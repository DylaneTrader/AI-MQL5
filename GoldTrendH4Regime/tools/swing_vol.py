"""Exploration : le volume (tick volume Exness) apporte-t-il un avantage à GoldTrendH4 ?

Copie d'étude : ne modifie ni swing.py ni GoldTrendH4.mq5.

Le courtier ne fournit que le *tick volume* (nombre de variations de prix), pas le volume échangé.
Il triple entre 2021 et 2026 et dépend fortement de l'heure : on le mesure donc en *volume relatif*
= volume de la bougie / moyenne des N bougies précédentes de la même tranche horaire.

Usage :
  python swing_vol.py profile   # comportement du volume + volume des trades gagnants / perdants
  python swing_vol.py grid      # filtres de volume, calibration 10/2021-2023, validation 2024-11/2026
"""
from __future__ import annotations

import sys
from dataclasses import replace

import numpy as np
import pandas as pd

import swing

BASE = swing.SP(tf="H4", family="donchian", n=55, k_init=4.0, k_trail=4.0, direction="long")
S0, S1, S2 = swing.SPLITS["H4"]
RV_LOOKBACK = 30  # nb de bougies de la même tranche horaire (~30 jours de marché)


def add_volume(d: pd.DataFrame) -> pd.DataFrame:
    d = d.copy()
    v = d.tick_volume.astype(float)
    slot = d.time.dt.hour
    base = v.groupby(slot).transform(lambda s: s.shift(1).rolling(RV_LOOKBACK, min_periods=10).mean())
    d["rvol"] = v / base                                   # volume relatif de la bougie
    d["rvol5"] = d.rvol.rolling(5).mean()                  # volume relatif moyen des 5 dernières bougies
    d["vtrend"] = v.rolling(30).mean() / v.rolling(180).mean()  # ~1 semaine vs ~1 mois et demi
    return d


# ---------------------------------------------------------------- filtre branché sur swing.prepare
_ORIG_PREPARE = swing.prepare
FILTER = None  # fonction d -> masque booléen (True = entrée autorisée)


def _prepare_with_filter(df, p):
    d = _ORIG_PREPARE(df, p)
    d = add_volume(d)
    if FILTER is not None:
        ok = FILTER(d).fillna(False).to_numpy()
        d["sig"] = np.where(ok, d.sig, 0)
    return d


swing.prepare = _prepare_with_filter


def run(flt, start, end, p=BASE):
    global FILTER
    FILTER = flt
    df = swing.load("H4")
    tr, eq = swing.simulate(df, p, start, end)
    FILTER = None
    return tr, eq, swing.stats(tr, eq, p.initial_balance)


# ---------------------------------------------------------------- 1) profil
def profile():
    df = add_volume(swing.load("H4"))
    d = df[df.time >= "2021-07-16"].copy()
    d["absret_atr"] = (d.close - d.open).abs()
    print("== Tick volume médian par bougie H4, par année ==")
    print(d.groupby(d.time.dt.year).tick_volume.median().astype(int).to_string())
    print("\n== Médiane par tranche horaire (heure serveur GMT) ==")
    print(d.groupby(d.time.dt.hour).tick_volume.median().astype(int).to_string())
    rng = d.high - d.low
    rrng = rng / rng.groupby(d.time.dt.hour).transform(lambda s: s.shift(1).rolling(RV_LOOKBACK, min_periods=10).mean())
    ok = d.rvol.notna() & rrng.notna()
    print("\nCorrélation volume relatif / amplitude relative de la bougie :",
          round(float(np.corrcoef(d.rvol[ok], rrng[ok])[0, 1]), 2))

    tr, eq, st = run(None, S0, S2)
    print(f"\nRéférence : {st['trades']} trades, PF {st['profit_factor']}, {st['return_pct']} %")
    # volume de la bougie de signal = bougie qui précède l'entrée
    full = swing.prepare(swing.load("H4"), BASE)
    idx = full.set_index("time")
    sig_t = [full.time[full.time < t].iloc[-1] for t in tr.entry_time]
    tr["rvol"] = idx.loc[sig_t, "rvol"].to_numpy()
    tr["rvol5"] = idx.loc[sig_t, "rvol5"].to_numpy()
    tr["vtrend"] = idx.loc[sig_t, "vtrend"].to_numpy()
    tr["win"] = tr.pnl > 0
    print("\n== Volume au signal : gagnants vs perdants (médianes) ==")
    print(tr.groupby("win")[["rvol", "rvol5", "vtrend", "r"]].median().round(2).to_string())
    for col in ("rvol", "rvol5", "vtrend"):
        rho = tr[[col, "r"]].corr(method="spearman").iloc[0, 1]
        print(f"Corrélation de rang {col} / R du trade : {rho:+.2f}")
    tr["tercile"] = pd.qcut(tr.rvol, 3, labels=["faible", "moyen", "fort"])
    g = tr.groupby("tercile", observed=True).agg(trades=("r", "size"), r_moyen=("r", "mean"),
                                                  gagnants=("win", "mean"), pnl=("pnl", "sum"))
    print("\n== Résultat par tiers de volume relatif au signal ==")
    print(g.round(2).to_string())
    tr.to_csv(swing.OUT / "trades_trend_volume.csv", index=False)


