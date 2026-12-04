"""GoldTrendH4Regime appliqué TEL QUEL aux paires majeures et au DXY, à 0,1 lot fixe (Dukascopy H4, 2003 -> 2026).

Règles de l'EA, sans aucun réglage refait (tout est donc hors échantillon pour ces marchés) :
  - entrée à l'ouverture qui suit la clôture H4 au-dessus du plus haut (achat) / sous le plus bas (vente)
    des 55 bougies précédentes ;
  - stop initial et stop suiveur = 4 x ATR(20) H4 (le suiveur part du plus haut / plus bas depuis l'entrée) ;
  - une cassure inverse ferme la position ;
  - régime « momentum 12 mois » (clôture D1 > clôture d'il y a 252 séances, connu le lendemain) :
      règle de l'EA (B) : achats toujours, ventes seulement en régime baissier.
    Variante C (symétrique : achats en régime haussier, ventes en régime baissier), car sur une paire de
    devises « acheter » n'a pas de sens particulier (acheter EUR/USD = vendre le dollar).
Taille : 0,1 lot fixe (au lieu de 3 % de risque), demandé par l'utilisateur.
Frais : spread médian Exness actuel x 2 (spreads plus larges avant 2010) + 2 points de glissement par
exécution (10 pour le DXY). Swap : barème Exness actuel (points/lot/nuit, triple le mercredi) ;
variante sans swap, car les taux ont beaucoup changé depuis 2003.

Usage : python fx_trend.py
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).parent
DATA = HERE / "data" / "fx"
OUT = HERE / "results" / "fx_trend" / (sys.argv[1] if len(sys.argv) > 1 else "dukascopy")
OUT.mkdir(parents=True, exist_ok=True)

import sys
SOURCE = sys.argv[1] if len(sys.argv) > 1 else "dukascopy"
LOT = 0.1
CH, ATR_N, K = 55, 20, 4.0
# symbole : point, contrat, spread médian Exness (points), glissement (points), swap achat, swap vente (points)
MK = {
    "EURUSDm": (1e-5, 100_000, 8, 2, -5.5, 0.0),
    "GBPUSDm": (1e-5, 100_000, 10, 2, -1.6, -1.3),
    "USDJPYm": (1e-3, 100_000, 10, 2, 0.0, -13.9),
    "USDCHFm": (1e-5, 100_000, 12, 2, 0.0, -10.8),
    "AUDUSDm": (1e-5, 100_000, 11, 2, 0.0, -2.1),
    "USDCADm": (1e-5, 100_000, 15, 2, 0.0, -8.1),
    "NZDUSDm": (1e-5, 100_000, 14, 2, -3.8, 0.0),
    "DXYm":    (1e-3, 1_000, 42, 10, -4.2, -7.3),
}
BLOCKS = [("2003-2008", "2003-01-01", "2009-01-01"), ("2009-2013", "2009-01-01", "2014-01-01"),
          ("2014-2018", "2014-01-01", "2019-01-01"), ("2019-2026", "2019-01-01", "2026-12-01")]


def usd_per_quote(sym: str, px: float) -> float:
    """Valeur en $ d'une unité de la devise de cotation."""
    return 1.0 / px if sym.startswith("USD") else 1.0


def regime(h4: pd.DataFrame) -> pd.Series:
    c = h4.set_index("time").close.resample("D").last().dropna()
    up = (c > c.shift(252)).where(c.shift(252).notna())
    up = up.astype(float).shift(1)
    return up.asfreq("D").ffill()


