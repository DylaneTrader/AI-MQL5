"""Exploration : filtre de régime (tendance de fond) pour GoldTrendH4, sur 2003 -> 2026 (Dukascopy).

Copie d'étude : ne modifie ni swing.py ni GoldTrendH4.mq5. Mêmes signaux que l'EA (canal 55, stop 4 ATR,
risque 3 %) ; seul change le droit d'acheter / vendre selon le régime.

Régime (calculé sur les clôtures QUOTIDIENNES, appliqué le lendemain : pas de regard vers le futur) :
  mm{N}     haussier si clôture > moyenne mobile N jours, baissier sinon
  x50_200   haussier si MM50 > MM200
  mom{M}    haussier si clôture > clôture d'il y a M mois (momentum)

Règles :
  A  « achats filtrés »    : achats seulement en régime haussier, jamais de vente
  B  « + ventes en baisse » : achats toujours (EA actuel) + ventes en régime baissier
  C  « symétrique »        : achats en régime haussier, ventes en régime baissier

Attention au biais : l'idée vient de l'observation de 2011-2015. On teste donc des définitions
standard, sans les optimiser, et on regarde si TOUTES vont dans le même sens.

Usage : python swing_regime.py
"""
from __future__ import annotations

from dataclasses import replace

import numpy as np
import pandas as pd

import swing
from swing_long import EA, PERIODS, REGIMES, gold_eq, load
from swing_risk import daily_metrics

_ORIG = swing.prepare
CURRENT = {"up": None, "rule": None}


def regime_daily(df: pd.DataFrame, kind: str) -> pd.Series:
    """Série booléenne quotidienne (True = haussier), décalée d'un jour."""
    c = df.set_index("time").close.resample("D").last().dropna()
    if kind.startswith("mm"):
        up = c > c.rolling(int(kind[2:])).mean()
    elif kind == "x50_200":
        up = c.rolling(50).mean() > c.rolling(200).mean()
    elif kind.startswith("mom"):
        m = int(kind[3:])
        up = c > c.shift(int(m * 21))       # ~21 séances par mois
    else:
        raise ValueError(kind)
    up = up.where(up.index >= up.index[0] + pd.Timedelta(days=400))  # période de chauffe
    up = up.astype("float").shift(1)          # connu seulement le lendemain
    return up.asfreq("D").ffill().map(lambda v: np.nan if pd.isna(v) else bool(v))


def _prepare(df, p):
    d = _ORIG(df, p)
    if CURRENT["up"] is None:
        return d
    up = CURRENT["up"].reindex(d.time.dt.normalize()).to_numpy()
    up_ok = np.where(pd.isna(up), False, up).astype(bool)
    dn_ok = np.where(pd.isna(up), False, ~up_ok).astype(bool)
    rule = CURRENT["rule"]
    longs = d.raw == 1
    shorts = d.raw == -1
    if rule == "A":
        d["sig"] = np.where(longs & up_ok, 1, 0)
    elif rule == "B":
        d["sig"] = np.where(longs, 1, np.where(shorts & dn_ok, -1, 0))
    elif rule == "C":
        d["sig"] = np.where(longs & up_ok, 1, np.where(shorts & dn_ok, -1, 0))
    return d


swing.prepare = _prepare


def run(df, kind, rule, start, end, p=EA):
    CURRENT["up"] = regime_daily(df, kind) if kind else None
    CURRENT["rule"] = rule
    pp = p if kind is None else replace(p, direction="both")
    tr, eq = swing.simulate(df, pp, start, end)
    CURRENT["up"] = None
    s = swing.stats(tr, eq, p.initial_balance)
    m = daily_metrics(eq.set_index("time").equity)
    return tr, s, m


KINDS = ["mm200", "x50_200", "mom12"]
RULES = {"A": "achats filtrés", "B": "+ ventes en baisse", "C": "symétrique"}


