#!/usr/bin/env python3
"""
Machine learning et HMM pour prédire le mouvement intraday d'un symbole (l'or par défaut), comparés à la
chaîne de Markov de l'EA. Barres M1 en cache : fetch_rates.py.

Cible (méthode de la triple barrière) : à chaque clôture M15 entre 3h et 19h UTC, le prix touche-t-il
+K x ATR(14) avant -K x ATR(14), dans les H bougies suivantes et avant 20h45 ? À l'échéance sans contact,
c'est le signe du rendement qui compte. Un trade 1:1 sur ce signal gagne en moyenne 2p - 1 R moins le spread.

Prédicteurs comparés :
  - Markov (EA)  : chaîne d'ordre 2 sur les rendements discrétisés (Baisse / Neutre / Hausse), fenêtre 3000 ;
  - HMM          : modèle de Markov caché gaussien à 3 régimes sur les rendements et amplitudes H1,
                   probabilités filtrées (causales), rendement moyen prédit ;
  - Momentum 4 h : rendement des 16 dernières bougies ;
  - Logistique, Gradient boosting (avec et sans les régimes HMM) : ~40 variables de prix, volatilité,
    heure, session, liquidité de session, structure (swings) et chaîne de Markov.

Validation : walk-forward dans l'échantillon d'apprentissage (01/03/2022 -> 31/12/2024), 4 périodes de test
de 6 mois, apprentissage sur tout ce qui précède (embargo d'un jour). --final évalue une seule fois les
modèles retenus sur les périodes de validation (02/2021 -> 02/2022 et 2025 -> 2026).

--trades : méta-labeling des setups SMC d'un journal de l'EA (le setup va-t-il gagner ?).

Usage :
    python tools/research/ml_gold.py --data build/data/XAUUSDm_M1.parquet --out reports/ml_or
    python tools/research/ml_gold.py ... --trades build/runs/is_diag_notp_all/trades.csv
    python tools/research/ml_gold.py ... --final
"""

import argparse
import sys
import warnings
from pathlib import Path

import numpy as np
import pandas as pd
from hmmlearn.hmm import GaussianHMM
from numpy.lib.stride_tricks import sliding_window_view
from scipy.special import logsumexp
from scipy.stats import multivariate_normal
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.inspection import permutation_importance
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from parse_report import analyse_trades  # noqa: E402

warnings.filterwarnings("ignore", category=RuntimeWarning)

DAY_SHIFT = pd.Timedelta(hours=2)        # jour de trading = [J-1 22h ; J 22h)
START_MIN, END_MIN = 3 * 60, 19 * 60     # heure de clôture de la bougie de départ (UTC)
EOD_LAST_OPEN = 20 * 60 + 30             # dernière bougie M15 avant la fermeture forcée de 20h45
IS_START, IS_END = "2022-03-01", "2025-01-01"
FOLDS = [("2023-01-01", "2023-07-01"), ("2023-07-01", "2024-01-01"),
         ("2024-01-01", "2024-07-01"), ("2024-07-01", "2025-01-01")]
FINAL_TESTS = [("2021-02-01", "2022-03-01"), ("2025-01-01", "2026-10-10")]
EMBARGO = pd.Timedelta(days=1)


def point_of(symbol: str) -> float:
    return 0.001 if ("XAU" in symbol.upper() or "GOLD" in symbol.upper()) else 1e-5


# ---------------------------------------------------------------------------------------------------
# Données et variables
# ---------------------------------------------------------------------------------------------------
def load(path: Path):
    m1 = pd.read_parquet(path).set_index("time").sort_index()
    m15 = m1.resample("15min", label="left", closed="left").agg(
        {"open": "first", "high": "max", "low": "min", "close": "last", "spread": "mean"}).dropna(subset=["open"])
    return m1, m15


