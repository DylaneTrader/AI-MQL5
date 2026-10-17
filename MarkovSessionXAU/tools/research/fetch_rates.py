#!/usr/bin/env python3
"""
Télécharge l'historique M1 de symboles MT5 et le met en cache (parquet) pour les études hors testeur.

Identifiants : variables d'environnement MT5_LOGIN, MT5_PASSWORD, MT5_SERVER (jamais dans le dépôt).
Le terminal doit être disponible (il est lancé par la bibliothèque MetaTrader5 s'il est fermé) ;
fermez-le ensuite avant un backtest en ligne de commande.

Usage :
    python tools/research/fetch_rates.py --symbols XAUUSDm EURUSDm GBPUSDm --from 2021-01-01 --out build/data
"""

import argparse
import datetime as dt
import os
import sys
from pathlib import Path

import MetaTrader5 as mt5
import pandas as pd

TERMINAL = r"C:\Program Files\MetaTrader 5 EXNESS\terminal64.exe"


def fetch(symbol: str, start: dt.datetime, end: dt.datetime) -> pd.DataFrame:
    """Barres M1 par tranches d'un an (limite de taille des requêtes)."""
    mt5.symbol_select(symbol, True)
    parts = []
    cur = start
    while cur < end:
        nxt = min(dt.datetime(cur.year + 1, 1, 1), end)
        rates = mt5.copy_rates_range(symbol, mt5.TIMEFRAME_M1, cur, nxt)
        if rates is not None and len(rates):
            parts.append(pd.DataFrame(rates))
        else:
            print(f"  {symbol} {cur:%Y} : aucune donnée ({mt5.last_error()})")
        cur = nxt
    if not parts:
        return pd.DataFrame()
    df = pd.concat(parts, ignore_index=True).drop_duplicates("time").sort_values("time")
    df["time"] = pd.to_datetime(df["time"], unit="s")   # heure serveur (GMT+0 chez Exness)
    return df[["time", "open", "high", "low", "close", "tick_volume", "spread"]].reset_index(drop=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--symbols", nargs="+", default=["XAUUSDm"])
    ap.add_argument("--from", dest="start", default="2021-01-01")
    ap.add_argument("--to", dest="end", default=None, help="exclu (défaut : maintenant)")
    ap.add_argument("--out", type=Path, default=Path("build/data"))
    args = ap.parse_args()

    missing = [k for k in ("MT5_LOGIN", "MT5_PASSWORD", "MT5_SERVER") if not os.environ.get(k)]
    if missing:
        sys.exit(f"Variables d'environnement manquantes : {', '.join(missing)}")
    if not mt5.initialize(path=TERMINAL, login=int(os.environ["MT5_LOGIN"]), password=os.environ["MT5_PASSWORD"],
                          server=os.environ["MT5_SERVER"], timeout=60000):
        sys.exit(f"Connexion MT5 impossible : {mt5.last_error()}")

    start = dt.datetime.fromisoformat(args.start)
    end = dt.datetime.fromisoformat(args.end) if args.end else dt.datetime.now() + dt.timedelta(days=1)
    args.out.mkdir(parents=True, exist_ok=True)
    try:
        for symbol in args.symbols:
            df = fetch(symbol, start, end)
            if df.empty:
                print(f"{symbol} : rien à écrire")
                continue
            path = args.out / f"{symbol}_M1.parquet"
            df.to_parquet(path, index=False)
            print(f"{symbol} : {len(df):,} barres M1 du {df.time.iloc[0]} au {df.time.iloc[-1]} -> {path}")
    finally:
        mt5.shutdown()


if __name__ == "__main__":
    main()
