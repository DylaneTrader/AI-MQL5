"""Tenue des zones SRZones sur l'historique (or, EURUSD, GBPUSD).

Reproduit à l'identique l'algorithme de SRZones.mq5 (pivots, regroupement, passages, force,
sélection des zones affichées) sur des barres M15/H1/H4/D1 reconstruites depuis le M1 d'Exness
(heure serveur GMT+0), recalcule les zones à chaque heure sur les seules barres fermées, puis
mesure ce qui se passe quand le prix touche une zone affichée :

  - contact : le prix entre dans la zone en venant de l'extérieur. Rebond s'il s'éloigne de
    1 ATR du bord touché avant de dépasser le bord opposé de 1 ATR ; cassure sinon ;
  - rejet confirmé (alerte de l'indicateur) : mèche dans la zone, clôture M15 dehors du côté
    d'entrée. Trade simulé : entrée à la clôture, objectif 1 ATR, stop 0,25 ATR derrière la zone ;
  - cassure confirmée (alerte de l'indicateur) : clôture M15 au-delà de la zone. Trade simulé :
    entrée à la clôture, objectif 1 ATR plus loin, stop 0,25 ATR de l'autre côté de la zone.

Chaque zone réelle a un témoin : une zone de même largeur, du même côté du prix, décalée de
1 à 3 ATR et placée là où l'indicateur n'affiche rien (aucune zone de force >= 15). Les
événements du témoin sont mesurés de la même façon : l'écart réel - témoin est l'apport des
zones, la géométrie (largeur, distances) étant la même des deux côtés.

Usage : python -X utf8 sr_study.py --data <dossier des parquet M1> --out <dossier de sortie>
"""
import argparse
import json
import math
import os
import time

import numpy as np
import pandas as pd
from numba import njit

# --- Réglages par défaut de l'indicateur (graphique M15) ---
LOOKBACK = 400
PIVOT_N = 3
MIN_SWING = 0.8
HALF_LIFE = 150
ATR_P = 14
MERGE_ATR = 0.35
MIN_WIDTH_ATR = 0.15
ZONES_PER_SIDE = 4
MIN_STRENGTH = 15
MAX_DIST_ATR = 12.0

USE_TF = (0, 1, 2, 3)  # unités dont on prend les pivots
DEDUP_TF = True      # un extrême commun à plusieurs unités compte une fois (v1.00 de l'indicateur)

TFS = [("M15", "15min", 900), ("H1", "1h", 3600), ("H4", "4h", 14400), ("D1", "1D", 86400)]
REF = 1  # index de l'unité de référence (H1)

VP_DAYS = 5          # profil de volume composite (journées de semaine, jour en cours compris)
VP_BIN_ATR = 0.1     # pas du profil (x ATR réf.)
VA_PCT = 70          # zone de valeur (%)
VBD_LOOKBACK, VBD_HIGH, VBD_LOW, VBD_STRONG, VBD_WEAK = 20, 1.2, 0.8, 0.6, 0.35
ACCEPT_BARS = 4      # setup 2
REENTRY_BARS = 12    # setup 3
DAY_NAMES = {0: "faible", 1: "normale", 2: "expansion +", 3: "expansion -", 4: "effort sans résultat"}

K_ATR = 1.0          # distance de rebond / de suite
STOP_PAD = 0.25      # stop derrière la zone (x ATR) pour les trades simulés
HORIZON_MIN = 3 * 24 * 60
DEDUP_SEC = 4 * 3600


# ---------------------------------------------------------------------------
# Données
# ---------------------------------------------------------------------------
def load_m1(path):
    df = pd.read_parquet(path)
    df["time"] = pd.to_datetime(df["time"])
    df = df.sort_values("time").drop_duplicates("time").set_index("time")
    # Début du vrai M1 : premier jour avec au moins 600 barres
    counts = df["close"].resample("1D").count()
    start = counts[counts >= 600].index[0]
    return df[df.index >= start]


def resample(m1, rule):
    agg = m1.resample(rule, label="left", closed="left").agg(
        {"open": "first", "high": "max", "low": "min", "close": "last", "spread": "median",
         "tick_volume": "sum"})
    return agg.dropna(subset=["open"])


# ---------------------------------------------------------------------------
# Algorithme (miroir de SRZones.mq5)
# ---------------------------------------------------------------------------
@njit(cache=True)
def atr_sma(h, l, c, p):
    n = len(h)
    atr = np.zeros(n)
    s = 0.0
    tr = np.zeros(n)
    for i in range(1, n):
        tr[i] = max(h[i] - l[i], max(abs(h[i] - c[i - 1]), abs(l[i] - c[i - 1])))
        s += tr[i]
        if i > p:
            s -= tr[i - p]
        if i >= p:
            atr[i] = s / p
    return atr


