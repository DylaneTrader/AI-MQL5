#!/usr/bin/env python3
"""
Évaluation complète de la stratégie sur le CAC 40 : figures (out/*.png) et résultats chiffrés (out/results.json).

Périodes :
  - reproduction : 01/01/2005 → 31/12/2015 (la période du document) ;
  - hors échantillon : 01/01/2017 → 16/10/2026 (après la rédaction du document, janvier 2017).

Usage : python analysis.py
"""

import json
from pathlib import Path

import matplotlib
import numpy as np
import pandas as pd
from scipy.stats import spearmanr

from momentum import Costs, Engine, date_index, load, metrics

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

OUT = Path(__file__).parent / "out"
PERIODS = {"2005-2015": ("2005-01-01", "2015-12-31"), "2017-2026": ("2017-01-01", "2026-10-16")}
GRID = list(range(1, 61))
PARAMS = {"texte (29, 14)": (29, 14), "figure (14, 29)": (14, 29)}
BLUE, RED, GREY, GREEN = "#1f4e79", "#c0392b", "#7f8c8d", "#2e7d32"


def span(e, period):
    a, b = PERIODS[period]
    return date_index(e.dates, a), date_index(e.dates, b)


def fmt_metrics(m):
    return {k: (float(v) if not isinstance(v, pd.Series) else {str(i.year): float(x) for i, x in v.items()})
            for k, v in m.items()}