def simulate(sym: str, h4: pd.DataFrame, rule: str, swap_on: bool, spread_mult: float = 2.0):
    point, contract, spr, slip_pts, sw_l, sw_s = MK[sym]
    d = h4.copy()
    prev = d.close.shift()
    tr = np.maximum(d.high - d.low, np.maximum((d.high - prev).abs(), (d.low - prev).abs()))
    d["atr"] = tr.rolling(ATR_N).mean()
    hh = d.high.shift(1).rolling(CH).max()
    ll = d.low.shift(1).rolling(CH).min()
    raw = np.where(d.close > hh, 1, np.where(d.close < ll, -1, 0))
    up = regime(d).reindex(d.time.dt.normalize()).to_numpy()
    up_ok = up == 1.0
    dn_ok = up == 0.0
    if rule == "B":
        sig = np.where(raw == 1, 1, np.where((raw == -1) & dn_ok, -1, 0))
    else:
        sig = np.where((raw == 1) & up_ok, 1, np.where((raw == -1) & dn_ok, -1, 0))
    t = d.time.to_numpy()
    o, h, l, c, atr = (d[x].to_numpy() for x in ("open", "high", "low", "close", "atr"))
    sp, slip = spr * spread_mult * point, slip_pts * point
    units = LOT * contract

    trades, eq = [], []
    bal, pos = 0.0, None

    def nights(t_in, t_out):
        days = pd.date_range(pd.Timestamp(t_in).normalize() + pd.Timedelta(days=1),
                             pd.Timestamp(t_out).normalize(), freq="D")
        w = 0
        for dd in days:
            wd = (dd - pd.Timedelta(days=1)).weekday()
            if wd < 5:
                w += 3 if wd == 2 else 1
        return w

    def close(i, px, why):
        nonlocal bal, pos
        conv = usd_per_quote(sym, px)
        pnl_px = (px - pos["entry"]) * pos["dir"] * units * conv
        n = nights(pos["t"], t[i])
        swap = (sw_l if pos["dir"] == 1 else sw_s) * point * units * conv * n if swap_on else 0.0
        bal += pnl_px + swap
        trades.append((pd.Timestamp(pos["t"]), pd.Timestamp(t[i]), pos["dir"], pos["entry"], px, why,
                       pnl_px, swap, pnl_px + swap, pos["risk_usd"]))
        pos = None

    for i in range(CH + ATR_N + 5, len(d)):
        if raw[i - 1] != 0:
            if pos is not None and pos["dir"] != raw[i - 1]:
                close(i, (o[i] - slip) if pos["dir"] == 1 else (o[i] + sp + slip), "inverse")
            s = sig[i - 1]
            if s != 0 and pos is None and atr[i - 1] > 0:
                r = K * atr[i - 1]
                entry = (o[i] + sp + slip) if s == 1 else (o[i] - slip)
                pos = {"dir": s, "entry": entry, "t": t[i], "stop": entry - s * r, "ext": h[i] if s == 1 else l[i],
                       "risk_usd": r * units * usd_per_quote(sym, entry)}
        if pos is not None:
            if pos["dir"] == 1:
                if o[i] <= pos["stop"]:
                    close(i, o[i] - slip, "stop")
                elif l[i] <= pos["stop"]:
                    close(i, pos["stop"] - slip, "stop")
            else:
                if o[i] + sp >= pos["stop"]:
                    close(i, o[i] + sp + slip, "stop")
                elif h[i] + sp >= pos["stop"]:
                    close(i, pos["stop"] + slip, "stop")
        if pos is not None and np.isfinite(atr[i]):
            if pos["dir"] == 1:
                pos["ext"] = max(pos["ext"], h[i])
                pos["stop"] = max(pos["stop"], pos["ext"] - K * atr[i])
            else:
                pos["ext"] = min(pos["ext"], l[i])
                pos["stop"] = min(pos["stop"], pos["ext"] + K * atr[i])
        open_pnl = 0.0
        if pos is not None:
            mark = c[i] if pos["dir"] == 1 else c[i] + sp
            open_pnl = (mark - pos["entry"]) * pos["dir"] * units * usd_per_quote(sym, mark)
        eq.append((pd.Timestamp(t[i]), bal + open_pnl))
    if pos is not None:
        close(len(d) - 1, c[-1], "fin")
    tr_df = pd.DataFrame(trades, columns=["entree", "sortie", "sens", "prix_in", "prix_out", "raison",
                                          "pnl_prix", "swap", "pnl", "risque_usd"])
    e = pd.DataFrame(eq, columns=["time", "equity"]).set_index("time").equity.resample("D").last().ffill()
    return tr_df, e