@njit(cache=True)
def find_pivots(h, l, atr, N, min_swing):
    """Pivots sur toute la série : index, prix, sens, amplitude (x ATR de l'unité)."""
    n = len(h)
    idx = np.empty(2 * n, np.int64)
    price = np.empty(2 * n)
    dirs = np.empty(2 * n, np.int64)
    swing = np.empty(2 * n)
    m = 0
    for i in range(N, n - N):
        if atr[i] <= 0:
            continue
        is_high = True
        is_low = True
        lowest = l[i]
        highest = h[i]
        for k in range(1, N + 1):
            if h[i - k] >= h[i] or h[i + k] > h[i]:
                is_high = False
            if l[i - k] <= l[i] or l[i + k] < l[i]:
                is_low = False
            lowest = min(lowest, min(l[i - k], l[i + k]))
            highest = max(highest, max(h[i - k], h[i + k]))
        if is_high:
            sw = (h[i] - lowest) / atr[i]
            if sw >= min_swing:
                idx[m] = i; price[m] = h[i]; dirs[m] = 1; swing[m] = sw; m += 1
        if is_low:
            sw = (highest - l[i]) / atr[i]
            if sw >= min_swing:
                idx[m] = i; price[m] = l[i]; dirs[m] = -1; swing[m] = sw; m += 1
    return idx[:m], price[:m], dirs[:m], swing[:m]


@njit(cache=True)
def cluster(prices, weights, dirs, tfs, times, tol, min_width):
    """Regroupement « la fenêtre la plus dense d'abord », fusion des chevauchements.
    prices est trié (tri stable). Renvoie un tableau (nz, 9) :
    lo, hi, base, pivots, highs, lows, masque, premier, dernier."""
    n = len(prices)
    used = np.zeros(n, np.bool_)
    zones = np.zeros((n, 9))
    nz = 0
    remaining = n
    while remaining > 0:
        best = -1.0
        best_i = -1
        lo = 0
        hi = 0
        s = 0.0
        for i in range(n):
            while hi < n and prices[hi] <= prices[i] + tol:
                if not used[hi]:
                    s += weights[hi]
                hi += 1
            while prices[lo] < prices[i] - tol:
                if not used[lo]:
                    s -= weights[lo]
                lo += 1
            if (not used[i]) and s > best:
                best = s
                best_i = i
        if best_i < 0:
            break
        zlo = 1e300; zhi = -1e300; base = 0.0; piv = 0; hs = 0; ls = 0; mask = 0
        first = 0.0; last = 0.0
        for j in range(n):
            if used[j] or abs(prices[j] - prices[best_i]) > tol:
                continue
            zlo = min(zlo, prices[j]); zhi = max(zhi, prices[j]); base += weights[j]; piv += 1
            if dirs[j] > 0:
                hs += 1
            else:
                ls += 1
            mask |= (1 << tfs[j])
            if first == 0.0 or times[j] < first:
                first = times[j]
            if times[j] > last:
                last = times[j]
            used[j] = True
            remaining -= 1
        zones[nz, 0] = zlo; zones[nz, 1] = zhi; zones[nz, 2] = base; zones[nz, 3] = piv
        zones[nz, 4] = hs; zones[nz, 5] = ls; zones[nz, 6] = mask; zones[nz, 7] = first; zones[nz, 8] = last
        nz += 1
    zones = zones[:nz]
    # Tri stable par bas croissant (insertion, comme l'indicateur)
    for a in range(1, nz):
        v = zones[a].copy()
        b = a - 1
        while b >= 0 and zones[b, 0] > v[0]:
            zones[b + 1] = zones[b]
            b -= 1
        zones[b + 1] = v
    out = np.zeros((nz, 9))
    m = 0
    for k in range(nz):
        z = zones[k].copy()
        if z[1] - z[0] < min_width:
            mid = (z[0] + z[1]) / 2.0
            z[0] = mid - min_width / 2.0
            z[1] = mid + min_width / 2.0
        if m > 0 and z[0] <= out[m - 1, 1]:
            p = out[m - 1]
            p[0] = min(p[0], z[0]); p[1] = max(p[1], z[1]); p[2] += z[2]; p[3] += z[3]
            p[4] += z[4]; p[5] += z[5]; p[6] = float(int(p[6]) | int(z[6]))
            p[7] = min(p[7], z[7]); p[8] = max(p[8], z[8])
            continue
        out[m] = z
        m += 1
    return out[:m]


@njit(cache=True)
def count_tests(lo, hi, h, l, c):
    """Passages du prix dans [lo, hi] (barres fermées de l'unité de référence)."""
    n = len(h)
    inside = False
    side = 0
    tests = 0
    rej = 0
    for i in range(1, n):
        touch = h[i] >= lo and l[i] <= hi
        if not inside:
            if not touch:
                continue
            pc = c[i - 1]
            side = 1 if pc > hi else (-1 if pc < lo else 0)
            if side == 0:
                continue
            inside = True
        if c[i] > hi or c[i] < lo:
            ex = 1 if c[i] > hi else -1
            tests += 1
            if ex == side:
                rej += 1
            inside = False
    return tests, rej


@njit(cache=True)
def build_profile(l, h, v, a, b, binw):
    """Profil de volume des barres M1 [a, b) : tick volume réparti sur les pas entre bas et haut."""
    mn = 1e300
    mx = -1e300
    for i in range(a, b):
        mn = min(mn, l[i])
        mx = max(mx, h[i])
    lo0 = math.floor(mn / binw) * binw
    n = int(math.floor((mx - lo0) / binw)) + 1
    vol = np.zeros(n)
    for i in range(a, b):
        ia = int(math.floor((l[i] - lo0) / binw))
        ib = int(math.floor((h[i] - lo0) / binw))
        ia = max(0, min(n - 1, ia))
        ib = max(ia, min(n - 1, ib))
        x = v[i] / (ib - ia + 1)
        for j in range(ia, ib + 1):
            vol[j] += x
    return vol, lo0