def heatmaps(e, res):
    grids = {}
    for period in PERIODS:
        s, en = span(e, period)
        grids[period] = e.cagr_grid(GRID, GRID, s, en)
    fig, axes = plt.subplots(1, 2, figsize=(11, 4.6))
    vmax = np.nanpercentile(np.abs(np.concatenate([g.ravel() for g in grids.values()])), 98) * 100
    for ax, (period, g) in zip(axes, grids.items()):
        im = ax.imshow(100 * g, origin="lower", cmap="RdBu", vmin=-vmax, vmax=vmax, aspect="auto",
                       extent=[0.5, 60.5, 0.5, 60.5])
        ax.set_title(f"Rendement annuel brut, {period}")
        ax.set_xlabel("tf : durée de détention (jours de bourse)")
        ax.set_ylabel("tp : période de classement (jours de bourse)")
        ax.plot(14, 29, "k*", ms=12)
        ax.plot(29, 14, "kx", ms=10, mew=2)
    fig.colorbar(im, ax=axes, label="% par an", shrink=0.85)
    fig.text(0.01, -0.04, "★ (tp, tf) = (29, 14) du texte   ✕ (14, 29) de la figure 3", fontsize=8)
    fig.savefig(OUT / "heatmaps.png", dpi=130, bbox_inches="tight")
    plt.close(fig)

    a, b = grids["2005-2015"].ravel(), grids["2017-2026"].ravel()
    ok = ~np.isnan(a) & ~np.isnan(b)
    rho = spearmanr(a[ok], b[ok]).statistic
    top = np.argsort(-a[ok])[: int(0.05 * ok.sum())]
    res["heatmap"] = {
        "share_positive": {p: float((g > 0).mean()) for p, g in grids.items()},
        "median": {p: float(np.nanmedian(g)) for p, g in grids.items()},
        "best": {p: {"tp": GRID[int(np.nanargmax(g) // len(GRID))], "tf": GRID[int(np.nanargmax(g) % len(GRID))],
                     "cagr": float(np.nanmax(g))} for p, g in grids.items()},
        "spearman_is_oos": float(rho),
        "top5pct_is_mean_is": float(a[ok][top].mean()),
        "top5pct_is_mean_oos": float(b[ok][top].mean()),
        "oos_mean_all": float(b[ok].mean()),
    }
    fig, ax = plt.subplots(figsize=(6, 4.6))
    ax.scatter(100 * a[ok], 100 * b[ok], s=4, alpha=0.35, color=BLUE)
    ax.scatter(100 * a[ok][top], 100 * b[ok][top], s=6, color=RED, label="5 % meilleurs en 2005-2015")
    ax.axhline(0, color="k", lw=0.6)
    ax.axvline(0, color="k", lw=0.6)
    ax.set_xlabel("Rendement annuel 2005-2015 (%)")
    ax.set_ylabel("Rendement annuel 2017-2026 (%)")
    ax.set_title(f"Stabilité des 3 600 réglages (rang de Spearman = {rho:.2f})")
    ax.legend(fontsize=8)
    fig.savefig(OUT / "stabilite.png", dpi=130, bbox_inches="tight")
    plt.close(fig)


def equity_curves(e, idx, res):
    s, en = date_index(e.dates, "2005-01-01"), date_index(e.dates, "2026-10-16")
    fig, ax = plt.subplots(figsize=(10, 4.6))
    res["full"] = {}
    for (label, (tp, tf)), col in zip(PARAMS.items(), [RED, GREEN]):
        for costs, ls, cname in [(Costs(), "-", "brut"), (Costs.realistic(), "--", "réaliste")]:
            eq = e.daily_equity(tp, tf, s, en, 1, costs)
            res["full"][f"{label} {cname}"] = fmt_metrics(metrics(eq))
            ax.plot(eq.index, eq / eq.iloc[0], ls, color=col, lw=1.2, label=f"{label}, {cname}")
    cac = idx.iloc[s:en]
    ax.plot(cac.index, cac / cac.iloc[0], color=BLUE, lw=1.2, label="Indice CAC 40 (prix)")
    ew = (1 + e.prices.iloc[s:en].pct_change(fill_method=None).mean(axis=1).fillna(0)).cumprod()
    ax.plot(ew.index, ew, color=GREY, lw=1, label="Panier équipondéré (jambe vendeuse)")
    res["full"]["CAC 40"] = fmt_metrics(metrics(cac))
    res["full"]["Panier équipondéré"] = fmt_metrics(metrics(ew))
    ax.axvline(pd.Timestamp("2017-01-20"), color="k", lw=0.8, ls=":")
    ax.text(pd.Timestamp("2017-03-01"), ax.get_ylim()[1] * 0.92, "rédaction du document", fontsize=8)
    ax.set_yscale("log")
    ax.set_ylabel("Valeur pour 1 € investi (échelle log)")
    ax.set_title("Stratégie long meilleur titre / short panier, n = 1, 2005-2026")
    ax.legend(fontsize=7, loc="upper left")
    ax.grid(alpha=0.3)
    fig.savefig(OUT / "courbes.png", dpi=130, bbox_inches="tight")
    plt.close(fig)

    res["periods"] = {}
    for period in PERIODS:
        s2, e2 = span(e, period)
        for label, (tp, tf) in PARAMS.items():
            for costs, cname in [(Costs(), "brut"), (Costs.realistic(), "réaliste")]:
                eq = e.daily_equity(tp, tf, s2, e2, 1, costs)
                res["periods"][f"{period} | {label} | {cname}"] = fmt_metrics(metrics(eq))
        res["periods"][f"{period} | CAC 40"] = fmt_metrics(metrics(idx.iloc[s2:e2]))


def portfolio_size(e, res):
    sizes = [1, 2, 3, 5, 8, 10, 15, 20]
    fig, ax = plt.subplots(figsize=(7, 4))
    res["n"] = {}
    for period, col in zip(PERIODS, [BLUE, RED]):
        s, en = span(e, period)
        years = (e.dates[en - 1] - e.dates[s]).days / 365.25
        vals = [e.final_equity(e.period_returns(29, 14, n), 14, s, en) ** (1 / years) - 1 for n in sizes]
        res["n"][period] = dict(zip(map(str, sizes), map(float, vals)))
        ax.plot(sizes, [100 * v for v in vals], "o-", color=col, label=period)
    ax.axhline(0, color="k", lw=0.6)
    ax.set_xlabel("n : nombre de titres achetés")
    ax.set_ylabel("Rendement annuel brut (%)")
    ax.set_title("Effet de la taille du portefeuille acheteur, (tp, tf) = (29, 14)")
    ax.legend()
    ax.grid(alpha=0.3)
    fig.savefig(OUT / "taille_n.png", dpi=130, bbox_inches="tight")
    plt.close(fig)


def placebo(e, res, n_sim=2000):
    rng = np.random.default_rng(2017)
    res["placebo"] = {}
    fig, axes = plt.subplots(1, 2, figsize=(10, 3.8))
    for ax, period in zip(axes, PERIODS):
        s, en = span(e, period)
        years = (e.dates[en - 1] - e.dates[s]).days / 365.25
        actual = e.final_equity(e.period_returns(29, 14), 14, s, en) ** (1 / years) - 1
        sims = np.array([e.final_equity(e.random_period_returns(29, 14, rng), 14, s, en) ** (1 / years) - 1
                         for _ in range(n_sim)])
        p = float((sims >= actual).mean())
        res["placebo"][period] = {"actual": float(actual), "p_value": p, "median": float(np.median(sims)),
                                  "p5": float(np.percentile(sims, 5)), "p95": float(np.percentile(sims, 95))}
        ax.hist(100 * sims, bins=60, color=GREY)
        ax.axvline(100 * actual, color=RED, lw=2, label=f"stratégie : {100 * actual:.1f} %")
        ax.set_title(f"{period} : titre tiré au hasard (p = {p:.2f})")
        ax.set_xlabel("Rendement annuel brut (%)")
        ax.legend(fontsize=8, loc="upper left")
    fig.tight_layout()
    fig.savefig(OUT / "placebo.png", dpi=130, bbox_inches="tight")
    plt.close(fig)


def walk_forward(e, res, lookback=3):
    """Chaque année, on choisit le meilleur (tp, tf) des `lookback` années précédentes et on l'applique."""
    grid = list(range(5, 61, 5))
    cache = {(tp, tf): e.period_returns(tp, tf) for tp in grid for tf in grid}
    rows = []
    for year in range(2008, 2027):
        s_is = date_index(e.dates, f"{year - lookback}-01-01")
        s_oos = date_index(e.dates, f"{year}-01-01")
        e_oos = date_index(e.dates, f"{year}-12-31") if year < 2026 else date_index(e.dates, "2026-10-16")
        best = max(cache, key=lambda k: e.final_equity(cache[k], k[1], s_is, s_oos))
        is_ret = e.final_equity(cache[best], best[1], s_is, s_oos) ** (1 / lookback) - 1
        oos = e.final_equity(cache[best], best[1], s_oos, e_oos) - 1
        fixed = e.final_equity(cache[(30, 15)], 15, s_oos, e_oos) - 1
        rows.append({"year": year, "tp": best[0], "tf": best[1], "is": float(is_ret), "oos": float(oos),
                     "fixed_30_15": float(fixed)})
    res["walk_forward"] = rows
    df = pd.DataFrame(rows)
    fig, ax = plt.subplots(figsize=(9, 3.8))
    x = np.arange(len(df))
    ax.bar(x - 0.2, 100 * df["is"], 0.4, color=GREY, label=f"meilleur réglage, {lookback} ans précédents (par an)")
    ax.bar(x + 0.2, 100 * df["oos"], 0.4, color=RED, label="même réglage, année suivante")
    ax.set_xticks(x, df["year"], rotation=45)
    ax.axhline(0, color="k", lw=0.6)
    ax.set_ylabel("%")
    ax.set_title(f"Sélection glissante : meilleur (tp, tf) des {lookback} années précédentes, appliqué l'année suivante")
    ax.legend(fontsize=8, loc="upper left")
    fig.savefig(OUT / "walk_forward.png", dpi=130, bbox_inches="tight")
    plt.close(fig)


def main():
    OUT.mkdir(exist_ok=True)
    res = {}
    for uni in ["actuel", "élargi"]:
        prices, idx = load(uni)
        e = Engine(prices)
        r = {"n_stocks": int(prices.shape[1]), "first": str(prices.index[0].date()),
             "last": str(prices.index[-1].date())}
        if uni == "actuel":
            heatmaps(e, r)
            equity_curves(e, idx, r)
            portfolio_size(e, r)
            placebo(e, r)
            walk_forward(e, r)
        else:
            r["periods"] = {}
            for period in PERIODS:
                s, en = span(e, period)
                for label, (tp, tf) in PARAMS.items():
                    for costs, cname in [(Costs(), "brut"), (Costs.realistic(), "réaliste")]:
                        r["periods"][f"{period} | {label} | {cname}"] = fmt_metrics(
                            metrics(e.daily_equity(tp, tf, s, en, 1, costs)))
        res[uni] = r
        print(f"univers {uni} : fait")
    (OUT / "results.json").write_text(json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