# ---------------------------------------------------------------- 2) grille de filtres
FILTERS = {
    "aucun": None,
    **{f"rvol>={x}": (lambda x: lambda d: d.rvol >= x)(x) for x in (0.8, 1.0, 1.2, 1.5, 2.0)},
    **{f"rvol<={x}": (lambda x: lambda d: d.rvol <= x)(x) for x in (1.0, 1.5)},
    **{f"rvol5>={x}": (lambda x: lambda d: d.rvol5 >= x)(x) for x in (1.0, 1.2)},
    **{f"vtrend>={x}": (lambda x: lambda d: d.vtrend >= x)(x) for x in (1.0, 1.1)},
    **{f"vtrend<={x}": (lambda x: lambda d: d.vtrend <= x)(x) for x in (1.0,)},
}


def random_skip_test(n_kept_target: int, start, end, n_sims=300, seed=1):
    """Distribution du PF quand on retire des signaux AU HASARD jusqu'à garder ~n_kept_target trades."""
    rng = np.random.default_rng(seed)
    _, _, ref = run(None, start, end)
    keep_p = min(1.0, n_kept_target / max(ref["trades"], 1))
    pfs, rets = [], []
    for _ in range(n_sims):
        u = pd.Series(rng.random(20000))
        _, _, st = run(lambda d, u=u: pd.Series(u.iloc[:len(d)].to_numpy() < keep_p, index=d.index), start, end)
        if st.get("trades", 0) > 0 and st.get("profit_factor"):
            pfs.append(st["profit_factor"]); rets.append(st["return_pct"])
    return np.array(pfs), np.array(rets)


def grid():
    rows = []
    for name, flt in FILTERS.items():
        a = run(flt, S0, S1)[2]
        b = run(flt, S1, S2)[2]
        t = run(flt, S0, S2)[2]
        rows.append({"filtre": name,
                     "IS_trades": a.get("trades"), "IS_PF": a.get("profit_factor"), "IS_ret": a.get("return_pct"),
                     "OOS_trades": b.get("trades"), "OOS_PF": b.get("profit_factor"), "OOS_ret": b.get("return_pct"),
                     "OOS_DD": b.get("max_dd_pct"),
                     "TOT_PF": t.get("profit_factor"), "TOT_ret": t.get("return_pct"), "TOT_DD": t.get("max_dd_pct"),
                     "TOT_t": t.get("t_stat")})
        print(rows[-1], flush=True)
    res = pd.DataFrame(rows)
    res.to_csv(swing.OUT / "grid_trend_volume.csv", index=False)
    print("\n", res.to_string(index=False))

    cand = res[res.filtre != "aucun"].sort_values("IS_PF", ascending=False).iloc[0]
    print(f"\nMeilleur filtre en calibration : {cand.filtre} -> validation PF {cand.OOS_PF}, {cand.OOS_ret} %")
    pfs, rets = random_skip_test(int(cand.OOS_trades), S1, S2)
    print(f"Retrait aléatoire du même nombre de signaux (validation, {len(pfs)} tirages) : "
          f"PF médian {np.median(pfs):.2f}, P(PF >= {cand.OOS_PF}) = {(pfs >= cand.OOS_PF).mean():.0%}, "
          f"rendement médian {np.median(rets):.1f} %")


if __name__ == "__main__":
    {"profile": profile, "grid": grid}[sys.argv[1] if len(sys.argv) > 1 else "profile"]()
