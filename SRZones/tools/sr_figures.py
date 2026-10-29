"""Figures de l'étude de tenue des zones et aperçu des zones sur l'or.

Usage : python -X utf8 sr_figures.py --data <dossier des parquet M1> --results <json,...> --out <dossier>
"""
import argparse
import json
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.patches import Rectangle

import sr_study as s

INK, MUTED, GRID = "#1f2430", "#6b7280", "#e5e7eb"
REAL, PLACEBO = "#2563eb", "#9ca3af"
RES, SUP = "#dc2626", "#16a34a"


def fig_edges(results, out):
    """Taux de rebond et R moyen : zones réelles contre témoins, par marché."""
    markets = list(results)
    fig, axes = plt.subplots(1, 3, figsize=(12, 3.8))
    titles = {"contact": "Contact : taux de rebond", "rejet": "Rejet confirmé : R moyen",
              "cassure": "Cassure confirmée : R moyen"}
    for ax, kind in zip(axes, ("contact", "rejet", "cassure")):
        x = np.arange(len(markets))
        r = [results[m][kind]["ensemble"]["reel"] for m in markets]
        t = [results[m][kind]["ensemble"]["temoin"] for m in markets]
        ax.bar(x - 0.18, r, 0.36, color=REAL, label="Zones SRZones")
        ax.bar(x + 0.18, t, 0.36, color=PLACEBO, label="Niveaux témoins")
        for i, m in enumerate(markets):
            e = results[m][kind]["ensemble"]
            ax.annotate(f"{e['ecart']:+.3f}\n[{e['ic_bas']:+.3f} ; {e['ic_haut']:+.3f}]", (i, max(r[i], t[i], 0)),
                        textcoords="offset points", xytext=(0, 4), ha="center", fontsize=7.5, color=INK)
        ax.set_xticks(x, markets)
        ax.set_title(titles[kind], fontsize=10, color=INK, loc="left")
        ax.axhline(0, color=INK, lw=0.6)
        ax.grid(axis="y", color=GRID)
        ax.set_axisbelow(True)
        for sp in ("top", "right"):
            ax.spines[sp].set_visible(False)
        if kind == "contact":
            ax.set_ylim(0.5, 0.66)
        else:
            lo = min(min(r), min(t))
            ax.set_ylim(min(-0.16, lo - 0.03), 0.06)
    axes[0].legend(frameon=False, fontsize=8, loc="upper left")
    fig.text(0.01, 0.01, "Écart réel - témoin et intervalle à 95 % (bootstrap par semaines). R moyen après spread.",
             fontsize=7.5, color=MUTED)
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    fig.savefig(os.path.join(out, "fig_tenue.png"), dpi=150)
    plt.close(fig)


def fig_force(results, out):
    """Le taux de rebond selon la force affichée : réel et témoin, pour chaque marché."""
    buckets = ["force 15-40", "force 40-70", "force 70-100"]
    fig, ax = plt.subplots(figsize=(7, 3.4))
    for j, m in enumerate(results):
        c = results[m]["contact"]
        y = [c[b]["reel"] - c[b]["temoin"] for b in buckets]
        lo = [c[b]["reel"] - c[b]["temoin"] - c[b]["ic_bas"] for b in buckets]
        hi = [c[b]["ic_haut"] - (c[b]["reel"] - c[b]["temoin"]) for b in buckets]
        x = np.arange(3) + (j - 1) * 0.2
        ax.errorbar(x, y, yerr=[lo, hi], fmt="o", capsize=3, label=m)
    ax.axhline(0, color=INK, lw=0.6)
    ax.set_xticks(range(3), ["Force 15-40", "Force 40-70", "Force 70-100"])
    ax.set_ylabel("Rebond réel - témoin", fontsize=9)
    ax.set_title("La force ne prédit pas le rebond", fontsize=10, color=INK, loc="left")
    ax.grid(axis="y", color=GRID)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    ax.legend(frameon=False, fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(out, "fig_force.png"), dpi=150)
    plt.close(fig)


def fig_apercu(data, out):
    """Zones calculées sur l'or (graphique M15, réglages par défaut) sur les derniers jours."""
    m1 = s.load_m1(os.path.join(data, "XAUUSDm_M1_20261028.parquet"))
    m1 = m1[m1.index >= m1.index[-1] - np.timedelta64(800, "D")]
    mk = s.Market("XAUUSD", m1)
    m15 = mk.tf[0]
    h1 = mk.tf[1]
    T = int(h1["t"][-1])
    i15 = int(np.searchsorted(m15["t"], T))
    price = m15["c"][i15 - 1]
    z = mk.compute(T, price)
    res, sup = s.select(z, price)
    n = 4 * 24 * 4
    a = i15 - n
    t = np.arange(n)
    fig, ax = plt.subplots(figsize=(12, 5.6))
    zones, force = z["zones"], z["force"]
    for lst, col, tag in ((res, RES, "R"), (sup, SUP, "S")):
        for rank, k in enumerate(lst):
            lo, hi = zones[k, 0], zones[k, 1]
            alpha = 0.10 + 0.30 * force[k] / 100
            ax.add_patch(Rectangle((0, lo), n + 40, hi - lo, color=col, alpha=alpha, lw=0))
            ax.text(n + 38, (lo + hi) / 2, f"{tag}{rank + 1}  F{force[k]}",
                    color=col, fontsize=8, ha="right", va="center")
    op, h, l, c = (m15[x][a:i15] for x in ("o", "h", "l", "c"))
    up = c >= op
    ax.vlines(t, l, h, color=np.where(up, "#374151", "#374151"), lw=0.6)
    ax.bar(t[up], (c - op)[up], bottom=op[up], width=0.7, color="#ffffff", edgecolor="#374151", lw=0.5)
    ax.bar(t[~up], (op - c)[~up], bottom=c[~up], width=0.7, color="#374151", edgecolor="#374151", lw=0.5)
    ax.set_xlim(-2, n + 40)
    lo_all = min(l.min(), *(zones[k, 0] for k in sup)) if sup else l.min()
    hi_all = max(h.max(), *(zones[k, 1] for k in res)) if res else h.max()
    ax.set_ylim(lo_all - 0.5 * z["atr"], hi_all + 0.5 * z["atr"])
    ax.set_title(f"XAUUSD M15, zones SRZones au {np.datetime_as_string(np.datetime64(int(T), 's'), unit='m').replace('T', ' ')} UTC "
                 f"(calcul Python identique à l'indicateur)", fontsize=10, color=INK, loc="left")
    ticks = np.arange(0, n, 96)
    ax.set_xticks(ticks, [np.datetime_as_string(np.datetime64(int(m15["t"][a + i]), "s"), unit="D") for i in ticks],
                  fontsize=8)
    ax.grid(color=GRID, lw=0.5)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    fig.tight_layout()
    fig.savefig(os.path.join(out, "apercu.png"), dpi=150)
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--results", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    results = {}
    for p in args.results.split(","):
        results.update(json.load(open(p, encoding="utf-8")))
    with open(os.path.join(args.out, "resultats.json"), "w", encoding="utf-8") as f:
        json.dump(results, f, ensure_ascii=False, indent=1)
    fig_edges(results, args.out)
    fig_force(results, args.out)
    fig_apercu(args.data, args.out)


if __name__ == "__main__":
    main()