def summary(tr: pd.DataFrame, e: pd.Series, a: str, z: str) -> dict:
    x = tr[(tr.entree >= a) & (tr.entree < z)]
    ee = e[(e.index >= a) & (e.index < z)]
    ee = ee - ee.iloc[0] if len(ee) else ee
    gains, pertes = x.pnl[x.pnl > 0].sum(), -x.pnl[x.pnl < 0].sum()
    years = max((pd.Timestamp(z) - pd.Timestamp(max(a, str(e.index[0].date())))).days / 365.25, 0.1)
    return {"trades": len(x), "net_$": round(x.pnl.sum()), "par_an_$": round(x.pnl.sum() / years),
            "PF": round(gains / pertes, 2) if pertes > 0 else np.nan,
            "t": round(x.pnl.mean() / x.pnl.std() * np.sqrt(len(x)), 2) if len(x) > 2 else np.nan,
            "reussite_%": round((x.pnl > 0).mean() * 100) if len(x) else np.nan,
            "pire_creux_$": round((ee - ee.cummax()).min()) if len(ee) else np.nan,
            "swap_$": round(x.swap.sum()), "risque_moy_$": round(x.risque_usd.mean()) if len(x) else np.nan}


def main():
    pd.set_option("display.width", 250)
    rows, curves = [], {}
    for rule in ("B", "C"):
        for swap_on in (True, False):
            for sym in MK:
                h4 = pd.read_parquet(DATA / f"{sym}_{SOURCE}_H4.parquet")
                tr, e = simulate(sym, h4, rule, swap_on)
                curves[(rule, swap_on, sym)] = e
                if rule == "B" and swap_on:
                    tr.to_csv(OUT / f"trades_{sym.rstrip('m')}.csv", index=False)
                start = str(h4.time.min().date())
                for lab, a, z in [("tout", "2003-01-01", "2026-12-01"), *BLOCKS]:
                    if pd.Timestamp(z) <= h4.time.min() + pd.Timedelta(days=400):
                        continue
                    rows.append({"regle": rule, "swap": swap_on, "marche": sym.rstrip("m"), "periode": lab,
                                 "debut": start, **summary(tr, e, a, z)})
            # portefeuille : somme des 7 paires (sans DXY, qui n'est pas indépendant) puis avec
            for name, syms in [("7 paires", [s for s in MK if s != "DXYm"]), ("7 paires + DXY", list(MK))]:
                pe = pd.concat([curves[(rule, swap_on, s)] for s in syms], axis=1).ffill().fillna(0).sum(axis=1)
                yearly = pe.resample("YE").last().diff().fillna(pe.resample("YE").last().iloc[0])
                rows.append({"regle": rule, "swap": swap_on, "marche": name, "periode": "tout",
                             "net_$": round(pe.iloc[-1]), "par_an_$": round(pe.iloc[-1] / ((pe.index[-1] - pe.index[0]).days / 365.25)),
                             "pire_creux_$": round((pe - pe.cummax()).min()),
                             "annees_positives": f"{(yearly > 0).sum()}/{len(yearly)}"})
                if rule == "B" and swap_on:
                    pe.to_csv(OUT / f"portefeuille_{name.replace(' ', '_').replace('+', 'plus')}.csv")
    df = pd.DataFrame(rows)
    df.to_csv(OUT / "fx_trend.csv", index=False)
    for rule, swap_on in [("B", True), ("C", True), ("B", False), ("C", False)]:
        x = df[(df.regle == rule) & (df.swap == swap_on)]
        print(f"\n===== Règle {rule} ({'EA tel quel' if rule == 'B' else 'symétrique'}), swap {'actuel' if swap_on else 'nul'}, 0,1 lot =====")
        print(x[x.periode == "tout"].drop(columns=["regle", "swap", "periode"]).to_string(index=False))
        blk = x[x.periode != "tout"].pivot(index="marche", columns="periode", values="net_$")
        print("\nGain net par bloc ($) :")
        print(blk[[b[0] for b in BLOCKS if b[0] in blk.columns]].to_string())


if __name__ == "__main__":
    main()
