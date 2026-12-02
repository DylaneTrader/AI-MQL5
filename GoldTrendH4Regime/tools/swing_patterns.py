"""Exploration : signaux de retournement (sorties) et de continuation (entrées) pour GoldTrendH4.

Copie d'étude : ne modifie ni swing.py ni GoldTrendH4.mq5. Base : H4, Donchian 55, stop 4 ATR, achats
seulement, risque 3 %. Tous les signaux sont lus sur la bougie CLÔTURÉE et appliqués à l'ouverture
de la suivante (pas de regard vers le futur).

Retournement baissier (candidats à la sortie d'un achat) :
  engulf    avalement baissier (bougie rouge qui englobe le corps vert précédent)
  shooting  étoile filante : mèche haute >= 2 x corps, clôture dans le tiers bas, près du plus haut 20 bougies
  evening   étoile du soir (vert fort, petite bougie, rouge qui clôture sous le milieu du premier corps)
  rsi_div   divergence : clôture plus haute qu'au sommet précédent (3-20 bougies) mais RSI(14) plus bas
  rsi_ob    RSI(14) repasse sous 70 après l'avoir dépassé
  any_rev   l'un des cinq

Continuation haussière (sur la bougie de signal de l'EA) :
  strong    clôture dans le quart haut de la bougie et corps >= 50 % de l'amplitude
  bull_eng  avalement haussier
  inside    cassure d'une bougie intérieure (la bougie précédente est contenue dans celle d'avant)
  tight     base serrée : amplitude des 10 bougies précédentes <= 3 ATR (compression avant cassure)
  soldiers  trois bougies vertes successives, clôtures croissantes, chacune dans sa moitié haute
  ema_up    clôture > EMA50 > EMA200
  any_cont  l'un des cinq premiers

Usage : python swing_patterns.py
"""
from __future__ import annotations

from dataclasses import replace

import numpy as np
import pandas as pd

import swing

BASE = swing.SP(tf="H4", family="donchian", n=55, k_init=4.0, k_trail=4.0, direction="long",
                risk_pct=3.0, initial_balance=10000.0)
S0, S1, S2 = swing.SPLITS["H4"]
REV = ["engulf", "shooting", "evening", "rsi_div", "rsi_ob", "any_rev"]
CONT = ["strong", "bull_eng", "inside", "tight", "soldiers", "ema_up", "any_cont"]


# ------------------------------------------------------------------ détecteurs
def rsi(c: pd.Series, n=14) -> pd.Series:
    d = c.diff()
    up = d.clip(lower=0).ewm(alpha=1 / n, adjust=False).mean()
    dn = (-d.clip(upper=0)).ewm(alpha=1 / n, adjust=False).mean()
    return 100 - 100 / (1 + up / dn)


def patterns(df: pd.DataFrame) -> pd.DataFrame:
    d = swing.prepare(df, BASE)
    o, h, l, c = d.open, d.high, d.low, d.close
    body, rng = (c - o).abs(), (h - l).replace(0, np.nan)
    green, red = c > o, c < o
    po, pc = o.shift(), c.shift()
    r = rsi(c)
    d["rsi"] = r

    d["engulf"] = red & (pc > po) & (o >= pc) & (c <= po)
    upper = h - np.maximum(o, c)
    d["shooting"] = (upper >= 2 * body) & ((c - l) / rng <= 1 / 3) & (h >= h.rolling(20).max())
    g2, b2 = c.shift(2) > o.shift(2), (c.shift(2) - o.shift(2)).abs()
    d["evening"] = g2 & (b2 >= 0.6 * (h.shift(2) - l.shift(2))) & (body.shift() <= 0.3 * b2) & red & \
        (c < (o.shift(2) + c.shift(2)) / 2)
    cv, rv = c.to_numpy(), r.to_numpy()
    div = np.zeros(len(d), bool)
    for i in range(25, len(d)):
        w = slice(i - 20, i - 2)
        j = i - 20 + int(np.argmax(cv[w]))
        div[i] = cv[i] > cv[j] and rv[i] < rv[j] - 2 and rv[j] > 60
    d["rsi_div"] = div
    d["rsi_ob"] = (r.shift() >= 70) & (r < 70)
    d["any_rev"] = d[REV[:-1]].any(axis=1)

    d["strong"] = ((c - l) / rng >= 0.75) & (body / rng >= 0.5)
    d["bull_eng"] = green & (pc < po) & (o <= pc) & (c >= po)
    d["inside"] = (h.shift() < h.shift(2)) & (l.shift() > l.shift(2)) & (c > h.shift())
    d["tight"] = (h.shift().rolling(10).max() - l.shift().rolling(10).min()) <= 3 * d.atr.shift()
    mid = (c - l) / rng >= 0.5
    d["soldiers"] = green & green.shift() & green.shift(2) & (c > pc) & (pc > c.shift(2)) & \
        mid & mid.shift() & mid.shift(2)
    e50, e200 = c.ewm(span=50, adjust=False).mean(), c.ewm(span=200, adjust=False).mean()
    d["ema_up"] = (c > e50) & (e50 > e200)
    d["any_cont"] = d[CONT[:-2]].any(axis=1)
    for k in REV + CONT:
        d[k] = d[k].fillna(False).astype(bool)
    return d


