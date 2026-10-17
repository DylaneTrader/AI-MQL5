#!/usr/bin/env python3
"""
Vérifie indépendamment les TP posés par MarkovSessionXAU pendant un backtest.

Pour un échantillon d'entrées du journal CSV de l'EA, le niveau attendu est recalculé depuis
l'historique M1 : plus haut (BUY) ou plus bas (SELL) non liquidé d'une session précédente
(Asie / Londres / New York, session en cours exclue), le plus proche à au moins
InpMinRR x distance du SL. Le TP de l'EA doit lui être égal.

Usage :
    python tools/research/verify_tp.py build/runs/v1.01_baseline/trades.csv --sample 60
"""

import argparse
import csv
import datetime as dt
import os
import random

import numpy as np

ASIA, LONDON, NY = 22, 7, 12   # heures serveur, comme les inputs par défaut de l'EA
H1_BARS = 10 * 24 + 48         # InpSessionLookbackDays = 10


def load_m1(symbol, start, end):
    import MetaTrader5 as mt5
    kw = {}
    if os.environ.get("MT5_LOGIN"):
        kw = dict(login=int(os.environ["MT5_LOGIN"]), password=os.environ["MT5_PASSWORD"],
                  server=os.environ["MT5_SERVER"])
    path = os.environ.get("MT5_TERMINAL", r"C:\Program Files\MetaTrader 5 EXNESS\terminal64.exe")
    if not mt5.initialize(path=path, timeout=60000, **kw):
        raise SystemExit(f"Connexion MT5 impossible : {mt5.last_error()}")
    r = mt5.copy_rates_range(symbol, mt5.TIMEFRAME_M1, start, end)
    mt5.shutdown()
    return r["time"].astype("int64"), r["open"], r["high"], r["low"]


def session_key(t):
    s = t - ASIA * 3600
    day = s // 86400
    hs = (s - day * 86400) // 3600
    lon, ny = (LONDON - ASIA) % 24, (NY - ASIA) % 24
    return day * 3 + (0 if hs < lon else (1 if hs < ny else 2))


def h1_bars(T, O, H, L, ts):
    """Barres H1 vues par l'EA au premier tick de ts (testeur en OHLC M1), barre en cours incluse."""
    i = np.searchsorted(T, ts)
    j0 = np.searchsorted(T, ts - 20 * 86400)
    bars = {}
    for k in range(j0, i):
        hr = T[k] // 3600
        b = bars.get(hr)
        if b is None:
            bars[hr] = [hr * 3600, H[k], L[k]]
        else:
            b[1], b[2] = max(b[1], H[k]), min(b[2], L[k])
    hr = ts // 3600
    b = bars.get(hr)
    if b is None:
        bars[hr] = [hr * 3600, O[i], O[i]]
    else:
        b[1], b[2] = max(b[1], O[i]), min(b[2], O[i])
    return [bars[h] for h in sorted(bars)][-H1_BARS:]


def unliquidated_levels(rt, now_key):
    out, run_max, run_min, i = [], -np.inf, np.inf, len(rt) - 1
    while i >= 0:
        key, hi, lo, j = session_key(rt[i][0]), rt[i][1], rt[i][2], i - 1
        while j >= 0 and session_key(rt[j][0]) == key:
            hi, lo, j = max(hi, rt[j][1]), min(lo, rt[j][2]), j - 1
        if key < now_key and j >= 0:
            if run_max <= hi:
                out.append((hi, True))
            if run_min >= lo:
                out.append((lo, False))
        run_max, run_min, i = max(run_max, hi), min(run_min, lo), j
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("trades_csv")
    ap.add_argument("--symbol", default="XAUUSDm")
    ap.add_argument("--sample", type=int, default=60)
    ap.add_argument("--min-rr", type=float, default=1.0)
    args = ap.parse_args()

    rows = [r for r in csv.DictReader(open(args.trades_csv, encoding="cp1252")) if r["action"] in ("BUY", "SELL")]
    random.seed(7)
    sample = random.sample(rows, min(args.sample, len(rows)))
    first = min(dt.datetime.strptime(r["datetime"], "%Y.%m.%d %H:%M:%S") for r in sample)
    last = max(dt.datetime.strptime(r["datetime"], "%Y.%m.%d %H:%M:%S") for r in sample)
    T, O, H, L = load_m1(args.symbol, first - dt.timedelta(days=25), last + dt.timedelta(days=1))

    ok = 0
    for r in sample:
        ts = int(dt.datetime.strptime(r["datetime"], "%Y.%m.%d %H:%M:%S").replace(tzinfo=dt.UTC).timestamp())
        entry, sl, tp, buy = float(r["price"]), float(r["sl"]), float(r["tp"]), r["side"] == "BUY"
        min_dist = args.min_rr * abs(entry - sl) - 0.0015
        cand = [p for p, is_high in unliquidated_levels(h1_bars(T, O, H, L, ts), session_key(ts))
                if is_high == buy and ((p - entry) if buy else (entry - p)) >= min_dist]
        expected = (min(cand) if buy else max(cand)) if cand else None
        if expected is not None and abs(expected - tp) < 0.0015:
            ok += 1
        else:
            print(f"ÉCART {r['datetime']} {r['side']} entrée {entry} TP EA {tp} attendu {expected} ({r['target']})")
    print(f"TP conformes : {ok}/{len(sample)}")


if __name__ == "__main__":
    main()
