"""Exploration : le volume améliore-t-il les entrées de GoldTrendH4, et surtout les ventes ?

Copie d'étude : ne modifie ni swing.py ni GoldTrendH4.mq5. Risque 3 %, lots fractionnaires, 10 000 $.
Volume = tick volume Exness en *volume relatif* (bougie / moyenne des 30 bougies précédentes à la même heure),
voir swing_vol.py. Calibration 10/2021-2023, validation 2024-11/2026.

Usage : python swing_vol_short.py
"""
from __future__ import annotations

from dataclasses import replace

import numpy as np
import pandas as pd

import swing
import swing_vol as sv  # branche le filtre de volume sur swing.prepare

S0, S1, S2 = sv.S0, sv.S1, sv.S2
LONG = replace(sv.BASE, risk_pct=3.0, initial_balance=10000.0)
BOTH = replace(LONG, direction="both")

VOL = {
    "aucun": lambda d: pd.Series(True, index=d.index),
    "rvol>=1.0": lambda d: d.rvol >= 1.0,
    "rvol>=1.5": lambda d: d.rvol >= 1.5,
    "rvol>=2.0": lambda d: d.rvol >= 2.0,
    "rvol<=1.0": lambda d: d.rvol <= 1.0,
    "rvol5>=1.0": lambda d: d.rvol5 >= 1.0,
    "rvol5>=1.2": lambda d: d.rvol5 >= 1.2,
    "vtrend>=1.0": lambda d: d.vtrend >= 1.0,
    "vtrend>=1.1": lambda d: d.vtrend >= 1.1,
}


def stats3(flt, p):
    out = {}
    for lab, a, b in (("IS", S0, S1), ("OOS", S1, S2), ("TOT", S0, S2)):
        tr, eq, s = sv.run(flt, a, b, p)
        out[lab] = s
    return out


def fmt(name, o):
    g = lambda lab, k: o[lab].get(k)
    return {"variante": name, "IS_n": g("IS", "trades"), "IS_PF": g("IS", "profit_factor"), "IS_ret": g("IS", "return_pct"),
            "OOS_n": g("OOS", "trades"), "OOS_PF": g("OOS", "profit_factor"), "OOS_ret": g("OOS", "return_pct"),
            "n": g("TOT", "trades"), "PF": g("TOT", "profit_factor"), "ret": g("TOT", "return_pct"),
            "DD": g("TOT", "max_dd_pct"), "t": g("TOT", "t_stat")}


def event_study():
    print("== 1) Après une cassure du canal 55, le volume annonce-t-il la suite ? (toutes les cassures 10/2021-11/2026) ==")
    df = swing.load("H4")
    d = sv.add_volume(swing.prepare.__wrapped__(df, BOTH) if hasattr(swing.prepare, "__wrapped__")
                      else sv._ORIG_PREPARE(df, BOTH))
    d = d[d.time >= S0].reset_index(drop=True)
    rows = []
    for side, lab in ((1, "haussière"), (-1, "baissière")):
        m = d.raw == side
        # première cassure d'une série seulement (évite de compter 10 fois la même vague)
        m = m & (d.raw.shift() != side)
        for hz in (12, 30, 60):
            fwd = side * (d.close.shift(-hz) - d.close) / d.atr
            x = pd.DataFrame({"rvol": d.rvol[m], "fwd": fwd[m]}).dropna()
            x["tiers"] = pd.qcut(x.rvol, 3, labels=["faible", "moyen", "fort"])
            g = x.groupby("tiers", observed=True).fwd
            hi, lo = x.fwd[x.tiers == "fort"], x.fwd[x.tiers == "faible"]
            tval = (hi.mean() - lo.mean()) / np.sqrt(hi.var() / len(hi) + lo.var() / len(lo))
            rho = x[["rvol", "fwd"]].corr(method="spearman").iloc[0, 1]
            rows.append({"cassure": lab, "horizon": f"{hz} b. ({hz * 4 // 24} j)", "nb": len(x),
                         "gain moyen faible vol (ATR)": round(g.mean()["faible"], 2),
                         "moyen": round(g.mean()["moyen"], 2),
                         "fort": round(g.mean()["fort"], 2),
                         "fort - faible (t)": f"{hi.mean() - lo.mean():+.2f} ({tval:+.1f})",
                         "corr. rang": round(rho, 2),
                         "% favorable": f"{(x.fwd > 0).mean():.0%}"})
    print(pd.DataFrame(rows).to_string(index=False))