# ------------------------------------------------------------------ simulation avec crochets
def simulate(d: pd.DataFrame, p: swing.SP, start, end, exit_mask=None, exit_mode="exit",
             tight_k=2.0, min_r=0.0, entry_ok=None, risk_absent=None):
    """Même moteur que swing.simulate (achats seulement) + :
    exit_mask   : bool par bougie ; signal de retournement lu à la clôture
    exit_mode   : "exit" (sortie à l'ouverture suivante) | "tighten" (stop resserré à tight_k ATR)
    min_r       : n'agir sur le retournement que si le gain latent >= min_r R
    entry_ok    : bool par bougie de signal ; False -> pas d'entrée (ou risque réduit si risk_absent)
    """
    t = d.time.to_numpy()
    o, h, l, c = (d[x].to_numpy() for x in ("open", "high", "low", "close"))
    sp = np.maximum(d.spread.to_numpy(), p.min_spread_pts) * swing.PT
    atr, sig, raw = d.atr.to_numpy(), d.sig.to_numpy(), d.raw.to_numpy()
    em = exit_mask if exit_mask is not None else np.zeros(len(d), bool)
    eo = entry_ok if entry_ok is not None else np.ones(len(d), bool)
    slip = p.slip_pts * swing.PT
    i0 = max(int(np.searchsorted(t, np.datetime64(start))), max(p.n, p.atr_period) + 5)
    i1 = int(np.searchsorted(t, np.datetime64(end))) if end is not None else len(d)
    bal, pos, trades, equity = p.initial_balance, None, [], []

    def close_pos(i, px, reason):
        nonlocal bal, pos
        pnl_px = (px - pos["entry"]) * swing.CONTRACT * pos["lots"]
        nights = swing.nights_weight(pd.Timestamp(pos["t_in"]), pd.Timestamp(t[i]))
        swap = -swing.SWAP_LONG_ANNUAL / 360 * pos["entry"] * swing.CONTRACT * pos["lots"] * nights
        pnl = pnl_px + swap
        bal += pnl
        trades.append((pd.Timestamp(pos["t_in"]), pd.Timestamp(t[i]), 1, pos["lots"], pos["entry"], px, reason,
                       pnl_px, swap, pnl, pnl / (pos["risk_d"] * swing.CONTRACT * pos["lots"]), bal))
        pos = None

    for i in range(i0, i1):
        if i > i0:
            # sortie sur retournement (lu sur la bougie i-1)
            if pos is not None and exit_mode == "exit" and em[i - 1] and \
                    (c[i - 1] - pos["entry"]) / pos["risk_d"] >= min_r:
                close_pos(i, o[i] - slip, "reversal")
            if raw[i - 1] == -1 and pos is not None:
                close_pos(i, o[i] - slip, "channel")
            if sig[i - 1] == 1 and pos is None and np.isfinite(atr[i - 1]) and atr[i - 1] > 0:
                risk = p.risk_pct
                if not eo[i - 1]:
                    risk = risk_absent if risk_absent is not None else 0.0
                if risk > 0:
                    risk_d = p.k_init * atr[i - 1]
                    lots = bal * risk / 100 / (risk_d * swing.CONTRACT)
                    entry = o[i] + sp[i] + slip
                    pos = {"entry": entry, "lots": lots, "t_in": t[i], "stop": entry - risk_d,
                           "risk_d": risk_d, "ext": h[i], "k": p.k_trail}
        if pos is not None:
            if o[i] <= pos["stop"]:
                close_pos(i, o[i] - slip, "stop")
            elif l[i] <= pos["stop"]:
                close_pos(i, pos["stop"] - slip, "stop")
        if pos is not None and np.isfinite(atr[i]):
            if exit_mode == "tighten" and em[i] and (c[i] - pos["entry"]) / pos["risk_d"] >= min_r:
                pos["k"] = min(pos["k"], tight_k)
            pos["ext"] = max(pos["ext"], h[i])
            pos["stop"] = max(pos["stop"], pos["ext"] - pos["k"] * atr[i])
        open_pnl = (c[i] - pos["entry"]) * swing.CONTRACT * pos["lots"] if pos is not None else 0.0
        equity.append((pd.Timestamp(t[i]), bal + open_pnl, pos is not None))
    if pos is not None:
        close_pos(i1 - 1, c[i1 - 1], "end")
    cols = ["entry_time", "exit_time", "dir", "lots", "entry", "exit", "reason",
            "pnl_price", "swap", "pnl", "r", "balance"]
    return pd.DataFrame(trades, columns=cols), pd.DataFrame(equity, columns=["time", "equity", "in_pos"])


