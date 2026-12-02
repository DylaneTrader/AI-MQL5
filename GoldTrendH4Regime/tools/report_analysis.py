"""Analyses et figures du rapport GoldTrendH4Regime (2003 -> 2026, données Dukascopy H4).

EA : cassure Donchian 55 bougies H4, stop initial et suiveur 4 ATR(20), achats toujours, ventes seulement
si la clôture D1 est sous celle d'il y a 252 séances, risque 3 % par trade, 10 000 $ de départ.
Sorties : results/rapport/*.png et results/rapport/metrics.json
Usage : python report_analysis.py
"""
from __future__ import annotations

import json
from dataclasses import replace
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.dates as mdates
import matplotlib.pyplot as plt
import matplotlib.ticker as mticker
import numpy as np
import pandas as pd

import swing
import swing_regime as sr

OUT = swing.OUT / "rapport"
OUT.mkdir(parents=True, exist_ok=True)
START, END = "2003-06-01", "2026-11-01"
EA = replace(sr.EA, direction="both")            # risque 3 %, 10 000 $, canal 55, 4 ATR
C_EA, C_GOLD, C_CFD = "#2a78d6", "#eb6834", "#eda100"
SURF, INK, INK2, GRID, BAND = "#ffffff", "#0b0b0b", "#52514e", "#e4e3df", "#f0efec"
M: dict = {}

plt.rcParams.update({"font.family": "Segoe UI", "font.size": 9.5, "text.color": INK, "axes.labelcolor": INK2,
                     "xtick.color": INK2, "ytick.color": INK2, "axes.edgecolor": GRID})


def style(a, pct=True, zero=True):
    a.set_facecolor(SURF)
    a.grid(axis="y", color=GRID, lw=0.7)
    if zero:
        a.axhline(0, color=INK2, lw=0.8)
    for sp in ("top", "right", "left"):
        a.spines[sp].set_visible(False)
    a.tick_params(length=0)
    if pct:
        a.yaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v:+.0f} %" if v else "0"))


def save(fig, name):
    fig.savefig(OUT / name, dpi=170, bbox_inches="tight", facecolor=SURF)
    plt.close(fig)


# ------------------------------------------------------------------ simulation
def simulate(df, p=EA, kind="mom12", start=START, end=END):
    sr.CURRENT["up"], sr.CURRENT["rule"] = sr.regime_daily(df, kind), "B"
    tr, eq = swing.simulate(df, p, start, end)
    sr.CURRENT["up"] = None
    return tr, eq


def metrics(d: pd.Series) -> dict:
    """d : valeur liquidative quotidienne."""
    r = d.pct_change().dropna()
    yrs = (d.index[-1] - d.index[0]).days / 365.25
    cagr = (d.iloc[-1] / d.iloc[0]) ** (1 / yrs) - 1
    dd = d / d.cummax() - 1
    under, longest, st = dd < 0, 0, None
    for t, u in under.items():
        if u:
            st = st or t
            longest = max(longest, (t - st).days)
        else:
            st = None
    m = d.resample("ME").last().pct_change().dropna()
    neg = r[r < 0]
    return {"total": (d.iloc[-1] / d.iloc[0] - 1) * 100, "cagr": cagr * 100, "vol": r.std() * np.sqrt(252) * 100,
            "maxdd": -dd.min() * 100, "sharpe": r.mean() / r.std() * np.sqrt(252),
            "sortino": r.mean() / neg.std() * np.sqrt(252), "calmar": cagr / -dd.min(),
            "underwater_days": longest, "pct_months_pos": (m > 0).mean() * 100,
            "worst_month": m.min() * 100, "best_month": m.max() * 100}


def gold_series(df, swap: bool) -> pd.Series:
    s = df[(df.time >= START) & (df.time < END)].set_index("time").close.resample("D").last().ffill()
    eq = s / s.iloc[0]
    if swap:
        drag = np.ones(len(s))
        for i in range(1, len(s)):
            drag[i] = drag[i - 1] * (1 - swing.SWAP_LONG_ANNUAL / 360 * swing.nights_weight(s.index[i - 1], s.index[i]))
        eq = eq * drag
    return eq * 10000


