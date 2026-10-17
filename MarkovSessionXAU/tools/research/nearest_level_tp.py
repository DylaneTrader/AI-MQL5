#!/usr/bin/env python3
"""
Le niveau de session non liquidé le plus proche comme take profit (or, ouverture de New York).

Chaque jour à 12h00 UTC : achat si le haut non liquidé le plus proche (H1) est plus près que le bas (L1), vente
sinon. TP = ce niveau. SL au choix : niveau opposé, même distance que le TP (1:1), 1 ATR M15. Sortie à 20h45 sans
contact. Le spread de 12h est déduit. Résultat en R (1 R = distance du SL).

Même construction des niveaux que liquidity_draw.py (sessions terminées sur 10 jours, celles du jour comprises).

Usage :
    python tools/research/nearest_level_tp.py --data build/data/XAUUSDm_M1.parquet --out reports/etude_liquidite
"""

import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
from liquidity_draw import DAY_SHIFT, EOD, LOOKBACK, build_sessions, liquidation_times, load, m15_atr  # noqa: E402

POINT = 0.001


def simulate(m1, sess, lt_hi, lt_lo, atr15, period, start=pd.Timedelta(hours=12)):
    t = m1.index
    tv = t.asi8
    hi, lo, cl, sp = m1.high.to_numpy(), m1.low.to_numpy(), m1.close.to_numpy(), m1.spread.to_numpy()
    days = pd.DatetimeIndex(sorted(set((t + DAY_SHIFT).normalize())))
    days = days[(days >= pd.Timestamp(period[0])) & (days < pd.Timestamp(period[1])) & (days.dayofweek < 5)]
    s_end = sess["end"].to_numpy().astype("datetime64[ns]").astype(np.int64)
    rows = []
    for day in days:
        s = day + start
        a = tv.searchsorted(s.value)
        e = tv.searchsorted((day + EOD).value)
        if a == 0 or e - a < 60:
            continue
        p0, atr, spread = cl[a - 1], atr15.asof(s), sp[a - 1] * POINT
        if not np.isfinite(atr) or atr <= 0:
            continue
        ok = (s_end <= s.value) & (s_end >= (s - LOOKBACK).value)
        hs = sess.hi.to_numpy()[ok & (lt_hi > s.value)]
        ls = sess.lo.to_numpy()[ok & (lt_lo > s.value)]
        hs, ls = hs[hs > p0], ls[ls < p0]
        if len(hs) == 0 or len(ls) == 0:
            continue
        h1, l1 = hs.min(), ls.max()
        d_up, d_dn = h1 - p0, p0 - l1
        side = 1 if d_up <= d_dn else -1
        tp_dist = d_up if side > 0 else d_dn
        opp_dist = d_dn if side > 0 else d_up
        ph, pl, pc = hi[a:e], lo[a:e], cl[a:e]
        res = {"day": day, "side": side, "tp_atr": tp_dist / atr, "opp_atr": opp_dist / atr}
        for name, sl_dist in (("SL au niveau opposé", opp_dist), ("SL à même distance (1:1)", tp_dist),
                              ("SL à 1 ATR", atr)):
            tp_px = p0 + side * tp_dist
            sl_px = p0 - side * sl_dist
            hit_tp = np.nonzero(ph >= tp_px)[0] if side > 0 else np.nonzero(pl <= tp_px)[0]
            hit_sl = np.nonzero(pl <= sl_px)[0] if side > 0 else np.nonzero(ph >= sl_px)[0]
            i_tp = hit_tp[0] if len(hit_tp) else np.inf
            i_sl = hit_sl[0] if len(hit_sl) else np.inf
            if i_sl <= i_tp and np.isfinite(i_sl):
                r = -1.0                                   # même minute : le SL d'abord (prudence)
            elif np.isfinite(i_tp):
                r = tp_dist / sl_dist
            else:
                r = side * (pc[-1] - p0) / sl_dist         # fin de journée
            res[name] = r - spread / sl_dist
        rows.append(res)
    return pd.DataFrame(rows)


def summary(df: pd.DataFrame) -> str:
    lines = ["| SL | Trades | TP atteint | R:R moyen | R moyen (spread déduit) | t | PF |",
             "|---|---:|---:|---:|---:|---:|---:|"]
    for name in ("SL au niveau opposé", "SL à même distance (1:1)", "SL à 1 ATR"):
        r = df[name].to_numpy()
        if name == "SL au niveau opposé":
            rr = (df.tp_atr / df.opp_atr).mean()
        elif name.startswith("SL à même"):
            rr = 1.0
        else:
            rr = df.tp_atr.mean()
        win = np.mean(r > 0)
        t = r.mean() / (r.std(ddof=1) / np.sqrt(len(r)))
        pf = r[r > 0].sum() / -r[r < 0].sum()
        lines.append(f"| {name} | {len(r)} | {win:.1%} | {rr:.2f} | {r.mean():+.3f} | {t:+.2f} | {pf:.2f} |")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--from", dest="start", default="2022-03-01")
    ap.add_argument("--to", dest="end", default="2025-01-01")
    ap.add_argument("--out", type=Path, default=Path("reports/etude_liquidite"))
    args = ap.parse_args()
    m1 = load(args.data, args.start, args.end)
    sess = build_sessions(m1)
    lt_hi, lt_lo = liquidation_times(sess, m1)
    df = simulate(m1, sess, lt_hi, lt_lo, m15_atr(m1), (args.start, args.end))
    text = "\n".join(["## Le niveau le plus proche comme TP (départ 12h UTC, un trade par jour)", "",
                      f"{args.start} -> {args.end}. Direction : vers le niveau non liquidé le plus proche. "
                      f"Distance médiane du TP : {df.tp_atr.median():.2f} ATR ; du niveau opposé : "
                      f"{df.opp_atr.median():.2f} ATR.", "", summary(df), ""])
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "niveau_proche_tp.md").write_text(text + "\n", encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
