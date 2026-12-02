"""Exploration : quel dosage du risque permet à GoldTrendH4 de battre l'achat-conservation de l'or ?

Copie d'étude : ne modifie ni swing.py ni GoldTrendH4.mq5. Période : 10/2021 -> 11/2026.

- Achat-conservation : 1 once d'or par tranche de son prix (sans levier), avec et sans le swap acheteur
  d'un CFD (4,5 %/an, triple le mercredi), comme si on gardait la position chez Exness.
- EA : risque de 0,5 % à 8 % par trade (lots fractionnaires, puis lots réels sur 3 000 $ et 10 000 $).
- Tirages aléatoires : on rejoue les 77 trades dans un ordre au hasard (avec remise) pour voir
  la pire baisse et le rendement probables, pas seulement ceux de l'historique.

Usage : python swing_risk.py
"""
from __future__ import annotations

from dataclasses import replace

import numpy as np
import pandas as pd

import swing

BASE = swing.SP(tf="H4", family="donchian", n=55, k_init=4.0, k_trail=4.0, direction="long")
S0, _, S2 = swing.SPLITS["H4"]
RISKS = [0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 5.0, 6.0, 8.0]


def daily_metrics(eq: pd.Series) -> dict:
    """eq : valeur liquidative indexée par date."""
    d = eq.resample("D").last().dropna()
    r = d.pct_change().dropna()
    years = (d.index[-1] - d.index[0]).days / 365.25
    dd = d / d.cummax() - 1
    cagr = (d.iloc[-1] / d.iloc[0]) ** (1 / years) - 1
    # pire durée sous l'ancien sommet
    under = dd < 0
    longest, cur, start = 0, 0, None
    for t, u in under.items():
        if u:
            start = start or t
            longest = max(longest, (t - start).days)
        else:
            start = None
    return {
        "rendement_%": round((d.iloc[-1] / d.iloc[0] - 1) * 100, 1),
        "cagr_%": round(cagr * 100, 1),
        "pire_baisse_%": round(-dd.min() * 100, 1),
        "sharpe": round(r.mean() / r.std() * np.sqrt(252), 2),
        "calmar": round(cagr / -dd.min(), 2),
        "pire_annee_%": round((d.resample("YE").last().pct_change().dropna().min()) * 100, 1)
        if len(d.resample("YE").last()) > 2 else None,
        "jours_sous_sommet": longest,
    }


def buy_hold(df: pd.DataFrame, with_swap: bool) -> pd.Series:
    s = df[(df.time >= pd.Timestamp(S0))].set_index("time").close
    px = s.resample("D").last().dropna()
    eq = px / px.iloc[0]
    if with_swap:
        drag = np.ones(len(px))
        for i in range(1, len(px)):
            nights = swing.nights_weight(px.index[i - 1], px.index[i])
            drag[i] = drag[i - 1] * (1 - swing.SWAP_LONG_ANNUAL / 360 * nights)
        eq = eq * drag
    return eq * 10000


def leverage_stats(tr: pd.DataFrame) -> tuple[float, float]:
    """Exposition notionnelle à l'entrée en multiple du solde (moyenne, max)."""
    bal_before = tr.balance - tr.pnl
    lev = tr.lots * swing.CONTRACT * tr.entry / bal_before
    return round(float(lev.mean()), 2), round(float(lev.max()), 2)


def bootstrap(r: np.ndarray, risk: float, n_trades: int, sims=5000, seed=7) -> dict:
    """Rejoue n_trades R tirés au hasard (avec remise), mise = risk % du solde courant."""
    rng = np.random.default_rng(seed)
    draws = rng.choice(r, size=(sims, n_trades), replace=True)
    growth = 1 + draws * risk / 100
    eq = np.cumprod(growth, axis=1)
    peak = np.maximum.accumulate(np.concatenate([np.ones((sims, 1)), eq], axis=1), axis=1)[:, 1:]
    dd = 1 - eq / peak
    maxdd = dd.max(axis=1)
    final = eq[:, -1]
    return {
        "rend_median_%": round((np.median(final) - 1) * 100, 1),
        "rend_p10_%": round((np.percentile(final, 10) - 1) * 100, 1),
        "P(perte)": f"{(final < 1).mean():.0%}",
        "baisse_mediane_%": round(np.median(maxdd) * 100, 1),
        "baisse_p95_%": round(np.percentile(maxdd, 95) * 100, 1),
        "P(baisse>30%)": f"{(maxdd > 0.30).mean():.1%}",
    }


def main():
    pd.set_option("display.width", 200)
    df = swing.load("H4")

    print("== Achat-conservation de l'or, 10/2021 -> 11/2026 ==")
    bh = {"Or sans swap": buy_hold(df, False), "Or en CFD (swap 4,5 %/an)": buy_hold(df, True)}
    rows = [{"stratégie": k, **daily_metrics(v)} for k, v in bh.items()]

    print("== EA, lots fractionnaires ==")
    trades_ref = None
    for risk in RISKS:
        p = replace(BASE, risk_pct=risk, initial_balance=10000.0)
        tr, eq = swing.simulate(df, p, S0, S2)
        if risk == 1.0:
            trades_ref = tr
        lev_mean, lev_max = leverage_stats(tr)
        m = daily_metrics(eq.set_index("time").equity)
        rows.append({"stratégie": f"EA risque {risk:g} %", **m, "levier_moy": lev_mean, "levier_max": lev_max})
    res = pd.DataFrame(rows)
    print(res.to_string(index=False))
    res.to_csv(swing.OUT / "risk_sizing.csv", index=False)

    print("\n== EA par année (rendement %) ==")
    yrows = {}
    for risk in [1.0, 2.0, 3.0, 4.0, 5.0]:
        tr, eq = swing.simulate(df, replace(BASE, risk_pct=risk, initial_balance=10000.0), S0, S2)
        e = eq.set_index("time").equity.resample("YE").last()
        e = pd.concat([pd.Series([10000.0], index=[pd.Timestamp(S0) - pd.Timedelta(days=1)]), e])
        yrows[f"EA {risk:g} %"] = (e.pct_change().dropna() * 100).round(1).to_numpy()
    for k, v in bh.items():
        e = v.resample("YE").last()
        e = pd.concat([pd.Series([v.iloc[0]], index=[v.index[0] - pd.Timedelta(days=1)]), e])
        yrows[k] = (e.pct_change().dropna() * 100).round(1).to_numpy()
    years = list(range(2021, 2027))
    print(pd.DataFrame(yrows, index=years).T.to_string())

    print("\n== Tirages aléatoires des 77 trades (5 000 tirages) ==")
    r = trades_ref.r.to_numpy()
    brows = [{"risque_%": risk, **bootstrap(r, risk, len(r))} for risk in RISKS]
    print(pd.DataFrame(brows).to_string(index=False))

    print("\n== Lots réels (minimum 0,01, pas de 0,01) ==")
    lrows = []
    for bal in (3000.0, 10000.0):
        for risk in [1.0, 2.0, 3.0, 5.0]:
            p = replace(BASE, risk_pct=risk, initial_balance=bal, fractional=False, max_risk_min_lot=0.0)
            tr, eq = swing.simulate(df, p, S0, S2)
            st = swing.stats(tr, eq, bal)
            m = daily_metrics(eq.set_index("time").equity)
            lrows.append({"solde": int(bal), "risque_%": risk, "trades": st.get("trades"),
                          **{k: m[k] for k in ("rendement_%", "cagr_%", "pire_baisse_%", "sharpe")}})
    print(pd.DataFrame(lrows).to_string(index=False))


if __name__ == "__main__":
    main()
