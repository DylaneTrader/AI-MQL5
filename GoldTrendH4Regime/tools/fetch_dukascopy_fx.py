"""Télécharge l'historique H1 (bid) Dukascopy des paires majeures et du DXY, puis le convertit en H4.

Source : https://datafeed.dukascopy.com/datafeed/<SYMBOLE>/<année>/<mois 00-11>/BID_candles_hour_1.bi5
Format identique à fetch_dukascopy.py ; seule l'échelle des prix change selon l'instrument
(elle est déterminée en recoupant avec les cours Exness de data/fx/).
Fichiers bruts : data/dukascopy_fx_raw/<SYMBOLE>/AAAA_MM.bi5 (vide = mois sans données).

Usage : python fetch_dukascopy_fx.py fetch   |   python fetch_dukascopy_fx.py build
        -> data/fx/<SYMBOLE>_dukascopy_H4.parquet
"""
from __future__ import annotations

import lzma
import struct
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).parent
RAW = HERE / "data" / "dukascopy_fx_raw"
URL = "https://datafeed.dukascopy.com/datafeed/{s}/{y}/{m:02d}/BID_candles_hour_1.bi5"
SYMBOLS = {"EURUSD": "EURUSDm", "GBPUSD": "GBPUSDm", "USDJPY": "USDJPYm", "USDCHF": "USDCHFm",
           "AUDUSD": "AUDUSDm", "USDCAD": "USDCADm", "NZDUSD": "NZDUSDm", "DOLLARIDXUSD": "DXYm"}
FIRST, LAST = (2003, 5), (2026, 11)


def months():
    y, m = FIRST
    while (y, m) <= LAST:
        yield y, m
        y, m = (y + 1, 1) if m == 12 else (y, m + 1)


def path(s, y, m) -> Path:
    return RAW / s / f"{y}_{m:02d}.bi5"


def fetch(job) -> str:
    s, y, m = job
    f = path(s, y, m)
    if f.exists():
        return "cache"
    for attempt in range(8):
        try:
            req = urllib.request.Request(URL.format(s=s, y=y, m=m - 1), headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=90) as r:
                data = r.read()
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_bytes(data)
            return "ok"
        except urllib.error.HTTPError as e:
            if e.code == 404:
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_bytes(b"")
                return "404"
        except Exception:
            pass
        time.sleep(min(60, 5 * (attempt + 1)))
    return "échec"


def parse(s, y, m) -> pd.DataFrame:
    raw = path(s, y, m).read_bytes()
    if not raw:
        return pd.DataFrame()
    b = lzma.decompress(raw, format=lzma.FORMAT_ALONE)
    n = len(b) // 24
    a = np.array(struct.unpack(">" + "iiiiif" * n, b[: n * 24]), dtype=float).reshape(n, 6)
    t0 = pd.Timestamp(year=y, month=m, day=1)
    df = pd.DataFrame({"time": t0 + pd.to_timedelta(a[:, 0], unit="s"), "open": a[:, 1], "close": a[:, 2],
                       "low": a[:, 3], "high": a[:, 4], "volume": a[:, 5]})
    return df[df.volume > 0]


def build():
    out = HERE / "data" / "fx"
    for s, ex in SYMBOLS.items():
        parts = [parse(s, y, m) for y, m in months() if path(s, y, m).exists()]
        h1 = pd.concat([p for p in parts if len(p)], ignore_index=True).sort_values("time")
        # échelle : recoupement avec la clôture H4 Exness
        e = pd.read_parquet(out / f"{ex}_M1.parquet", columns=["time", "close"]).set_index("time").close
        ref = e.resample("D").last().dropna()
        dk = h1.set_index("time").close.resample("D").last().dropna()
        common = ref.index.intersection(dk.index)
        scale = 10 ** round(np.log10((dk[common] / ref[common]).median()))
        for c in ("open", "high", "low", "close"):
            h1[c] = h1[c] / scale
        h4 = (h1.set_index("time")[["open", "high", "low", "close"]].resample("4h")
              .agg({"open": "first", "high": "max", "low": "min", "close": "last"}).dropna().reset_index())
        h4["spread"] = 0
        h4.to_parquet(out / f"{ex}_dukascopy_H4.parquet", index=False)
        err = (h1.set_index("time").close.resample("D").last().dropna()[common] / ref[common] - 1).abs().median()
        print(f"{s:13s} échelle 1/{scale:g}  {len(h4)} bougies H4  {h4.time.min():%Y-%m-%d} -> "
              f"{h4.time.max():%Y-%m-%d}  écart médian avec Exness {err * 1e4:.1f} pb")


def main():
    if sys.argv[1] == "fetch":
        todo = [(s, y, m) for s in SYMBOLS for y, m in months() if not path(s, y, m).exists()]
        print(f"{len(todo)} fichiers à télécharger", flush=True)
        t0, st = time.time(), {}
        with ThreadPoolExecutor(3) as ex:
            for i, r in enumerate(ex.map(fetch, todo), 1):
                st[r] = st.get(r, 0) + 1
                if i % 50 == 0:
                    print(f"{i}/{len(todo)} {st} {(time.time() - t0) / 60:.1f} min", flush=True)
        print("fin", st, f"{(time.time() - t0) / 60:.1f} min", flush=True)
    else:
        build()


if __name__ == "__main__":
    main()