def main():
    pd.set_option("display.width", 230)
    df = load()

    print("== 1) Part du temps en régime haussier (2003-06 -> 2026-10) ==")
    for k in KINDS:
        r = regime_daily(df, k)
        r = r[(r.index >= "2003-06-01")].dropna()
        bear = r[(r.index >= "2011-09-01") & (r.index < "2016-01-01")]
        print(f"{k:8s} haussier {r.mean():.0%} du temps ; pendant 09/2011-2015 : {bear.mean():.0%} ; "
              f"changements de régime : {int((r.astype(int).diff().abs() > 0).sum())}")

    print("\n== 2) Résultats par période (risque 3 %) ==")
    rows = []
    variants = [("EA actuel", None, None)] + [(f"{k} {r} {RULES[r]}", k, r) for k in KINDS for r in RULES]
    for name, k, r in variants:
        row = {"variante": name}
        for lab, s0, s1 in PERIODS + [REGIMES[2]]:
            short = {"2003-06 -> 2021-09 (jamais vu)": "03-21", "2021-10 -> 2026-10 (période connue)": "21-26",
                     "2003-06 -> 2026-10 (tout)": "tout", "09/2011-2015 marché baissier": "11-15"}[lab]
            tr, s, m = run(df, k, r, s0, s1)
            row[f"{short} PF"] = s.get("profit_factor")
            row[f"{short} %"] = m["rendement_%"]
            if short == "tout":
                row["tout /an"] = m["cagr_%"]
                row["tout baisse"] = m["pire_baisse_%"]
                row["tout sharpe"] = m["sharpe"]
                row["trades"] = s.get("trades")
                row["ventes"] = s.get("n_short")
                row["PF ventes"] = s.get("pf_short")
        rows.append(row)
        print(name, flush=True)
    res = pd.DataFrame(rows)
    res.to_csv(swing.OUT / "regime_results.csv", index=False)
    print(res.to_string(index=False))
    g = gold_eq(df, "2003-06-01", "2026-11-01", swap=False)
    gm = daily_metrics(g)
    print(f"\nOr 2003-2026 : {gm['rendement_%']} %, {gm['cagr_%']} %/an, baisse {gm['pire_baisse_%']} %, sharpe {gm['sharpe']}")

    print("\n== 3) Robustesse : autres longueurs (PF et rendement sur 23 ans, et 09/2011-2015) ==")
    rows = []
    for k in ["mm100", "mm150", "mm200", "mm250", "mom6", "mom9", "mom12"]:
        for r in RULES:
            _, s, m = run(df, k, r, "2003-06-01", "2026-11-01")
            _, sb, mb = run(df, k, r, "2011-09-01", "2016-01-01")
            rows.append({"régime": k, "règle": r, "PF": s.get("profit_factor"), "rend %": m["rendement_%"],
                         "/an": m["cagr_%"], "baisse": m["pire_baisse_%"], "sharpe": m["sharpe"],
                         "11-15 %": mb["rendement_%"]})
    rb = pd.DataFrame(rows)
    _, s0, m0 = run(df, None, None, "2003-06-01", "2026-11-01")
    _, sb0, mb0 = run(df, None, None, "2011-09-01", "2016-01-01")
    print(f"Référence EA : PF {s0['profit_factor']}, {m0['rendement_%']} %, {m0['cagr_%']} %/an, "
          f"baisse {m0['pire_baisse_%']} %, sharpe {m0['sharpe']}, 2011-15 {mb0['rendement_%']} %")
    print(rb.to_string(index=False))
    for r in RULES:
        x = rb[rb["règle"] == r]
        print(f"Règle {r} : sharpe > référence dans {(x.sharpe > m0['sharpe']).sum()}/{len(x)} cas, "
              f"rendement > référence dans {(x['rend %'] > m0['rendement_%']).sum()}/{len(x)}, "
              f"baisse < référence dans {(x.baisse < m0['pire_baisse_%']).sum()}/{len(x)}")
    rb.to_csv(swing.OUT / "regime_robustness.csv", index=False)

    print("\n== 4) Par année : EA actuel vs meilleure règle (sharpe) de la robustesse ==")
    best = rb.sort_values("sharpe", ascending=False).iloc[0]
    print(f"Retenue pour l'illustration : {best['régime']} règle {best['règle']}")
    out = {}
    for lab, k, r in (("EA actuel", None, None), (f"{best['régime']} {best['règle']}", best["régime"], best["règle"])):
        CURRENT["up"] = regime_daily(df, k) if k else None
        CURRENT["rule"] = r
        pp = EA if k is None else replace(EA, direction="both")
        tr, eq = swing.simulate(df, pp, "2003-06-01", "2026-11-01")
        CURRENT["up"] = None
        e = eq.set_index("time").equity.resample("YE").last()
        e = pd.concat([pd.Series([EA.initial_balance], index=[pd.Timestamp("2003-05-31")]), e])
        out[lab] = (e.pct_change().dropna() * 100).round(1).to_numpy()
        years = e.index[1:].year
    gy = df.set_index("time").close.resample("YE").last()
    gy = pd.concat([pd.Series([df[df.time >= "2003-06-01"].open.iloc[0]], index=[pd.Timestamp("2003-05-31")]), gy])
    out["or"] = (gy.pct_change().dropna() * 100).round(1).to_numpy()
    print(pd.DataFrame(out, index=years).T.to_string())


if __name__ == "__main__":
    main()
