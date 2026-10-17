#!/usr/bin/env python3
"""
Liquidité de session pendant les heures de volatilité (ouverture de New York, 12h-15h UTC).

Niveaux : plus hauts et plus bas des sessions déjà terminées (Asie 22h-7h, Londres 7h-12h, New York 12h-22h, sur
10 jours, celles du jour comprises), que le prix n'a pas encore dépassés (non liquidés). La session en cours
n'est jamais utilisée.

Au départ (12h00 chaque jour, puis chaque clôture M15 jusqu'à 14h45) :
  1. Où sont les niveaux les plus proches (en ATR M15) et combien y en a-t-il près du prix ?
  2. Combien sont pris d'ici 15h et d'ici 20h45 ?
  3. Lequel du haut le plus proche (H1) ou du bas le plus proche (L1) est pris en premier ?
  4. Après la première prise : le prix va-t-il chercher le niveau suivant du même côté (continuation) ou le
     niveau opposé (retour) ?

Chaque fréquence est comparée à celle d'un niveau fictif placé à la même distance (en ATR), mesurée sur les
trajectoires réelles des autres jours : c'est ce que donnerait le seul effet de la distance. Un écart positif
signifie que le niveau attire le prix plus que le hasard.

Usage :
    python tools/research/liquidity_draw.py --data build/data/XAUUSDm_M1.parquet --out reports/etude_liquidite
"""

import argparse
from pathlib import Path

import matplotlib
import numpy as np
import pandas as pd

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

DAY_SHIFT = pd.Timedelta(hours=2)          # jour de trading = [J-1 22h ; J 22h)
LOOKBACK = pd.Timedelta(days=10)
WINDOW_END = pd.Timedelta(hours=15)        # fin des heures de volatilité
EOD = pd.Timedelta(hours=20, minutes=45)   # fermeture forcée de l'EA
GRID = np.round(np.arange(0.05, 20.0001, 0.05), 2)   # distances (ATR) des niveaux fictifs


def session_of(hours):
    return np.where((hours >= 22) | (hours < 7), 0, np.where(hours < 12, 1, 2))


def load(path: Path, start: str, end: str) -> pd.DataFrame:
    m1 = pd.read_parquet(path).set_index("time").sort_index()
    return m1.loc[pd.Timestamp(start) - pd.Timedelta(days=15):end]


def build_sessions(m1: pd.DataFrame) -> pd.DataFrame:
    t = m1.index
    td = (t + DAY_SHIFT).normalize()
    s = session_of(t.hour.to_numpy())
    df = pd.DataFrame({"td": td, "s": s, "hi": m1.high.to_numpy(), "lo": m1.low.to_numpy(),
                       "t": t}, index=t)
    g = df.groupby(["td", "s"]).agg(hi=("hi", "max"), lo=("lo", "min"), start=("t", "min"), end=("t", "max"),
                                    n=("hi", "size"))
    g["end"] = g["end"] + pd.Timedelta(minutes=1)
    g = g[g.n >= 60].reset_index()                           # sessions d'au moins une heure de cotation
    return g


def liquidation_times(sess: pd.DataFrame, m1: pd.DataFrame):
    """Première minute après la fin de la session où son haut (bas) est dépassé (NaT si jamais, sur 10 jours)."""
    t = m1.index.asi8
    hi, lo = m1.high.to_numpy(), m1.low.to_numpy()
    lt_hi = np.full(len(sess), np.iinfo(np.int64).max)
    lt_lo = np.full(len(sess), np.iinfo(np.int64).max)
    look = pd.Timedelta(LOOKBACK).value + pd.Timedelta(days=1).value
    for k, row in enumerate(sess.itertuples()):
        a = t.searchsorted(row.end.value)
        b = t.searchsorted(row.end.value + look)
        above = np.nonzero(hi[a:b] > row.hi)[0]
        below = np.nonzero(lo[a:b] < row.lo)[0]
        if len(above):
            lt_hi[k] = t[a + above[0]]
        if len(below):
            lt_lo[k] = t[a + below[0]]
    return lt_hi, lt_lo


