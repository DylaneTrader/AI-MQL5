"""Backtest de stratégies de tendance sur l'or en H4 / D1 (positions de plusieurs jours).

Familles :
- "donchian" : cassure du plus haut/bas des N bougies, stop suiveur Chandelier (plus haut depuis l'entrée - k x ATR).
- "ema"      : croisement EMA rapide / lente, sortie au croisement inverse, stop de protection k x ATR.

Hypothèses :
- Signal sur la bougie clôturée, entrée à l'ouverture de la suivante. Une seule position à la fois.
- Stop vérifié sur le plus bas/haut de chaque bougie ; gap au-delà du stop -> sortie à l'ouverture.
- Coûts : spread max(spread de la bougie, 200 pts) + 20 pts de slippage par exécution.
- Swap : achats -4,5 %/an du nominal par nuit (équivalent du swap actuel Exness de -474 pts à ~3 860 $),
  triple le mercredi, ventes 0 (swap court actuel = 0). Hypothèse prudente pour 2018-2022 (taux plus bas).
- Taille : risque fixe en % du capital sur la distance du stop initial (lots fractionnaires pour mesurer
  la stratégie ; voir `practical` pour la contrainte du lot minimum 0,01).

Usage : python swing.py grid   |   python swing.py run '<json params>'
"""
from __future__ import annotations

import itertools
import json
import sys
from dataclasses import asdict, dataclass, replace
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).parent
DATA, OUT = HERE / "data", HERE / "results"
PT, CONTRACT = 0.001, 100.0
SWAP_LONG_ANNUAL = 0.045
SWAP_SHORT_ANNUAL = 0.0

SPLITS = {  # (début calibration, début validation, fin)
    "H4": ("2021-10-01", "2024-01-01", None),
    "D1": ("2018-10-01", "2023-01-01", None),
}


@dataclass(frozen=True)
class SP:
    tf: str = "D1"
    family: str = "donchian"
    n: int = 20                 # donchian : canal ; ema : période rapide
    slow: int = 100             # ema : période lente
    k_init: float = 3.0         # stop initial = k_init x ATR
    k_trail: float = 3.0        # donchian : stop suiveur = plus haut depuis l'entrée - k_trail x ATR
    atr_period: int = 20
    direction: str = "both"     # "both" ou "long"
    risk_pct: float = 1.0
    min_spread_pts: int = 200
    slip_pts: int = 20
    initial_balance: float = 3000.0
    fractional: bool = True     # False : lots arrondis au 0,01 inférieur, min 0,01
    max_risk_min_lot: float = 0.0  # si lot < 0,01 : prendre 0,01 tant que le risque réel <= ce % (0 = ignorer le trade)


def load(tf: str) -> pd.DataFrame:
    return pd.read_parquet(DATA / f"XAUUSDm_{tf}.parquet").reset_index(drop=True)


def prepare(df: pd.DataFrame, p: SP):
    d = df.copy()
    prev = d.close.shift()
    tr = np.maximum(d.high - d.low, np.maximum((d.high - prev).abs(), (d.low - prev).abs()))
    d["atr"] = tr.rolling(p.atr_period).mean()
    if p.family == "donchian":
        d["hh"] = d.high.shift(1).rolling(p.n).max()
        d["ll"] = d.low.shift(1).rolling(p.n).min()
        long_ = d.close > d.hh
        short = d.close < d.ll
    else:
        f = d.close.ewm(span=p.n, adjust=False).mean()
        s = d.close.ewm(span=p.slow, adjust=False).mean()
        long_ = (f > s) & (f.shift() <= s.shift())
        short = (f < s) & (f.shift() >= s.shift())
    d["raw"] = np.where(long_, 1, np.where(short, -1, 0))      # sert aussi de signal de sortie
    d["sig"] = np.where(long_, 1, np.where(short & (p.direction != "long"), -1, 0))  # signal d'entrée
    return d


def nights_weight(t_in: pd.Timestamp, t_out: pd.Timestamp) -> int:
    """Nombre de nuits de swap (minuit serveur franchis, du lundi au vendredi soir, mercredi x3)."""
    days = pd.date_range(t_in.normalize() + pd.Timedelta(days=1), t_out.normalize(), freq="D")
    w = 0
    for dday in days:
        wd = (dday - pd.Timedelta(days=1)).weekday()   # jour dont la nuit est facturée
        if wd < 5:
            w += 3 if wd == 2 else 1
    return w


