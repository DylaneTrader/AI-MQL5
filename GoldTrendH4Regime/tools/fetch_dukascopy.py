"""Télécharge l'historique XAUUSD H1 (prix bid) de Dukascopy et le convertit en H4.

Source : https://datafeed.dukascopy.com/datafeed/XAUUSD/<année>/<mois 00-11>/BID_candles_hour_1.bi5
Format : LZMA, enregistrements de 24 octets big-endian
         (secondes depuis le début du mois, ouverture, clôture, bas, haut en millièmes de $, volume float).
Les fichiers bruts sont gardés dans data/dukascopy_raw/ (un téléchargement par mois, repris s'il manque).
Heure UTC = heure serveur Exness (GMT), donc les bougies H4 tombent sur les mêmes heures (0, 4, 8...).

Usage : python fetch_dukascopy.py        -> data/XAUUSD_dukascopy_H1.parquet et _H4.parquet
"""
from __future__ import annotations

import lzma
import struct
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).parent
RAW = HERE / "data" / "dukascopy_raw"
URL = "https://datafeed.dukascopy.com/datafeed/XAUUSD/{y}/{m:02d}/BID_candles_hour_1.bi5"
FIRST, LAST = (2003, 5), (2026, 10)   # mois inclus


def months():
    y, m = FIRST
    while (y, m) <= LAST:
        yield y, m
        y, m = (y + 1, 1) if m == 12 else (y, m + 1)


def fetch(ym) -> tuple[tuple[int, int], str]:
    y, m = ym
    f = RAW / f"{y}_{m:02d}.bi5"
    if f.exists() and f.stat().st_size > 0:
        return ym, "cache"
    url = URL.format(y=y, m=m - 1)          # mois numérotés de 0 à 11 chez Dukascopy
    for attempt in range(6):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=90) as r:
                data = r.read()
            f.write_bytes(data)
            return ym, f"ok {len(data)} o"
        except urllib.error.HTTPError as e:
            if e.code == 404:
                f.write_bytes(b"")
                return ym, "404"
            err = str(e)
        except Exception as e:  # délai dépassé, connexion coupée...
            err = str(e)
        time.sleep(20 * (attempt + 1))
    return ym, f"ÉCHEC {err}"


def parse(y: int, m: int) -> pd.DataFrame:
    raw = (RAW / f"{y}_{m:02d}.bi5").read_bytes()
    if not raw:
        return pd.DataFrame()
    b = lzma.decompress(raw, format=lzma.FORMAT_ALONE)
    n = len(b) // 24
    a = np.array(struct.unpack(">" + "iiiiif" * n, b[: n * 24]), dtype=float).reshape(n, 6)
    t0 = pd.Timestamp(year=y, month=m, day=1)
    df = pd.DataFrame({"time": t0 + pd.to_timedelta(a[:, 0], unit="s"),
                       "open": a[:, 1] / 1000, "close": a[:, 2] / 1000,
                       "low": a[:, 3] / 1000, "high": a[:, 4] / 1000, "volume": a[:, 5]})
    return df[df.volume > 0]               # retire les bougies « plates » du week-end


def main():
    RAW.mkdir(parents=True, exist_ok=True)
    todo = list(months())
    with ThreadPoolExecutor(3) as ex:
        for ym, status in ex.map(fetch, todo):
            if status != "cache":
                print(ym, status, flush=True)
    failed = [ym for ym in todo if not (RAW / f"{ym[0]}_{ym[1]:02d}.bi5").exists()]
    if failed:
        print("Mois manquants, relancer le script :", failed)
        return
    h1 = pd.concat([parse(y, m) for y, m in todo], ignore_index=True).sort_values("time")
    h1 = h1.drop_duplicates("time").reset_index(drop=True)
    h1.to_parquet(HERE / "data" / "XAUUSD_dukascopy_H1.parquet")
    g = h1.set_index("time").resample("4h", origin="start_day")
    h4 = pd.DataFrame({"open": g.open.first(), "high": g.high.max(), "low": g.low.min(),
                       "close": g.close.last(), "tick_volume": g.volume.sum()}).dropna().reset_index()
    h4["spread"] = 0                        # inconnu : le moteur applique un minimum de 200 points
    h4["real_volume"] = 0
    h4.to_parquet(HERE / "data" / "XAUUSD_dukascopy_H4.parquet")
    print(f"H1 : {len(h1)} bougies {h1.time.iloc[0]} -> {h1.time.iloc[-1]} | H4 : {len(h4)} bougies")


if __name__ == "__main__":
    main()