def m15_atr(m1: pd.DataFrame) -> pd.Series:
    m15 = m1.resample("15min", label="left", closed="left").agg(
        {"high": "max", "low": "min", "close": "last"}).dropna()
    pc = m15.close.shift(1)
    tr = np.maximum(m15.high - m15.low, np.maximum((m15.high - pc).abs(), (m15.low - pc).abs()))
    atr = tr.rolling(14).mean()
    atr.index = atr.index + pd.Timedelta(minutes=15)          # connu à la clôture de la bougie
    return atr


def first_passage(path_hi, path_lo, p0, atr, minutes):
    """Pour chaque distance de GRID (ATR) : minute du premier contact au-dessus / en dessous (inf si jamais)."""
    up = np.maximum.accumulate(path_hi) - p0
    dn = p0 - np.minimum.accumulate(path_lo)
    tu = np.searchsorted(up, GRID * atr, side="left")       # cumul croissant : premier indice >= distance
    tdn = np.searchsorted(dn, GRID * atr, side="left")
    tu = np.where(tu < len(up), minutes[np.clip(tu, 0, len(up) - 1)], np.inf)
    tdn = np.where(tdn < len(dn), minutes[np.clip(tdn, 0, len(dn) - 1)], np.inf)
    return tu, tdn


def grid_index(d):
    return np.clip(np.round(d / 0.05).astype(int) - 1, 0, len(GRID) - 1)


def analyse_starts(m1, sess, lt_hi, lt_lo, atr15, start_offsets, period):
    """Une observation par jour et par heure de départ."""
    t = m1.index
    tv = t.asi8
    hi, lo, cl = m1.high.to_numpy(), m1.low.to_numpy(), m1.close.to_numpy()
    days = pd.DatetimeIndex(sorted(set((t + DAY_SHIFT).normalize())))
    days = days[(days >= pd.Timestamp(period[0])) & (days < pd.Timestamp(period[1])) & (days.dayofweek < 5)]
    s_end = sess["end"].to_numpy().astype("datetime64[ns]").astype(np.int64)
    rows, fp_up, fp_dn = [], [], []
    for day in days:
        for off in start_offsets:
            s = day + off
            a = tv.searchsorted(s.value)                   # première minute après le départ
            e_win = tv.searchsorted((day + WINDOW_END).value)
            e_eod = tv.searchsorted((day + EOD).value)
            if a == 0 or e_eod - a < 60 or tv[a] - s.value > 5 * 60 * 10 ** 9:
                continue
            p0 = cl[a - 1]
            atr = atr15.asof(s)
            if not np.isfinite(atr) or atr <= 0:
                continue
            # Niveaux non liquidés des sessions terminées
            ok = (s_end <= s.value) & (s_end >= (s - LOOKBACK).value)
            hs = sess.hi.to_numpy()[ok & (lt_hi > s.value)]
            ls = sess.lo.to_numpy()[ok & (lt_lo > s.value)]
            hs = np.sort(hs[hs > p0])
            ls = np.sort(ls[ls < p0])[::-1]
            if len(hs) == 0 or len(ls) == 0:
                continue
            minutes = (tv[a:e_eod] - s.value) / 60e9
            ph, pl = hi[a:e_eod], lo[a:e_eod]
            win_min = (day + WINDOW_END - s) / pd.Timedelta(minutes=1)

            def t_hit_up(level):
                idx = np.nonzero(ph >= level)[0]
                return minutes[idx[0]] if len(idx) else np.inf

            def t_hit_dn(level):
                idx = np.nonzero(pl <= level)[0]
                return minutes[idx[0]] if len(idx) else np.inf

            th = [t_hit_up(x) for x in hs[:3]] + [np.inf] * (3 - min(3, len(hs)))
            tl = [t_hit_dn(x) for x in ls[:3]] + [np.inf] * (3 - min(3, len(ls)))
            # Nombre de niveaux pris (tous, au-dessus et en dessous)
            all_h = np.array([t_hit_up(x) for x in hs[hs <= p0 + 15 * atr]])
            all_l = np.array([t_hit_dn(x) for x in ls[ls >= p0 - 15 * atr]])
            fu, fd = first_passage(ph, pl, p0, atr, minutes)
            fp_up.append(fu)
            fp_dn.append(fd)
            rows.append({
                "day": day, "start": s, "atr": atr, "p0": p0, "win_min": win_min,
                "a1": (hs[0] - p0) / atr, "b1": (p0 - ls[0]) / atr,
                "a2": (hs[1] - p0) / atr if len(hs) > 1 else np.nan,
                "b2": (p0 - ls[1]) / atr if len(ls) > 1 else np.nan,
                "n_up_2atr": int((hs <= p0 + 2 * atr).sum()), "n_dn_2atr": int((ls >= p0 - 2 * atr).sum()),
                "th1": th[0], "th2": th[1], "tl1": tl[0], "tl2": tl[1],
                "n_taken_win": int((all_h < win_min).sum() + (all_l < win_min).sum()),
                "n_taken_eod": int(np.isfinite(all_h).sum() + np.isfinite(all_l).sum()),
            })
    df = pd.DataFrame(rows)
    return df, np.array(fp_up), np.array(fp_dn)


