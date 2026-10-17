#!/usr/bin/env python3
"""
Moteur de backtest de la stratégie « inertie des actions » (A. Messager, 2017) sur le CAC 40.

Règle : à chaque date de rebalancement t, on classe les titres selon leur performance entre t - tp et t
(jours de bourse). On achète les n meilleurs (poids égaux) et on vend à découvert le panier équipondéré de
tous les titres disponibles, pour le même montant. Les positions sont gardées tf jours puis renouvelées.
La phase Φ (jour de départ) n'a pas de sens économique : on fait tourner tf sous-portefeuilles décalés d'un
jour, chacun avec 1/tf du capital, ce qui revient à moyenner sur Φ comme dans le document.

Coûts (scénario « réaliste ») : 0,10 % par sens sur la jambe acheteuse à chaque changement de titre, 0,10 %
par sens sur le volume rééquilibré du panier vendeur, emprunt de titres à 0,50 % par an sur la jambe vendeuse.
"""

from dataclasses import dataclass
from pathlib import Path

import numpy as np
import pandas as pd

DATA = Path(__file__).parent / "data"


@dataclass
class Costs:
    long_side: float = 0.0     # coût par sens sur la jambe acheteuse
    short_side: float = 0.0    # coût par sens sur le volume rééquilibré du panier
    borrow: float = 0.0        # coût d'emprunt annuel sur la jambe vendeuse

    @staticmethod
    def realistic():
        return Costs(0.0010, 0.0010, 0.0050)


# Historiques inexploitables chez Yahoo : (titre, début, fin) de la partie conservée
VALID_RANGE = {
    "STLAP.PA": ("2021-01-19", None),     # avant la fusion PSA-FCA : séries PSA incohérentes
    "ATO.PA": (None, "2024-10-31"),       # restructuration de novembre 2024 : +8 500 % artificiel
    "VIV.PA": (None, "2024-12-06"),       # scission en quatre sociétés en décembre 2024
}


def load(universe: str) -> tuple[pd.DataFrame, pd.Series]:
    """Cours de clôture ajustés des divisions d'actions (rendement de prix, sans dividendes)."""
    from fetch_data import CURRENT, FORMER
    p = pd.read_parquet(DATA / "close_split.parquet")
    idx = pd.read_parquet(DATA / "index.parquet").iloc[:, 0]
    cols = list(CURRENT) + (list(FORMER) if universe == "élargi" else [])
    p = p[[c for c in cols if c in p.columns]].copy()
    for t, (a, b) in VALID_RANGE.items():
        if t in p.columns:
            if a:
                p.loc[p.index < pd.Timestamp(a), t] = np.nan
            if b:
                p.loc[p.index > pd.Timestamp(b), t] = np.nan
    p = p.loc[p.index.isin(idx.index)]              # jours de bourse de Paris
    # gel du cours après la dernière cotation (aucun titre n'est concerné ici, garde-fou)
    p = p.apply(lambda s: s.loc[: s.last_valid_index()].ffill().reindex(s.index))
    return p, idx.reindex(p.index).ffill()


