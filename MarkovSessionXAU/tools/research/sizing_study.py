#!/usr/bin/env python3
"""
Taille de position : mêmes trades (résultats en R d'un journal de l'EA), règles de risque différentes.

Règles comparées :
  - risque fixe 0,5 % / 1 % / 2 % du capital ;
  - risque réduit en drawdown : 1 %, puis 0,5 % sous -5 % du pic, 0,25 % sous -10 % (InpDDRiskThreshold) ;
  - Kelly fractionnaire : 1/4 du Kelly estimé sur les trades passés (au moins 30), plafonné à 2 %, 0 si négatif ;
  - anti-martingale : +0,5 % après un gain (plafond 2 %), retour à 1 % après une perte.

Pour chaque règle : rendement, drawdown max et rapport rendement / drawdown sur la séquence réelle, puis
distribution sur 2 000 séquences tirées au hasard (bootstrap des trades) : médiane, 5e centile, probabilité
d'un drawdown de plus de 20 %.

Usage :
    python tools/research/sizing_study.py --run "Or sans TP=build/runs/is_diag_notp" --out reports/etude_taille
"""

import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from parse_report import analyse_trades  # noqa: E402


def fixed(p):
    return lambda hist, eq, peak: p


def dd_throttle(hist, eq, peak):
    dd = 1 - eq / peak
    return 0.0025 if dd >= 0.10 else 0.005 if dd >= 0.05 else 0.01


def kelly_quarter(hist, eq, peak):
    if len(hist) < 30:
        return 0.005
    r = np.asarray(hist)
    wins, losses = r[r > 0], -r[r < 0]
    if len(wins) == 0 or len(losses) == 0:
        return 0.005
    p, b = len(wins) / len(r), wins.mean() / losses.mean()
    k = p - (1 - p) / b
    return float(np.clip(k / 4, 0.0, 0.02))


def anti_martingale(hist, eq, peak):
    streak = 0
    for x in reversed(hist):
        if x > 0:
            streak += 1
        else:
            break
    return min(0.01 + 0.005 * streak, 0.02)


RULES = {"Risque fixe 0,5 %": fixed(0.005), "Risque fixe 1 %": fixed(0.01), "Risque fixe 2 %": fixed(0.02),
         "Réduit en drawdown (1 % -> 0,5 % -> 0,25 %)": dd_throttle, "Kelly / 4 (plafond 2 %)": kelly_quarter,
         "Anti-martingale (1 % à 2 %)": anti_martingale}


def simulate(r: np.ndarray, rule):
    eq, peak, max_dd = 1.0, 1.0, 0.0
    hist = []
    for x in r:
        risk = rule(hist, eq, peak)
        eq *= 1 + risk * x
        peak = max(peak, eq)
        max_dd = max(max_dd, 1 - eq / peak)
        hist.append(x)
    return eq - 1, max_dd


def study(r: np.ndarray, n_boot=2000, seed=0) -> pd.DataFrame:
    rng = np.random.default_rng(seed)
    boots = [rng.choice(r, len(r), replace=True) for _ in range(n_boot)]
    rows = []
    for name, rule in RULES.items():
        ret, dd = simulate(r, rule)
        sims = np.array([simulate(b, rule) for b in boots])
        rows.append({"règle": name, "rendement": ret, "DD max": dd, "rendement / DD": ret / dd if dd > 0 else np.nan,
                     "bootstrap : médiane": np.median(sims[:, 0]), "5e centile": np.percentile(sims[:, 0], 5),
                     "P(DD > 20 %)": np.mean(sims[:, 1] > 0.20)})
    return pd.DataFrame(rows).set_index("règle")


def md_table(df: pd.DataFrame) -> str:
    pct = {"rendement", "DD max", "bootstrap : médiane", "5e centile", "P(DD > 20 %)"}
    cols = list(df.columns)
    lines = ["| règle | " + " | ".join(cols) + " |", "|---|" + "---:|" * len(cols)]
    for idx, row in df.iterrows():
        cells = [(f"{row[c]:+.1%}" if c in ("rendement", "bootstrap : médiane", "5e centile") else
                  f"{row[c]:.1%}" if c in pct else f"{row[c]:+.2f}") if pd.notna(row[c]) else "-" for c in cols]
        lines.append(f"| {idx} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", action="append", required=True, metavar="NOM=DOSSIER")
    ap.add_argument("--out", type=Path, default=Path("reports/etude_taille"))
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    md = ["# Taille de position : mêmes trades, règles de risque différentes", ""]
    for item in args.run:
        name, folder = item.split("=", 1)
        trades = sorted(analyse_trades(Path(folder) / "trades.csv")["trades"], key=lambda t: t["open"])
        r = np.array([t["r"] for t in trades])
        p, wins, losses = (r > 0).mean(), r[r > 0], -r[r < 0]
        kelly = p - (1 - p) / (wins.mean() / losses.mean()) if len(wins) and len(losses) else np.nan
        md += [f"## {name} : {len(r)} trades, R moyen {r.mean():+.3f}, Kelly estimé {kelly:+.1%}", "",
               md_table(study(r)), ""]
    text = "\n".join(md) + "\n"
    (args.out / "resultats.md").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