def benchmark(df, fp_up, fp_dn):
    """Fréquences attendues pour des niveaux fictifs aux mêmes distances, sur les trajectoires des autres départs."""
    n = len(df)
    ia1, ib1 = grid_index(df.a1.to_numpy()), grid_index(df.b1.to_numpy())
    win = df.win_min.to_numpy()
    exp = {k: np.zeros(n) for k in ("h1_win", "l1_win", "h1_eod", "l1_eod", "h1_first", "l1_first", "near_first")}
    for i in range(n):
        tu = fp_up[:, ia1[i]]
        td = fp_dn[:, ib1[i]]
        mask = np.ones(n, dtype=bool)
        mask[i] = False
        tu, td = tu[mask], td[mask]
        exp["h1_win"][i] = np.mean(tu < win[i])
        exp["l1_win"][i] = np.mean(td < win[i])
        exp["h1_eod"][i] = np.mean(np.isfinite(tu))
        exp["l1_eod"][i] = np.mean(np.isfinite(td))
        exp["h1_first"][i] = np.mean(tu < td)
        exp["l1_first"][i] = np.mean(td < tu)
        exp["near_first"][i] = exp["h1_first"][i] if df.a1.iat[i] <= df.b1.iat[i] else exp["l1_first"][i]
    return exp


def after_first(df, fp_up, fp_dn, m1):
    """Après la première prise (H1 ou L1) : niveau suivant du même côté (continuation) ou niveau opposé (retour),
    comparé à des niveaux fictifs aux mêmes distances depuis le prix au moment de la prise (approximation : on
    réutilise les trajectoires depuis le départ des autres jours)."""
    rows = []
    for _, r in df.iterrows():
        if not np.isfinite(min(r.th1, r.tl1)):
            continue
        if r.th1 < r.tl1:
            side, t0, nxt, opp = "haut", r.th1, r.th2, r.tl1
            d_next = (r.a2 - r.a1) if np.isfinite(r.a2) else np.nan
            d_opp = r.a1 + r.b1
        else:
            side, t0, nxt, opp = "bas", r.tl1, r.tl2, r.th1
            d_next = (r.b2 - r.b1) if np.isfinite(r.b2) else np.nan
            d_opp = r.a1 + r.b1
        if not np.isfinite(d_next):
            continue
        cont = nxt < opp and np.isfinite(nxt)
        rev = opp < nxt and np.isfinite(opp)
        rows.append({"side": side, "t0": t0, "d_next": d_next, "d_opp": d_opp, "cont": cont, "rev": rev})
    a = pd.DataFrame(rows)
    if a.empty:
        return a, np.nan, np.nan
    # Référence : depuis un départ quelconque, P(+d_next avant -d_opp) (et l'inverse), trajectoires des départs
    iu, id_ = grid_index(a.d_next.to_numpy()), grid_index(a.d_opp.to_numpy())
    exp_c = np.array([np.mean(fp_up[:, iu[k]] < fp_dn[:, id_[k]]) for k in range(len(a))])
    exp_r = np.array([np.mean(fp_dn[:, id_[k]] < fp_up[:, iu[k]]) for k in range(len(a))])
    return a, exp_c, exp_r


