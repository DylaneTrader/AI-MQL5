#!/usr/bin/env python3
"""
Rejoue hors testeur d'autres take profits sur les trades d'un backtest SANS TP (InpTPMode=TP_NONE : sortie au
SL ou en fin de journée), grâce aux excursions journalisées par l'EA (v1.20) :
  - mfe_r : plus grand gain latent atteint avant la sortie (multiples du risque initial) ;
  - runup : écart favorable atteint avant l'exécution de l'ordre limite (un TP plus proche aurait fait
    annuler l'ordre : CIBLE_ATTEINTE) ;
  - sessRR : distance du niveau de session qu'aurait visé la v1.10.

TP fixe à x R : trade conservé si runup < x ; gain x si mfe >= x, sinon résultat réel (SL ou fin de journée).
Approximation : un trade fermé plus tôt libère la place pour un autre setup, ce que ce rejeu ignore.

Usage :
    python tools/research/exit_study.py --run Or=build/runs/is_diag_notp --run EURUSD=build/runs/eu_is_notp \
        --out reports/etude_sorties
"""

import argparse
import sys
from pathlib import Path

import matplotlib
import numpy as np
import pandas as pd

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from parse_report import analyse_trades  # noqa: E402

GRID = (0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0)


def stats(r: np.ndarray) -> dict:
    if len(r) == 0:
        return {"trades": 0}
    gains, losses = r[r > 0].sum(), -r[r < 0].sum()
    t = r.mean() / (r.std(ddof=1) / np.sqrt(len(r))) if len(r) > 2 else np.nan
    return {"trades": len(r), "gagnants": (r > 0).mean(), "R moyen": r.mean(), "t": t,
            "PF": gains / losses if losses > 0 else np.nan}


def replay(trades: list) -> pd.DataFrame:
    df = pd.DataFrame(trades)
    df = df[df.mfe.notna()]
    runup = df.runup.fillna(0.0).to_numpy()          # entrée au marché : pas d'attente
    mfe, real = df.mfe.to_numpy(), df.r.to_numpy()
    rows = [{"politique": "Sans TP (SL ou fin de journée)", **stats(real)}]
    sess = df.sess_rr.to_numpy(dtype=float)
    ok = np.isfinite(sess) & (runup < np.nan_to_num(sess, nan=0.0))
    r_sess = np.where(mfe[ok] >= sess[ok], sess[ok], real[ok])
    rows.append({"politique": "TP de session (v1.10)", **stats(r_sess)})
    for x in GRID:
        keep = runup < x
        r = np.where(mfe[keep] >= x, x, real[keep])
        rows.append({"politique": f"TP fixe {x:g} R", **stats(r)})
    return pd.DataFrame(rows).set_index("politique")


def md_table(df: pd.DataFrame) -> str:
    fmt = {"trades": "{:.0f}", "gagnants": "{:.0%}", "R moyen": "{:+.3f}", "t": "{:+.2f}", "PF": "{:.2f}"}
    cols = list(df.columns)
    lines = ["| politique | " + " | ".join(cols) + " |", "|---|" + "---:|" * len(cols)]
    for idx, row in df.iterrows():
        cells = [fmt[c].format(row[c]) if pd.notna(row[c]) else "-" for c in cols]
        lines.append(f"| {idx} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", action="append", required=True, metavar="NOM=DOSSIER")
    ap.add_argument("--out", type=Path, default=Path("reports/etude_sorties"))
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    md = ["# Rejeu des take profits sur les trades sans TP", ""]
    fig, ax = plt.subplots(figsize=(8, 4))
    for item in args.run:
        name, folder = item.split("=", 1)
        trades = analyse_trades(Path(folder) / "trades.csv")["trades"]
        tab = replay(trades)
        md += [f"## {name} ({Path(folder).name})", "", md_table(tab), ""]
        fixed = tab[tab.index.str.startswith("TP fixe")]
        ax.plot(GRID, fixed["R moyen"], marker="o", label=name)
    ax.axhline(0, color="k", lw=0.8)
    ax.set_xlabel("TP fixe (multiples du risque)")
    ax.set_ylabel("R moyen par trade")
    ax.set_title("Résultat moyen selon la distance du TP (rejeu, 2022-2024)")
    ax.legend()
    fig.tight_layout()
    fig.savefig(args.out / "courbe_tp.png", dpi=110)
    md += ["![Courbe des TP](courbe_tp.png)", ""]
    text = "\n".join(md) + "\n"
    (args.out / "resultats.md").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