@njit(cache=True)
def profile_levels(vol, lo0, binw, va_pct, k):
    """POC, VAH, VAL, profil lissé et extrêmes locaux (miroir de ProfileLevels)."""
    n = len(vol)
    total = 0.0
    p = 0
    for i in range(n):
        total += vol[i]
        if vol[i] > vol[p]:
            p = i
    s_ = vol[p]
    target = total * va_pct / 100.0
    up = p + 1
    dn = p - 1
    while s_ < target and (up < n or dn >= 0):
        vu = vol[up] if up < n else -1.0
        vd = vol[dn] if dn >= 0 else -1.0
        if vu >= vd:
            s_ += vu
            up += 1
        else:
            s_ += vd
            dn -= 1
    poc = lo0 + (p + 0.5) * binw
    vah = lo0 + up * binw
    val = lo0 + (dn + 1) * binw
    sm = np.zeros(n)
    mean = 0.0
    for i in range(n):
        acc = 0.0
        cnt = 0
        for j in range(max(0, i - 2), min(n - 1, i + 2) + 1):
            acc += vol[j]
            cnt += 1
        sm[i] = acc / cnt
        mean += sm[i] / n
    hidx = np.full(n, -1, np.int64)
    lidx = np.full(n, -1, np.int64)
    nh = 0
    nl = 0
    first_h = -1
    last_h = -1
    for i in range(n):
        is_max = True
        is_min = True
        for j in range(max(0, i - k), min(n - 1, i + k) + 1):
            if j == i:
                continue
            if j < i:
                if sm[j] >= sm[i]:
                    is_max = False
                if sm[j] <= sm[i]:
                    is_min = False
            else:
                if sm[j] > sm[i]:
                    is_max = False
                if sm[j] < sm[i]:
                    is_min = False
        if is_max and sm[i] >= mean:
            hidx[nh] = i
            nh += 1
            if first_h < 0:
                first_h = i
            last_h = i
        if is_min and sm[i] <= 0.5 * mean:
            lidx[nl] = i
            nl += 1
    return poc, vah, val, sm, hidx[:nh], lidx[:nl], first_h, last_h


def nodes(sm, hidx, lidx, first_h, last_h, lo0, binw, max_nodes=6):
    """HVN les plus actifs, LVN les plus creux entre deux HVN (tri stable, comme SortNodes)."""
    h = sorted(hidx, key=lambda i: -sm[i])[:max_nodes]
    lv = [i for i in sorted(lidx, key=lambda i: sm[i]) if first_h < i < last_h][:max_nodes]
    return [lo0 + (i + 0.5) * binw for i in h], [lo0 + (i + 0.5) * binw for i in lv]


def mql_round(x):
    return math.floor(x + 0.5)


