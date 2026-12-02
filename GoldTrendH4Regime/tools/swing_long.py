"""GoldTrendH4 sur l'historique long Dukascopy (2003 -> 2026), réglages INCHANGÉS.

Les réglages de l'EA (canal 55, stop 4 ATR, achats seulement) ont été choisis sur 10/2021-2023 :
toute la période 2003 -> 09/2021 est donc un test hors échantillon jamais vu.

Hypothèses : spread minimum 200 points (l'historique de spread Dukascopy n'est pas utilisé) + 20 points
de glissement ; swap acheteur 4,5 %/an (prudent : les taux étaient proches de 0 en 2009-2015 et 2020-2021).

Usage : python swing_long.py
"""
from __future__ import annotations

from dataclasses import replace

import numpy as np
import pandas as pd

import swing
from swing_risk import daily_metrics

EA = swing.SP(tf="H4", family="donchian", n=55, k_init=4.0, k_trail=4.0, direction="long",
              risk_pct=3.0, initial_balance=10000.0)
PERIODS = [("2003-06 -> 2021-09 (jamais vu)", "2003-06-01", "2021-10-01"),
           ("2021-10 -> 2026-10 (période connue)", "2021-10-01", "2026-11-01"),
           ("2003-06 -> 2026-10 (tout)", "2003-06-01", "2026-11-01")]
REGIMES = [("2003-2008 hausse + krach", "2003-06-01", "2009-01-01"),
           ("2009-08/2011 envolée", "2009-01-01", "2011-09-01"),
           ("09/2011-2015 marché baissier", "2011-09-01", "2016-01-01"),
           ("2016-2018 sans direction", "2016-01-01", "2019-01-01"),
           ("2019-09/2021", "2019-01-01", "2021-10-01")]


def load() -> pd.DataFrame:
    return pd.read_parquet(swing.DATA / "XAUUSD_dukascopy_H4.parquet")


def gold_eq(df, start, end, swap=True) -> pd.Series:
    s = df[(df.time >= start) & (df.time < end)].set_index("time").close.resample("D").last().dropna()
    eq = s / s.iloc[0]
    if swap:
        drag = np.ones(len(s))
        for i in range(1, len(s)):
            drag[i] = drag[i - 1] * (1 - swing.SWAP_LONG_ANNUAL / 360 * swing.nights_weight(s.index[i - 1], s.index[i]))
        eq = eq * drag
    return eq * 10000


def ea(df, p, start, end):
    tr, eq = swing.simulate(df, p, start, end)
    s = swing.stats(tr, eq, p.initial_balance)
    m = daily_metrics(eq.set_index("time").equity)
    return tr, eq, s, m