def pct(x):
    return f"{100 * x:.1f} %"


def zstat(obs: np.ndarray, exp: np.ndarray) -> float:
    """Écart entre fréquence observée et attendue, en écarts-types (somme de Bernoulli indépendantes)."""
    var = np.sum(exp * (1 - exp))
    return (obs.sum() - exp.sum()) / np.sqrt(var) if var > 0 else np.nan


def report(df, exp, cont, title):
    lines = [f"### {title}", "",
             f"{len(df)} départs ; distance médiane au haut non liquidé le plus proche (H1) : {df.a1.median():.2f} ATR, "
             f"au bas le plus proche (L1) : {df.b1.median():.2f} ATR. Niveaux non liquidés à moins de 2 ATR : "
             f"{df.n_up_2atr.mean():.2f} au-dessus, {df.n_dn_2atr.mean():.2f} en dessous en moyenne.", "",
             "| Événement | Observé | Hasard (niveau fictif à même distance) | Écart (z) |", "|---|---:|---:|---:|"]
    h1w, l1w = df.th1 < df.win_min, df.tl1 < df.win_min
    h1e, l1e = np.isfinite(df.th1), np.isfinite(df.tl1)
    for label, obs, e in (("H1 pris avant 15h", h1w, exp["h1_win"]), ("L1 pris avant 15h", l1w, exp["l1_win"]),
                          ("H1 pris avant 20h45", h1e, exp["h1_eod"]), ("L1 pris avant 20h45", l1e, exp["l1_eod"])):
        lines.append(f"| {label} | {pct(obs.mean())} | {pct(e.mean())} | {zstat(obs.to_numpy(), e):+.1f} |")
    h1f = (df.th1 < df.tl1).to_numpy()
    l1f = (df.tl1 < df.th1).to_numpy()
    near = np.where(df.a1 <= df.b1, h1f, l1f)
    lines += [f"| H1 pris avant L1 | {pct(h1f.mean())} | {pct(exp['h1_first'].mean())} | {zstat(h1f, exp['h1_first']):+.1f} |",
              f"| L1 pris avant H1 | {pct(l1f.mean())} | {pct(exp['l1_first'].mean())} | {zstat(l1f, exp['l1_first']):+.1f} |",
              f"| Le plus proche des deux pris en premier | {pct(near.mean())} | {pct(exp['near_first'].mean())} | "
              f"{zstat(near, exp['near_first']):+.1f} |", ""]
    w = df.n_taken_win
    e = df.n_taken_eod
    lines += [f"Niveaux pris (tous côtés, jusqu'à 15 ATR) : en moyenne {w.mean():.2f} d'ici 15h "
              f"(0 : {pct((w == 0).mean())}, 1 : {pct((w == 1).mean())}, 2 : {pct((w == 2).mean())}, "
              f"3 ou plus : {pct((w >= 3).mean())}), {e.mean():.2f} d'ici 20h45.", ""]
    a, ec, er = cont
    if len(a):
        lines += ["Après la première prise de H1 ou L1 :", "",
                  "| Suite | Observé | Hasard | Écart (z) |", "|---|---:|---:|---:|",
                  f"| Niveau suivant du même côté pris avant le niveau opposé (continuation) | {pct(a.cont.mean())} | "
                  f"{pct(ec.mean())} | {zstat(a.cont.to_numpy(), ec):+.1f} |",
                  f"| Niveau opposé pris avant le suivant (retour) | {pct(a.rev.mean())} | {pct(er.mean())} | "
                  f"{zstat(a.rev.to_numpy(), er):+.1f} |", ""]
    return lines


def distance_table(df, exp):
    bins = [0, 0.5, 1, 2, 3, 5, np.inf]
    rows = []
    for side, d, obs, e in (("haut (H1)", df.a1, np.isfinite(df.th1), exp["h1_eod"]),
                            ("bas (L1)", df.b1, np.isfinite(df.tl1), exp["l1_eod"])):
        cat = pd.cut(d, bins, right=False)
        g = pd.DataFrame({"cat": cat, "obs": obs, "exp": e}).groupby("cat", observed=True).agg(
            n=("obs", "size"), obs=("obs", "mean"), exp=("exp", "mean"))
        for iv, r in g.iterrows():
            rows.append(f"| {side} | {iv.left:g}-{iv.right:g} ATR | {r.n:.0f} | {pct(r.obs)} | {pct(r.exp)} |")
    return ["| Niveau | Distance à 12h | Jours | Pris avant 20h45 | Hasard |", "|---|---|---:|---:|---:|"] + rows


