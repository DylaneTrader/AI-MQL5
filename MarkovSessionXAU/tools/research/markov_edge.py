#!/usr/bin/env python3
"""
Pouvoir prédictif du signal Markov de MarkovSessionXAU, mesuré hors du testeur MT5.

Même construction que l'EA : états Baisse / Neutre / Hausse (bande neutre = k x |rendement| moyen
de la fenêtre), chaîne d'ordre N estimée sur les `train` dernières transitions, lissage de Laplace.
Pour chaque signal, on mesure le rendement des 1, 4 et 16 bougies suivantes DANS LE SENS DU SIGNAL,
en points de base, et on le compare à la dérive moyenne du marché sur le même horizon.

Deux critères :
  - abs    : celui de l'EA (P(Hausse) >= 0,40 et P(Hausse) - P(Baisse) >= 0,10, symétrique en vente) ;
  - excess : écart à la fréquence de base de la fenêtre, pour isoler l'effet de mémoire de la tendance.

Le terminal MT5 doit pouvoir démarrer (fermez-le s'il est lancé en mode testeur). Identifiants
facultatifs : MT5_LOGIN / MT5_PASSWORD / MT5_SERVER ; sinon, le compte déjà connecté est utilisé.

Usage :
    python tools/research/markov_edge.py --tf M15 H1 --orders 1 2
"""

import argparse
import datetime as dt
import os

import numpy as np

HORIZONS = (1, 4, 16)


def load_closes(symbol: str, tf_name: str, start: dt.datetime, end: dt.datetime):
    import MetaTrader5 as mt5
    kw = {}
    if os.environ.get("MT5_LOGIN"):
        kw = dict(login=int(os.environ["MT5_LOGIN"]), password=os.environ["MT5_PASSWORD"],
                  server=os.environ["MT5_SERVER"])
    path = os.environ.get("MT5_TERMINAL", r"C:\Program Files\MetaTrader 5 EXNESS\terminal64.exe")
    if not mt5.initialize(path=path, timeout=60000, **kw):
        raise SystemExit(f"Connexion MT5 impossible : {mt5.last_error()}")
    tf = {"M5": mt5.TIMEFRAME_M5, "M15": mt5.TIMEFRAME_M15, "M30": mt5.TIMEFRAME_M30,
          "H1": mt5.TIMEFRAME_H1, "H4": mt5.TIMEFRAME_H4}[tf_name]
    rates = mt5.copy_rates_range(symbol, tf, start, end)
    mt5.shutdown()
    if rates is None or len(rates) == 0:
        raise SystemExit(f"Pas de données {symbol} {tf_name}")
    return rates["time"].astype("int64"), rates["close"].astype(float)


def study(times, close, order=2, train=3000, k=0.4, pmin=0.40, emin=0.10, min_obs=50, alpha=1.0):
    ret = np.diff(np.log(close))
    n = len(ret)
    res = {c: {h: [] for h in HORIZONS} for c in ("abs", "excess")}
    count = {c: {1: 0, -1: 0} for c in res}
    by_year = {c: {} for c in res}
    pw = 3 ** np.arange(order)
    train = min(train, n // 4)
    for t in range(train + order, n - max(HORIZONS)):
        w = ret[t - train - order + 1: t + 1]
        theta = k * np.mean(np.abs(w))
        s = np.where(w > theta, 2, np.where(w < -theta, 0, 1))
        comp = np.zeros(len(s) - order + 1, dtype=int)
        for j in range(order):
            comp += s[order - 1 - j: len(s) - j] * pw[j]
        prev, nxt = comp[:-1], s[order:]
        cnt = np.bincount(prev * 3 + nxt, minlength=3 ** order * 3).reshape(-1, 3)
        row = cnt[comp[-1]]
        tot = row.sum()
        if tot < min_obs:
            continue
        p = (row + alpha) / (tot + 3 * alpha)
        base = np.bincount(nxt, minlength=3) / len(nxt)
        excess = (p[2] - base[2]) - (p[0] - base[0])
        signals = {
            "abs": 1 if (p[2] >= pmin and p[2] - p[0] >= emin) else (-1 if (p[0] >= pmin and p[0] - p[2] >= emin) else 0),
            "excess": 1 if excess >= emin else (-1 if excess <= -emin else 0),
        }
        year = dt.datetime.fromtimestamp(int(times[t + 1]), dt.UTC).year
        for c, sgn in signals.items():
            if sgn == 0:
                continue
            count[c][sgn] += 1
            for h in HORIZONS:
                res[c][h].append(sgn * ret[t + 1: t + 1 + h].sum() * 1e4)
            by_year[c].setdefault(year, []).append(sgn * ret[t + 1: t + 5].sum() * 1e4)
    drift = {h: np.mean([ret[i: i + h].sum() for i in range(0, n - h, h)]) * 1e4 for h in HORIZONS}
    return res, count, by_year, drift


def describe(name, res, count, by_year, drift) -> str:
    lines = [f"### {name}", "",
             "| Critère | Signaux (achat / vente) | h | Rendement moyen dans le sens du signal (pb) | t | Dérive du marché (pb) |",
             "|---|---|---:|---:|---:|---:|"]
    for c in res:
        for h in HORIZONS:
            xs = np.array(res[c][h])
            if len(xs) < 2:
                continue
            m, sd = xs.mean(), xs.std(ddof=1)
            lines.append(f"| {c} | {count[c][1]} / {count[c][-1]} | {h} | {m:+.2f} | {m / sd * np.sqrt(len(xs)):+.2f} | {drift[h]:+.2f} |")
    lines.append("")
    for c in by_year:
        if by_year[c]:
            years = ", ".join(f"{y} : {np.mean(v):+.2f} (n={len(v)})" for y, v in sorted(by_year[c].items()))
            lines.append(f"- {c}, rendement à 4 bougies dans le sens du signal, par année : {years}")
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--symbol", default="XAUUSDm")
    ap.add_argument("--tf", nargs="+", default=["M15", "H1"])
    ap.add_argument("--orders", nargs="+", type=int, default=[1, 2])
    ap.add_argument("--start", default="2022-01-01")
    ap.add_argument("--end", default="2026-10-10")
    args = ap.parse_args()
    start, end = dt.datetime.fromisoformat(args.start), dt.datetime.fromisoformat(args.end)
    for tf in args.tf:
        times, close = load_closes(args.symbol, tf, start, end)
        for order in args.orders:
            print(describe(f"{args.symbol} {tf}, ordre {order}", *study(times, close, order=order)))


if __name__ == "__main__":
    main()