def swing_structure(h, l, c, L=3):
    """Structure comme dans l'EA : swings fractals (L bougies de chaque côté), cassure par clôture,
    BOS / CHoCH / MSS. Renvoie tendance, dernier événement signé (1 BOS, 2 CHoCH, 3 MSS) et ancienneté."""
    n = len(c)
    trend_out = np.zeros(n)
    event_out = np.zeros(n)
    since_out = np.zeros(n)
    hi_p, lo_p = np.nan, np.nan
    hi_b, lo_b = True, True
    trend, await_c, last_j, ev = 0, False, -10 ** 6, 0
    for j in range(n):
        if j >= 2 * L:
            k = j - L
            wh = h[k - L:k + L + 1]
            wl = l[k - L:k + L + 1]
            if h[k] >= wh.max() and (wh >= h[k]).sum() == 1:
                hi_p, hi_b = h[k], False
            if l[k] <= wl.min() and (wl <= l[k]).sum() == 1:
                lo_p, lo_b = l[k], False
        d = 0
        if not hi_b and c[j] > hi_p:
            hi_b, d = True, 1
        elif not lo_b and c[j] < lo_p:
            lo_b, d = True, -1
        if d:
            if trend == -d:
                label, trend, await_c = 2, d, True
            elif trend == d and await_c:
                label, await_c = 3, False
            else:
                label, trend, await_c = 1, d, False
            ev, last_j = label * d, j
        trend_out[j], event_out[j], since_out[j] = trend, ev, min(j - last_j, 200)
    return trend_out, event_out, since_out


def markov_features(r, window=3000, k_band=0.4, alpha=1.0):
    """P(Hausse | état) et P(Baisse | état) de la chaîne d'ordre 2 de l'EA, sur une fenêtre glissante."""
    mean_abs = pd.Series(np.abs(r)).rolling(window, min_periods=300).mean().to_numpy()
    band = k_band * mean_abs
    s = np.where(r > band, 2, np.where(r < -band, 0, 1))
    comp = 3 * np.r_[1, s[:-1]] + s                       # état composé (avant-dernière, dernière bougie)
    cat = np.r_[0, comp[:-1]] * 3 + s                     # transition (état composé précédent -> état)
    onehot = np.zeros((len(r), 27), dtype=np.int32)
    onehot[np.arange(len(r)), cat] = 1
    cum = np.cumsum(onehot, axis=0)
    cnt = cum - np.vstack([np.zeros((window, 27), dtype=np.int64), cum[:-window]])
    rows = np.arange(len(r))
    base = comp * 3
    n_dn, n_fl, n_up = (cnt[rows, base + j] for j in range(3))
    tot = n_dn + n_fl + n_up + 3 * alpha
    p_up = (n_up + alpha) / tot
    p_dn = (n_dn + alpha) / tot
    p_up[np.isnan(mean_abs)] = np.nan
    p_dn[np.isnan(mean_abs)] = np.nan
    return p_up, p_dn


def session_id(hours):
    return np.where((hours >= 22) | (hours < 7), 0, np.where(hours < 12, 1, 2))


