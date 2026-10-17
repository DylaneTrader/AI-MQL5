#!/usr/bin/env python3
"""
Recherche de configurations autour de la fenêtre de volatilité de New York (or).

Fenêtre de déclenchement : 8h-11h heure de New York (12h-15h UTC en été, 13h-16h UTC en hiver) : les chiffres
américains (NFP, CPI, PCE...) sortent à 8h30 heure de New York toute l'année.

Familles de setups (direction choisie par le setup, une position au plus par jour et par configuration) :
  SR  prise du niveau de session non liquidé le plus proche, puis retour (clôture revenue de l'autre côté du
      niveau, ou cassure du dernier swing : MSS) -> entrée au marché à contre-sens de la prise ;
  BR  clôture au-delà du niveau le plus proche, puis retest du niveau -> ordre limite dans le sens de la cassure ;
  LRB cassure du range de Londres (7h-12h UTC) -> entrée au marché, SL derrière la bougie de cassure ou au milieu
      du range ;
  NEWS jour d'annonce détecté (amplitude 8h30-8h35 au moins 3 fois celle des 5 minutes normales de 8h00-8h25) :
      repli à 50 % de l'impulsion (limite) ou continuation à 8h45 ;
  SB  « silver bullet » : niveau le plus proche pris entre 8h et 10h, puis premier FVG dans l'autre sens entre
      10h et 11h -> limite au bord du FVG.
Unités de temps : M3, M5, M15 (structure, FVG, ATR) ; NEWS travaille sur M1.

Sorties simulées minute par minute (ordre des prix du testeur MT5 « OHLC M1 » : O-B-H-C si la bougie monte,
O-H-B-C sinon ; SL prioritaire en cas de doute) jusqu'à 20h45 UTC :
  ICT    50 % fermés à 1 R, SL au prix d'entrée, reste au niveau de liquidité suivant (ou fin de journée) ;
  SANSTP SL ou fin de journée ;
  NIVEAU TP = niveau de liquidité suivant (ou fin de journée).
Coûts : spread de la minute d'entrée ; deux spreads de plus dans les minutes d'annonce (8h28-8h40 heure de NY).

Niveaux : comme liquidity_draw.py (plus hauts / plus bas non liquidés des sessions terminées, 10 jours).
Chaque trade est aussi étiqueté avec le régime HMM (paramètres d'Experts/HmmParams.mqh) et le jour d'annonce.

Usage :
    python tools/research/setup_mining.py --data build/data/XAUUSDm_M1.parquet --out reports/etude_setups
"""

import argparse
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from scipy.special import logsumexp
from scipy.stats import multivariate_normal

sys.path.insert(0, str(Path(__file__).resolve().parent))
from liquidity_draw import DAY_SHIFT, LOOKBACK, build_sessions, liquidation_times  # noqa: E402

POINT = 0.001
WIN_ET = (8 * 60, 11 * 60)
NEWS_ET = 8 * 60 + 30
SB_ET = (10 * 60, 11 * 60)
EOD_UTC = 20 * 60 + 45
BUF = 0.1                       # marge des SL (x ATR de l'unité de temps)


