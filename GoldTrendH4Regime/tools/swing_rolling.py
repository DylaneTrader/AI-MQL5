"""Rendement glissant sur 12 mois : GoldTrendH4Regime et GoldTrendH4 (risque 3 %) contre l'or, 2003 -> 2026.

Données Dukascopy H4, mêmes hypothèses que swing_long.py. Sortie : results/rolling_12m.png et .csv.
Usage : python swing_rolling.py
"""
from __future__ import annotations

from dataclasses import replace

import matplotlib

matplotlib.use("Agg")
import matplotlib.dates as mdates
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

import swing
import swing_regime as sr

START, END = "2003-06-01", "2026-11-01"
C_EA, C_GOLD, C_ORIG = "#2a78d6", "#eb6834", "#1baf7a"
SURF, INK, INK2, GRID = "#fcfcfb", "#0b0b0b", "#52514e", "#e4e3df"


def daily(eq: pd.DataFrame) -> pd.Series:
    return eq.set_index("time").equity.resample("D").last().ffill()


def main():
    df = sr.load()
    sr.CURRENT["up"], sr.CURRENT["rule"] = sr.regime_daily(df, "mom12"), "B"
    _, eq_r = swing.simulate(df, replace(sr.EA, direction="both"), START, END)
    sr.CURRENT["up"] = None
    _, eq_o = swing.simulate(df, sr.EA, START, END)
    gold = df[(df.time >= START) & (df.time < END)].set_index("time").close.resample("D").last().ffill()

    s = pd.DataFrame({"regime": daily(eq_r), "orig": daily(eq_o), "or": gold}).dropna()
    roll = (s / s.shift(365) - 1).dropna() * 100
    roll["ecart"] = roll.regime - roll["or"]
    roll.round(2).to_csv(swing.OUT / "rolling_12m.csv")

    # chiffres clés (fenêtres quotidiennes)
    stats = {}
    for c, lab in (("regime", "EA régime"), ("orig", "GoldTrendH4"), ("or", "Or")):
        x = roll[c]
        stats[lab] = {"médiane": x.median(), "pire": x.min(), "meilleure": x.max(), "% < 0": (x < 0).mean() * 100}
    print(pd.DataFrame(stats).T.round(1).to_string())
    print(f"EA régime devant l'or : {(roll.ecart > 0).mean():.0%} des fenêtres de 12 mois")
    gneg = roll["or"] < 0
    print(f"Quand l'or perd sur 12 mois ({gneg.mean():.0%} du temps) : EA régime positif {((roll.regime > 0) & gneg).sum() / gneg.sum():.0%} "
          f"des cas, rendement médian {roll.regime[gneg].median():+.1f} % (or {roll['or'][gneg].median():+.1f} %)")
    gup = roll["or"] > 20
    print(f"Quand l'or fait > +20 % ({gup.mean():.0%} du temps) : EA régime médian {roll.regime[gup].median():+.1f} % "
          f"(or {roll['or'][gup].median():+.1f} %)")
    print(f"Corrélation EA régime / or : {roll.regime.corr(roll['or']):.2f}")

    # graphique
    plt.rcParams.update({"font.family": "Segoe UI", "font.size": 10, "text.color": INK,
                         "axes.labelcolor": INK2, "xtick.color": INK2, "ytick.color": INK2})
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(13, 8.2), sharex=True, facecolor=SURF,
                                 gridspec_kw={"height_ratios": [2.3, 1], "hspace": 0.12})
    for a in (a1, a2):
        a.set_facecolor(SURF)
        a.grid(axis="y", color=GRID, lw=0.8)
        a.axhline(0, color=INK2, lw=0.9)
        for sp in ("top", "right", "left"):
            a.spines[sp].set_visible(False)
        a.spines["bottom"].set_color(GRID)
        a.tick_params(length=0)
        a.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:+.0f} %" if v else "0"))

    a1.plot(roll.index, roll["or"], color=C_GOLD, lw=1.6, label="Or (achat-conservation)")
    a1.plot(roll.index, roll.orig, color=C_ORIG, lw=1.3, alpha=0.85, label="GoldTrendH4 (achats seuls)")
    a1.plot(roll.index, roll.regime, color=C_EA, lw=2.0, label="GoldTrendH4Regime (installé)")
    ends = sorted(((roll[c].iloc[-1], c) for c in ("or", "orig", "regime")))
    placed = []
    for y, c in ends:                       # écarte les étiquettes de fin d'au moins 6 points
        yy = max(y, placed[-1] + 6) if placed else y
        placed.append(yy)
        a1.annotate(f"{y:+.0f} %", (roll.index[-1], yy), xytext=(6, 0), textcoords="offset points",
                    va="center", fontsize=9, color=INK2)
    a1.axvspan(pd.Timestamp("2011-09-01"), pd.Timestamp("2016-01-01"), color="#f0efec", zorder=0)
    a1.text(pd.Timestamp("2013-10-15"), -33, "Marché baissier 2011-2015",
            ha="center", va="bottom", fontsize=9, color=INK2)
    a1.set_title("Rendement glissant sur 12 mois — EA (risque 3 %) contre l'or, 2004 → 2026",
                 loc="left", fontsize=13, fontweight="semibold", pad=26)
    a1.text(0, 1.015, "Chaque point = gain ou perte des 12 mois précédents. Données Dukascopy H4, moteur Python.",
            transform=a1.transAxes, fontsize=9.5, color=INK2)
    a1.legend(loc="upper left", frameon=False, ncol=3, bbox_to_anchor=(0, 0.995), fontsize=9.5)

    e = roll.ecart
    a2.fill_between(e.index, e, 0, where=e >= 0, color=C_EA, alpha=0.55, lw=0, interpolate=True,
                    label="EA régime devant l'or")
    a2.fill_between(e.index, e, 0, where=e < 0, color=C_GOLD, alpha=0.55, lw=0, interpolate=True,
                    label="Or devant l'EA régime")
    a2.set_title("Écart sur 12 mois : EA régime − or (points de %)", loc="left", fontsize=10.5, color=INK, pad=6)
    a2.legend(loc="lower left", frameon=False, ncol=2, fontsize=9)
    a2.xaxis.set_major_locator(mdates.YearLocator(2))
    a2.xaxis.set_major_formatter(mdates.DateFormatter("%Y"))
    a2.set_xlim(roll.index[0], roll.index[-1] + pd.Timedelta(days=200))
    fig.savefig(swing.OUT / "rolling_12m.png", dpi=150, bbox_inches="tight", facecolor=SURF)
    print("graphique :", swing.OUT / "rolling_12m.png")


if __name__ == "__main__":
    main()