def shorts():
    print("\n== 2) Ventes seules (canal N, stop k ATR), avec et sans filtre de volume ==")
    rows = []
    for n in (20, 55):
        for k in (2.0, 3.0, 4.0):
            p = replace(BOTH, n=n, k_init=k, k_trail=k)
            for name, vf in VOL.items():
                flt = (lambda vf: lambda d: (d.sig != 1) & vf(d))(vf)  # aucune entrée à l'achat
                rows.append({"canal": n, "k": k, **fmt(name, stats3(flt, p))})
                print(rows[-1], flush=True)
    res = pd.DataFrame(rows)
    res.to_csv(swing.OUT / "vol_shorts.csv", index=False)
    print("\n", res.to_string(index=False))
    ok_is = res[(res.IS_PF > 1) & (res.IS_n >= 10)]
    print(f"\nConfigs vendeuses rentables en calibration (>= 10 trades) : {len(ok_is)} / {len(res)} ; "
          f"dont rentables aussi en validation : {int((ok_is.OOS_PF > 1).sum())}")
    print(f"Sans filtre : {int(((res.variante == 'aucun') & (res.PF > 1)).sum())} / 6 rentables sur la période ; "
          f"avec un filtre : {int(((res.variante != 'aucun') & (res.PF > 1)).sum())} / {int((res.variante != 'aucun').sum())}")
    return res


def longs():
    print("\n== 3) Achats (EA actuel, risque 3 %) avec filtre de volume ==")
    rows = []
    for name, vf in VOL.items():
        rows.append(fmt(name, stats3(vf, LONG)))
    res = pd.DataFrame(rows)
    res.to_csv(swing.OUT / "vol_longs_risk3.csv", index=False)
    print(res.to_string(index=False))
    return res


def combined(short_res):
    print("\n== 4) Achats de l'EA + meilleure vente de calibration ==")
    cand = short_res[short_res.IS_n >= 10].sort_values("IS_PF", ascending=False).iloc[0]
    print(f"Meilleure vente en calibration : canal {cand.canal}, {cand.k} ATR, filtre {cand.variante} "
          f"(IS PF {cand.IS_PF}, OOS PF {cand.OOS_PF})")
    if cand.canal != 55 or cand.k != 4.0:
        print("(Canal ou stop différents de l'EA : un EA à deux jeux de réglages serait nécessaire ; "
              "test combiné avec les réglages de l'EA ci-dessous.)")
    vf = VOL[cand.variante]
    ref = stats3(lambda d: d.sig != -1, BOTH)
    comb = stats3(lambda d: (d.sig == 1) | ((d.sig == -1) & vf(d)), BOTH)
    allb = stats3(None, BOTH)
    print(pd.DataFrame([fmt("achats seuls (EA)", ref), fmt(f"achats + ventes {cand.variante}", comb),
                        fmt("achats + toutes ventes", allb)]).to_string(index=False))

    # contrôle : même proportion de ventes gardées au hasard
    df = swing.load("H4")
    d = sv.add_volume(sv._ORIG_PREPARE(df, BOTH))
    sel = d.sig == -1
    keep = float(vf(d)[sel & (d.time >= S0)].mean())
    rng = np.random.default_rng(11)
    pfs = []
    for _ in range(200):
        u = pd.Series(rng.random(len(d)))
        s = sv.run(lambda dd, u=u: (dd.sig == 1) | ((dd.sig == -1) & pd.Series(u.iloc[:len(dd)].to_numpy() < keep,
                                                                                 index=dd.index)), S1, S2, BOTH)[2]
        if s.get("profit_factor"):
            pfs.append(s["profit_factor"])
    pfs = np.array(pfs)
    oos = comb["OOS"].get("profit_factor")
    print(f"Contrôle validation : ventes gardées au hasard ({keep:.0%}) -> PF médian {np.median(pfs):.2f}, "
          f"P(hasard >= {oos}) = {(pfs >= oos).mean():.0%}")


if __name__ == "__main__":
    pd.set_option("display.width", 220)
    event_study()
    s = shorts()
    longs()
    combined(s)