def main():
    df = sr.load()
    tr, eq = simulate(df)
    ea = eq.set_index("time").equity.resample("D").last().ffill()
    gold = gold_series(df, False)
    cfd = gold_series(df, True)
    idx = ea.index.intersection(gold.index)
    ea, gold, cfd = ea[idx], gold[idx], cfd[idx]
    tr.to_csv(OUT / "trades.csv", index=False)

    # ---------------- 1) synthèse
    M["synthese"] = {"EA": metrics(ea), "Or": metrics(gold), "Or CFD": metrics(cfd)}
    st = swing.stats(tr, eq, EA.initial_balance)
    longs, shorts = tr[tr.dir == 1], tr[tr.dir == -1]

    def side(x):
        w, l_ = x.pnl[x.pnl > 0], x.pnl[x.pnl < 0]
        return {"n": len(x), "pnl": x.pnl.sum(), "pf": w.sum() / -l_.sum(), "win": (x.pnl > 0).mean() * 100,
                "avg_r": x.r.mean(), "avg_win_r": x.r[x.r > 0].mean(), "avg_loss_r": x.r[x.r < 0].mean(),
                "best_r": x.r.max(), "worst_r": x.r.min(),
                "hold_days": ((x.exit_time - x.entry_time).dt.total_seconds() / 86400).mean()}
    M["trades"] = {"tous": side(tr), "achats": side(longs), "ventes": side(shorts), "t_stat": st["t_stat"],
                   "exposure": st["exposure_pct"], "swap": tr.swap.sum(), "par_an": len(tr) / 23.4}
    # part des gains apportée par les 10 % meilleurs trades
    srt = tr.pnl.sort_values(ascending=False)
    M["trades"]["top10pct_share"] = srt.iloc[:max(1, len(srt) // 10)].sum() / tr.pnl.sum() * 100

    # ---------------- 2) courbe de capital + baisses
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 6.4), sharex=True, gridspec_kw={"height_ratios": [2.2, 1], "hspace": 0.1})
    for s, c, lab, lw in ((gold, C_GOLD, "Or (achat-conservation)", 1.4), (ea, C_EA, "GoldTrendH4Regime", 1.9)):
        a1.plot(s.index, s, color=c, lw=lw, label=lab)
        a1.annotate(f"{s.iloc[-1]:,.0f} $".replace(",", " "), (s.index[-1], s.iloc[-1]), xytext=(5, 0),
                    textcoords="offset points", va="center", fontsize=8.5, color=INK2)
    a1.set_yscale("log")
    style(a1, pct=False, zero=False)
    a1.yaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v / 1000:.0f} k$"))
    a1.yaxis.set_minor_formatter(mticker.NullFormatter())
    a1.set_yticks([10000, 20000, 50000, 100000])
    a1.tick_params(which="minor", length=0)
    a1.legend(loc="upper left", frameon=False)
    a1.set_title("Capital de 10 000 $ (échelle logarithmique)", loc="left", fontsize=10.5)
    for s, c in ((gold, C_GOLD), (ea, C_EA)):
        dd = (s / s.cummax() - 1) * 100
        a2.fill_between(dd.index, dd, 0, color=c, alpha=0.35 if c == C_GOLD else 0.6, lw=0)
    style(a2)
    a2.set_title("Baisse depuis le dernier sommet", loc="left", fontsize=10.5)
    a2.xaxis.set_major_locator(mdates.YearLocator(2))
    a2.xaxis.set_major_formatter(mdates.DateFormatter("%Y"))
    save(fig, "f1_capital.png")

    # ---------------- 3) années
    ye = ea.resample("YE").last()
    ye = pd.concat([pd.Series([ea.iloc[0]], index=[ea.index[0] - pd.Timedelta(days=1)]), ye]).pct_change().dropna() * 100
    yg = gold.resample("YE").last()
    yg = pd.concat([pd.Series([gold.iloc[0]], index=[gold.index[0] - pd.Timedelta(days=1)]), yg]).pct_change().dropna() * 100
    years = list(ye.index.year)
    M["annees"] = {"annee": years, "ea": ye.round(1).tolist(), "or": yg.round(1).tolist(),
                   "trades": [int((tr.exit_time.dt.year == y).sum()) for y in years]}
    fig, a = plt.subplots(figsize=(10, 3.6))
    x = np.arange(len(years))
    a.bar(x - 0.2, yg.values, 0.38, color=C_GOLD, label="Or", zorder=2)
    a.bar(x + 0.2, ye.values, 0.38, color=C_EA, label="GoldTrendH4Regime", zorder=2)
    style(a)
    a.set_xticks(x, [str(y)[2:] if i % 1 == 0 else "" for i, y in enumerate(years)])
    a.set_xlim(-0.7, len(years) - 0.3)
    a.legend(loc="upper left", frameon=False, ncol=2)
    a.set_title("Rendement par année civile (2003 : depuis juin ; 2026 : jusqu'à fin octobre)", loc="left", fontsize=10.5)
    save(fig, "f2_annees.png")

    # ---------------- 4) glissant 12 mois (le graphique vu en séance, sans l'ancienne version)
    roll = pd.DataFrame({"ea": ea / ea.shift(365) - 1, "or": gold / gold.shift(365) - 1}).dropna() * 100
    roll["ecart"] = roll.ea - roll["or"]
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 6.2), sharex=True, gridspec_kw={"height_ratios": [2.2, 1], "hspace": 0.12})
    a1.axvspan(pd.Timestamp("2011-09-01"), pd.Timestamp("2016-01-01"), color=BAND, zorder=0)
    a1.plot(roll.index, roll["or"], color=C_GOLD, lw=1.3, label="Or (achat-conservation)")
    a1.plot(roll.index, roll.ea, color=C_EA, lw=1.8, label="GoldTrendH4Regime")
    style(a1)
    a1.text(pd.Timestamp("2013-10-15"), -33, "Marché baissier 2011-2015", ha="center", va="bottom", fontsize=8.5, color=INK2)
    a1.legend(loc="upper left", frameon=False, ncol=2)
    a1.set_title("Rendement des 12 mois précédents", loc="left", fontsize=10.5)
    e = roll.ecart
    a2.fill_between(e.index, e, 0, where=e >= 0, color=C_EA, alpha=0.6, lw=0, interpolate=True, label="EA devant")
    a2.fill_between(e.index, e, 0, where=e < 0, color=C_GOLD, alpha=0.5, lw=0, interpolate=True, label="Or devant")
    style(a2)
    a2.legend(loc="lower left", frameon=False, ncol=2, fontsize=8.5)
    a2.set_title("Écart sur 12 mois : EA − or (points de %)", loc="left", fontsize=10.5)
    a2.xaxis.set_major_locator(mdates.YearLocator(2))
    a2.xaxis.set_major_formatter(mdates.DateFormatter("%Y"))
    save(fig, "f3_glissant12.png")
    gneg, gup = roll["or"] < 0, roll["or"] > 20
    M["glissant"] = {
        "12m": {"ea_med": roll.ea.median(), "or_med": roll["or"].median(), "ea_min": roll.ea.min(), "or_min": roll["or"].min(),
                "ea_max": roll.ea.max(), "or_max": roll["or"].max(), "ea_neg": (roll.ea < 0).mean() * 100,
                "or_neg": (roll["or"] < 0).mean() * 100, "ea_devant": (e > 0).mean() * 100,
                "or_neg_ea_pos": ((roll.ea > 0) & gneg).sum() / gneg.sum() * 100,
                "or_neg_ea_med": roll.ea[gneg].median(), "or_neg_or_med": roll["or"][gneg].median(),
                "or_up20_ea_med": roll.ea[gup].median(), "or_up20_or_med": roll["or"][gup].median(),
                "dernier_ea": roll.ea.iloc[-1], "dernier_or": roll["or"].iloc[-1]}}
    for yrs in (3, 5):
        n = int(365.25 * yrs)
        ra = ((ea / ea.shift(n)) ** (1 / yrs) - 1).dropna() * 100
        rg = ((gold / gold.shift(n)) ** (1 / yrs) - 1).dropna() * 100
        dda = ea.rolling(n).apply(lambda v: -(v / np.maximum.accumulate(v) - 1).min(), raw=True).dropna() * 100
        ddg = gold.rolling(n).apply(lambda v: -(v / np.maximum.accumulate(v) - 1).min(), raw=True).dropna() * 100
        M["glissant"][f"{yrs}a"] = {"ea_devant": (ra > rg).mean() * 100, "ea_min": ra.min(), "or_min": rg.min(),
                                    "ea_neg": (ra < 0).mean() * 100, "or_neg": (rg < 0).mean() * 100,
                                    "ea_med": ra.median(), "or_med": rg.median(),
                                    "dd_moindre": (dda < ddg).mean() * 100,
                                    "ratio_devant": ((ra / dda) > (rg / ddg)).mean() * 100}

    # ---------------- 5) mois haussiers / baissiers de l'or (captures)
    mea = ea.resample("ME").last().pct_change().dropna() * 100
    mgo = gold.resample("ME").last().pct_change().dropna() * 100
    up, dn = mgo > 0, mgo < 0
    beta = np.cov(mea, mgo)[0, 1] / mgo.var()
    M["captures"] = {"up_capture": mea[up].mean() / mgo[up].mean() * 100, "down_capture": mea[dn].mean() / mgo[dn].mean() * 100,
                     "ea_mois_or_hausse": mea[up].mean(), "or_mois_hausse": mgo[up].mean(),
                     "ea_mois_or_baisse": mea[dn].mean(), "or_mois_baisse": mgo[dn].mean(),
                     "ea_pos_quand_or_baisse": (mea[dn] > 0).mean() * 100, "beta": beta,
                     "correlation": mea.corr(mgo), "n_up": int(up.sum()), "n_dn": int(dn.sum())}
    fig, a = plt.subplots(figsize=(5.2, 4.2))
    a.scatter(mgo, mea, s=12, color=C_EA, alpha=0.55, lw=0)
    lim = max(abs(mgo).max(), abs(mea).max()) * 1.05
    a.plot([-lim, lim], [-lim, lim], color=INK2, lw=0.8, ls="--")
    a.axvline(0, color=INK2, lw=0.6)
    style(a)
    a.xaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v:+.0f} %" if v else "0"))
    a.set_xlim(-lim, lim)
    a.set_ylim(-lim, lim)
    a.set_xlabel("Or, rendement du mois")
    a.set_ylabel("EA, rendement du mois")
    a.text(-lim * 0.95, lim * 0.9, "pointillés : EA = or", fontsize=8, color=INK2)
    a.set_title("280 mois : EA contre or", loc="left", fontsize=10.5)
    save(fig, "f4_captures.png")

    # ---------------- 6) pires baisses de l'or et comportement de l'EA
    dd = gold / gold.cummax() - 1
    episodes, i = [], 0
    vals = dd.values
    while i < len(vals):
        if vals[i] < 0:
            j = i
            while j < len(vals) and vals[j] < 0:
                j += 1
            seg = dd.iloc[i:j]
            trough = seg.idxmin()
            peak = dd.index[i - 1] if i > 0 else dd.index[0]
            episodes.append((seg.min(), peak, trough))
            i = j
        else:
            i += 1
    episodes = sorted(episodes)[:6]
    rows = []
    for depth, peak, trough in sorted(episodes, key=lambda x: x[1]):
        rows.append({"sommet": peak.strftime("%m/%Y"), "creux": trough.strftime("%m/%Y"),
                     "or": depth * 100, "ea": (ea[trough] / ea[peak] - 1) * 100,
                     "jours": (trough - peak).days})
    M["crises"] = rows

    # ---------------- 7) régimes de marché
    regs = [("2003-2008 : hausse puis krach", "2003-06-01", "2009-01-01"), ("2009-08/2011 : envolée", "2009-01-01", "2011-09-01"),
            ("09/2011-2015 : marché baissier", "2011-09-01", "2016-01-01"), ("2016-2018 : sans direction", "2016-01-01", "2019-01-01"),
            ("2019-09/2021 : reprise", "2019-01-01", "2021-10-01"), ("10/2021-10/2026 : envolée et rechute", "2021-10-01", "2026-11-01")]
    rows = []
    for lab, a0, a1_ in regs:
        e_, g_ = ea[a0:a1_], gold[a0:a1_]
        rows.append({"periode": lab, "ea": (e_.iloc[-1] / e_.iloc[0] - 1) * 100, "or": (g_.iloc[-1] / g_.iloc[0] - 1) * 100,
                     "ea_dd": -(e_ / e_.cummax() - 1).min() * 100, "or_dd": -(g_ / g_.cummax() - 1).min() * 100})
    M["regimes"] = rows

    # ---------------- 8) dosage du risque : courbe rendement / baisse
    rows = []
    for risk in (1, 2, 3, 4, 5, 6, 8, 10):
        _, eq_ = simulate(df, replace(EA, risk_pct=float(risk)))
        m = metrics(eq_.set_index("time").equity.resample("D").last().ffill())
        rows.append({"risque": risk, "cagr": m["cagr"], "maxdd": m["maxdd"], "sharpe": m["sharpe"]})
    M["risque"] = rows
    rk = pd.DataFrame(rows)
    gm, cm = M["synthese"]["Or"], M["synthese"]["Or CFD"]
    # risque qui donne la même baisse max que l'or (interpolation)
    M["risque_meme_dd"] = float(np.interp(gm["maxdd"], rk.maxdd, rk.risque))
    M["cagr_meme_dd"] = float(np.interp(gm["maxdd"], rk.maxdd, rk.cagr))
    M["risque_meme_cagr"] = float(np.interp(gm["cagr"], rk.cagr, rk.risque))
    M["dd_meme_cagr"] = float(np.interp(gm["cagr"], rk.cagr, rk.maxdd))
    fig, a = plt.subplots(figsize=(6.2, 4.2))
    a.plot(rk.maxdd, rk.cagr, color=C_EA, lw=1.8, marker="o", ms=5, zorder=3)
    for _, r in rk.iterrows():
        a.annotate(f"{r.risque:g} %", (r.maxdd, r.cagr), xytext=(6, -10), textcoords="offset points", fontsize=8, color=INK2)
    a.scatter([gm["maxdd"]], [gm["cagr"]], s=60, color=C_GOLD, zorder=4)
    a.annotate("Or", (gm["maxdd"], gm["cagr"]), xytext=(7, 4), textcoords="offset points", fontsize=9, color=INK)
    a.scatter([cm["maxdd"]], [cm["cagr"]], s=50, color=C_CFD, zorder=4)
    a.annotate("Or en CFD (swap)", (cm["maxdd"], cm["cagr"]), xytext=(7, -10), textcoords="offset points", fontsize=8.5, color=INK)
    style(a, zero=False)
    a.yaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v:.0f} %"))
    a.xaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v:.0f} %"))
    a.set_xlabel("Pire baisse sur 23 ans")
    a.set_ylabel("Rendement annuel moyen")
    a.set_title("Risque par trade : rendement contre pire baisse", loc="left", fontsize=10.5)
    save(fig, "f5_risque.png")

    # ---------------- 9) tirages aléatoires des trades
    rng = np.random.default_rng(42)
    r = tr.r.to_numpy()
    n, sims, yrs = len(r), 10000, (ea.index[-1] - ea.index[0]).days / 365.25
    draws = rng.choice(r, size=(sims, n), replace=True) * EA.risk_pct / 100
    path = np.cumprod(1 + draws, axis=1)
    peak = np.maximum.accumulate(np.concatenate([np.ones((sims, 1)), path], axis=1), axis=1)[:, 1:]
    mdd = (1 - path / peak).max(axis=1) * 100
    cagr = (path[:, -1] ** (1 / yrs) - 1) * 100
    M["bootstrap"] = {"sims": sims, "n_trades": n, "cagr_p5": np.percentile(cagr, 5), "cagr_p50": np.median(cagr),
                      "cagr_p95": np.percentile(cagr, 95), "dd_p50": np.median(mdd), "dd_p95": np.percentile(mdd, 95),
                      "p_bat_or": (cagr > gm["cagr"]).mean() * 100, "p_bat_cfd": (cagr > cm["cagr"]).mean() * 100,
                      "p_perte": (cagr < 0).mean() * 100, "p_dd_or": (mdd >= gm["maxdd"]).mean() * 100,
                      "p_dd30": (mdd > 30).mean() * 100}
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(10, 3.4))
    a1.hist(cagr, bins=60, color=C_EA, alpha=0.8)
    a1.axvline(gm["cagr"], color=C_GOLD, lw=1.6)
    a1.text(gm["cagr"], a1.get_ylim()[1] * 0.95, " or", color=INK, fontsize=8.5, va="top")
    a1.axvline(cm["cagr"], color=C_CFD, lw=1.4, ls="--")
    a1.text(cm["cagr"], a1.get_ylim()[1] * 0.8, "or CFD ", color=INK, fontsize=8.5, va="top", ha="right")
    a1.set_title("Rendement annuel moyen", loc="left", fontsize=10)
    a2.hist(mdd, bins=60, color=C_EA, alpha=0.8)
    a2.axvline(gm["maxdd"], color=C_GOLD, lw=1.6)
    a2.text(gm["maxdd"], a2.get_ylim()[1] * 0.95, "or ", color=INK, fontsize=8.5, va="top", ha="right")
    a2.set_title("Pire baisse", loc="left", fontsize=10)
    for a in (a1, a2):
        style(a, pct=False, zero=False)
        a.set_yticks([])
        a.xaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v:.0f} %"))
    fig.suptitle(f"{sims:,} historiques simulés : les {n} trades rejoués dans un ordre aléatoire".replace(",", " "),
                 x=0.125, ha="left", fontsize=10.5, y=1.02)
    save(fig, "f6_bootstrap.png")

    # ---------------- 9b) Monte Carlo prospectif : blocs de 12 mois tirés ensemble pour l'EA et l'or
    rm = np.column_stack([mea.to_numpy(), mgo.reindex(mea.index).to_numpy()]) / 100
    nm, blk = len(rm), 12
    rng2 = np.random.default_rng(7)
    mc = {}
    fan = None
    for h in (5, 10):
        months = h * 12
        starts = rng2.integers(0, nm - blk + 1, size=(sims, months // blk))
        idx_m = (starts[:, :, None] + np.arange(blk)[None, None, :]).reshape(sims, months)
        paths = np.cumprod(1 + rm[idx_m], axis=1)                    # (sims, months, 2)
        pk = np.maximum.accumulate(np.concatenate([np.ones((sims, 1, 2)), paths], axis=1), axis=1)[:, 1:]
        dd = (1 - paths / pk).max(axis=1) * 100
        fin = paths[:, -1]
        cg = (fin ** (1 / h) - 1) * 100
        mc[f"{h}a"] = {"p_bat_or": (fin[:, 0] > fin[:, 1]).mean() * 100,
                       "ea_p5": np.percentile(cg[:, 0], 5), "ea_p50": np.median(cg[:, 0]), "ea_p95": np.percentile(cg[:, 0], 95),
                       "or_p5": np.percentile(cg[:, 1], 5), "or_p50": np.median(cg[:, 1]), "or_p95": np.percentile(cg[:, 1], 95),
                       "ea_perte": (fin[:, 0] < 1).mean() * 100, "or_perte": (fin[:, 1] < 1).mean() * 100,
                       "ea_dd_p50": np.median(dd[:, 0]), "or_dd_p50": np.median(dd[:, 1]),
                       "ea_dd30": (dd[:, 0] > 30).mean() * 100, "or_dd30": (dd[:, 1] > 30).mean() * 100,
                       "ratio_meilleur": ((cg[:, 0] / dd[:, 0].clip(0.1)) > (cg[:, 1] / dd[:, 1].clip(0.1))).mean() * 100}
        if h == 10:
            fan = paths
    M["montecarlo"] = mc
    fig, a = plt.subplots(figsize=(10, 3.9))
    x = np.arange(1, 121) / 12
    for k, col, lab in ((1, C_GOLD, "Or"), (0, C_EA, "EA")):
        v = fan[:, :, k] * 10000
        a.fill_between(x, np.percentile(v, 5, axis=0), np.percentile(v, 95, axis=0), color=col, alpha=0.13, lw=0)
        a.fill_between(x, np.percentile(v, 25, axis=0), np.percentile(v, 75, axis=0), color=col, alpha=0.22, lw=0)
        med = np.median(v, axis=0)
        a.plot(x, med, color=col, lw=2)
        a.annotate(f"{lab} : {med[-1]:,.0f} $".replace(",", " "), (x[-1], med[-1]), xytext=(6, 0),
                   textcoords="offset points", va="center", fontsize=8.5, color=INK)
    a.axhline(10000, color=INK2, lw=0.8)
    style(a, pct=False, zero=False)
    a.set_yscale("log")
    a.yaxis.set_major_formatter(mticker.FuncFormatter(lambda v, _: f"{v / 1000:.0f} k$"))
    a.yaxis.set_minor_formatter(mticker.NullFormatter())
    a.tick_params(which="minor", length=0)
    a.set_xlim(0, 11.6)
    a.set_xlabel("Années")
    a.set_title(f"{sims:,} futurs simulés sur 10 ans pour 10 000 $ : médiane, 50 % et 90 % des cas".replace(",", " "),
                loc="left", fontsize=10.5)
    save(fig, "f9_montecarlo.png")

    # ---------------- 10) réglages voisins (canal x stop)
    grid = {}
    for nn in (20, 35, 55, 80, 110):
        for k in (2.5, 3.0, 4.0, 5.0, 6.0):
            _, eq_ = simulate(df, replace(EA, n=nn, k_init=k, k_trail=k))
            m = metrics(eq_.set_index("time").equity.resample("D").last().ffill())
            grid[(nn, k)] = (m["cagr"], m["sharpe"], m["maxdd"])
    g = pd.DataFrame({k: {"cagr": v[0], "sharpe": v[1], "maxdd": v[2]} for k, v in grid.items()}).T
    M["voisins"] = {"n": len(g), "sharpe_sup_or": int((g.sharpe > gm["sharpe"]).sum()),
                    "cagr_positif": int((g.cagr > 0).sum()), "dd_inf_or": int((g.maxdd < gm["maxdd"]).sum()),
                    "cagr_min": g.cagr.min(), "cagr_max": g.cagr.max(), "sharpe_min": g.sharpe.min(), "sharpe_max": g.sharpe.max()}
    sh = g.sharpe.unstack()
    fig, a = plt.subplots(figsize=(5.6, 3.5))
    im = a.imshow(sh.values, cmap="Blues", vmin=0.3, vmax=0.8, aspect="auto")
    a.set_xticks(range(sh.shape[1]), [f"{c:g}" for c in sh.columns])
    a.set_yticks(range(sh.shape[0]), [str(i) for i in sh.index])
    a.set_xlabel("Stop (× ATR)")
    a.set_ylabel("Canal (bougies H4)")
    for i_ in range(sh.shape[0]):
        for j_ in range(sh.shape[1]):
            v = sh.values[i_, j_]
            a.text(j_, i_, f"{v:.2f}", ha="center", va="center", fontsize=8.5, color="white" if v > 0.6 else INK)
    a.add_patch(plt.Rectangle((2 - 0.5, 2 - 0.5), 1, 1, fill=False, ec=C_GOLD, lw=2))
    for sp in a.spines.values():
        sp.set_visible(False)
    a.tick_params(length=0)
    a.set_title(f"Sharpe sur 23 ans (or : {gm['sharpe']:.2f}) ; cadre = réglage de l'EA", loc="left", fontsize=10)
    save(fig, "f7_voisins.png")

    # ---------------- 11) définitions du régime
    rows = []
    for kind in ("mm100", "mm150", "mm200", "mm250", "x50_200", "mom6", "mom9", "mom12"):
        _, eq_ = simulate(df, kind=kind)
        m = metrics(eq_.set_index("time").equity.resample("D").last().ffill())
        rows.append({"regime": kind, "cagr": m["cagr"], "maxdd": m["maxdd"], "sharpe": m["sharpe"]})
    M["definitions"] = rows

    # ---------------- 12) coûts
    rows = []
    base_sw, base_ss = swing.SWAP_LONG_ANNUAL, swing.SWAP_SHORT_ANNUAL
    tests = [("Hypothèse de base", {}, None, None), ("Spread minimum 500 pts", {"min_spread_pts": 500}, None, None),
             ("Spread minimum 1 000 pts", {"min_spread_pts": 1000}, None, None), ("Glissement 100 pts", {"slip_pts": 100}, None, None),
             ("Swap acheteur nul", {}, 0.0, None), ("Swap acheteur 8 %/an", {}, 0.08, None),
             ("Swap vendeur 3 %/an payé", {}, None, 0.03), ("Tout défavorable (1 000 pts, 8 %, 3 %)", {"min_spread_pts": 1000}, 0.08, 0.03)]
    for lab, kw, sw, ss in tests:
        swing.SWAP_LONG_ANNUAL = base_sw if sw is None else sw
        swing.SWAP_SHORT_ANNUAL = base_ss if ss is None else ss
        _, eq_ = simulate(df, replace(EA, **kw))
        m = metrics(eq_.set_index("time").equity.resample("D").last().ffill())
        rows.append({"test": lab, "cagr": m["cagr"], "maxdd": m["maxdd"], "sharpe": m["sharpe"]})
    swing.SWAP_LONG_ANNUAL, swing.SWAP_SHORT_ANNUAL = base_sw, base_ss
    M["couts"] = rows

    # ---------------- 13) stabilité dans le temps
    rows = []
    for lab, a0, a1_ in (("2003-2008", "2003-06-01", "2009-01-01"), ("2009-2014", "2009-01-01", "2015-01-01"),
                         ("2015-2020", "2015-01-01", "2021-01-01"), ("2021-2026", "2021-01-01", "2026-11-01")):
        t = tr[(tr.entry_time >= a0) & (tr.entry_time < a1_)]
        w, l_ = t.pnl[t.pnl > 0].sum(), -t.pnl[t.pnl < 0].sum()
        e_, g_ = ea[a0:a1_], gold[a0:a1_]
        yy = (e_.index[-1] - e_.index[0]).days / 365.25
        rows.append({"periode": lab, "trades": len(t), "pf": w / l_, "r_moy": t.r.mean(),
                     "ea_an": ((e_.iloc[-1] / e_.iloc[0]) ** (1 / yy) - 1) * 100,
                     "or_an": ((g_.iloc[-1] / g_.iloc[0]) ** (1 / yy) - 1) * 100})
    M["stabilite"] = rows

    # ---------------- 14) distribution des trades
    fig, a = plt.subplots(figsize=(6.2, 3.3))
    bins = np.arange(-2, 12.5, 0.5)
    a.hist(np.clip(longs.r, -2, 12), bins=bins, color=C_EA, alpha=0.85, label="Achats")
    a.hist(np.clip(shorts.r, -2, 12), bins=bins, color="#1baf7a", alpha=0.85, label="Ventes")
    style(a, pct=False, zero=False)
    a.axvline(0, color=INK2, lw=0.8)
    a.set_xlabel("Résultat du trade en R (1 R = la perte prévue au stop initial ; > 12 R regroupés à 12)")
    a.legend(frameon=False)
    a.set_title("Beaucoup de petites pertes, quelques très gros gains", loc="left", fontsize=10.5)
    save(fig, "f8_trades.png")

    json.dump(M, open(OUT / "metrics.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False, default=float)
    print(json.dumps(M, indent=1, ensure_ascii=False, default=lambda v: round(float(v), 3)))


if __name__ == "__main__":
    main()