class Market:
    def __init__(self, name, m1):
        self.name = name
        self.m1 = m1
        self.tf = []
        for k, (tname, rule, sec) in enumerate(TFS):
            b = resample(m1, rule)
            o = b.index.values.astype("datetime64[s]").astype(np.int64)
            h, l, c = b["high"].values, b["low"].values, b["close"].values
            atr = atr_sma(h, l, c, ATR_P)
            pidx, pprice, pdir, pswing = find_pivots(h, l, atr, PIVOT_N, MIN_SWING)
            w = max(0.5, min(4.0, math.sqrt(sec / 3600.0)))
            self.tf.append(dict(name=tname, sec=sec, t=o, o=b["open"].values, h=h, l=l, c=c, atr=atr, w=w,
                                v=b["tick_volume"].values,
                                pidx=pidx, pprice=pprice, pdir=pdir, pswing=pswing,
                                spread=b["spread"].values))
        self.m1_t = m1.index.values.astype("datetime64[s]").astype(np.int64)
        self.m1_h = m1["high"].values
        self.m1_l = m1["low"].values
        self.m1_v = m1["tick_volume"].values.astype(float)
        pt = 0.001 if "XAU" in name else 0.00001   # points d'Exness : or à 3 décimales, paires à 5
        self.spread_price = float(np.nanmedian(m1["spread"].values[m1["spread"].values > 0])) * pt \
            if (m1["spread"].values > 0).any() else 0.0
        self.classify_days(self.tf[3])

    def classify_days(self, d1):
        """Journées de semaine et leur classement (miroir de ComputeDays)."""
        wd = pd.to_datetime(d1["t"], unit="s").dayofweek.values < 5
        self.wd_t = d1["t"][wd]
        o, h, l, c = d1["o"][wd], d1["h"][wd], d1["l"][wd], d1["c"][wd]
        v = d1["v"][wd].astype(float)
        atr = atr_sma(h, l, c, ATR_P)
        self.day_type = np.full(len(o), -1)
        for i in range(ATR_P + 1, len(o)):
            med = float(np.median(v[max(0, i - VBD_LOOKBACK):i]))
            a = atr[i - 1]
            if med <= 0 or a <= 0:
                continue
            rel = v[i] / med
            body = (c[i] - o[i]) / a
            t = 1
            if rel < VBD_LOW:
                t = 0
            elif rel >= VBD_HIGH and abs(body) >= VBD_STRONG:
                t = 2 if body > 0 else 3
            elif rel >= VBD_HIGH and abs(body) < VBD_WEAK:
                t = 4
            self.day_type[i] = t

    def closed_count(self, k, T):
        d = self.tf[k]
        return int(np.searchsorted(d["t"], T - d["sec"], side="right"))

    def compute(self, T, price):
        """Zones à l'instant T (ouverture d'une barre H1), sur les barres fermées."""
        P, N = ATR_P, PIVOT_N
        r = self.tf[REF]
        nref = self.closed_count(REF, T)
        wref = LOOKBACK + P + 1
        if nref < wref:
            return None
        s_ref = nref - wref
        ref_atr = r["atr"][nref - 1]
        if ref_atr <= 0:
            return None
        pr, wt, dr, tf, tm = [], [], [], [], []
        for k, d in enumerate(self.tf):
            if k not in USE_TF:
                continue
            n = self.closed_count(k, T)
            win = LOOKBACK + 2 * N + P + 1
            if n < win:
                return None
            s = n - win
            last = n - 1
            frm = max(N, P + 1)
            sel = (d["pidx"] >= s + frm) & (d["pidx"] <= last - N)
            gi = d["pidx"][sel]
            age = (last - gi).astype(float)
            decay = np.power(0.5, age / HALF_LIFE)
            pr.append(d["pprice"][sel])
            wt.append(d["w"] * decay * (1.0 + np.minimum(d["pswing"][sel], 3.0) / 3.0))
            dr.append(d["pdir"][sel])
            tf.append(np.full(sel.sum(), k, np.int64))
            tm.append(d["t"][gi].astype(float))
        pr = np.concatenate(pr); wt = np.concatenate(wt); dr = np.concatenate(dr)
        tf = np.concatenate(tf); tm = np.concatenate(tm)
        if DEDUP_TF:
            # Un même extrême vu sur plusieurs unités ne compte qu'une fois : on garde l'unité la
            # plus haute (pivot de même sens, même prix, dans la barre de l'unité supérieure)
            keep = np.ones(len(pr), bool)
            for k2 in range(1, len(self.tf)):
                sec2 = self.tf[k2]["sec"]
                m2 = tf == k2
                keys = set(zip(dr[m2].tolist(), np.round(pr[m2], 6).tolist(), tm[m2].astype(np.int64).tolist()))
                low = np.where(tf < k2)[0]
                starts = (tm[low].astype(np.int64) // sec2) * sec2
                for ii, st in zip(low, starts):
                    if (int(dr[ii]), round(float(pr[ii]), 6), int(st)) in keys:
                        keep[ii] = False
            pr, wt, dr, tf, tm = pr[keep], wt[keep], dr[keep], tf[keep], tm[keep]
        order = np.argsort(pr, kind="stable")
        zones = cluster(pr[order], wt[order], dr[order], tf[order], tm[order],
                        MERGE_ATR * ref_atr, MIN_WIDTH_ATR * ref_atr)
        # Chiffres ronds : pas automatique sur l'ATR des 14 derniers jours fermés
        d1 = self.tf[3]
        n1 = self.closed_count(3, T)
        hh, ll, cc = d1["h"][n1 - P - 1:n1], d1["l"][n1 - P - 1:n1], d1["c"][n1 - P - 1:n1]
        a = atr_sma(hh, ll, cc, P)[-1]
        step = 0.0
        if a > 0:
            base = 10 ** math.floor(math.log10(a))
            m = a / base
            step = base * (5 if m >= 5 else (2 if m >= 2 else 1))
        rh, rl, rc = r["h"][s_ref:nref], r["l"][s_ref:nref], r["c"][s_ref:nref]
        nz = len(zones)
        raw = np.zeros(nz); tests = np.zeros(nz, int); rej = np.zeros(nz, int)
        max_raw = 0.0
        for i in range(nz):
            lo, hi = zones[i, 0], zones[i, 1]
            tests[i], rej[i] = count_tests(lo, hi, rh, rl, rc)
            rnd = step > 0 and math.floor(hi / step) * step >= lo
            ntf = bin(int(zones[i, 6])).count("1")
            raw[i] = zones[i, 2] * (1 + 0.25 * (ntf - 1)) * (1.1 if rnd else 1.0)
            dist = price - hi if price > hi else (lo - price if price < lo else 0.0)
            if dist <= MAX_DIST_ATR * ref_atr:
                max_raw = max(max_raw, raw[i])
        force = np.array([min(100, mql_round(100.0 * x / max_raw)) if max_raw > 0 else 0 for x in raw])
        out = dict(zones=zones, force=force, tests=tests, rej=rej, atr=ref_atr, poc=0.0, vah=0.0, val=0.0,
                   hvn=[], lvn=[], binw=0.0, veille=-1)
        # Profil composite des VP_DAYS dernières journées de semaine, barres M1 fermées avant T
        di = int(np.searchsorted(self.wd_t, T, side="right")) - 1
        if hasattr(self, "m1_t") and di - (VP_DAYS - 1) >= 0:
            frm = self.wd_t[di - (VP_DAYS - 1)]
            a = int(np.searchsorted(self.m1_t, frm, side="left"))
            b = int(np.searchsorted(self.m1_t, T, side="left"))
            binw = VP_BIN_ATR * ref_atr
            if b > a:
                vol, lo0 = build_profile(self.m1_l, self.m1_h, self.m1_v, a, b, binw)
                if vol.sum() > 0:
                    k = max(2, mql_round(0.5 / VP_BIN_ATR))
                    poc, vah, val, sm, hidx, lidx, fh, lh = profile_levels(vol, lo0, binw, VA_PCT, k)
                    hv, lv = nodes(sm, list(hidx), list(lidx), fh, lh, lo0, binw)
                    out.update(poc=poc, vah=vah, val=val, hvn=hv, lvn=lv, binw=binw)
        if di - 1 >= 0:
            out["veille"] = int(self.day_type[di - 1])
        return out


def select(z, price):
    """Zones affichées : (index, rang) des résistances et supports, comme SelectZones."""
    zones, force, atr = z["zones"], z["force"], z["atr"]
    n = len(zones)
    maxd = MAX_DIST_ATR * atr
    active = -1
    for k in range(n):
        if zones[k, 0] <= price <= zones[k, 1] and force[k] >= MIN_STRENGTH:
            if active < 0 or force[k] > force[active]:
                active = k
    res = []
    for k in range(n):
        if len(res) >= ZONES_PER_SIDE:
            break
        if k == active or zones[k, 0] <= price or force[k] < MIN_STRENGTH:
            continue
        if zones[k, 0] - price > maxd:
            break
        res.append(k)
    sup = [k for k in range(n) if k != active and zones[k, 1] < price and force[k] >= MIN_STRENGTH
           and price - zones[k, 1] <= maxd]
    sup.sort(key=lambda k: -zones[k, 1])
    return res, sup[:ZONES_PER_SIDE]


# ---------------------------------------------------------------------------
# Issues sur le M1
# ---------------------------------------------------------------------------
@njit(cache=True)
def first_hit(h, l, start, end, up, down):
    """1 si le prix atteint up d'abord, -1 s'il atteint down d'abord, 0 sinon.
    Les deux dans la même minute : on retient le pire cas, donné par l'appelant (2)."""
    for i in range(start, end):
        hu = h[i] >= up
        hd = l[i] <= down
        if hu and hd:
            return 2, i
        if hu:
            return 1, i
        if hd:
            return -1, i
    return 0, end


def m1_range(mk, t0, t1):
    a = int(np.searchsorted(mk.m1_t, t0, side="left"))
    b = int(np.searchsorted(mk.m1_t, t1, side="left"))
    return a, b


def touch_outcome(mk, lo, hi, side, t0, atr):
    """Contact au cours de la barre M15 qui commence à t0, en venant de side (-1 dessous, +1 dessus)."""
    a, b = m1_range(mk, t0, t0 + 900)
    for i in range(a, b):
        if (side < 0 and mk.m1_h[i] >= lo) or (side > 0 and mk.m1_l[i] <= hi):
            end = min(len(mk.m1_t), i + HORIZON_MIN)
            if side < 0:   # résistance : rebond vers le bas, cassure au-dessus
                code, _ = first_hit(mk.m1_h, mk.m1_l, i, end, hi + K_ATR * atr, lo - K_ATR * atr)
                return {1: 0, -1: 1, 2: 0, 0: -1}[code]
            code, _ = first_hit(mk.m1_h, mk.m1_l, i, end, hi + K_ATR * atr, lo - K_ATR * atr)
            return {1: 1, -1: 0, 2: 0, 0: -1}[code]
    return -1


def trade_outcome(mk, t_close, entry, target, stop, direction):
    """Trade entré à la clôture d'une barre M15 : R obtenu (spread déduit), None si non résolu."""
    a, _ = m1_range(mk, t_close, t_close)
    end = min(len(mk.m1_t), a + HORIZON_MIN)
    risk = abs(entry - stop)
    if risk <= 0:
        return None
    cost = mk.spread_price / risk
    if direction > 0:
        code, _ = first_hit(mk.m1_h, mk.m1_l, a, end, target, stop)
        win = code == 1
    else:
        code, _ = first_hit(mk.m1_h, mk.m1_l, a, end, stop, target)
        win = code == -1
    if code == 0:
        return None
    return (abs(target - entry) / risk if win else -1.0) - cost


def retest_outcome(mk, t_signal, edge, target, stop, direction, wait_min=240):
    """Ordre limite au bord de la zone acceptée (retest), valable wait_min minutes après le signal.
    Annulé si l'objectif est atteint avant le retest. R obtenu (spread déduit), None sinon."""
    a, _ = m1_range(mk, t_signal, t_signal)
    end_wait = min(len(mk.m1_t), a + wait_min)
    risk = abs(edge - stop)
    if risk <= 0:
        return None
    for i in range(a, end_wait):
        if direction > 0:
            if mk.m1_h[i] >= target:
                return None
            if mk.m1_l[i] <= edge:
                break
        else:
            if mk.m1_l[i] <= target:
                return None
            if mk.m1_h[i] >= edge:
                break
    else:
        return None
    end = min(len(mk.m1_t), i + HORIZON_MIN)
    if direction > 0:
        code, _ = first_hit(mk.m1_h, mk.m1_l, i, end, target, stop)
        win = code == 1
    else:
        code, _ = first_hit(mk.m1_h, mk.m1_l, i, end, stop, target)
        win = code == -1
    if code == 0:
        return None
    return (abs(target - edge) / risk if win else -1.0) - mk.spread_price / risk


# ---------------------------------------------------------------------------
# Étude
# ---------------------------------------------------------------------------
def placebo_zone(rng, zones, force, lo, hi, price, atr, is_res):
    w = hi - lo
    strong = zones[force >= MIN_STRENGTH]
    for _ in range(30):
        shift = rng.uniform(1.0, 3.0) * atr * (1 if rng.random() < 0.5 else -1)
        plo, phi = lo + shift, hi + shift
        if is_res and plo <= price:
            continue
        if (not is_res) and phi >= price:
            continue
        if len(strong) and np.any((strong[:, 0] <= phi) & (strong[:, 1] >= plo)):
            continue
        return plo, phi
    return None


def volume_tags(z, lo, hi):
    """Nœuds de volume dans [lo, hi] à un demi-pas près (miroir de ZoneVolumeTags)."""
    if z["poc"] <= 0:
        return dict(poc=False, vah=False, val=False, hvn=False, lvn=False)
    e = z["binw"] / 2

    def inz(x):
        return lo - e <= x <= hi + e
    return dict(poc=inz(z["poc"]), vah=inz(z["vah"]), val=inz(z["val"]),
                hvn=any(inz(x) for x in z["hvn"]), lvn=any(inz(x) for x in z["lvn"]))


def setup_events(mk, z, b):
    """Setups 2 et 3 sur la barre M15 fermée b (règles de ComputeBarSetups, zones de l'heure)."""
    m15 = mk.tf[0]
    c, h, l = m15["c"], m15["h"], m15["l"]
    if b < 25:
        return []
    out = []
    price, atr = c[b], z["atr"]
    pad = 0.1 * atr
    zones, force = z["zones"], z["force"]
    best, pick = 1e300, None
    for k in range(len(zones)):
        lo, hi = zones[k, 0], zones[k, 1]
        dist = price - hi if price > hi else (lo - price if price < lo else 0.0)
        if force[k] < MIN_STRENGTH or dist > 3.0 * atr:
            continue
        seg = c[b - ACCEPT_BARS + 1:b + 1]
        prev = c[max(0, b - 20):b - ACCEPT_BARS + 1]
        all_above, all_below = bool((seg > hi).all()), bool((seg < lo).all())
        was_below, was_above = bool((prev < lo).any()), bool((prev > hi).any())
        d = 1 if (all_above and was_below) else (-1 if (all_below and was_above) else 0)
        if d == 0 or dist >= best:
            continue
        best, pick = dist, (k, d)
    if pick is not None:
        k, d = pick
        lo, hi = zones[k, 0], zones[k, 1]
        res, sup = select(z, price)
        target = (zones[res[0], 0] if res else 0) if d > 0 else (zones[sup[0], 1] if sup else 0)
        stop = lo - pad if d > 0 else hi + pad
        if target and (target - price) * d > 0:
            out.append(("setup2", d, (lo + hi) / 2, price, stop, target, hi if d > 0 else lo))
        return out
    if z["poc"] <= 0:
        return out
    vah, val, poc = z["vah"], z["val"], z["poc"]

    def inside(x):
        return val <= x <= vah
    if inside(c[b]) and not inside(c[b - 1]):
        side = 1 if c[b - 1] > vah else -1
        ext = h[b - 1] if side > 0 else l[b - 1]
        for i in range(b - 1, max(0, b - 1 - REENTRY_BARS) - 1, -1):
            if side > 0 and c[i] > vah:
                ext = max(ext, h[i])
            if side < 0 and c[i] < val:
                ext = min(ext, l[i])
        d = -side
        stop = ext + pad if side > 0 else ext - pad
        if (poc - price) * d > 0:
            out.append(("setup3", d, vah if side > 0 else val, price, stop, poc, 0.0))
    return out


def run_market(mk, seed=7):
    rng = np.random.default_rng(seed)
    m15 = mk.tf[0]
    h1 = mk.tf[REF]
    events = []
    last_evt = {}   # (kind, groupe, côté) -> [(t, mid)]
    t_start = time.time()
    n_calc = 0
    for j in range(len(h1["t"])):
        T = int(h1["t"][j])
        i15 = int(np.searchsorted(m15["t"], T, side="left"))
        if i15 < 2 or i15 >= len(m15["t"]):
            continue
        price = m15["c"][i15 - 1]
        z = mk.compute(T, price)
        if z is None:
            continue
        n_calc += 1
        res, sup = select(z, price)
        zones, force, atr = z["zones"], z["force"], z["atr"]
        cands = []
        for rank, k in enumerate(res):
            cands.append(("reel", k, zones[k, 0], zones[k, 1], True, rank))
        for rank, k in enumerate(sup):
            cands.append(("reel", k, zones[k, 0], zones[k, 1], False, rank))
        for (_, k, lo, hi, is_res, rank) in list(cands):
            pz = placebo_zone(rng, zones, force, lo, hi, price, atr, is_res)
            if pz is not None:
                cands.append(("temoin", k, pz[0], pz[1], is_res, rank))
        # Les 4 barres M15 de l'heure qui suit
        for b in range(i15, min(i15 + 4, len(m15["t"]))):
            if m15["t"][b] >= T + 3600:
                break
            pc = m15["c"][b - 1]
            hb, lb, cb = m15["h"][b], m15["l"][b], m15["c"][b]
            tb = int(m15["t"][b])
            # Setups 2 et 3 sur la barre qui se ferme (zones et profil de l'heure)
            for (kind, d, smid, entry, stop, target, edge) in setup_events(mk, z, b):
                key = (kind, "reel", d)
                lst = last_evt.setdefault(key, [])
                lst[:] = [(t, m) for (t, m) in lst if tb - t < DEDUP_SEC]
                if any(abs(m - smid) < 0.5 * atr for (_, m) in lst):
                    continue
                lst.append((tb, smid))
                r = trade_outcome(mk, tb + 900, entry, target, stop, d)
                name = "setup2_immediat" if kind == "setup2" else kind
                if r is not None:
                    events.append(dict(grp="reel", t=tb, side=d, kind=name, r=r, win=int(r > 0), atr=atr,
                                       rr=abs(target - entry) / abs(entry - stop), veille=z["veille"]))
                if kind == "setup2":
                    # Entrée conseillée par l'indicateur : au retest du bord de la zone
                    r = retest_outcome(mk, tb + 900, edge, target, stop, d)
                    if r is not None:
                        events.append(dict(grp="reel", t=tb, side=d, kind="setup2", r=r, win=int(r > 0), atr=atr,
                                           rr=abs(target - edge) / abs(edge - stop), veille=z["veille"]))
            for (grp, k, lo, hi, is_res, rank) in cands:
                mid = (lo + hi) / 2
                side = -1 if pc < lo else (1 if pc > hi else 0)
                if side == 0 or not (hb >= lo and lb <= hi):
                    continue

                def dup(kind):
                    key = (kind, grp, side)
                    lst = last_evt.setdefault(key, [])
                    lst[:] = [(t, m) for (t, m) in lst if tb - t < DEDUP_SEC]
                    if any(abs(m - mid) < 0.5 * atr for (_, m) in lst):
                        return True
                    lst.append((tb, mid))
                    return False

                vt = volume_tags(z, lo, hi)
                info = dict(grp=grp, t=tb, side=side, rank=rank, atr=atr, width=(hi - lo) / atr,
                            force=int(force[k]), ntf=bin(int(zones[k, 6])).count("1"),
                            flip=bool(zones[k, 4] > 0 and zones[k, 5] > 0),
                            tests=int(z["tests"][k]), rej=int(z["rej"][k]),
                            toptf=int(zones[k, 6]).bit_length() - 1,
                            vnode=bool(vt["poc"] or vt["vah"] or vt["val"] or vt["hvn"]),
                            vpoc=bool(vt["poc"]), vlvn=bool(vt["lvn"]), veille=z["veille"])
                if not dup("contact"):
                    o = touch_outcome(mk, lo, hi, side, tb, atr)
                    if o >= 0:
                        events.append(dict(info, kind="contact", win=o))
                # Rejet confirmé à la clôture
                if (side < 0 and cb < lo) or (side > 0 and cb > hi):
                    if not dup("rejet"):
                        if side < 0:
                            r = trade_outcome(mk, tb + 900, cb, cb - K_ATR * atr, hi + STOP_PAD * atr, -1)
                        else:
                            r = trade_outcome(mk, tb + 900, cb, cb + K_ATR * atr, lo - STOP_PAD * atr, +1)
                        if r is not None:
                            events.append(dict(info, kind="rejet", r=r, win=int(r > 0)))
                # Cassure confirmée à la clôture
                if (side < 0 and cb > hi) or (side > 0 and cb < lo):
                    if not dup("cassure"):
                        if side < 0:
                            r = trade_outcome(mk, tb + 900, cb, cb + K_ATR * atr, lo - STOP_PAD * atr, +1)
                        else:
                            r = trade_outcome(mk, tb + 900, cb, cb - K_ATR * atr, hi + STOP_PAD * atr, -1)
                        if r is not None:
                            events.append(dict(info, kind="cassure", r=r, win=int(r > 0)))
    print(f"  {mk.name} : {n_calc} calculs de zones, {len(events)} événements, {time.time() - t_start:.0f} s")
    return pd.DataFrame(events)


def block_boot(df, col, n=2000, seed=1):
    """Écart réel - témoin et intervalle à 95 % (bootstrap par semaines)."""
    rng = np.random.default_rng(seed)
    df = df.copy()
    df["wk"] = df["t"] // (7 * 86400)
    g = df.groupby(["wk", "grp"])[col].agg(["sum", "count"]).unstack(fill_value=0)
    weeks = g.index.values
    s_r, c_r = g[("sum", "reel")].values, g[("count", "reel")].values
    s_t, c_t = g[("sum", "temoin")].values, g[("count", "temoin")].values
    diffs = np.empty(n)
    for b in range(n):
        ix = rng.integers(0, len(weeks), len(weeks))
        diffs[b] = s_r[ix].sum() / max(1, c_r[ix].sum()) - s_t[ix].sum() / max(1, c_t[ix].sum())
    est = s_r.sum() / max(1, c_r.sum()) - s_t.sum() / max(1, c_t.sum())
    return est, np.percentile(diffs, 2.5), np.percentile(diffs, 97.5)


def summarize(df, label):
    out = {}
    for kind, col in (("contact", "win"), ("rejet", "r"), ("cassure", "r")):
        d = df[df.kind == kind]
        if d.empty:
            continue
        res = {}

        def cell(sub):
            r = sub[sub.grp == "reel"]
            t = sub[sub.grp == "temoin"]
            c = dict(n_reel=int(len(r)), n_temoin=int(len(t)),
                     reel=float(r[col].mean()) if len(r) else None,
                     temoin=float(t[col].mean()) if len(t) else None)
            if kind != "contact":
                c["gagnants_reel"] = float(r["win"].mean()) if len(r) else None
                c["gagnants_temoin"] = float(t["win"].mean()) if len(t) else None
            if len(r) > 30 and len(t) > 30:
                e, lo, hi = block_boot(sub, col)
                c.update(ecart=float(e), ic_bas=float(lo), ic_haut=float(hi))
            return c

        res["ensemble"] = cell(d)
        res["support"] = cell(d[d.side > 0])
        res["resistance"] = cell(d[d.side < 0])
        res["rang 1"] = cell(d[d["rank"] == 0])
        res["rang 2-4"] = cell(d[d["rank"] > 0])
        # Les découpages par attribut de la zone ne concernent que les zones réelles :
        # le témoin hérite des attributs de la zone qu'il double.
        for lo_f, hi_f in ((15, 40), (40, 70), (70, 101)):
            res[f"force {lo_f}-{min(hi_f, 100)}"] = cell(d[(d.force >= lo_f) & (d.force < hi_f)])
        res["1 unité"] = cell(d[d.ntf == 1])
        res["2 unités et +"] = cell(d[d.ntf >= 2])
        res["nœud de volume (POC, VAH, VAL, HVN)"] = cell(d[d.vnode == True])
        res["sans nœud de volume"] = cell(d[d.vnode == False])
        res["POC"] = cell(d[d.vpoc == True])
        res["LVN"] = cell(d[d.vlvn == True])
        for t, nm in DAY_NAMES.items():
            res["veille " + nm] = cell(d[d.veille == t])
        res["flip"] = cell(d[d.flip == True])
        res["sans flip"] = cell(d[d.flip == False])
        res["vierge (0 passage)"] = cell(d[d.tests == 0])
        res["tenue >= 60 % (3+ passages)"] = cell(d[(d.tests >= 3) & ((d.rej + 1) / (d.tests + 2) >= 0.6)])
        res["tenue < 40 % (3+ passages)"] = cell(d[(d.tests >= 3) & ((d.rej + 1) / (d.tests + 2) < 0.4)])
        for t, nm in enumerate(["M15", "H1", "H4", "D1"]):
            res["unité max " + nm] = cell(d[d.toptf == t])
        years = sorted(set(pd.to_datetime(d["t"], unit="s").dt.year))
        for y in years:
            res[str(y)] = cell(d[pd.to_datetime(d["t"], unit="s").dt.year == y])
        out[kind] = res
    # Setups 2 et 3 : pas de témoin, R moyen après spread et intervalle (bootstrap par semaines)
    for kind in ("setup2", "setup2_immediat", "setup3"):
        d = df[df.kind == kind]
        if len(d) < 20:
            continue
        rng = np.random.default_rng(3)
        wk = (d["t"] // (7 * 86400)).values
        uw = np.unique(wk)
        sums = np.array([d["r"].values[wk == w].sum() for w in uw])
        cnts = np.array([(wk == w).sum() for w in uw])
        boots = []
        for _ in range(2000):
            ix = rng.integers(0, len(uw), len(uw))
            boots.append(sums[ix].sum() / max(1, cnts[ix].sum()))
        out[kind] = dict(n=int(len(d)), r_moyen=float(d["r"].mean()), gagnants=float(d["win"].mean()),
                         rr_moyen=float(d["rr"].median()), ic_bas=float(np.percentile(boots, 2.5)),
                         ic_haut=float(np.percentile(boots, 97.5)))
    print(f"\n=== {label}")
    for kind, res in out.items():
        if kind.startswith("setup"):
            print(f"  {kind:8s} n={res['n']} R moyen {res['r_moyen']:+.3f} [{res['ic_bas']:+.3f} ; {res['ic_haut']:+.3f}] "
                  f"gagnants {res['gagnants']:.0%} R/R médian {res['rr_moyen']:.2f}")
            continue
        e = res["ensemble"]
        if "ecart" in e:
            print(f"  {kind:8s} réel {e['reel']:.3f} (n={e['n_reel']})  témoin {e['temoin']:.3f} "
                  f"(n={e['n_temoin']})  écart {e['ecart']:+.3f} [{e['ic_bas']:+.3f} ; {e['ic_haut']:+.3f}]")
    return out


def main():
    global PIVOT_N, USE_TF, DEDUP_TF
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--pivot-n", type=int, default=PIVOT_N)
    ap.add_argument("--use-tf", default="0,1,2,3")
    ap.add_argument("--no-dedup", action="store_true")
    ap.add_argument("--markets", default="XAUUSDm_M1_20261028.parquet:XAUUSD,EURUSDm_M1.parquet:EURUSD,GBPUSDm_M1.parquet:GBPUSD")
    args = ap.parse_args()
    PIVOT_N = args.pivot_n
    USE_TF = tuple(int(x) for x in args.use_tf.split(","))
    DEDUP_TF = not args.no_dedup
    os.makedirs(args.out, exist_ok=True)
    results = {}
    all_events = []
    for spec in args.markets.split(","):
        fname, name = spec.split(":")
        m1 = load_m1(os.path.join(args.data, fname))
        print(f"{name} : M1 du {m1.index[0]:%Y-%m-%d} au {m1.index[-1]:%Y-%m-%d} ({len(m1)} barres)")
        mk = Market(name, m1)
        ev = run_market(mk)
        ev["marche"] = name
        all_events.append(ev)
        results[name] = summarize(ev, name)
        results[name]["periode"] = [str(m1.index[0].date()), str(m1.index[-1].date())]
        results[name]["spread"] = mk.spread_price
    ev = pd.concat(all_events, ignore_index=True)
    ev.to_parquet(os.path.join(args.out, "evenements.parquet"))
    with open(os.path.join(args.out, "resultats.json"), "w", encoding="utf-8") as f:
        json.dump(results, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