def simulate(df: pd.DataFrame, p: SP, start=None, end=None):
    d = prepare(df, p)
    t = d.time.to_numpy()
    o, h, l, c = (d[x].to_numpy() for x in ("open", "high", "low", "close"))
    sp = np.maximum(d.spread.to_numpy(), p.min_spread_pts) * PT
    atr, sig, raw = d.atr.to_numpy(), d.sig.to_numpy(), d.raw.to_numpy()
    slip = p.slip_pts * PT
    warm = max(p.n, p.slow if p.family == "ema" else 0, p.atr_period) + 5

    i0 = int(np.searchsorted(t, np.datetime64(start))) if start is not None else 0
    i1 = int(np.searchsorted(t, np.datetime64(end))) if end is not None else len(d)
    i0 = max(i0, warm)

    bal = p.initial_balance
    pos = None
    trades, equity = [], []

    def close_pos(i, px, reason):
        nonlocal bal, pos
        dirn, entry, lots, t_in, risk_d = pos["dir"], pos["entry"], pos["lots"], pos["t_in"], pos["risk_d"]
        pnl_px = (px - entry) * dirn * CONTRACT * lots
        nights = nights_weight(pd.Timestamp(t_in), pd.Timestamp(t[i]))
        rate = SWAP_LONG_ANNUAL if dirn == 1 else SWAP_SHORT_ANNUAL
        swap = -rate / 360 * entry * CONTRACT * lots * nights
        pnl = pnl_px + swap
        bal += pnl
        trades.append((pd.Timestamp(t_in), pd.Timestamp(t[i]), dirn, lots, entry, px, reason,
                       pnl_px, swap, pnl, pnl / (risk_d * CONTRACT * lots), bal))
        pos = None

    for i in range(i0, i1):
        # 1) exécution d'un signal de la bougie précédente (entrée / retournement) à l'ouverture
        if i > i0 and raw[i - 1] != 0:
            s = sig[i - 1]
            if pos is not None and pos["dir"] != raw[i - 1]:
                px = (o[i] - slip) if pos["dir"] == 1 else (o[i] + sp[i] + slip)
                close_pos(i, px, "reverse")
            if s != 0 and pos is None and np.isfinite(atr[i - 1]) and atr[i - 1] > 0:
                risk_d = p.k_init * atr[i - 1]
                lots = bal * p.risk_pct / 100 / (risk_d * CONTRACT)
                if not p.fractional:
                    lots = np.floor(lots * 100 + 1e-9) / 100
                    if lots < 0.01 and p.max_risk_min_lot > 0 and \
                            risk_d * CONTRACT * 0.01 <= bal * p.max_risk_min_lot / 100:
                        lots = 0.01
                if lots >= (0.0 if p.fractional else 0.01) and lots > 0:
                    entry = (o[i] + sp[i] + slip) if s == 1 else (o[i] - slip)
                    stop = entry - s * risk_d
                    pos = {"dir": s, "entry": entry, "lots": lots, "t_in": t[i], "stop": stop,
                           "risk_d": risk_d, "ext": h[i] if s == 1 else l[i]}
        # 2) stop pendant la bougie
        if pos is not None:
            if pos["dir"] == 1:
                if o[i] <= pos["stop"]:
                    close_pos(i, o[i] - slip, "stop")
                elif l[i] <= pos["stop"]:
                    close_pos(i, pos["stop"] - slip, "stop")
            else:
                ask_o, ask_h = o[i] + sp[i], h[i] + sp[i]
                if ask_o >= pos["stop"]:
                    close_pos(i, ask_o + slip, "stop")
                elif ask_h >= pos["stop"]:
                    close_pos(i, pos["stop"] + slip, "stop")
        # 3) mise à jour du stop suiveur à la clôture (famille donchian)
        if pos is not None and p.family == "donchian" and np.isfinite(atr[i]):
            if pos["dir"] == 1:
                pos["ext"] = max(pos["ext"], h[i])
                pos["stop"] = max(pos["stop"], pos["ext"] - p.k_trail * atr[i])
            else:
                pos["ext"] = min(pos["ext"], l[i])
                pos["stop"] = min(pos["stop"], pos["ext"] + p.k_trail * atr[i])
        # 4) valeur liquidative (mark-to-market) à la clôture
        open_pnl = 0.0
        if pos is not None:
            mark = c[i] if pos["dir"] == 1 else c[i] + sp[i]
            open_pnl = (mark - pos["entry"]) * pos["dir"] * CONTRACT * pos["lots"]
        equity.append((pd.Timestamp(t[i]), bal + open_pnl, pos is not None))

    if pos is not None:
        i = i1 - 1
        close_pos(i, (c[i] if pos["dir"] == 1 else c[i] + sp[i]), "end")
    cols = ["entry_time", "exit_time", "dir", "lots", "entry", "exit", "reason",
            "pnl_price", "swap", "pnl", "r", "balance"]
    return pd.DataFrame(trades, columns=cols), pd.DataFrame(equity, columns=["time", "equity", "in_pos"])