def st(d, start, end, **kw):
    tr, eq = simulate(d, BASE, start, end, **kw)
    s = swing.stats(tr, eq, BASE.initial_balance)
    e = eq.set_index("time").equity.resample("D").last().dropna()
    r = e.pct_change().dropna()
    s["sharpe"] = round(float(r.mean() / r.std() * np.sqrt(252)), 2)
    return s, tr, eq


def row(name, d, **kw):
    a, b, t = st(d, S0, S1, **kw)[0], st(d, S1, S2, **kw)[0], st(d, S0, S2, **kw)[0]
    return {"variante": name, "IS_PF": a.get("profit_factor"), "IS_ret": a.get("return_pct"),
            "OOS_PF": b.get("profit_factor"), "OOS_ret": b.get("return_pct"), "OOS_DD": b.get("max_dd_pct"),
            "trades": t.get("trades"), "PF": t.get("profit_factor"), "ret": t.get("return_pct"),
            "DD": t.get("max_dd_pct"), "sharpe": t.get("sharpe"), "R_moy": t.get("avg_r")}


# ------------------------------------------------------------------ études
def main():
    pd.set_option("display.width", 220)
    df = swing.load("H4")
    d = patterns(df)
    in_period = (d.time >= S0).to_numpy()

    # 0) contrôle : le moteur reproduit swing.simulate
    ref_tr, _ = swing.simulate(df, BASE, S0, S2)
    my_tr = st(d, S0, S2)[1]
    print(f"Contrôle moteur : swing {len(ref_tr)} trades / {ref_tr.balance.iloc[-1]:.0f} $ | "
          f"copie {len(my_tr)} trades / {my_tr.balance.iloc[-1]:.0f} $")

    # 1) étude d'événement : rendement des 6/12/24 bougies suivantes (en ATR), pendant les positions
    print("\n== 1) Après un signal de retournement, le prix baisse-t-il ? (bougies où l'EA est en position) ==")
    held = np.zeros(len(d), bool)
    tidx = d.time.to_numpy()
    for _, tr in my_tr.iterrows():
        a = np.searchsorted(tidx, np.datetime64(tr.entry_time))
        b = np.searchsorted(tidx, np.datetime64(tr.exit_time))
        held[a:b] = True
    rows = []
    for k in REV:
        m = held & d[k].to_numpy()
        for hz in (6, 12, 24):
            fwd = ((d.close.shift(-hz) - d.close) / d.atr).to_numpy()
            ok = np.isfinite(fwd)
            x, y = fwd[m & ok], fwd[held & ~d[k].to_numpy() & ok]
            rows.append({"signal": k, "horizon": f"{hz} b. ({hz * 4 // 24} j)", "nb": int(m.sum()),
                         "après signal (ATR)": round(float(np.mean(x)), 2) if len(x) else None,
                         "sans signal (ATR)": round(float(np.mean(y)), 2),
                         "% baisse après": f"{(x < 0).mean():.0%}" if len(x) else None,
                         "% baisse sans": f"{(y < 0).mean():.0%}"})
    ev = pd.DataFrame(rows)
    print(ev.to_string(index=False))
    # même test sur toutes les bougies en tendance (plus d'observations)
    print("\n-- Même mesure sur toutes les bougies en tendance haussière (clôture > EMA50 > EMA200), horizon 12 --")
    trend = d.ema_up.to_numpy() & in_period
    fwd = ((d.close.shift(-12) - d.close) / d.atr).to_numpy()
    for k in REV:
        m = trend & d[k].to_numpy() & np.isfinite(fwd)
        n_ = trend & ~d[k].to_numpy() & np.isfinite(fwd)
        diff = fwd[m].mean() - fwd[n_].mean()
        se = np.sqrt(fwd[m].var() / m.sum() + fwd[n_].var() / n_.sum())
        print(f"{k:9s} n={m.sum():4d}  après {fwd[m].mean():+.2f} ATR  sans {fwd[n_].mean():+.2f} ATR  "
              f"écart {diff:+.2f} (t={diff / se:+.2f})")

    # 2) sorties sur retournement
    print("\n== 2) Sorties sur retournement (risque 3 %, calibration 10/2021-2023, validation 2024-11/2026) ==")
    rows = [row("référence", d)]
    for k in REV:
        m = d[k].to_numpy()
        rows.append(row(f"{k} -> sortie", d, exit_mask=m))
        rows.append(row(f"{k} -> sortie si gain>=1R", d, exit_mask=m, min_r=1.0))
        rows.append(row(f"{k} -> stop resserré 2 ATR", d, exit_mask=m, exit_mode="tighten"))
    ex = pd.DataFrame(rows)
    print(ex.to_string(index=False))
    ex.to_csv(swing.OUT / "patterns_exits.csv", index=False)

    # 3) coïncidence continuation / entrées
    print("\n== 3) Les signaux de continuation coïncident-ils avec les entrées de l'EA ? ==")
    sig_bar = d.sig.to_numpy() == 1
    ent_idx = [np.searchsorted(tidx, np.datetime64(t)) - 1 for t in my_tr.entry_time]
    ent = np.zeros(len(d), bool)
    ent[ent_idx] = True
    rows = []
    for k in CONT:
        m = d[k].to_numpy()
        win = my_tr.r.to_numpy() > 0
        present = m[ent_idx]
        rows.append({"signal": k,
                     "% toutes bougies": f"{m[in_period].mean():.0%}",
                     "% cassures (signal EA)": f"{m[sig_bar & in_period].mean():.0%}",
                     "% entrées réelles": f"{present.mean():.0%}",
                     "entrées avec": int(present.sum()),
                     "R moyen avec": round(float(my_tr.r[present].mean()), 2) if present.any() else None,
                     "R moyen sans": round(float(my_tr.r[~present].mean()), 2) if (~present).any() else None,
                     "% gagnants avec": f"{win[present].mean():.0%}" if present.any() else None,
                     "% gagnants sans": f"{win[~present].mean():.0%}" if (~present).any() else None})
    co = pd.DataFrame(rows)
    print(co.to_string(index=False))

    # 4) prise en compte des continuations : filtre strict ou risque réduit sans signal
    print("\n== 4) Prise en compte de la continuation à l'entrée ==")
    rows = [row("référence", d)]
    for k in CONT:
        m = d[k].to_numpy()
        rows.append(row(f"{k} obligatoire", d, entry_ok=m))
        rows.append(row(f"{k} sinon risque 1,5 %", d, entry_ok=m, risk_absent=1.5))
    en = pd.DataFrame(rows)
    print(en.to_string(index=False))
    en.to_csv(swing.OUT / "patterns_entries.csv", index=False)

    # 5) contrôle aléatoire pour les meilleures variantes de calibration
    print("\n== 5) Contrôle : mêmes règles avec des signaux tirés au hasard (300 tirages) ==")
    best_ex = ex.iloc[1:].sort_values("IS_PF", ascending=False).iloc[0]
    best_en = en.iloc[1:].sort_values("IS_PF", ascending=False).iloc[0]
    rng = np.random.default_rng(3)
    for best, kind in ((best_ex, "sortie"), (best_en, "entrée")):
        name = best.variante
        k = name.split(" ")[0]
        freq = d[k].to_numpy()[in_period].mean()
        kw = {}
        if kind == "sortie":
            kw = {"exit_mode": "tighten"} if "resserré" in name else ({"min_r": 1.0} if "1R" in name else {})
        else:
            kw = {"risk_absent": 1.5} if "1,5" in name else {}
        pfs = []
        for _ in range(300):
            m = rng.random(len(d)) < freq
            if kind == "entrée":
                # garder la même proportion d'entrées retenues que le vrai signal
                p_keep = d[k].to_numpy()[sig_bar & in_period].mean()
                m = rng.random(len(d)) < p_keep
                s = st(d, S1, S2, entry_ok=m, **kw)[0]
            else:
                s = st(d, S1, S2, exit_mask=m, **kw)[0]
            if s.get("profit_factor"):
                pfs.append(s["profit_factor"])
        pfs = np.array(pfs)
        print(f"Meilleure {kind} en calibration : « {name} » -> validation PF {best.OOS_PF} "
              f"(référence {ex.iloc[0].OOS_PF}). Hasard : PF médian {np.median(pfs):.2f}, "
              f"P(hasard >= {best.OOS_PF}) = {(pfs >= best.OOS_PF).mean():.0%}")


if __name__ == "__main__":
    main()