def build_features(m15: pd.DataFrame, point: float) -> pd.DataFrame:
    t = m15.index
    o, h, l, c = (m15[k].to_numpy() for k in ("open", "high", "low", "close"))
    prev_c = np.r_[c[0], c[:-1]]
    tr = np.maximum(h - l, np.maximum(np.abs(h - prev_c), np.abs(l - prev_c)))
    atr = pd.Series(tr).rolling(14).mean().to_numpy()
    lc = np.log(c)
    ret = np.r_[0.0, np.diff(lc)]
    f = pd.DataFrame(index=t)
    f["atr"] = atr
    unit = atr / c                                        # 1 ATR en rendement
    for k in (1, 2, 4, 8, 16, 32, 96):
        f[f"r{k}"] = (lc - np.r_[np.full(k, np.nan), lc[:-k]]) / unit
    f["atr_bp"] = unit * 1e4
    f["atr_ratio"] = atr / pd.Series(tr).rolling(96 * 5).mean().to_numpy()
    rs = pd.Series(ret)
    f["vol_ratio"] = (rs.rolling(16).std() / rs.rolling(96).std()).to_numpy()
    for n in (16, 96):
        hh = pd.Series(h).rolling(n).max().to_numpy()
        ll = pd.Series(l).rolling(n).min().to_numpy()
        f[f"pos{n}"] = (c - ll) / np.where(hh > ll, hh - ll, np.nan)
    for span in (20, 50, 200):
        ema = pd.Series(c).ewm(span=span, adjust=False).mean().to_numpy()
        f[f"ema{span}"] = (c - ema) / atr
        if span == 20:
            f["ema20_slope"] = (ema - np.r_[np.full(4, np.nan), ema[:-4]]) / atr

    close_t = t + pd.Timedelta(minutes=15)
    hour = close_t.hour + close_t.minute / 60.0
    f["h_sin"] = np.sin(2 * np.pi * hour / 24)
    f["h_cos"] = np.cos(2 * np.pi * hour / 24)
    td = (t + DAY_SHIFT).normalize()
    f["dow"] = td.dayofweek
    sess = session_id(t.hour.to_numpy())
    f["session"] = sess

    # Relatif au jour et à la session
    tdi = pd.Series(td.asi8 // 86_400_000_000_000, index=t)
    g = pd.DataFrame({"td": tdi.to_numpy(), "o": o, "h": h, "l": l, "c": c})
    day_open = g.groupby("td")["o"].transform("first").to_numpy()
    day_hi = g.groupby("td")["h"].cummax().to_numpy()
    day_lo = g.groupby("td")["l"].cummin().to_numpy()
    f["r_day"] = (c - day_open) / atr
    f["pos_day"] = (c - day_lo) / np.where(day_hi > day_lo, day_hi - day_lo, np.nan)
    f["rng_day"] = (day_hi - day_lo) / atr
    skey = tdi.to_numpy() * 3 + sess
    g["s"] = skey
    sess_open = g.groupby("s")["o"].transform("first").to_numpy()
    sess_hi = g.groupby("s")["h"].cummax().to_numpy()
    sess_lo = g.groupby("s")["l"].cummin().to_numpy()
    f["r_sess"] = (c - sess_open) / atr
    # Session précédente : extrêmes, distance, prise
    ext = g.groupby("s").agg(hi=("h", "max"), lo=("l", "min"))
    prev = ext.shift(1)
    p_hi = prev["hi"].reindex(skey).to_numpy()
    p_lo = prev["lo"].reindex(skey).to_numpy()
    f["d_prev_sess_hi"] = (p_hi - c) / atr
    f["d_prev_sess_lo"] = (c - p_lo) / atr
    f["took_prev_hi"] = (sess_hi > p_hi).astype(float)
    f["took_prev_lo"] = (sess_lo < p_lo).astype(float)
    # Jour précédent
    dext = g.groupby("td").agg(hi=("h", "max"), lo=("l", "min"), cl=("c", "last")).shift(1)
    pdh = dext["hi"].reindex(tdi.to_numpy()).to_numpy()
    pdl = dext["lo"].reindex(tdi.to_numpy()).to_numpy()
    pdc = dext["cl"].reindex(tdi.to_numpy()).to_numpy()
    f["d_pdh"] = (pdh - c) / atr
    f["d_pdl"] = (c - pdl) / atr
    f["r_pdc"] = (c - pdc) / atr

    # Structure (swings) et chaîne de Markov de l'EA
    trend, event, since = swing_structure(h, l, c)
    f["trend"] = trend
    f["event"] = event
    f["since_break"] = since
    p_up, p_dn = markov_features(ret)
    f["mk_up"] = p_up
    f["mk_edge"] = p_up - p_dn
    f["spread_atr"] = m15["spread"].to_numpy() * point / atr
    return f


# ---------------------------------------------------------------------------------------------------
# Cible : triple barrière
# ---------------------------------------------------------------------------------------------------
def triple_barrier(m1: pd.DataFrame, m15: pd.DataFrame, atr: np.ndarray, k: float, horizon: int):
    t = m15.index
    hi, lo, cl = (m15[c].to_numpy() for c in ("high", "low", "close"))
    n = len(cl)
    td = ((t + DAY_SHIFT).normalize().asi8 // 86_400_000_000_000).astype(np.int64)
    minute = (t.hour * 60 + t.minute).to_numpy()
    pad = lambda a, v: np.r_[a[1:], np.full(horizon, v)]  # noqa: E731
    fh = sliding_window_view(pad(hi, np.nan), horizon)[:n]
    fl = sliding_window_view(pad(lo, np.nan), horizon)[:n]
    fc = sliding_window_view(pad(cl, np.nan), horizon)[:n]
    ftd = sliding_window_view(pad(td, -1), horizon)[:n]
    fmin = sliding_window_view(pad(minute, 10 ** 6), horizon)[:n]
    valid = np.cumprod((ftd == td[:, None]) & (fmin <= EOD_LAST_OPEN), axis=1).astype(bool)
    up, dn = cl + k * atr, cl - k * atr
    hit_up = (fh >= up[:, None]) & valid
    hit_dn = (fl <= dn[:, None]) & valid
    big = horizon + 5
    first_up = np.where(hit_up.any(1), hit_up.argmax(1), big)
    first_dn = np.where(hit_dn.any(1), hit_dn.argmax(1), big)
    n_valid = valid.sum(1)
    out = np.full(n, np.nan)
    exit_k = np.full(n, -1)
    win = first_up < first_dn
    loss = first_dn < first_up
    out[win], exit_k[win] = 1.0, first_up[win]
    out[loss], exit_k[loss] = -1.0, first_dn[loss]
    to = (first_up == big) & (first_dn == big) & (n_valid > 0)
    last = np.clip(n_valid - 1, 0, horizon - 1)
    out[to] = (fc[np.arange(n), last][to] - cl[to]) / (k * atr[to])
    exit_k[to] = last[to]
    # Les deux barrières dans la même bougie M15 : ordre lu dans les barres M1
    amb = np.nonzero((first_up == first_dn) & (first_up < big))[0]
    m1h, m1l, m1t = m1["high"].to_numpy(), m1["low"].to_numpy(), m1.index.asi8
    for i in amb:
        j = i + 1 + first_up[i]
        a = m1t.searchsorted(t[j].value)
        b = m1t.searchsorted((t[j] + pd.Timedelta(minutes=15)).value)
        res = -1.0
        for m in range(a, b):
            u, d = m1h[m] >= up[i], m1l[m] <= dn[i]
            if u and not d:
                res = 1.0
                break
            if d:
                break                                      # baisse d'abord, ou les deux dans la minute : prudence
        out[i], exit_k[i] = res, first_up[i]
    exit_idx = np.where(exit_k >= 0, np.arange(n) + 1 + exit_k, -1)
    return out, exit_idx


# ---------------------------------------------------------------------------------------------------
# HMM : régimes cachés, probabilités filtrées (causales)
# ---------------------------------------------------------------------------------------------------
def hmm_inputs(m1: pd.DataFrame) -> pd.DataFrame:
    h1 = m1.resample("1h", label="left", closed="left").agg(
        {"open": "first", "high": "max", "low": "min", "close": "last"}).dropna()
    x = pd.DataFrame({"r": np.log(h1.close / h1.open) * 1e4,
                      "lr": np.log(np.maximum((h1.high - h1.low) / h1.open * 1e4, 0.5))}, index=h1.index)
    return x


def fit_hmm(x: pd.DataFrame, train_end: pd.Timestamp, n_states=3, seed=0):
    tr = x.loc[IS_START:train_end - EMBARGO]
    mu, sd = tr.mean(), tr.std()
    z = ((x - mu) / sd).to_numpy()
    model = GaussianHMM(n_components=n_states, covariance_type="full", n_iter=300, tol=1e-4, random_state=seed)
    model.fit(((tr - mu) / sd).to_numpy())
    logb = np.column_stack([multivariate_normal(model.means_[s], model.covars_[s], allow_singular=True).logpdf(z)
                            for s in range(n_states)])
    log_a = np.log(model.transmat_ + 1e-300)
    alpha = np.empty_like(logb)
    a = np.log(model.startprob_ + 1e-300) + logb[0]
    alpha[0] = a - logsumexp(a)
    for i in range(1, len(z)):
        a = logsumexp(alpha[i - 1][:, None] + log_a, axis=0) + logb[i]
        alpha[i] = a - logsumexp(a)
    filt = np.exp(alpha)
    order = np.argsort(model.covars_[:, 1, 1])               # régimes classés par volatilité (amplitude)
    pred_r = (filt @ model.transmat_) @ model.means_[:, 0]   # rendement H1 suivant prédit (standardisé)
    out = pd.DataFrame(filt[:, order], index=x.index, columns=[f"hmm_p{k}" for k in range(n_states)])
    out["hmm_pred"] = pred_r
    info = pd.DataFrame({"rendement H1 moy. (pb)": model.means_[order, 0] * sd["r"] + mu["r"],
                         "amplitude H1 typique (pb)": np.exp(model.means_[order, 1] * sd["lr"] + mu["lr"]),
                         "persistance P(rester)": np.diag(model.transmat_)[order],
                         "part du temps (apprentissage)": filt[x.index < train_end][:, order].mean(0)},
                        index=[f"régime {k} ({'calme' if k == 0 else 'agité' if k == n_states - 1 else 'moyen'})"
                               for k in range(n_states)])
    info.index.name = "régime"
    return out, info


def hmm_to_m15(hmm_h1: pd.DataFrame, m15_index: pd.DatetimeIndex) -> pd.DataFrame:
    """Dernière bougie H1 terminée à la clôture de chaque bougie M15."""
    last_h1 = (m15_index + pd.Timedelta(minutes=15)).floor("1h") - pd.Timedelta(hours=1)
    return hmm_h1.reindex(last_h1).set_axis(m15_index)


# ---------------------------------------------------------------------------------------------------
# Évaluation
# ---------------------------------------------------------------------------------------------------
BASE_FEATURES = None   # rempli dans main()


def make_models():
    return {
        "Logistique": lambda: make_pipeline(StandardScaler(), LogisticRegression(C=0.05, max_iter=3000)),
        "Gradient boosting": lambda: HistGradientBoostingClassifier(
            learning_rate=0.04, max_iter=250, max_leaf_nodes=15, min_samples_leaf=400, l2_regularization=2.0,
            random_state=0),
    }


def auc_ci(y, s, days, n_boot=300, seed=0):
    """AUC et intervalle à 95 % par bootstrap de journées entières (les cibles se chevauchent dans un jour)."""
    m = np.isfinite(s) & np.isfinite(y)
    y, s, days = y[m], s[m], days[m]
    auc = roc_auc_score(y, s)
    rng = np.random.default_rng(seed)
    uniq = np.unique(days)
    pos = {d: np.nonzero(days == d)[0] for d in uniq}
    boots = []
    for _ in range(n_boot):
        pick = rng.choice(uniq, len(uniq))
        idx = np.concatenate([pos[d] for d in pick])
        if len(np.unique(y[idx])) == 2:
            boots.append(roc_auc_score(y[idx], s[idx]))
    lo, hi = np.percentile(boots, [2.5, 97.5])
    return auc, lo, hi


def simulate(score, lo_thr, hi_thr, outcome, exit_idx, cost):
    """Un trade à la fois : achat si score >= hi_thr, vente si score <= lo_thr ; résultat en R (barrières
    à 1 R), spread déduit."""
    res = []
    busy_until = -1
    idx = np.nonzero(np.isfinite(score) & np.isfinite(outcome) & (exit_idx >= 0))[0]
    for i in idx:
        if i <= busy_until:
            continue
        if score[i] >= hi_thr:
            res.append(outcome[i] - cost[i])
        elif score[i] <= lo_thr:
            res.append(-outcome[i] - cost[i])
        else:
            continue
        busy_until = exit_idx[i]
    return np.array(res)


def econ_row(name, r):
    if len(r) == 0:
        return {"modèle": name, "trades": 0}
    gains, losses = r[r > 0].sum(), -r[r < 0].sum()
    t = r.mean() / (r.std(ddof=1) / np.sqrt(len(r))) if len(r) > 2 else np.nan
    return {"modèle": name, "trades": len(r), "gagnants": (r > 0).mean(), "R moyen": r.mean(), "t": t,
            "PF": gains / losses if losses > 0 else np.nan}


def md_table(df: pd.DataFrame, fmt: dict = None) -> str:
    fmt = fmt or {}
    cols = list(df.columns)
    lines = ["| " + " | ".join([df.index.name or ""] + cols) + " |", "|---|" + "---:|" * len(cols)]
    for idx, row in df.iterrows():
        cells = []
        for c in cols:
            v = row[c]
            if isinstance(v, (float, np.floating)):
                cells.append(fmt.get(c, "{:.3f}").format(v) if np.isfinite(v) else "-")
            else:
                cells.append(str(v))
        lines.append(f"| {idx} | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def run_period(train_mask, test_mask, hmm_train_end, data, feats, hmm_x, models, keep_preds):
    """Entraîne sur train_mask (HMM : jusqu'à hmm_train_end), prédit test_mask ; scores par prédicteur."""
    hmm_h1, info = fit_hmm(hmm_x, pd.Timestamp(hmm_train_end))
    hmm_m15 = hmm_to_m15(hmm_h1, data.index)
    X_all = pd.concat([data[feats], hmm_m15], axis=1)
    y = data["y"].to_numpy()
    tr = train_mask & np.isfinite(y)
    scores = {"Markov (EA)": data["mk_edge"].to_numpy(), "HMM": hmm_m15["hmm_pred"].to_numpy(),
              "Momentum 4 h": data["r16"].to_numpy()}
    for mname, factory in models.items():
        for with_hmm in (True, False):
            cols = feats + (list(hmm_m15.columns) if with_hmm else [])
            label = mname + ("" if with_hmm else " sans HMM")
            if mname == "Logistique" and not with_hmm:
                continue
            model = factory()
            Xtr = X_all.loc[tr, cols]
            ok = Xtr.notna().all(1).to_numpy()
            model.fit(Xtr[ok].to_numpy(), y[tr][ok])
            Xte = X_all[cols]
            s = np.full(len(y), np.nan)
            rows = np.nonzero((test_mask | train_mask) & Xte.notna().all(1).to_numpy())[0]
            s[rows] = model.predict_proba(Xte.iloc[rows].to_numpy())[:, 1]
            scores[label] = s
            if keep_preds is not None and label == "Gradient boosting":
                keep_preds["model"], keep_preds["cols"] = model, cols
                keep_preds["X_test"] = X_all.loc[test_mask, cols]
                keep_preds["y_test"] = y[test_mask]
    return scores, info


def evaluate(periods, data, feats, hmm_x, out_md, title):
    models = make_models()
    y = data["y"].to_numpy()
    days = data["td"].to_numpy()
    pooled = {}
    fold_rows = []
    econ = {}
    imp = []
    hmm_info = None
    for (a, b) in periods:
        test = (data.index >= a) & (data.index < b) & data["eligible"].to_numpy()
        # Apprentissage : tout ce qui précède la période de test dans l'échantillon d'apprentissage (embargo d'un
        # jour) ; pour une période de validation, tout l'échantillon d'apprentissage
        train_end = min(pd.Timestamp(a), pd.Timestamp(IS_END)) if a >= IS_START else pd.Timestamp(IS_END)
        train = (data.index >= IS_START) & (data.index < train_end - EMBARGO) & data["eligible"].to_numpy()
        keep = {}
        scores, info = run_period(train, test, train_end, data, feats, hmm_x, models, keep)
        hmm_info = info
        row = {"période de test": f"{a[:7]} -> {b[:7]}", "points": int(test.sum())}
        for name, s in scores.items():
            m = test & np.isfinite(s) & np.isfinite(y)
            row[name] = roc_auc_score(y[m], s[m]) if m.sum() > 100 else np.nan
            pooled.setdefault(name, []).append(np.nonzero(m)[0])
            # Seuils fixés sur l'apprentissage : 10 % de scores les plus hauts / bas
            st = s[train & np.isfinite(s)]
            lo_thr, hi_thr = np.quantile(st, [0.1, 0.9])
            sc = np.where(test, s, np.nan)
            r = simulate(sc, lo_thr, hi_thr, data["outcome"].to_numpy(), data["exit_idx"].to_numpy(),
                         data["cost"].to_numpy())
            econ.setdefault(name, []).append(r)
            data.loc[test, f"s_{name}"] = s[test]
        fold_rows.append(row)
        if keep:
            ok = keep["X_test"].notna().all(1).to_numpy() & np.isfinite(keep["y_test"])
            pi = permutation_importance(keep["model"], keep["X_test"][ok].to_numpy(), keep["y_test"][ok],
                                        scoring="roc_auc", n_repeats=3, random_state=0)
            imp.append(pd.Series(pi.importances_mean, index=keep["cols"]))

    folds = pd.DataFrame(fold_rows).set_index("période de test")
    pooled_rows = []
    for name in scores:
        idx = np.concatenate(pooled[name])
        auc, lo, hi = auc_ci(y[idx], data[f"s_{name}"].to_numpy()[idx], days[idx])
        r = np.concatenate(econ[name])
        pooled_rows.append({"prédicteur": name, "AUC": auc, "IC 95 % bas": lo, "IC 95 % haut": hi,
                            **{k: v for k, v in econ_row(name, r).items() if k != "modèle"}})
    pooled_df = pd.DataFrame(pooled_rows).set_index("prédicteur")
    md = [f"## {title}", "", "### AUC par période de test (0,5 = hasard)", "", md_table(folds, {"points": "{:.0f}"}),
          "", "### Toutes périodes de test réunies", "",
          "AUC avec intervalle de confiance (bootstrap de journées). Test économique : un trade à la fois, "
          "achat quand le score est dans les 10 % les plus hauts de l'apprentissage, vente dans les 10 % les "
          "plus bas ; SL = TP = 1 ATR ou sortie à l'échéance, spread déduit, résultat en R.", "",
          md_table(pooled_df, {"trades": "{:.0f}", "gagnants": "{:.1%}", "R moyen": "{:+.3f}", "t": "{:+.2f}",
                               "PF": "{:.2f}"}), ""]
    if imp:
        mean_imp = pd.concat(imp, axis=1).mean(1).sort_values(ascending=False).head(12)
        tab = pd.DataFrame({"perte d'AUC si mélangée": mean_imp.values}, index=mean_imp.index)
        tab.index.name = "variable"
        md += ["### Variables les plus utiles au gradient boosting (importance par permutation)", "",
               md_table(tab, {"perte d'AUC si mélangée": "{:+.4f}"}), ""]
    if hmm_info is not None:
        md += ["### Régimes du HMM (dernier apprentissage)", "",
               md_table(hmm_info, {"rendement H1 moy. (pb)": "{:+.2f}", "amplitude H1 typique (pb)": "{:.1f}",
                                   "persistance P(rester)": "{:.3f}", "part du temps (apprentissage)": "{:.1%}"}),
               ""]
    out_md.extend(md)
    return pooled_df


# ---------------------------------------------------------------------------------------------------
# Méta-labeling des setups SMC
# ---------------------------------------------------------------------------------------------------
def meta_labeling(trades_csv: Path, data: pd.DataFrame, feats: list, out_md: list):
    trades = analyse_trades(trades_csv)["trades"]
    if not trades:
        return
    # Variables orientées dans le sens du trade : rendements, écarts aux moyennes, structure, Markov ;
    # positions dans un range centrées puis orientées ; distances aux extrêmes permutées pour une vente
    signed = [c for c in feats if c.startswith(("r", "ema", "trend", "event", "mk_edge")) and c != "rng_day"]
    centered = [c for c in feats if c.startswith("pos")]
    swaps = (("d_prev_sess_hi", "d_prev_sess_lo"), ("took_prev_hi", "took_prev_lo"), ("d_pdh", "d_pdl"))
    rows = []
    for t in trades:
        # Dernière bougie M15 close avant l'exécution
        bar = (pd.Timestamp(t["open"]).floor("15min") - pd.Timedelta(minutes=15))
        if bar not in data.index:
            continue
        side = 1.0 if t["side"] == "BUY" else -1.0
        x = data.loc[bar, feats].copy()
        x[signed] = x[signed] * side
        x[centered] = (x[centered] - 0.5) * side
        if side < 0:
            for a_col, b_col in swaps:
                x[a_col], x[b_col] = x[b_col], x[a_col]   # « au-dessus » = dans le sens du trade
        x["side"] = side
        x["score"] = t["score"] or 0
        for c in ("HTF", "POI", "LIQ", "OTE", "KZ"):
            x[f"c_{c}"] = float(c in t["conf"])
        x["c_DP"] = float("DISCOUNT" in t["conf"] or "PREMIUM" in t["conf"])
        x["ob"] = float(t["entry_type"] == "OB")
        x["sess_rr"] = t["sess_rr"] if t["sess_rr"] is not None else 0.0
        x["R"] = t["r"]
        x["time"] = t["open"]
        rows.append(x)
    df = pd.DataFrame(rows)
    df["y"] = (df["R"] > 0).astype(int)
    xcols = [c for c in df.columns if c not in ("R", "time", "y")]
    lines = ["## Méta-labeling des setups SMC", "",
             f"{len(df)} trades du journal {trades_csv.parent.name} ; cible : le trade finit-il gagnant ? "
             "Les variables de prix sont orientées dans le sens du trade. Apprentissage sur les trades antérieurs "
             "à chaque période de test.", ""]
    res = []
    for a, b in FOLDS:
        tr = df[df.time < pd.Timestamp(a) - EMBARGO]
        te = df[(df.time >= pd.Timestamp(a)) & (df.time < pd.Timestamp(b))]
        if len(tr) < 60 or len(te) < 15:
            continue
        for name, model in (("Logistique", make_pipeline(StandardScaler(), LogisticRegression(C=0.05, max_iter=3000))),
                            ("Gradient boosting", HistGradientBoostingClassifier(
                                learning_rate=0.05, max_iter=150, max_leaf_nodes=7, min_samples_leaf=25,
                                l2_regularization=2.0, random_state=0))):
            Xtr = tr[xcols].fillna(0).to_numpy()
            model.fit(Xtr, tr["y"].to_numpy())
            p_tr = model.predict_proba(Xtr)[:, 1]
            p = model.predict_proba(te[xcols].fillna(0).to_numpy())[:, 1]
            thr = np.median(p_tr)
            res.append(pd.DataFrame({"modèle": name, "p": p, "keep": p >= thr, "R": te["R"].to_numpy(),
                                     "y": te["y"].to_numpy()}))
    if not res:
        out_md.extend(lines + ["Pas assez de trades pour un walk-forward.", ""])
        return
    allr = pd.concat(res)
    tab_rows = []
    for name, g in allr.groupby("modèle"):
        auc = roc_auc_score(g.y, g.p) if g.y.nunique() == 2 else np.nan
        kept, dropped = g[g.keep], g[~g.keep]
        tab_rows.append({"modèle": name, "trades testés": len(g), "AUC": auc, "R moyen (tous)": g.R.mean(),
                         "gardés": len(kept), "R moyen gardés": kept.R.mean(), "R moyen écartés": dropped.R.mean()})
    tab = pd.DataFrame(tab_rows).set_index("modèle")
    lines += [md_table(tab, {"trades testés": "{:.0f}", "AUC": "{:.3f}", "R moyen (tous)": "{:+.3f}",
                             "gardés": "{:.0f}", "R moyen gardés": "{:+.3f}", "R moyen écartés": "{:+.3f}"}), ""]
    out_md.extend(lines)


# ---------------------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--out", type=Path, default=Path("reports/ml_or"))
    ap.add_argument("--k", type=float, default=1.0, help="barrières à +/- K x ATR")
    ap.add_argument("--horizon", type=int, default=16, help="échéance en bougies M15")
    ap.add_argument("--trades", type=Path, action="append", default=[], help="journal(s) de l'EA (méta-labeling)")
    ap.add_argument("--final", action="store_true", help="évaluation unique sur les périodes de validation")
    args = ap.parse_args()

    symbol = args.data.stem.split("_")[0]
    m1, m15 = load(args.data)
    feats_df = build_features(m15, point_of(symbol))
    outcome, exit_idx = triple_barrier(m1, m15, feats_df["atr"].to_numpy(), args.k, args.horizon)
    data = feats_df.copy()
    data["outcome"] = outcome
    data["exit_idx"] = exit_idx
    data["y"] = np.where(np.isfinite(outcome), (outcome > 0).astype(float), np.nan)
    data["cost"] = data["spread_atr"] / args.k
    close_t = data.index + pd.Timedelta(minutes=15)
    mins = close_t.hour * 60 + close_t.minute
    td = (data.index + DAY_SHIFT).normalize()
    data["td"] = td.asi8 // 86_400_000_000_000
    data["eligible"] = (mins >= START_MIN) & (mins <= END_MIN) & (td.dayofweek < 5) & np.isfinite(outcome) \
        & data["atr"].notna().to_numpy()
    feats = [c for c in feats_df.columns if c not in ("atr",)]
    hmm_x = hmm_inputs(m1)

    args.out.mkdir(parents=True, exist_ok=True)
    elig = data[data.eligible & (data.index >= IS_START) & (data.index < IS_END)]
    md = [f"# Machine learning et HMM : {symbol}", "",
          f"Cible : +/-{args.k:g} ATR(14) M15 en {args.horizon} bougies au plus (avant 20h45), départ à chaque "
          f"clôture M15 de 3h à 19h UTC. Échantillon d'apprentissage : {len(elig):,} points, hausse d'abord dans "
          f"{elig.y.mean():.1%} des cas ; échéance sans contact : {(elig.outcome.abs() < 1).mean():.1%}. "
          f"Spread moyen : {elig.cost.mean():.3f} R.", ""]
    evaluate(FOLDS, data, feats, hmm_x, md, "Walk-forward dans l'échantillon d'apprentissage (2023 -> 2024)")
    if args.final:
        evaluate(FINAL_TESTS, data, feats, hmm_x, md,
                 "Validation finale (02/2021 -> 02/2022 et 2025 -> 2026), apprentissage sur 03/2022 -> 12/2024")
    for tcsv in args.trades:
        meta_labeling(tcsv, data, feats, md)
    text = "\n".join(md) + "\n"
    name = "resultats_final.md" if args.final else "resultats.md"
    (args.out / name).write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