def plot_first(df, exp, path):
    ratio = np.minimum(df.a1, df.b1) / np.maximum(df.a1, df.b1)
    near = np.where(df.a1 <= df.b1, df.th1 < df.tl1, df.tl1 < df.th1)
    bins = [0, 0.25, 0.5, 0.75, 1.0001]
    cat = pd.cut(ratio, bins, right=False)
    g = pd.DataFrame({"cat": cat, "obs": near, "exp": exp["near_first"]}).groupby("cat", observed=True).agg(
        obs=("obs", "mean"), exp=("exp", "mean"), n=("obs", "size"))
    fig, ax = plt.subplots(figsize=(7, 3.6))
    x = np.arange(len(g))
    ax.bar(x - 0.2, g.obs * 100, width=0.4, label="observé", color="#c9a227")
    ax.bar(x + 0.2, g.exp * 100, width=0.4, label="hasard (niveaux fictifs)", color="#bbbbbb")
    ax.set_xticks(x)
    ax.set_xticklabels([f"{iv.left:.2f}-{min(iv.right, 1):.2f}\n({n} j.)" for iv, n in zip(g.index, g.n)])
    ax.set_xlabel("distance du niveau le plus proche / distance du plus lointain")
    ax.set_ylabel("% pris en premier")
    ax.set_title("Or, départ 12h UTC : le niveau le plus proche est-il pris en premier ?")
    ax.legend()
    fig.tight_layout()
    fig.savefig(path, dpi=110)
    plt.close(fig)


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
    atr15 = m15_atr(m1)
    args.out.mkdir(parents=True, exist_ok=True)
    period = (args.start, args.end)
    md = ["# Liquidité de session pendant les heures de volatilité (or)", "",
          f"Période : {args.start} -> {args.end} (exclu). Niveaux : plus hauts / plus bas non liquidés des sessions "
          "terminées (10 jours, celles du jour comprises). ATR = ATR(14) M15 au départ. Hasard = même distance, "
          "trajectoires réelles des autres départs. z > 2 : effet significatif.", ""]

    df12, fu12, fd12 = analyse_starts(m1, sess, lt_hi, lt_lo, atr15, [pd.Timedelta(hours=12)], period)
    exp12 = benchmark(df12, fu12, fd12)
    md += ["## Départ à 12h00 UTC (ouverture de New York), un départ par jour", ""]
    md += report(df12, exp12, after_first(df12, fu12, fd12, m1), "Résultats")
    md += ["### Taux de prise selon la distance", ""] + distance_table(df12, exp12) + [""]
    plot_first(df12, exp12, args.out / "premier_niveau.png")
    md += ["![Premier niveau pris](premier_niveau.png)", ""]

    offs = [pd.Timedelta(hours=12, minutes=15 * k) for k in range(12)]
    dfw, fuw, fdw = analyse_starts(m1, sess, lt_hi, lt_lo, atr15, offs, period)
    expw = benchmark(dfw, fuw, fdw)
    md += ["## Départs à chaque clôture M15 de 12h00 à 14h45", "",
           "Les départs d'un même jour se chevauchent : les z sont surestimés, seule la tendance compte ici.", ""]
    md += report(dfw, expw, after_first(dfw, fuw, fdw, m1), "Résultats")

    text = "\n".join(md) + "\n"
    (args.out / "resultats.md").write_text(text, encoding="utf-8")
    csv_dir = Path("build/etude_liquidite")                  # données brutes, hors dépôt (lues par hmm_regime.py)
    csv_dir.mkdir(parents=True, exist_ok=True)
    df12.to_csv(csv_dir / "departs_12h.csv", index=False)
    print(text)


if __name__ == "__main__":
    main()