# ---------------------------------------------------------------------------------------------------
# Données
# ---------------------------------------------------------------------------------------------------
class Market:
    def __init__(self, path: Path, start: str, end: str):
        m1 = pd.read_parquet(path).set_index("time").sort_index()
        m1 = m1.loc[pd.Timestamp(start) - pd.Timedelta(days=20):pd.Timestamp(end)]
        self.m1 = m1
        self.t = m1.index.asi8
        self.o, self.h, self.l, self.c = (m1[k].to_numpy() for k in ("open", "high", "low", "close"))
        self.sp = m1["spread"].to_numpy() * POINT
        et = m1.index.tz_localize("UTC").tz_convert("America/New_York")
        self.et_min = (et.hour * 60 + et.minute).to_numpy()
        self.utc_min = (m1.index.hour * 60 + m1.index.minute).to_numpy()
        self.td = ((m1.index + DAY_SHIFT).normalize().asi8 // 86_400_000_000_000).astype(np.int64)
        sess = build_sessions(m1)
        lt_hi, lt_lo = liquidation_times(sess, m1)
        self.s_end = sess["end"].to_numpy().astype("datetime64[ns]").astype(np.int64)
        order = np.argsort(self.s_end)
        self.s_end, self.s_hi, self.s_lo = self.s_end[order], sess.hi.to_numpy()[order], sess.lo.to_numpy()[order]
        self.lt_hi, self.lt_lo = lt_hi[order], lt_lo[order]
        self.sess_tbl = sess
        self.hmm = self._hmm_probs()
        self.days = self._days(start, end)

    def _days(self, start, end):
        """Jours de trading (lundi-vendredi) : indices M1 du jour, de la fenêtre, de 20h45, et l'annonce de 8h30."""
        out = []
        uniq, first = np.unique(self.td, return_index=True)
        bounds = list(first) + [len(self.td)]
        for k, d in enumerate(uniq):
            date = pd.Timestamp(d * 86_400_000_000_000)
            if date < pd.Timestamp(start) or date >= pd.Timestamp(end) or date.dayofweek >= 5:
                continue
            a, b = bounds[k], bounds[k + 1]
            utc = self.utc_min[a:b]
            et = self.et_min[a:b]
            hour_utc = utc // 60
            day_part = (hour_utc < 21)                          # après minuit UTC (pas la soirée de la veille)
            idx = np.arange(a, b)
            eod = idx[day_part & (utc <= EOD_UTC)]
            win = idx[day_part & (et >= WIN_ET[0]) & (et < WIN_ET[1])]
            if len(eod) < 300 or len(win) < 150:
                continue
            news = self._news(idx[day_part], et[day_part])
            out.append({"date": date, "a": a, "eod": eod[-1], "win": win, "news": news})
        return out

    def _news(self, idx, et):
        """Réaction à 8h30 heure de NY : amplitude 8h30-8h35 / amplitude médiane des blocs de 5 min de 8h00 à 8h25."""
        pre = [idx[(et >= m) & (et < m + 5)] for m in range(480, 505, 5)]
        rel = idx[(et >= NEWS_ET) & (et < NEWS_ET + 5)]
        if len(rel) < 3 or any(len(p) < 3 for p in pre):
            return None
        rng = lambda ix: self.h[ix].max() - self.l[ix].min()   # noqa: E731
        base = np.median([rng(p) for p in pre])
        ratio = rng(rel) / base if base > 0 else np.nan
        return {"ratio": ratio, "i0": rel[0], "i_end": rel[-1], "hi": self.h[rel].max(), "lo": self.l[rel].min(),
                "open": self.o[rel[0]], "close": self.c[rel[-1]]}

    def _hmm_probs(self):
        txt = Path(__file__).resolve().parents[2].joinpath("Experts", "HmmParams.mqh").read_text(encoding="utf-8-sig")

        def arr(name):
            return np.array([float(v) for v in re.search(name + r"\[\d+\]\s*=\s*\{([^}]*)\}", txt).group(1).split(",")])
        mu, sd, start = arr("HMM_IN_MEAN"), arr("HMM_IN_SD"), arr("HMM_START")
        trans, means, covs = arr("HMM_TRANS").reshape(3, 3), arr("HMM_MEAN").reshape(3, 2), arr("HMM_COV").reshape(3, 2, 2)
        h1 = self.m1.resample("1h", label="left", closed="left").agg(
            {"open": "first", "high": "max", "low": "min", "close": "last"}).dropna()
        x = np.column_stack([np.log(h1.close / h1.open) * 1e4, np.log(np.maximum((h1.high - h1.low) / h1.open * 1e4, 0.5))])
        z = (x - mu) / sd
        logb = np.column_stack([multivariate_normal(means[k], covs[k]).logpdf(z) for k in range(3)])
        la = np.log(np.maximum(trans, 1e-300))
        alpha = np.empty_like(logb)
        a = np.log(np.maximum(start, 1e-300)) + logb[0]
        alpha[0] = a - logsumexp(a)
        for i in range(1, len(z)):
            a = logsumexp(alpha[i - 1][:, None] + la, axis=0) + logb[i]
            alpha[i] = a - logsumexp(a)
        return pd.DataFrame(np.exp(alpha), index=h1.index, columns=["calme", "hausse", "baisse"])

    def regime(self, t_ns):
        h = pd.Timestamp(t_ns).floor("1h") - pd.Timedelta(hours=1)
        if h not in self.hmm.index:
            return "?"
        p = self.hmm.loc[h]
        if p["calme"] >= 0.5:
            return "calme"
        return "hausse" if p["hausse"] >= p["baisse"] else "baisse"

    def levels(self, t_ns, price):
        """Hauts non liquidés au-dessus (croissants) et bas en dessous (décroissants) à l'instant t."""
        lo_i = np.searchsorted(self.s_end, t_ns - pd.Timedelta(LOOKBACK).value)
        hi_i = np.searchsorted(self.s_end, t_ns, side="right")
        hs = self.s_hi[lo_i:hi_i][self.lt_hi[lo_i:hi_i] > t_ns]
        ls = self.s_lo[lo_i:hi_i][self.lt_lo[lo_i:hi_i] > t_ns]
        return np.sort(hs[hs > price]), np.sort(ls[ls < price])[::-1]


class Frame:
    """Bougies d'une unité de temps, ATR et swings (L bougies de chaque côté, confirmés L bougies plus tard)."""

    def __init__(self, mk: Market, minutes: int, L: int = 3):
        bars = mk.m1.resample(f"{minutes}min", label="left", closed="left").agg(
            {"open": "first", "high": "max", "low": "min", "close": "last"}).dropna()
        self.minutes = minutes
        self.t = bars.index.asi8
        self.close_t = self.t + minutes * 60_000_000_000
        self.o, self.h, self.l, self.c = (bars[k].to_numpy() for k in ("open", "high", "low", "close"))
        pc = np.r_[self.c[0], self.c[:-1]]
        tr = np.maximum(self.h - self.l, np.maximum(np.abs(self.h - pc), np.abs(self.l - pc)))
        self.atr = pd.Series(tr).rolling(14).mean().to_numpy()
        n = len(self.c)
        self.sw_hi = np.full(n, np.nan)      # dernier swing high confirmé connu à la clôture de la bougie
        self.sw_lo = np.full(n, np.nan)
        last_h = last_l = np.nan
        for j in range(n):
            if j >= 2 * L:
                k = j - L
                wh, wl = self.h[k - L:k + L + 1], self.l[k - L:k + L + 1]
                if self.h[k] >= wh.max() and (wh >= self.h[k]).sum() == 1:
                    last_h = self.h[k]
                if self.l[k] <= wl.min() and (wl <= self.l[k]).sum() == 1:
                    last_l = self.l[k]
            self.sw_hi[j], self.sw_lo[j] = last_h, last_l
        self.m1_index = np.searchsorted(mk.t, self.close_t)   # première minute après la clôture

    def window_bars(self, mk: Market, day, et_from=WIN_ET[0], et_to=WIN_ET[1]):
        """Bougies dont la clôture tombe dans la fenêtre (heure de NY) du jour."""
        t0, t1 = mk.t[day["a"]], mk.t[day["eod"]]
        a, b = np.searchsorted(self.close_t, t0), np.searchsorted(self.close_t, t1)
        out = []
        for j in range(a, b):
            k = self.m1_index[j] - 1
            if k < 0 or k >= len(mk.t):
                continue
            if et_from <= mk.et_min[k] + 1 - 0 <= et_to and np.isfinite(self.atr[j]):
                out.append(j)
        return out


# ---------------------------------------------------------------------------------------------------
# Simulation des sorties (minute par minute)
# ---------------------------------------------------------------------------------------------------
def simulate(mk: Market, k0: int, k_eod: int, side: int, entry: float, sl: float, tp: float, plan: str,
             extra_cost: float = 0.0):
    """Résultat en R d'une position ouverte avant la minute k0. Prix ramenés au sens du trade : x' = side * prix de
    sortie (bid pour un achat, ask pour une vente)."""
    risk = abs(entry - sl)
    if risk <= 0 or k0 > k_eod:
        return None
    sl_raw = sl
    hi, lo, op, cl, sp = (a[k0:k_eod + 1] for a in (mk.h, mk.l, mk.o, mk.c, mk.sp))
    if side > 0:
        up, dn = hi, lo
        adverse_first = cl >= op               # O-B-H-C : le bas avant le haut
    else:
        up, dn = -(lo + sp), -(hi + sp)
        adverse_first = cl < op                # O-H-B-C : le haut (défavorable) avant le bas
    e, s = side * entry, side * sl_raw
    one_r = e + risk
    t_final = side * tp if (tp and tp > 0 and plan != "SANSTP") else np.inf
    cost = extra_cost / risk

    def first(mask):
        return int(np.argmax(mask)) if mask.any() else -1

    def close_r(k):
        px = cl[k] if side > 0 else cl[k] + sp[k]
        return side * (px - entry) / risk

    # Phase 1 : position entière
    k_sl = first(dn <= s)
    k_tp = first(up >= t_final) if np.isfinite(t_final) else -1
    k_1r = first(up >= one_r) if plan == "ICT" else -1
    events = [(k, n) for k, n in ((k_sl, "sl"), (k_tp, "tp"), (k_1r, "1r")) if k >= 0]
    if not events:
        return close_r(len(cl) - 1) - cost
    k = min(e_[0] for e_ in events)
    hit = {n for kk, n in events if kk == k}
    if "sl" in hit and (len(hit) == 1 or adverse_first[k]):
        return -1.0 - cost
    if "tp" in hit and ("1r" not in hit or t_final <= one_r):
        return (t_final - e) / risk - cost
    # Partiel à 1 R, SL au prix d'entrée pour le reste
    r_part = 0.5 * 1.0
    if "tp" in hit:                             # 1 R puis TP dans la même minute
        return r_part + 0.5 * (t_final - e) / risk - cost
    if not adverse_first[k] and dn[k] <= e:     # même minute, après le haut : retour au prix d'entrée
        return r_part - cost
    rest_dn, rest_up = dn[k + 1:], up[k + 1:]
    k_be = first(rest_dn <= e)
    k_tp2 = first(rest_up >= t_final) if np.isfinite(t_final) else -1
    if k_be < 0 and k_tp2 < 0:
        return r_part + 0.5 * close_r(len(cl) - 1) - cost
    if k_tp2 < 0 or (k_be >= 0 and (k_be < k_tp2 or (k_be == k_tp2 and adverse_first[k + 1 + k_be]))):
        return r_part - cost
    return r_part + 0.5 * (t_final - e) / risk - cost


def news_cost(mk: Market, k: int) -> float:
    """Deux spreads de plus si l'entrée tombe dans les minutes d'annonce (8h28-8h40 heure de NY)."""
    return 2 * mk.sp[k] if NEWS_ET - 2 <= mk.et_min[k] <= NEWS_ET + 10 else 0.0


def fill_limit(mk: Market, k_from: int, k_to: int, side: int, limit: float, cancel_at: float):
    """Minute d'exécution d'un ordre limite (ask <= limite pour un achat, bid >= limite pour une vente), -1 si
    annulé (prix arrivé à cancel_at avant) ou expiré."""
    if k_from > k_to:
        return -1
    lo, hi, sp = mk.l[k_from:k_to + 1], mk.h[k_from:k_to + 1], mk.sp[k_from:k_to + 1]
    if side > 0:
        fill, cancel = (lo + sp) <= limit, hi >= cancel_at
    else:
        fill, cancel = hi >= limit, (lo + sp) <= cancel_at
    kf = int(np.argmax(fill)) if fill.any() else -1
    kc = int(np.argmax(cancel)) if cancel.any() else -1
    if kf < 0 or (0 <= kc < kf):
        return -1
    return k_from + kf


# ---------------------------------------------------------------------------------------------------
# Familles de setups : chacune renvoie au plus un trade par jour
# ---------------------------------------------------------------------------------------------------
def make_trade(mk, day, k_entry, side, entry, sl, tp, family, extra):
    if k_entry < 0 or k_entry > day["eod"] - 5:
        return None
    rec = {"date": day["date"], "family": family, "side": side, "k": k_entry, "entry": entry, "sl": sl, "tp": tp,
           "regime": mk.regime(mk.t[k_entry]), "news": bool(day["news"] and day["news"]["ratio"] >= 3),
           "et_min": int(mk.et_min[k_entry])}
    cost = news_cost(mk, k_entry) + extra
    for plan in ("ICT", "SANSTP", "NIVEAU"):
        rec[plan] = simulate(mk, k_entry, day["eod"], side, entry, sl, tp, plan, cost)
    return rec if rec["ICT"] is not None else None


def market_entry(mk, k, side):
    """Prix d'entrée au marché à la minute k (clôture de la minute précédente) : ask pour un achat, bid sinon."""
    px = mk.c[k - 1]
    return px + mk.sp[k - 1] if side > 0 else px


def fam_sweep_reversal(mk, fr, day, confirm, K=4):
    pending = None
    for j in fr.window_bars(mk, day):
        k = fr.m1_index[j]
        atr = fr.atr[j]
        if pending is None:
            hs, ls = mk.levels(fr.t[j], fr.o[j])
            if len(hs) and fr.h[j] > hs[0]:
                pending = {"side": -1, "level": hs[0], "ext": fr.h[j], "j": j}
            elif len(ls) and fr.l[j] < ls[0]:
                pending = {"side": 1, "level": ls[0], "ext": fr.l[j], "j": j}
            else:
                continue
        p = pending
        p["ext"] = max(p["ext"], fr.h[j]) if p["side"] < 0 else min(p["ext"], fr.l[j])
        if j - p["j"] > K:
            pending = None
            continue
        if confirm == "retour":
            ok = fr.c[j] < p["level"] if p["side"] < 0 else fr.c[j] > p["level"]
        else:   # MSS : clôture au-delà du dernier swing dans le sens du retour
            ok = (fr.c[j] < fr.sw_lo[j]) if p["side"] < 0 else (fr.c[j] > fr.sw_hi[j])
        if not ok:
            continue
        side = p["side"]
        entry = market_entry(mk, k, side)
        sl = p["ext"] + BUF * atr if side < 0 else p["ext"] - BUF * atr
        hs, ls = mk.levels(fr.close_t[j], fr.c[j])
        tp = (ls[0] if len(ls) else 0.0) if side < 0 else (hs[0] if len(hs) else 0.0)
        if (side > 0 and sl >= entry) or (side < 0 and sl <= entry):
            pending = None
            continue
        return make_trade(mk, day, k, side, entry, sl, tp, f"SR-{confirm}", 0.0)
    return None


def fam_break_retest(mk, fr, day, K=6):
    bars = fr.window_bars(mk, day)
    for n, j in enumerate(bars):
        hs, ls = mk.levels(fr.t[j], fr.o[j])
        side = 0
        if len(hs) and fr.c[j] > hs[0]:
            side, level = 1, hs[0]
        elif len(ls) and fr.c[j] < ls[0]:
            side, level = -1, ls[0]
        if not side:
            continue
        atr = fr.atr[j]
        limit = level + side * 0.05 * atr
        sl = (min(fr.l[j], level - 0.5 * atr) - BUF * atr) if side > 0 else (max(fr.h[j], level + 0.5 * atr) + BUF * atr)
        nh, nl = mk.levels(fr.close_t[j], fr.c[j])
        tp = (nh[0] if len(nh) else 0.0) if side > 0 else (nl[0] if len(nl) else 0.0)
        risk = abs(limit - sl)
        cancel_at = tp if tp else limit + side * 2 * risk
        k_from = fr.m1_index[j]
        k_to = min(day["eod"], k_from + K * fr.minutes)
        kf = fill_limit(mk, k_from, k_to, side, limit, cancel_at)
        if kf < 0:
            continue
        return make_trade(mk, day, kf, side, limit, sl, tp, "BR", 0.0)
    return None


def fam_london_breakout(mk, fr, day, sl_mode):
    date = day["date"]
    t7 = (date + pd.Timedelta(hours=7)).value
    t12 = (date + pd.Timedelta(hours=12)).value
    a, b = np.searchsorted(mk.t, t7), np.searchsorted(mk.t, t12)
    if b - a < 200:
        return None
    lh, ll = mk.h[a:b].max(), mk.l[a:b].min()
    for j in fr.window_bars(mk, day):
        if fr.t[j] < t12:
            continue
        side = 1 if fr.c[j] > lh else (-1 if fr.c[j] < ll else 0)
        if not side:
            continue
        atr = fr.atr[j]
        k = fr.m1_index[j]
        entry = market_entry(mk, k, side)
        if sl_mode == "bougie":
            sl = fr.l[j] - BUF * atr if side > 0 else fr.h[j] + BUF * atr
        else:
            sl = (lh + ll) / 2
        if (side > 0 and sl >= entry) or (side < 0 and sl <= entry):
            return None
        hs, ls = mk.levels(fr.close_t[j], fr.c[j])
        tp = (hs[0] if len(hs) else 0.0) if side > 0 else (ls[0] if len(ls) else 0.0)
        return make_trade(mk, day, k, side, entry, sl, tp, f"LRB-{sl_mode}", 0.0)
    return None


def fam_news(mk, fr5, day, variant):
    nw = day["news"]
    if not nw or not np.isfinite(nw["ratio"]) or nw["ratio"] < 3:
        return None
    side = 1 if nw["close"] > nw["open"] else -1
    j5 = np.searchsorted(fr5.close_t, mk.t[nw["i0"]]) - 1
    if j5 < 0 or not np.isfinite(fr5.atr[j5]):
        return None
    atr = fr5.atr[j5]
    hi, lo = nw["hi"], nw["lo"]
    k_after = nw["i_end"] + 1
    if variant == "repli":
        limit = (hi + lo) / 2
        sl = lo - BUF * atr if side > 0 else hi + BUF * atr
        hs, ls = mk.levels(mk.t[k_after], mk.c[nw["i_end"]])
        tp = (hs[0] if len(hs) else 0.0) if side > 0 else (ls[0] if len(ls) else 0.0)
        risk = abs(limit - sl)
        cancel_at = tp if tp else limit + side * 2 * risk
        k_to = min(day["eod"], k_after + 60)
        kf = fill_limit(mk, k_after, k_to, side, limit, cancel_at)
        if kf < 0:
            return None
        return make_trade(mk, day, kf, side, limit, sl, tp, "NEWS-repli", 0.0)
    k = k_after + 10                                   # 8h45
    if k >= day["eod"]:
        return None
    mid = (hi + lo) / 2
    if (side > 0 and mk.c[k - 1] <= mid) or (side < 0 and mk.c[k - 1] >= mid):
        return None
    entry = market_entry(mk, k, side)
    sl = lo - BUF * atr if side > 0 else hi + BUF * atr
    hs, ls = mk.levels(mk.t[k], mk.c[k - 1])
    tp = (hs[0] if len(hs) else 0.0) if side > 0 else (ls[0] if len(ls) else 0.0)
    return make_trade(mk, day, k, side, entry, sl, tp, "NEWS-suite", 0.0)


def fam_silver_bullet(mk, fr, day):
    win = day["win"]
    k8 = win[0]
    hs, ls = mk.levels(mk.t[k8], mk.c[k8 - 1])
    if not len(hs) or not len(ls):
        return None
    k10 = win[np.searchsorted(mk.et_min[win], SB_ET[0])] if (mk.et_min[win] >= SB_ET[0]).any() else -1
    if k10 < 0:
        return None
    took_hi = (mk.h[k8:k10] > hs[0]).any()
    took_lo = (mk.l[k8:k10] < ls[0]).any()
    if took_hi == took_lo:
        return None
    side = -1 if took_hi else 1
    for j in fr.window_bars(mk, day, SB_ET[0], SB_ET[1]):
        if j < 2:
            continue
        i = j - 2
        if side < 0 and fr.h[j] < fr.l[i]:
            limit, sl = fr.h[j], max(fr.h[i], fr.h[i + 1], fr.h[j]) + BUF * fr.atr[j]
        elif side > 0 and fr.l[j] > fr.h[i]:
            limit, sl = fr.l[j], min(fr.l[i], fr.l[i + 1], fr.l[j]) - BUF * fr.atr[j]
        else:
            continue
        nh, nl = mk.levels(fr.close_t[j], fr.c[j])
        tp = (nh[0] if len(nh) else 0.0) if side > 0 else (nl[0] if len(nl) else 0.0)
        risk = abs(limit - sl)
        cancel_at = tp if tp else limit + side * 2 * risk
        k_from = fr.m1_index[j]
        kf = fill_limit(mk, k_from, min(day["eod"], k_from + 30), side, limit, cancel_at)
        if kf < 0:
            return None
        return make_trade(mk, day, kf, side, limit, sl, tp, "SB", 0.0)
    return None


# ---------------------------------------------------------------------------------------------------
# Évaluation
# ---------------------------------------------------------------------------------------------------
def stats(r):
    r = np.asarray(r, dtype=float)
    r = r[np.isfinite(r)]
    if len(r) < 3:
        return {"trades": len(r)}
    t = r.mean() / (r.std(ddof=1) / np.sqrt(len(r)))
    pf = r[r > 0].sum() / -r[r < 0].sum() if (r < 0).any() else np.nan
    return {"trades": len(r), "gagnants": (r > 0).mean(), "R moyen": r.mean(), "t": t, "PF": pf}


def run_all(mk: Market, only=None):
    frames = {m: Frame(mk, m) for m in (3, 5, 15)}
    configs = []
    for m in (3, 5, 15):
        configs += [(f"SR-retour M{m}", lambda d, fr=frames[m]: fam_sweep_reversal(mk, fr, d, "retour")),
                    (f"SR-MSS M{m}", lambda d, fr=frames[m]: fam_sweep_reversal(mk, fr, d, "mss")),
                    (f"BR M{m}", lambda d, fr=frames[m]: fam_break_retest(mk, fr, d)),
                    (f"LRB-bougie M{m}", lambda d, fr=frames[m]: fam_london_breakout(mk, fr, d, "bougie")),
                    (f"LRB-milieu M{m}", lambda d, fr=frames[m]: fam_london_breakout(mk, fr, d, "milieu"))]
    for m in (3, 5):
        configs.append((f"SB M{m}", lambda d, fr=frames[m]: fam_silver_bullet(mk, fr, d)))
    configs += [("NEWS-repli M1", lambda d: fam_news(mk, frames[5], d, "repli")),
                ("NEWS-suite M1", lambda d: fam_news(mk, frames[5], d, "suite"))]
    if only:
        configs = [c for c in configs if c[0] in only]
    trades = []
    for name, fn in configs:
        for day in mk.days:
            tr = fn(day)
            if tr:
                tr["config"] = name
                trades.append(tr)
    return pd.DataFrame(trades), [c[0] for c in configs]


def md_table(df, fmt):
    cols = list(df.columns)
    lines = ["| " + " | ".join([df.index.name or ""] + cols) + " |", "|---|" + "---:|" * len(cols)]
    for idx, row in df.iterrows():
        cells = []
        for c in cols:
            v = row[c]
            cells.append(fmt.get(c, "{}").format(v) if isinstance(v, (int, float, np.floating, np.integer))
                         and np.isfinite(v) else ("-" if not isinstance(v, str) else v))
        lines.append(f"| {idx} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--from", dest="start", default="2022-03-01")
    ap.add_argument("--to", dest="end", default="2025-01-01")
    ap.add_argument("--out", type=Path, default=Path("reports/etude_setups"))
    ap.add_argument("--configs", nargs="*", default=None, help="limiter aux configurations nommées")
    args = ap.parse_args()

    mk = Market(args.data, args.start, args.end)
    df, names = run_all(mk, args.configs)
    args.out.mkdir(parents=True, exist_ok=True)
    tag = f"{args.start[:7]}_{args.end[:7]}"
    csv_dir = Path("build/etude_setups")                     # données brutes, hors dépôt
    csv_dir.mkdir(parents=True, exist_ok=True)
    df.to_csv(csv_dir / f"trades_{tag}.csv", index=False)

    news_days = [d for d in mk.days if d["news"] and d["news"]["ratio"] >= 3]
    md = [f"# Configurations autour de la fenêtre de volatilité de New York ({args.start} -> {args.end})", "",
          f"{len(mk.days)} jours de trading ; jours d'annonce détectés à 8h30 heure de NY : {len(news_days)} "
          f"({len(news_days) / max(len(mk.days), 1):.0%}). {len(names)} configurations x 3 sorties = "
          f"{3 * len(names)} évaluations : un t de 2 peut sortir par hasard (environ 1 fois sur 40 par évaluation).", ""]
    rows = []
    for name in names:
        g = df[df.config == name]
        row = {"configuration": name}
        for plan in ("ICT", "SANSTP", "NIVEAU"):
            s = stats(g[plan])
            row[f"{plan} : trades"] = s.get("trades", 0)
            row[f"{plan} : R moyen"] = s.get("R moyen", np.nan)
            row[f"{plan} : t"] = s.get("t", np.nan)
        years = g.assign(y=pd.to_datetime(g.date).dt.year).groupby("y")["ICT"].mean()
        row["ICT par année"] = " / ".join(f"{v:+.2f}" for v in years.values)
        rows.append(row)
    tab = pd.DataFrame(rows).set_index("configuration")
    fmt = {c: ("{:.0f}" if c.endswith("trades") else "{:+.3f}" if c.endswith("R moyen") else "{:+.2f}")
           for c in tab.columns}
    md += ["## Toutes les configurations (R par trade, spread déduit)", "", md_table(tab, fmt), ""]

    best = tab.sort_values("ICT : t", ascending=False).head(6).index
    md += ["## Détail des meilleures configurations (sortie ICT)", ""]
    for name in best:
        g = df[df.config == name]
        parts = []
        for label, mask in (("achats", g.side > 0), ("ventes", g.side < 0), ("jours d'annonce", g.news),
                            ("autres jours", ~g.news), ("régime calme", g.regime == "calme"),
                            ("régime agité", g.regime.isin(["hausse", "baisse"]))):
            s = stats(g.loc[mask, "ICT"])
            if s.get("trades", 0) >= 3:
                parts.append(f"{label} {s['trades']} trades {s['R moyen']:+.2f} R")
        md += [f"- **{name}** : " + " ; ".join(parts)]
    text = "\n".join(md) + "\n"
    (args.out / f"resultats_{tag}.md").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