def stats(tr: pd.DataFrame, eq: pd.DataFrame, initial: float) -> dict:
    if tr.empty:
        return {"trades": 0}
    e = eq.equity.to_numpy()
    dd = (e - np.maximum.accumulate(e)) / np.maximum.accumulate(e)
    years = (eq.time.iloc[-1] - eq.time.iloc[0]).days / 365.25
    final = tr.balance.iloc[-1]
    gp, gl = tr.pnl[tr.pnl > 0].sum(), -tr.pnl[tr.pnl < 0].sum()

    def pf(x):
        a, b = x[x > 0].sum(), -x[x < 0].sum()
        return round(float(a / b), 3) if b > 0 else None

    r = tr.r.to_numpy()
    tstat = float(r.mean() / (r.std(ddof=1) / np.sqrt(len(r)))) if len(r) > 2 else 0.0
    return {
        "trades": int(len(tr)),
        "win_rate": round(float((tr.pnl > 0).mean() * 100), 1),
        "profit_factor": round(float(gp / gl), 3) if gl > 0 else None,
        "return_pct": round(float((final / initial - 1) * 100), 1),
        "cagr_pct": round(float(((final / initial) ** (1 / years) - 1) * 100), 1) if years > 0 and final > 0 else None,
        "max_dd_pct": round(float(-dd.min() * 100), 1),
        "avg_r": round(float(r.mean()), 3),
        "t_stat": round(tstat, 2),
        "pf_long": pf(tr.pnl[tr.dir == 1]),
        "pf_short": pf(tr.pnl[tr.dir == -1]),
        "n_long": int((tr.dir == 1).sum()),
        "n_short": int((tr.dir == -1).sum()),
        "swap_usd": round(float(tr.swap.sum()), 2),
        "exposure_pct": round(float(eq.in_pos.mean() * 100), 1),
    }


def gold_change(df, start, end):
    s = df[(df.time >= pd.Timestamp(start)) & ((df.time < pd.Timestamp(end)) if end else True)]
    return round(float((s.close.iloc[-1] / s.open.iloc[0] - 1) * 100), 1)


GRID = {
    "donchian": {"n": [20, 55], "k_init": [2.0, 3.0, 4.0], "direction": ["both", "long"]},
    "ema": {"n,slow": [(20, 100), (50, 200)], "k_init": [2.0, 3.0], "direction": ["both", "long"]},
}


def run_grid():
    rows = []
    for tf in ("H4", "D1"):
        df = load(tf)
        s0, s1, s2 = SPLITS[tf]
        print(f"[{tf}] or : calibration {gold_change(df, s0, s1)} % | validation {gold_change(df, s1, s2)} %", flush=True)
        for fam, grid in GRID.items():
            for combo in itertools.product(*grid.values()):
                kw = {}
                for k, v in zip(grid, combo):
                    if "," in k:
                        a, b = k.split(",")
                        kw[a], kw[b] = v
                    else:
                        kw[k] = v
                if fam == "donchian":
                    kw["k_trail"] = kw["k_init"]
                p = SP(tf=tf, family=fam, **kw)
                a = stats(*simulate(df, p, s0, s1), p.initial_balance)
                b = stats(*simulate(df, p, s1, s2), p.initial_balance)
                row = {"tf": tf, "family": fam, **kw}
                row.update({f"is_{k}": v for k, v in a.items()})
                row.update({f"oos_{k}": v for k, v in b.items()})
                rows.append(row)
                print(f"{tf} {fam} {kw} | IS PF={a.get('profit_factor')} ret={a.get('return_pct')}% n={a.get('trades')} "
                      f"| OOS PF={b.get('profit_factor')} ret={b.get('return_pct')}% DD={b.get('max_dd_pct')}% "
                      f"PFlong={b.get('pf_long')} PFshort={b.get('pf_short')}", flush=True)
    OUT.mkdir(exist_ok=True)
    pd.DataFrame(rows).to_csv(OUT / "grid_swing.csv", index=False)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "grid":
        run_grid()
    else:
        p = replace(SP(), **(json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}))
        df = load(p.tf)
        s0, s1, s2 = SPLITS[p.tf]
        for label, a, b in [("calibration", s0, s1), ("validation", s1, s2), ("total", s0, s2)]:
            tr, eq = simulate(df, p, a, b)
            print(label, json.dumps(stats(tr, eq, p.initial_balance)), "| or :", gold_change(df, a, b), "%")