class Engine:
    """Pré-calcule ce qui ne dépend que de tp (gagnants) ou de tf (rendements futurs)."""

    def __init__(self, prices: pd.DataFrame):
        self.prices = prices
        self.P = prices.to_numpy(float)
        self.dates = prices.index
        self.T, self.N = self.P.shape
        self._win, self._fwd = {}, {}

    def ranks(self, tp: int) -> np.ndarray:
        """Performance passée sur tp jours ; NaN si le titre n'existait pas à t - tp."""
        if not hasattr(self, "_ranks"):
            self._ranks = {}
        if tp not in self._ranks:
            M = np.full_like(self.P, np.nan)
            M[tp:] = self.P[tp:] / self.P[:-tp] - 1
            self._ranks[tp] = M
        return self._ranks[tp]

    def random_period_returns(self, tp: int, tf: int, rng) -> np.ndarray:
        """Placebo : un titre tiré au hasard parmi les disponibles au lieu du meilleur."""
        F = self.forward(tf)
        valid = ~np.isnan(self.ranks(tp)) & ~np.isnan(F)
        cnt = valid.sum(axis=1)
        basket = np.divide(np.where(valid, F, 0).sum(axis=1), cnt, out=np.full(self.T, np.nan), where=cnt > 0)
        u = rng.random((self.T, self.N))
        pick = np.argmax(np.where(valid, u, -1.0), axis=1)
        g = F[np.arange(self.T), pick] - basket
        return np.where(cnt > 1, g, np.nan)

    def winners(self, tp: int, n: int = 1) -> np.ndarray:
        key = (tp, n)
        if key not in self._win:
            M = self.ranks(tp)
            M = np.where(np.isnan(M), -np.inf, M)
            order = np.argsort(-M, axis=1)[:, :n]
            ok = np.isfinite(np.take_along_axis(M, order, axis=1)).all(axis=1)
            order[~ok] = -1
            self._win[key] = order
        return self._win[key]

    def forward(self, tf: int) -> np.ndarray:
        if tf not in self._fwd:
            F = np.full_like(self.P, np.nan)
            F[:-tf] = self.P[tf:] / self.P[:-tf] - 1
            self._fwd[tf] = F
        return self._fwd[tf]

    def period_returns(self, tp: int, tf: int, n: int = 1, costs: Costs = Costs()) -> np.ndarray:
        """g[t] : rendement long-short d'une position ouverte en t et fermée en t + tf, coûts déduits."""
        W, F = self.winners(tp, n), self.forward(tf)
        valid = ~np.isnan(self.ranks(tp)) & ~np.isnan(F)
        Fz = np.where(valid, F, 0.0)
        cnt = valid.sum(axis=1)
        basket = np.divide(Fz.sum(axis=1), cnt, out=np.full(self.T, np.nan), where=cnt > 0)
        ok = (W[:, 0] >= 0) & (cnt > n)
        rows = np.arange(self.T)[:, None]
        longr = np.where(ok, np.nanmean(np.where(W >= 0, F[rows, np.maximum(W, 0)], np.nan), axis=1), np.nan)
        g = longr - basket
        if costs.long_side or costs.short_side or costs.borrow:
            prev = np.roll(W[:, 0], tf)
            changed = (W[:, 0] != prev).astype(float) if n == 1 else 1.0
            # volume rééquilibré du panier : écart entre poids dérivés et poids égaux (demi-somme)
            drift = np.where(valid, (1 + Fz) / (1 + basket[:, None]), 0.0) / np.maximum(cnt, 1)[:, None]
            turnover = 0.5 * np.abs(drift - np.where(valid, 1.0 / np.maximum(cnt, 1)[:, None], 0.0)).sum(axis=1)
            g = g - 2 * costs.long_side * changed - 2 * costs.short_side * turnover - costs.borrow * tf / 252
        return np.where(ok, g, np.nan)

    def final_equity(self, g: np.ndarray, tf: int, start: int, end: int) -> float:
        """Capital final moyen des tf sous-portefeuilles (phases) entre les indices start et end."""
        finals = []
        for phi in range(tf):
            idx = np.arange(start + phi, end - tf + 1, tf)
            x = g[idx]
            x = x[~np.isnan(x)]
            finals.append(np.prod(1 + x) if len(x) else 1.0)
        # capital réparti en tf parts égales : capital final = moyenne des parts
        return float(np.mean(finals))

    def cagr_grid(self, tps, tfs, start, end, n=1, costs=Costs()):
        years = (self.dates[end - 1] - self.dates[start]).days / 365.25
        out = np.full((len(tps), len(tfs)), np.nan)
        for i, tp in enumerate(tps):
            for j, tf in enumerate(tfs):
                g = self.period_returns(tp, tf, n, costs)
                out[i, j] = self.final_equity(g, tf, start, end) ** (1 / years) - 1
        return out

    def daily_equity(self, tp: int, tf: int, start: int, end: int, n: int = 1, costs: Costs = Costs(),
                     pick=None) -> pd.Series:
        """Courbe quotidienne (valorisation au jour le jour) des tf sous-portefeuilles réunis.
        pick : fonction (t, valid) -> indices des titres achetés, pour les tests placebo."""
        W = self.winners(tp, n)
        M = self.ranks(tp)
        P = self.P
        total = np.zeros(end - start)
        g_cost = self.period_returns(tp, tf, n, costs) - self.period_returns(tp, tf, n, Costs())
        for phi in range(tf):
            eq = 1.0 / tf
            curve = np.full(end - start, np.nan)
            curve[: phi + 1] = eq
            for t in range(start + phi, end, tf):
                t2 = min(t + tf, end - 1)
                valid = ~np.isnan(M[t]) & ~np.isnan(P[t])
                if pick is not None:
                    w = pick(t, valid)
                else:
                    w = W[t][W[t] >= 0]
                if t2 <= t or len(w) == 0 or valid.sum() <= n:
                    curve[t - start: t2 - start + 1] = eq
                    continue
                seg = P[t: t2 + 1]
                longv = np.nanmean(seg[:, w] / P[t, w], axis=1)
                basketv = np.nanmean(seg[:, valid] / P[t, valid], axis=1)
                path = eq * (1 + longv - basketv)
                c = g_cost[t] if not np.isnan(g_cost[t]) else 0.0
                path[-1] += eq * c if t + tf <= end - 1 else 0.0
                curve[t - start: t2 - start + 1] = path
                eq = path[-1]
            total += pd.Series(curve).ffill().fillna(1.0 / tf).to_numpy()
        return pd.Series(total, index=self.dates[start:end])


def metrics(eq: pd.Series) -> dict:
    r = eq.pct_change().dropna()
    years = (eq.index[-1] - eq.index[0]).days / 365.25
    cagr = (eq.iloc[-1] / eq.iloc[0]) ** (1 / years) - 1
    vol = r.std() * np.sqrt(252)
    dd = (eq / eq.cummax() - 1).min()
    yearly = eq.resample("YE").last().pct_change()
    yearly.iloc[0] = eq.resample("YE").last().iloc[0] / eq.iloc[0] - 1
    return {"cagr": cagr, "vol": vol, "sharpe": (r.mean() * 252) / vol if vol > 0 else np.nan, "maxdd": dd,
            "final": eq.iloc[-1] / eq.iloc[0], "yearly": yearly, "pos_years": (yearly > 0).mean(),
            "calmar": cagr / -dd if dd < 0 else np.nan}


def date_index(dates: pd.DatetimeIndex, d: str) -> int:
    return int(dates.searchsorted(pd.Timestamp(d)))