def main():
    pd.set_option("display.width", 220)
    df = load()
    print(f"Données Dukascopy H4 : {len(df)} bougies, {df.time.iloc[0]} -> {df.time.iloc[-1]}")

    # 0) concordance avec Exness sur la période commune
    ex = swing.load("H4")
    a = df.set_index("time").close
    b = ex.set_index("time").close
    j = pd.concat([a, b], axis=1, keys=["duka", "exness"]).dropna()
    j = j[j.index >= "2021-10-01"]
    print(f"\n== 0) Concordance Dukascopy / Exness (H4, {len(j)} clôtures communes depuis 10/2021) ==")
    print(f"écart moyen {float((j.duka - j.exness).mean()):+.2f} $, écart absolu médian "
          f"{float((j.duka - j.exness).abs().median()):.2f} $, corrélation des variations "
          f"{float(j.pct_change().corr().iloc[0, 1]):.4f}")
    for name, d in (("Dukascopy", df), ("Exness", ex)):
        tr, eq, s, m = ea(d, EA, "2021-10-01", "2026-11-01")
        print(f"EA sur {name:9s} : {s['trades']} trades, PF {s['profit_factor']}, {s['return_pct']} %, "
              f"baisse {m['pire_baisse_%']} %")

    # 1) périodes
    print("\n== 1) EA (risque 3 %) contre achat-conservation ==")
    rows = []
    for lab, s0, s1 in PERIODS:
        tr, eq, s, m = ea(df, EA, s0, s1)
        g = daily_metrics(gold_eq(df, s0, s1, swap=False))
        gc = daily_metrics(gold_eq(df, s0, s1, swap=True))
        rows.append({"période": lab, "trades": s["trades"], "PF": s["profit_factor"], "t": s["t_stat"],
                     "EA rend.": m["rendement_%"], "EA /an": m["cagr_%"], "EA baisse": m["pire_baisse_%"],
                     "EA sharpe": m["sharpe"], "or rend.": g["rendement_%"], "or /an": g["cagr_%"],
                     "or baisse": g["pire_baisse_%"], "or sharpe": g["sharpe"], "or CFD /an": gc["cagr_%"]})
    print(pd.DataFrame(rows).to_string(index=False))

    # 2) régimes
    print("\n== 2) Par régime de marché ==")
    rows = []
    for lab, s0, s1 in REGIMES:
        tr, eq, s, m = ea(df, EA, s0, s1)
        g = daily_metrics(gold_eq(df, s0, s1, swap=False))
        rows.append({"régime": lab, "trades": s["trades"], "PF": s["profit_factor"],
                     "EA rend.": m["rendement_%"], "EA baisse": m["pire_baisse_%"],
                     "or rend.": g["rendement_%"], "or baisse": g["pire_baisse_%"]})
    print(pd.DataFrame(rows).to_string(index=False))

    # 3) par année
    print("\n== 3) Par année (rendement %) ==")
    tr, eq, s, m = ea(df, EA, "2003-06-01", "2026-11-01")
    e = eq.set_index("time").equity.resample("YE").last()
    e = pd.concat([pd.Series([EA.initial_balance], index=[pd.Timestamp("2003-05-31")]), e])
    g = df.set_index("time").close.resample("YE").last()
    g = pd.concat([pd.Series([df[df.time >= "2003-06-01"].open.iloc[0]], index=[pd.Timestamp("2003-05-31")]), g])
    ntr = tr.groupby(tr.exit_time.dt.year).size()
    yr = pd.DataFrame({"EA %": (e.pct_change().dropna() * 100).round(1).to_numpy(),
                       "or %": (g.pct_change().dropna() * 100).round(1).to_numpy()},
                      index=e.index[1:].year)
    yr["trades"] = ntr.reindex(yr.index).fillna(0).astype(int)
    print(yr.T.to_string())
    print(f"Années EA positives : {(yr['EA %'] > 0).sum()} / {len(yr)} ; années où l'or baisse : "
          f"{(yr['or %'] < 0).sum()}, EA positif dans {((yr['or %'] < 0) & (yr['EA %'] > 0)).sum()} d'entre elles")
    tr.to_csv(swing.OUT / "trades_long_history.csv", index=False)

    # 4) robustesse : réglages voisins sur la période jamais vue
    print("\n== 4) Réglages voisins sur 2003 -> 09/2021 (PF, achats seulement) ==")
    grid = {}
    for n in (20, 35, 55, 80, 110):
        for k in (2.5, 3.0, 4.0, 5.0, 6.0):
            s = ea(df, replace(EA, n=n, k_init=k, k_trail=k), "2003-06-01", "2021-10-01")[2]
            grid[(n, k)] = s.get("profit_factor")
    g = pd.Series(grid).unstack()
    g.index.name, g.columns.name = "canal", "stop ATR"
    print(g.round(2).to_string())
    print(f"Réglages rentables : {(g > 1).sum().sum()} / {g.size}")

    # 5) ventes sur la période longue (dont le marché baissier)
    print("\n== 5) Ventes seules (canal 55, stop 4 ATR, swap vendeur 0) ==")
    for lab, s0, s1 in [PERIODS[0], REGIMES[2], PERIODS[2]]:
        tr, eq, s, m = ea(df, replace(EA, direction="both"), s0, s1)
        sh = tr[tr.dir == -1]
        pf = sh.pnl[sh.pnl > 0].sum() / -sh.pnl[sh.pnl < 0].sum() if (sh.pnl < 0).any() else None
        print(f"{lab:35s} ventes {len(sh):3d}  PF ventes {pf:.2f}  | achats+ventes : PF {s['profit_factor']}, "
              f"{m['rendement_%']} %, baisse {m['pire_baisse_%']} %")

    # 6) sensibilité aux coûts sur la période jamais vue
    print("\n== 6) Sensibilité aux coûts, 2003 -> 09/2021 ==")
    for lab, p, sw in [("hypothèse de base", EA, None), ("spread min 500 pts", replace(EA, min_spread_pts=500), None),
                       ("sans swap", EA, 0.0), ("swap 8 %/an", EA, 0.08)]:
        old = swing.SWAP_LONG_ANNUAL
        if sw is not None:
            swing.SWAP_LONG_ANNUAL = sw
        s, m = ea(df, p, "2003-06-01", "2021-10-01")[2:]
        swing.SWAP_LONG_ANNUAL = old
        print(f"{lab:20s} PF {s['profit_factor']}  rend. {m['rendement_%']} %  /an {m['cagr_%']} %  baisse {m['pire_baisse_%']} %")


if __name__ == "__main__":
    main()
