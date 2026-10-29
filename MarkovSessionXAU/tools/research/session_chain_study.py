#!/usr/bin/env python3
"""
Étude : chaîne de Markov sur les états de session et probabilité d'aller chercher la liquidité (XAUUSD).

Sessions de l'EA (heure serveur Exness = UTC) : Asie 22h-7h, Londres 7h-12h, New York 12h-22h.

1. États de l'EA (4 par session) : ce que la session fait du haut et du bas de la précédente
   (I = dedans, H = haut seul, L = bas seul, B = les deux). Chaîne : P(état | état précédent, type de session).
2. Les 6 niveaux (2 par session) : hauts et bas des trois dernières sessions encore non pris à l'ouverture.
   Probabilité de prise, premier niveau pris, et chaîne à 6 états : identité du dernier niveau pris ->
   identité du premier niveau pris par la session suivante.
3. Modèle nul « même géométrie » : pour chaque session, les trajectoires réelles de toutes les autres sessions du
   même type, ramenées à son ouverture et à sa volatilité (portée moyenne des 20 sessions précédentes du même type).
   Les distances aux niveaux sont conservées ; seul le lien entre les niveaux et la trajectoire est rompu. Écart à ce
   modèle = effet propre de la liquidité ; z = écart / écart type (somme de Bernoulli indépendantes).
4. Prévision (hors échantillon glissant) : modèle de l'EA (750 sessions), fréquence de base, modèle nul limité au
   passé, logistique distance + état (apprentissage 2021-2023, test 2024-2026).
5. Intérêt pour le trading : aller chercher le niveau le plus proche, filtre de l'EA, retournement après la prise.

Usage :
    python tools/research/session_chain_study.py --data build/data/XAUUSDm_M1_20261028.parquet --out reports/etude_chaine_sessions
"""

import argparse
import json
from pathlib import Path

import matplotlib
import numpy as np
import pandas as pd
from scipy import stats

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ASIA_H, LONDON_H, NY_H = 22, 7, 12          # débuts de session (heure serveur = UTC), comme l'EA
TYPES = ["Asie", "Londres", "New York"]
STATES = ["I", "H", "L", "B"]               # codes de l'EA : SS_INSIDE 0, SS_HIGH 1, SS_LOW 2, SS_BOTH 3
STATE_LABEL = {"I": "dedans", "H": "haut seul", "L": "bas seul", "B": "les deux"}
VOL_WINDOW = 20                             # portée moyenne : 20 sessions précédentes du même type
EA_WINDOW = 750                             # fenêtre d'apprentissage de l'EA (InpSessionWindow)
SPLIT = pd.Timestamp("2024-01-01")          # apprentissage 2021-2023 / test 2024-2026
NAVY, RED, GREY, GREEN, ORANGE = "#1f4e79", "#c0392b", "#8c8c8c", "#2e7d32", "#e67e22"


# ---------------------------------------------------------------------------------------------------------------
# Sessions
# ---------------------------------------------------------------------------------------------------------------
def build_sessions(m1: pd.DataFrame):
    ts = m1["time"].values.astype("datetime64[s]").astype(np.int64)
    shifted = ts - ASIA_H * 3600
    day = shifted // 86400
    hs = (shifted % 86400) // 3600
    lon_off, ny_off = (LONDON_H - ASIA_H) % 24, (NY_H - ASIA_H) % 24
    typ = np.where(hs < lon_off, 0, np.where(hs < ny_off, 1, 2))
    key = day * 3 + typ
    cut = np.flatnonzero(np.diff(key)) + 1
    starts, ends = np.r_[0, cut], np.r_[cut, len(key)]
    hi, lo, op, cl = (m1[c].to_numpy(float) for c in ("high", "low", "open", "close"))
    times = m1["time"].to_numpy()
    rows = []
    for a, b in zip(starts, ends):
        ih = a + int(np.argmax(hi[a:b]))
        il = a + int(np.argmin(lo[a:b]))
        rows.append((key[a], typ[a], times[a], times[b - 1], op[a], cl[b - 1], hi[ih], lo[il], times[ih], times[il],
                     b - a, a, b))
    s = pd.DataFrame(rows, columns=["key", "typ", "start", "end", "open", "close", "high", "low", "t_high", "t_low",
                                    "nbars", "a", "b"])
    med = s.groupby("typ")["nbars"].transform("median")
    s["complete"] = s["nbars"] >= 0.6 * med
    s["range"] = s["high"] - s["low"]
    # Portée moyenne ex ante : 20 sessions complètes précédentes du même type
    s["scale"] = np.nan
    for t in range(3):
        idx = s.index[(s.typ == t) & s.complete]
        s.loc[idx, "scale"] = s.loc[idx, "range"].shift(1).rolling(VOL_WINDOW, min_periods=10).mean()
    s["scale"] = s.groupby("typ")["scale"].ffill()
    # Session précédente (toutes sessions confondues, comme l'EA)
    for c in ("key", "high", "low", "complete", "typ"):
        s["prev_" + c] = s[c].shift(1)
    s["gap"] = s["key"] - s["prev_key"]
    s["tookH"] = s["high"] > s["prev_high"]
    s["tookL"] = s["low"] < s["prev_low"]
    s["state"] = np.select([s.tookH & s.tookL, s.tookH, s.tookL], ["B", "H", "L"], "I")
    s["prev_state"] = s["state"].shift(1)
    s["dH"] = (s["prev_high"] - s["open"]) / s["scale"]
    s["dL"] = (s["open"] - s["prev_low"]) / s["scale"]
    s["ret"] = (s["close"] - s["open"]) / s["scale"]
    s["year"] = pd.to_datetime(s["start"]).dt.year
    s["usable"] = (s.complete & s.prev_complete.fillna(False).astype(bool) & s.scale.notna() & s.prev_state.notna()
                   & s.index.to_series().gt(1))
    return s, hi, lo


def paths(s: pd.DataFrame, hi, lo):
    """Excursions cumulées depuis l'ouverture, en portées moyennes : vers le haut et vers le bas (croissantes)."""
    up, dn = [], []
    for o, sc, a, b in zip(s.open.to_numpy(), s.scale.to_numpy(), s.a.to_numpy(), s.b.to_numpy()):
        if not np.isfinite(sc) or sc <= 0:
            up.append(None); dn.append(None)
            continue
        up.append(np.maximum.accumulate((hi[a:b] - o) / sc).astype(np.float64))
        dn.append(np.maximum.accumulate((o - lo[a:b]) / sc).astype(np.float64))
    return up, dn


def first_touch(arr, d):
    """Indice (minute) de la première bougie qui dépasse strictement d ; len(arr) si jamais."""
    return np.searchsorted(arr, d, side="right")


# ---------------------------------------------------------------------------------------------------------------
# Modèle nul « même géométrie »
# ---------------------------------------------------------------------------------------------------------------
def donors_of(s, t, past_only_before=None, max_n=None):
    m = (s.typ == t) & s.complete & s.scale.notna()
    idx = s.index[m]
    if past_only_before is not None:
        idx = idx[idx < past_only_before]
        if max_n:
            idx = idx[-max_n:]
    return idx


def null_state_probs(s, up, dn):
    """P_nul(H pris), P_nul(L pris), P_nul(les deux) pour chaque session utilisable, toutes autres sessions du
    même type comme trajectoires."""
    out = pd.DataFrame(index=s.index, columns=["pH", "pL", "pB"], dtype=float)
    for t in range(3):
        don = donors_of(s, t)
        U = np.array([up[i][-1] for i in don]); D = np.array([dn[i][-1] for i in don])
        tgt = s.index[s.usable & (s.typ == t)]
        dH, dL = s.loc[tgt, "dH"].to_numpy()[:, None], s.loc[tgt, "dL"].to_numpy()[:, None]
        hitH, hitL = U[None, :] > dH, D[None, :] > dL
        self_mask = (tgt.to_numpy()[:, None] == don.to_numpy()[None, :])
        w = (~self_mask).astype(float)
        n = w.sum(1)
        out.loc[tgt, "pH"] = (hitH * w).sum(1) / n
        out.loc[tgt, "pL"] = (hitL * w).sum(1) / n
        out.loc[tgt, "pB"] = (hitH & hitL).astype(float).__mul__(w).sum(1) / n
    out["pI"] = 1 - out.pH - out.pL + out.pB
    out["pHo"] = out.pH - out.pB
    out["pLo"] = out.pL - out.pB
    return out


def touch_matrices(s, up, dn, t, tgt, dist_up, dist_dn):
    """Pour chaque cible (lignes) et chaque donneur (colonnes) : minute de première prise des distances données
    (vers le haut et vers le bas), et longueur de la session du donneur."""
    don = donors_of(s, t)
    TU = np.empty((len(tgt), len(don)), dtype=np.int32)
    TD = np.empty((len(tgt), len(don)), dtype=np.int32)
    L = np.empty(len(don), dtype=np.int32)
    for j, i in enumerate(don):
        TU[:, j] = first_touch(up[i], dist_up)
        TD[:, j] = first_touch(dn[i], dist_dn)
        L[j] = len(up[i])
    self_mask = (np.asarray(tgt)[:, None] == don.to_numpy()[None, :])
    return TU, TD, L, self_mask, don


# ---------------------------------------------------------------------------------------------------------------
# Outils
# ---------------------------------------------------------------------------------------------------------------
def zscore(obs_bool, p_null):
    """Écart observé - nul pour une somme de Bernoulli indépendantes de probabilités p_null."""
    obs_bool, p_null = np.asarray(obs_bool, float), np.asarray(p_null, float)
    n = len(obs_bool)
    if n == 0:
        return np.nan, np.nan, np.nan, 0
    o, e = obs_bool.mean(), p_null.mean()
    var = (p_null * (1 - p_null)).sum() / n ** 2
    return o, e, (o - e) / np.sqrt(var) if var > 0 else np.nan, n


def wilson(k, n, z=1.96):
    if n == 0:
        return (np.nan, np.nan)
    p = k / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    h = z * np.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return (c - h, c + h)


def log_loss(y, p):
    p = np.clip(p, 1e-6, 1 - 1e-6)
    return float(-np.mean(y * np.log(p) + (1 - y) * np.log(1 - p)))


def auc(y, p):
    y = np.asarray(y, bool)
    if y.all() or (~y).all():
        return np.nan
    r = stats.rankdata(p)
    return float((r[y].sum() - y.sum() * (y.sum() + 1) / 2) / (y.sum() * (~y).sum()))


def pct(x):
    return None if x is None or not np.isfinite(x) else round(100 * float(x), 1)


# ---------------------------------------------------------------------------------------------------------------
# Analyses
# ---------------------------------------------------------------------------------------------------------------
def descriptive(s, res):
    u = s[s.usable]
    res["data"] = {"first": str(pd.to_datetime(s.start.min()).date()), "last": str(pd.to_datetime(s.end.max()).date()),
                   "sessions": int(len(s)), "usable": int(len(u)),
                   "by_type": {TYPES[t]: int((u.typ == t).sum()) for t in range(3)},
                   "incomplete": int((~s.complete).sum()), "weekend_transitions": int((u.gap > 1).sum())}
    rows = []
    for t in range(3):
        v = u[u.typ == t]
        rows.append({"type": TYPES[t], "n": int(len(v)),
                     "bars_median": int(s[(s.typ == t) & s.complete].nbars.median()),
                     "range_median": round(float(v.range.median()), 2),
                     "range_scale": round(float((v.range / v.scale).median()), 2),
                     "dH_median": round(float(v.dH.median()), 2), "dL_median": round(float(v.dL.median()), 2),
                     "gapped_open_pct": pct(((v.dH <= 0) | (v.dL <= 0)).mean())})
    res["sessions_table"] = rows
    yr = u.groupby("year").apply(lambda g: pd.Series({
        "n": len(g), "range_usd": g.range.median(),
        **{f"p_{st}": (g.state == st).mean() for st in STATES}}), include_groups=False)
    res["by_year"] = {int(y): {k: (round(float(v), 3) if k != "n" else int(v)) for k, v in r.items()} for y, r in yr.iterrows()}


def four_state(s, nul, res, figdir):
    u = s[s.usable].join(nul)
    out = {}
    for t in range(3):
        v = u[u.typ == t]
        marg = {}
        for st in STATES:
            col = {"I": "pI", "H": "pHo", "L": "pLo", "B": "pB"}[st]
            o, e, z, n = zscore(v.state == st, v[col])
            k = int((v.state == st).sum())
            marg[st] = {"obs": pct(o), "null": pct(e), "z": None if not np.isfinite(z) else round(float(z), 1),
                        "ci": [pct(x) for x in wilson(k, n)], "n": int(n)}
        oH, eH, zH, _ = zscore(v.tookH, v.pH)
        oL, eL, zL, _ = zscore(v.tookL, v.pL)
        trans = {}
        for ps in STATES:
            w = v[v.prev_state == ps]
            row = {"n": int(len(w))}
            for st in STATES:
                col = {"I": "pI", "H": "pHo", "L": "pLo", "B": "pB"}[st]
                o, e, z, n = zscore(w.state == st, w[col])
                row[st] = {"obs": pct(o), "null": pct(e), "z": None if not np.isfinite(z) else round(float(z), 1)}
            o, e, z, n = zscore(w.tookH, w.pH)
            row["takeH"] = {"obs": pct(o), "null": pct(e), "z": None if not np.isfinite(z) else round(float(z), 1)}
            o, e, z, n = zscore(w.tookL, w.pL)
            row["takeL"] = {"obs": pct(o), "null": pct(e), "z": None if not np.isfinite(z) else round(float(z), 1)}
            trans[ps] = row
        # Test d'indépendance classique (sans tenir compte de la géométrie)
        tab = pd.crosstab(v.prev_state, v.state).reindex(index=STATES, columns=STATES, fill_value=0)
        chi2, p, dof, _ = stats.chi2_contingency(tab)
        cramer = np.sqrt(chi2 / (tab.values.sum() * (min(tab.shape) - 1)))
        # Même question une fois la géométrie retirée : résidus (observé - nul) selon l'état précédent
        resid_H = (v.tookH.astype(float) - v.pH)
        resid_L = (v.tookL.astype(float) - v.pL)
        f_H = stats.f_oneway(*[resid_H[v.prev_state == ps] for ps in STATES if (v.prev_state == ps).sum() > 5])
        f_L = stats.f_oneway(*[resid_L[v.prev_state == ps] for ps in STATES if (v.prev_state == ps).sum() > 5])
        out[TYPES[t]] = {"n": int(len(v)), "marg": marg,
                         "takeH": {"obs": pct(oH), "null": pct(eH), "z": round(float(zH), 1)},
                         "takeL": {"obs": pct(oL), "null": pct(eL), "z": round(float(zL), 1)},
                         "trans": trans, "counts": tab.values.tolist(),
                         "chi2": round(float(chi2), 1), "chi2_p": float(p), "cramer_v": round(float(cramer), 3),
                         "resid_anova_H_p": float(f_H.pvalue), "resid_anova_L_p": float(f_L.pvalue)}
    res["four_state"] = out

    # Stabilité : 2021-2023 contre 2024-2026, probabilités de transition observées
    stab = {}
    for t in range(3):
        v = u[u.typ == t]
        a, b = v[v.start < SPLIT], v[v.start >= SPLIT]
        ma = pd.crosstab(a.prev_state, a.state, normalize="index").reindex(index=STATES, columns=STATES, fill_value=0)
        mb = pd.crosstab(b.prev_state, b.state, normalize="index").reindex(index=STATES, columns=STATES, fill_value=0)
        ea = (a.state.to_numpy()[:, None] == np.array(STATES)[None, :]).astype(float) - a[["pI", "pHo", "pLo", "pB"]].to_numpy()
        eb = (b.state.to_numpy()[:, None] == np.array(STATES)[None, :]).astype(float) - b[["pI", "pHo", "pLo", "pB"]].to_numpy()
        exa = pd.DataFrame(ea, columns=STATES).groupby(a.prev_state.to_numpy()).mean().reindex(STATES)
        exb = pd.DataFrame(eb, columns=STATES).groupby(b.prev_state.to_numpy()).mean().reindex(STATES)
        stab[TYPES[t]] = {"train": (100 * ma).round(1).values.tolist(), "test": (100 * mb).round(1).values.tolist(),
                          "max_abs_diff": round(float(100 * (ma - mb).abs().values.max()), 1),
                          "excess_train": (100 * exa).round(1).values.tolist(),
                          "excess_test": (100 * exb).round(1).values.tolist(),
                          "excess_sign_agree": int(np.sum(np.sign(exa.values) == np.sign(exb.values))),
                          "excess_corr": round(float(np.corrcoef(exa.values.ravel(), exb.values.ravel())[0, 1]), 2),
                          "n_train": int(len(a)), "n_test": int(len(b))}
    res["stability"] = stab

    # Par année : prise du haut, du bas, et des deux, observé contre nul
    yearly = {}
    for t in range(3):
        v = u[u.typ == t]
        rows = {}
        for y, w in v.groupby("year"):
            oh, eh, zh, n = zscore(w.tookH, w.pH)
            ol, el, zl, _ = zscore(w.tookL, w.pL)
            ob, eb, zb, _ = zscore(w.state == "B", w.pB)
            rows[int(y)] = {"n": int(n), "takeH": [pct(oh), pct(eh), round(float(zh), 1)],
                            "takeL": [pct(ol), pct(el), round(float(zl), 1)], "both": [pct(ob), pct(eb), round(float(zb), 1)],
                            "excess_any": round(float(100 * ((w.tookH | w.tookL).mean() - (w.pH + w.pL - w.pB).mean())), 1)}
        yearly[TYPES[t]] = rows
    res["yearly_vs_null"] = yearly
    fig, ax = plt.subplots(figsize=(9, 3.6))
    for t, c in zip(range(3), [NAVY, ORANGE, GREEN]):
        ys = sorted(yearly[TYPES[t]])
        ax.plot(ys, [yearly[TYPES[t]][y]["excess_any"] for y in ys], "o-", color=c, label=TYPES[t])
    ax.axhline(0, color="k", lw=0.8)
    ax.set_ylabel("observé - nul (points de %)")
    ax.set_title("Prise d'au moins un des deux niveaux de la session précédente : écart au modèle nul par année")
    ax.legend(fontsize=8)
    ax.grid(alpha=0.3)
    fig.tight_layout()
    fig.savefig(figdir / "fig_annees.png", dpi=150)
    plt.close(fig)

    # Figures : matrices observées, nulles et écarts
    fig, axes = plt.subplots(3, 3, figsize=(11, 10.5))
    for t in range(3):
        v = u[u.typ == t]
        obs = pd.crosstab(v.prev_state, v.state, normalize="index").reindex(index=STATES, columns=STATES, fill_value=0)
        nul_m = v.groupby("prev_state")[["pI", "pHo", "pLo", "pB"]].mean().reindex(STATES)
        nul_m.columns = STATES
        for k, (mat, title, cmap, vmin, vmax) in enumerate([
                (100 * obs, "observé", "Blues", 0, 70), (100 * nul_m, "modèle nul", "Blues", 0, 70),
                (100 * (obs - nul_m), "écart (points)", "RdBu", -12, 12)]):
            ax = axes[t, k]
            ax.imshow(mat.values, cmap=cmap, vmin=vmin, vmax=vmax)
            for i in range(4):
                for j in range(4):
                    ax.text(j, i, f"{mat.values[i, j]:.0f}" if k < 2 else f"{mat.values[i, j]:+.1f}", ha="center",
                            va="center", fontsize=9, color="black")
            ax.set_xticks(range(4), [STATE_LABEL[x] for x in STATES], fontsize=7)
            ax.set_yticks(range(4), [STATE_LABEL[x] for x in STATES], fontsize=7)
            ax.set_title(f"{TYPES[t]} : {title}", fontsize=9)
            if k == 0:
                ax.set_ylabel("état de la session précédente", fontsize=8)
            if t == 2:
                ax.set_xlabel("état de la session", fontsize=8)
    fig.tight_layout()
    fig.savefig(figdir / "fig_matrices_4etats.png", dpi=150)
    plt.close(fig)

    # Fréquences des états par type de session, observé contre nul
    fig, ax = plt.subplots(figsize=(9, 3.8))
    x = np.arange(4)
    for t in range(3):
        m = out[TYPES[t]]["marg"]
        ax.bar(x + t * 0.27 - 0.27, [m[st]["obs"] for st in STATES], 0.25, color=[NAVY, ORANGE, GREEN][t],
               label=f"{TYPES[t]} observé")
        ax.scatter(x + t * 0.27 - 0.27, [m[st]["null"] for st in STATES], color="black", marker="_", s=200, zorder=3,
                   label="modèle nul" if t == 0 else None)
    ax.set_xticks(x, [STATE_LABEL[st] for st in STATES])
    ax.set_ylabel("% des sessions")
    ax.set_title("États des sessions : observé (barres) et modèle nul de même géométrie (traits)")
    ax.legend(fontsize=8, ncol=4)
    ax.grid(axis="y", alpha=0.3)
    fig.tight_layout()
    fig.savefig(figdir / "fig_etats_frequences.png", dpi=150)
    plt.close(fig)


def distance_curves(s, nul, up, dn, res, figdir):
    """Probabilité de prendre le haut ou le bas de la session précédente selon la distance, observé contre nul
    et contre le mouvement brownien (formule de réflexion)."""
    u = s[s.usable].join(nul)
    bins = [-np.inf, 0, 0.1, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, np.inf]
    labels = ["déjà au-delà", "0-0,1", "0,1-0,25", "0,25-0,5", "0,5-0,75", "0,75-1", "1-1,5", "1,5-2", "2-3", "> 3"]
    out = {}
    fig, axes = plt.subplots(1, 3, figsize=(12, 3.8), sharey=True)
    for t in range(3):
        v = u[u.typ == t]
        d = pd.concat([pd.DataFrame({"d": v.dH, "took": v.tookH, "p": v.pH}),
                       pd.DataFrame({"d": v.dL, "took": v.tookL, "p": v.pL})])
        d["bin"] = pd.cut(d.d, bins, labels=labels)
        g = d.groupby("bin", observed=False).agg(n=("took", "size"), obs=("took", "mean"), null=("p", "mean"))
        # Brownien : sigma = écart type des excursions finales du type, en portées moyennes
        don = donors_of(s, t)
        ends = np.array([(s.close[i] - s.open[i]) / s.scale[i] for i in don])
        sig = ends.std()
        mids = np.array([np.nan, 0.05, 0.175, 0.375, 0.625, 0.875, 1.25, 1.75, 2.5, 3.5])
        g["brownian"] = np.where(np.isnan(mids), 1.0, 2 * (1 - stats.norm.cdf(mids / sig)))
        out[TYPES[t]] = {"bins": labels, "n": g.n.astype(int).tolist(), "obs": [pct(x) for x in g.obs],
                         "null": [pct(x) for x in g.null], "brownian": [pct(x) for x in g.brownian],
                         "sigma_close": round(float(sig), 2)}
        ax = axes[t]
        xs = np.arange(len(labels))
        ax.plot(xs, 100 * g.obs, "o-", color=NAVY, label="observé")
        ax.plot(xs, 100 * g.null, "s--", color=RED, label="modèle nul")
        ax.plot(xs, 100 * g.brownian, ":", color=GREY, label="brownien")
        ax.set_xticks(xs, labels, rotation=60, fontsize=7)
        ax.set_title(TYPES[t], fontsize=10)
        ax.grid(alpha=0.3)
        if t == 0:
            ax.set_ylabel("% de prise avant la fin de session")
            ax.legend(fontsize=8)
    fig.suptitle("Prise du haut ou du bas de la session précédente selon la distance à l'ouverture (en portées moyennes)",
                 fontsize=10)
    fig.tight_layout()
    fig.savefig(figdir / "fig_distance.png", dpi=150)
    plt.close(fig)
    res["distance"] = out


def timing_and_order(s, up, dn, res, figdir):
    """Moment de la prise et ordre (haut d'abord / bas d'abord), observé contre nul ; retournement après la prise."""
    u = s[s.usable]
    out, ret_out = {}, {}
    fig, axes = plt.subplots(1, 3, figsize=(12, 3.6))
    for t in range(3):
        v = u[u.typ == t]
        tgt = v.index.to_numpy()
        TU, TD, L, selfm, don = touch_matrices(s, up, dn, t, tgt, v.dH.to_numpy(), v.dL.to_numpy())
        w = ~selfm
        tH = np.array([first_touch(up[i], d) for i, d in zip(tgt, v.dH)])
        tL = np.array([first_touch(dn[i], d) for i, d in zip(tgt, v.dL)])
        nH = np.array([len(up[i]) for i in tgt])
        hitH, hitL = tH < nH, tL < nH
        HU, HD = TU < L[None, :], TD < L[None, :]
        # Ordre quand les deux sont pris
        both = hitH & hitL
        o_hfirst = (tH < tL)[both].mean()
        nb = (HU & HD & w)
        n_hfirst = ((TU < TD) & nb).sum(1) / np.maximum(nb.sum(1), 1)
        # Sachant le bas pris en premier : le haut est-il pris ensuite ? (« Judas swing » haussier)
        lfirst = hitL & (~hitH | (tL < tH))
        obs_rev_up = (hitH[lfirst]).mean() if lfirst.any() else np.nan
        cond = HD & (~HU | (TD < TU)) & w
        null_rev_up = ((HU & cond).sum(1) / np.maximum(cond.sum(1), 1))
        hfirst = hitH & (~hitL | (tH < tL))
        obs_rev_dn = (hitL[hfirst]).mean() if hfirst.any() else np.nan
        cond2 = HU & (~HD | (TU < TD)) & w
        null_rev_dn = ((HD & cond2).sum(1) / np.maximum(cond2.sum(1), 1))
        out[TYPES[t]] = {
            "both_n": int(both.sum()), "high_first_obs": pct(o_hfirst), "high_first_null": pct(n_hfirst[both].mean()),
            "low_first_then_high_obs": pct(obs_rev_up), "low_first_then_high_null": pct(null_rev_up[lfirst].mean()),
            "n_low_first": int(lfirst.sum()),
            "high_first_then_low_obs": pct(obs_rev_dn), "high_first_then_low_null": pct(null_rev_dn[hfirst].mean()),
            "n_high_first": int(hfirst.sum()),
            "median_minutes_high": int(np.median(tH[hitH & (tH > 0)])) if (hitH & (tH > 0)).any() else None,
            "median_minutes_low": int(np.median(tL[hitL & (tL > 0)])) if (hitL & (tL > 0)).any() else None,
            "taken_first_hour_pct": pct(((tH < 60) & hitH).sum() / max(hitH.sum(), 1)),
        }
        # z des probabilités conditionnelles (somme de Bernoulli)
        for key, obs_b, pn in (("z_low_then_high", hitH[lfirst], null_rev_up[lfirst]),
                               ("z_high_then_low", hitL[hfirst], null_rev_dn[hfirst])):
            o, e, z, n = zscore(obs_b, pn)
            out[TYPES[t]][key] = None if not np.isfinite(z) else round(float(z), 1)
        # Retour au prix après la prise (stop hunt ?) : (clôture - niveau) / portée, observé contre nul
        r_obs_L = (v.close.to_numpy() - v.prev_low.to_numpy()) / v.scale.to_numpy()
        r_obs_H = (v.prev_high.to_numpy() - v.close.to_numpy()) / v.scale.to_numpy()
        C = np.array([(s.close[i] - s.open[i]) / s.scale[i] for i in don])
        r_null_L = np.array([((C[None, :] + v.dL.to_numpy()[k]) * (HD[k] & w[k])).sum() / max((HD[k] & w[k]).sum(), 1)
                             for k in range(len(tgt))])
        r_null_H = np.array([((v.dH.to_numpy()[k] - C[None, :]) * (HU[k] & w[k])).sum() / max((HU[k] & w[k]).sum(), 1)
                             for k in range(len(tgt))])
        sel_L, sel_H = hitL & (v.dL.to_numpy() > 0), hitH & (v.dH.to_numpy() > 0)
        dL_ = r_obs_L[sel_L] - r_null_L[sel_L]
        dH_ = r_obs_H[sel_H] - r_null_H[sel_H]
        ret_out[TYPES[t]] = {
            "after_low_obs": round(float(r_obs_L[sel_L].mean()), 3), "after_low_null": round(float(r_null_L[sel_L].mean()), 3),
            "after_low_t": round(float(dL_.mean() / (dL_.std(ddof=1) / np.sqrt(len(dL_)))), 2), "n_low": int(sel_L.sum()),
            "after_high_obs": round(float(r_obs_H[sel_H].mean()), 3), "after_high_null": round(float(r_null_H[sel_H].mean()), 3),
            "after_high_t": round(float(dH_.mean() / (dH_.std(ddof=1) / np.sqrt(len(dH_)))), 2), "n_high": int(sel_H.sum()),
        }
        # Histogramme des minutes de prise (haut ou bas), observé contre nul
        ax = axes[t]
        mins_obs = np.r_[tH[hitH & (tH > 0)], tL[hitL & (tL > 0)]]
        mins_null = np.r_[TU[HU & w & (TU > 0)], TD[HD & w & (TD > 0)]]
        bins_m = np.arange(0, nH.max() + 30, 30)
        ax.hist(mins_obs, bins=bins_m, density=True, alpha=0.6, color=NAVY, label="observé")
        ax.hist(mins_null, bins=bins_m, density=True, histtype="step", color=RED, lw=1.5, label="modèle nul")
        ax.set_title(TYPES[t], fontsize=10)
        ax.set_xlabel("minutes après l'ouverture de la session", fontsize=8)
        if t == 0:
            ax.set_ylabel("densité (part des prises par minute)", fontsize=8)
            ax.legend(fontsize=8)
    fig.suptitle("Moment de la prise du haut ou du bas de la session précédente", fontsize=10)
    fig.tight_layout()
    fig.savefig(figdir / "fig_timing.png", dpi=150)
    plt.close(fig)
    res["order"] = out
    res["after_take"] = ret_out


def pools_six(s, up, dn, res, figdir):
    """Les 6 niveaux (haut et bas des 3 dernières sessions) non pris à l'ouverture : prise, premier pris,
    et chaîne à 6 états (dernier niveau pris -> premier niveau pris)."""
    keys = s.key.to_numpy()
    H, Lw, T = s.high.to_numpy(), s.low.to_numpy(), s.typ.to_numpy()
    recs = []   # une ligne par (session, niveau non pris)
    for g in s.index[s.usable & (s.index >= 3)]:
        if keys[g] - keys[g - 3] > 9:          # sessions manquantes (au-delà d'un week-end)
            continue
        if not (s.complete[g - 1] and s.complete[g - 2] and s.complete[g - 3]):
            continue
        for k in (1, 2, 3):
            j = g - k
            later_hi = H[j + 1:g].max() if k > 1 else -np.inf
            later_lo = Lw[j + 1:g].min() if k > 1 else np.inf
            if H[j] > later_hi:
                recs.append((g, T[g], j, T[j], k, "H", (H[j] - s.open[g]) / s.scale[g]))
            if Lw[j] < later_lo:
                recs.append((g, T[g], j, T[j], k, "L", (s.open[g] - Lw[j]) / s.scale[g]))
    P = pd.DataFrame(recs, columns=["g", "typ", "j", "pool_typ", "age", "side", "d"])
    P["ident"] = P.pool_typ.map(dict(enumerate(TYPES))) + " " + P.side.map({"H": "haut", "L": "bas"})
    # Observé : minute de prise de chaque niveau
    P["t_obs"] = [first_touch(up[g] if sd == "H" else dn[g], d) for g, sd, d in zip(P.g, P.side, P.d)]
    P["len"] = [len(up[g]) for g in P.g]
    P["taken"] = P.t_obs < P["len"]
    # Nul : probabilité de prise et distribution du premier niveau pris, par cible
    P["p_null"] = np.nan
    first_obs, first_null = {}, {}
    nearest_obs, nearest_null = [], []
    for t in range(3):
        tg = P[P.typ == t]
        if tg.empty:
            continue
        don = donors_of(s, t)
        U = [up[i] for i in don]; D = [dn[i] for i in don]
        Ld = np.array([len(x) for x in U])
        d_arr, side_up = tg.d.to_numpy(), (tg.side == "H").to_numpy()
        TT = np.empty((len(tg), len(don)), dtype=np.int32)
        for j in range(len(don)):
            TT[side_up, j] = first_touch(U[j], d_arr[side_up])
            TT[~side_up, j] = first_touch(D[j], d_arr[~side_up])
        selfm = tg.g.to_numpy()[:, None] == don.to_numpy()[None, :]
        hit = (TT < Ld[None, :]) & ~selfm
        P.loc[tg.index, "p_null"] = hit.sum(1) / (~selfm).sum(1)
        # Premier niveau pris dans chaque session cible : observé et nul
        for g, grp in tg.groupby("g"):
            rows = grp.index.to_numpy()
            pos = tg.index.get_indexer(rows)
            idents = grp.ident.to_numpy()
            dist = grp.d.to_numpy()
            near = int(np.argmin(np.abs(dist)))
            if grp.taken.any():
                tt = grp.t_obs.to_numpy()
                f = int(np.argmin(np.where(grp.taken, tt, 10 ** 9)))
                first_obs.setdefault(t, []).append(idents[f])
                nearest_obs.append((t, f == near, g))
            else:
                first_obs.setdefault(t, []).append("aucun")
                nearest_obs.append((t, None, g))
            sub = TT[pos][:, ~selfm[pos[0]]]
            subhit = sub < Ld[~selfm[pos[0]]][None, :]
            anyhit = subhit.any(0)
            fi = np.argmin(np.where(subhit, sub, 10 ** 9), axis=0)
            dist_counts = {}
            for ident in np.unique(idents):
                dist_counts[ident] = float(((idents[fi] == ident) & anyhit).mean())
            dist_counts["aucun"] = float((~anyhit).mean())
            first_null.setdefault(t, []).append(dist_counts)
            nearest_null.append((t, float(((fi == near) & anyhit).sum() / max(anyhit.sum(), 1)), g))
    # Taux de prise par identité de niveau et type de session courante
    take_tab = {}
    for t in range(3):
        v = P[P.typ == t]
        rows = {}
        for ident, w in v.groupby("ident"):
            o, e, z, n = zscore(w.taken, w.p_null)
            rows[ident] = {"n": int(n), "untaken_at_open_pct": None, "obs": pct(o), "null": pct(e),
                           "z": None if not np.isfinite(z) else round(float(z), 1), "d_median": round(float(w.d.median()), 2)}
        take_tab[TYPES[t]] = rows
    # Premier niveau pris : distribution observée contre nulle
    first_tab = {}
    for t in range(3):
        obs = pd.Series(first_obs.get(t, [])).value_counts(normalize=True)
        nul_df = pd.DataFrame(first_null.get(t, [])).fillna(0).mean()
        idents = sorted(set(obs.index) | set(nul_df.index), key=lambda x: (x == "aucun", x))
        first_tab[TYPES[t]] = {i: {"obs": pct(obs.get(i, 0.0)), "null": pct(nul_df.get(i, 0.0))} for i in idents}
    near_o = pd.DataFrame(nearest_obs, columns=["typ", "near", "g"]).dropna()
    near_n = pd.DataFrame(nearest_null, columns=["typ", "p", "g"])
    near_tab = {}
    for t in range(3):
        a = near_o[near_o.typ == t]
        b = near_n[(near_n.typ == t) & near_n.g.isin(a.g)]
        o, e, z, n = zscore(a.near.astype(float), b.p)
        near_tab[TYPES[t]] = {"obs": pct(o), "null": pct(e), "z": None if not np.isfinite(z) else round(float(z), 1),
                              "n": int(n)}
    res["pools"] = {"n_pools": int(len(P)), "n_sessions": int(P.g.nunique()),
                    "untaken_per_session": round(float(P.groupby("g").size().mean()), 2),
                    "take": take_tab, "first": first_tab, "nearest_first": near_tab}

    # Chaîne à 6 états : identité du dernier niveau pris avant la session -> premier niveau pris par la session
    last_ident = {}
    for g, grp in P[P.taken].groupby("g"):
        last_ident[g] = grp.loc[grp.t_obs.idxmax(), "ident"]
    first_ident = {g: i for t in range(3) for g, i in zip(P[P.typ == t].g.unique(), first_obs.get(t, []))}
    null_first = {g: dct for t in range(3) for g, dct in zip(P[P.typ == t].g.unique(), first_null.get(t, []))}
    chain_rows = []
    known = set(P.g)
    for g, fi in first_ident.items():
        if g - 1 not in known:
            continue                       # session précédente hors étude : dernier niveau pris inconnu
        prev = last_ident.get(g - 1, "aucun")
        chain_rows.append((s.typ[g], prev, fi, null_first[g]))
    C = pd.DataFrame(chain_rows, columns=["typ", "prev", "next", "nulld"])
    idents6 = [f"{TYPES[t]} {sd}" for t in range(3) for sd in ("haut", "bas")]
    chain = {}
    mats = {}
    for t in range(3):
        v = C[C.typ == t]
        rows = {}
        mo = pd.DataFrame(0.0, index=idents6 + ["aucun"], columns=idents6 + ["aucun"])
        mn = mo.copy()
        for prev, w in v.groupby("prev"):
            obs = w.next.value_counts(normalize=True)
            nul_d = pd.DataFrame(list(w.nulld)).fillna(0).mean()
            rows[prev] = {"n": int(len(w)), "obs": {k: pct(obs.get(k, 0)) for k in idents6 + ["aucun"]},
                          "null": {k: pct(nul_d.get(k, 0)) for k in idents6 + ["aucun"]}}
            for k in idents6 + ["aucun"]:
                mo.loc[prev, k] = 100 * obs.get(k, 0)
                mn.loc[prev, k] = 100 * nul_d.get(k, 0)
        # Le dernier niveau pris prédit-il le premier pris, au-delà de la géométrie ? Indicateur : même côté
        same_side = []
        for prev, nxt, nd in zip(v.prev, v.next, v.nulld):
            if prev == "aucun" or nxt == "aucun":
                continue
            side = prev.split()[-1]
            o = nxt.split()[-1] == side
            e = sum(p for k, p in nd.items() if k != "aucun" and k.split()[-1] == side) / max(1 - nd.get("aucun", 0), 1e-9)
            same_side.append((o, e))
        ss = np.array(same_side, dtype=float)
        o, e, z, n = zscore(ss[:, 0], ss[:, 1]) if len(ss) else (np.nan, np.nan, np.nan, 0)
        chain[TYPES[t]] = {"rows": rows, "same_side_obs": pct(o), "same_side_null": pct(e),
                           "same_side_z": None if not np.isfinite(z) else round(float(z), 1), "n": int(n)}
        mats[t] = (mo, mn, v.prev.value_counts())
    res["six_chain"] = chain

    fig, axes = plt.subplots(1, 3, figsize=(15, 5.2))
    for t in range(3):
        mo, mn, cnt = mats[t]
        keep_r = [r for r in mo.index if cnt.get(r, 0) >= 25]
        keep_c = [c for c in mo.columns if mo[c].max() > 0 or mn[c].max() > 0]
        diff = (mo - mn).loc[keep_r, keep_c]
        ax = axes[t]
        ax.imshow(diff.values, cmap="RdBu", vmin=-15, vmax=15)
        for i in range(diff.shape[0]):
            for j in range(diff.shape[1]):
                ax.text(j, i, f"{mo.loc[keep_r[i], keep_c[j]]:.0f}\n({diff.values[i, j]:+.0f})", ha="center",
                        va="center", fontsize=6.5)
        ax.set_xticks(range(len(keep_c)), keep_c, rotation=60, fontsize=7)
        ax.set_yticks(range(len(keep_r)), [f"{r} (n={cnt.get(r, 0)})" for r in keep_r], fontsize=7)
        ax.set_title(f"Session {TYPES[t]} : premier niveau pris", fontsize=9)
        if t == 0:
            ax.set_ylabel("dernier niveau pris avant la session", fontsize=8)
    fig.suptitle("Chaîne à 6 états : % observé (écart au modèle nul entre parenthèses ; bleu = plus que le hasard)",
                 fontsize=10)
    fig.tight_layout()
    fig.savefig(figdir / "fig_chaine_6etats.png", dpi=150)
    plt.close(fig)

    # Échelle : les niveaux d'un même côté sont emboîtés (un niveau plus ancien encore intact est au-delà des plus
    # récents). P(prendre le barreau n+1 | barreau n pris), observé contre nul (p_nul(n+1) / p_nul(n)).
    ladder = []
    for (g, side), grp in P[P.d > 0].groupby(["g", "side"]):
        grp = grp.sort_values("d")
        tk, pn = grp.taken.to_numpy(), grp.p_null.to_numpy()
        for n in range(len(grp) - 1):
            if tk[n]:
                ladder.append((s.typ[g], n + 1, tk[n + 1], min(pn[n + 1] / max(pn[n], 1e-9), 1.0)))
    Lg = pd.DataFrame(ladder, columns=["typ", "rung", "taken", "p"])
    lad = {}
    for t in range(3):
        for rung in (1, 2):
            w = Lg[(Lg.typ == t) & (Lg.rung == rung)]
            o, e, z, n = zscore(w.taken, w.p)
            lad[f"{TYPES[t]} {rung}->{rung + 1}"] = {"n": int(n), "obs": pct(o), "null": pct(e),
                                                     "z": None if not np.isfinite(z) else round(float(z), 1)}
    res["pools_ladder"] = lad
    first_is_prev = {TYPES[t]: pct(np.mean([i.startswith(TYPES[(t - 1) % 3]) for i in first_obs.get(t, [])
                                            if i != "aucun"])) for t in range(3)}
    res["pools_first_is_prev_session"] = first_is_prev

    # Taux de prise selon la distance, tous niveaux confondus
    bins = [-np.inf, 0, 0.25, 0.5, 1, 1.5, 2, 3, 5, np.inf]
    labels = ["déjà au-delà", "0-0,25", "0,25-0,5", "0,5-1", "1-1,5", "1,5-2", "2-3", "3-5", "> 5"]
    P["bin"] = pd.cut(P.d, bins, labels=labels)
    g = P.groupby("bin", observed=False).agg(n=("taken", "size"), obs=("taken", "mean"), null=("p_null", "mean"))
    res["pools"]["by_distance"] = {"bins": labels, "n": g.n.astype(int).tolist(), "obs": [pct(x) for x in g.obs],
                                   "null": [pct(x) for x in g.null]}
    return P


def prediction(s, up, dn, res, figdir):
    """Prévision de la prise du haut / du bas à l'ouverture : modèle de l'EA, fréquence de base, modèle nul limité
    au passé ; logistique distance + état (apprentissage 2021-2023, test 2024-2026)."""
    u = s[s.usable].copy()
    idx = u.index.to_numpy()
    # Modèle de l'EA : 750 dernières sessions (comptes par type courant et état précédent), lissage de Laplace
    pE_H, pE_L, pB_H, pB_L, pN_H, pN_L = (np.full(len(u), np.nan) for _ in range(6))
    st_codes = u.state.map({k: i for i, k in enumerate(STATES)}).to_numpy()
    pst_codes = u.prev_state.map({k: i for i, k in enumerate(STATES)}).to_numpy()
    typ = u.typ.to_numpy()
    tookH, tookL = u.tookH.to_numpy(), u.tookL.to_numpy()
    # Donneurs du passé pour le modèle nul ex ante
    don_all = {t: donors_of(s, t) for t in range(3)}
    Uend = {t: np.array([up[i][-1] for i in don_all[t]]) for t in range(3)}
    Dend = {t: np.array([dn[i][-1] for i in don_all[t]]) for t in range(3)}
    for k, g in enumerate(idx):
        lo_k = max(0, k - EA_WINDOW)
        win = slice(lo_k, k)
        m = (typ[win] == typ[k]) & (pst_codes[win] == pst_codes[k])
        c = np.bincount(st_codes[win][m], minlength=4)
        n = c.sum()
        pE_H[k] = (c[1] + c[3] + 1) / (n + 2)
        pE_L[k] = (c[2] + c[3] + 1) / (n + 2)
        mb = typ[win] == typ[k]
        pB_H[k] = (tookH[win][mb].sum() + 1) / (mb.sum() + 2)
        pB_L[k] = (tookL[win][mb].sum() + 1) / (mb.sum() + 2)
        dpast = don_all[typ[k]] < g
        if dpast.sum() >= 100:
            Ue, De = Uend[typ[k]][dpast][-500:], Dend[typ[k]][dpast][-500:]
            pN_H[k] = (Ue > u.dH.iloc[k]).mean()
            pN_L[k] = (De > u.dL.iloc[k]).mean()
    u["pE_H"], u["pE_L"], u["pB_H"], u["pB_L"], u["pN_H"], u["pN_L"] = pE_H, pE_L, pB_H, pB_L, pN_H, pN_L
    ev = u[(u.index >= u.index[0] + EA_WINDOW) & u.pN_H.notna()]
    out = {"period": [str(pd.to_datetime(ev.start.min()).date()), str(pd.to_datetime(ev.end.max()).date())],
           "n": int(len(ev))}
    for side in ("H", "L"):
        y = ev["took" + side].to_numpy().astype(float)
        out[side] = {}
        for name, col in (("ea", "pE_"), ("base", "pB_"), ("null", "pN_")):
            p = ev[col + side].to_numpy()
            out[side][name] = {"brier": round(float(np.mean((p - y) ** 2)), 4), "logloss": round(log_loss(y, p), 4),
                               "auc": round(auc(y, p), 3)}
    # Logistique : logit(p_nul) + état précédent (x type), apprentissage < 2024, test >= 2024
    import statsmodels.api as sm
    lr = {}
    for side in ("H", "L"):
        d = ev[["took" + side, "pN_" + side, "prev_state", "typ", "start"]].copy()
        d["x"] = np.log(np.clip(d["pN_" + side], 0.01, 0.99) / (1 - np.clip(d["pN_" + side], 0.01, 0.99)))
        dummies = pd.get_dummies(d.prev_state.astype(str) + "_" + d.typ.astype(str), drop_first=True, dtype=float)
        X0 = sm.add_constant(d[["x"]])
        X1 = pd.concat([X0, dummies], axis=1)
        tr, te = d.start < SPLIT, d.start >= SPLIT
        y = d["took" + side].astype(float)
        m0 = sm.Logit(y[tr], X0[tr]).fit(disp=0)
        m1 = sm.Logit(y[tr], X1[tr]).fit(disp=0)
        lr_stat = 2 * (m1.llf - m0.llf)
        p_lr = stats.chi2.sf(lr_stat, X1.shape[1] - X0.shape[1])
        p0, p1 = m0.predict(X0[te]), m1.predict(X1[te])
        lr[side] = {"coef_x": round(float(m0.params["x"]), 3), "lr_stat": round(float(lr_stat), 1),
                    "lr_df": int(X1.shape[1] - X0.shape[1]), "lr_p": float(p_lr),
                    "test_logloss_distance": round(log_loss(y[te].to_numpy(), p0.to_numpy()), 4),
                    "test_logloss_distance_state": round(log_loss(y[te].to_numpy(), p1.to_numpy()), 4),
                    "n_train": int(tr.sum()), "n_test": int(te.sum())}
    out["logit"] = lr
    res["prediction"] = out

    # Calibration : modèle de l'EA contre modèle nul (prise du haut)
    fig, axes = plt.subplots(1, 2, figsize=(10, 4.2))
    for ax, side, name in ((axes[0], "H", "haut"), (axes[1], "L", "bas")):
        y = ev["took" + side].astype(float)
        for col, lab, colr in (("pE_", "modèle de l'EA (états)", ORANGE), ("pN_", "modèle nul (distance)", NAVY)):
            p = ev[col + side]
            q = pd.qcut(p.rank(method="first"), 10, labels=False)
            cal = pd.DataFrame({"p": p, "y": y, "q": q}).groupby("q").mean()
            ax.plot(100 * cal.p, 100 * cal.y, "o-", color=colr, label=lab)
        ax.plot([0, 100], [0, 100], ":", color=GREY)
        ax.set_xlabel("probabilité prévue (%)")
        ax.set_ylabel("fréquence observée (%)")
        ax.set_title(f"Prise du {name} de la session précédente", fontsize=10)
        ax.legend(fontsize=8)
        ax.grid(alpha=0.3)
    fig.suptitle(f"Calibration hors échantillon glissant ({out['period'][0]} -> {out['period'][1]}, déciles)", fontsize=10)
    fig.tight_layout()
    fig.savefig(figdir / "fig_calibration.png", dpi=150)
    plt.close(fig)
    return u


def trading_tests(s, P, up, dn, u_pred, res, figdir):
    """1. Aller chercher le niveau non pris le plus proche (TP), stop au plus proche de l'autre côté.
    2. Direction donnée par le modèle de l'EA (écart de probabilités). 3. Résultats du filtre dans l'EA (backtests)."""
    out = {}
    # 1. Cible la plus proche
    rows = []
    for g, grp in P.groupby("g"):
        upg, dng = grp[grp.side == "H"], grp[grp.side == "L"]
        upg, dng = upg[upg.d > 0], dng[dng.d > 0]
        if upg.empty or dng.empty:
            continue
        a, b = upg.d.min(), dng.d.min()
        rows.append((g, s.typ[g], a, b, s.start[g]))
    T = pd.DataFrame(rows, columns=["g", "typ", "a", "b", "start"])

    def outcome(upa, dna, a, b, close_rel, long):
        tA = first_touch(upa, a) if long else first_touch(dna, a)
        tB = first_touch(dna, b) if long else first_touch(upa, b)
        n = len(upa)
        if tA < n and (tA < tB):
            return a / b
        if tB < n:
            return -1.0
        return (close_rel if long else -close_rel) / b

    res_rows = []
    for t in range(3):
        v = T[T.typ == t]
        don = donors_of(s, t)
        for g, a, b, st in zip(v.g, v.a, v.b, v.start):
            long = a < b                      # cible = niveau le plus proche
            A, B = (a, b) if long else (b, a)
            close_rel = (s.close[g] - s.open[g]) / s.scale[g]
            r_obs = outcome(up[g], dn[g], A, B, close_rel, long)
            # nul : mêmes distances, trajectoires des autres sessions du même type (échantillon de 300)
            rng = np.random.default_rng(g)
            pick = rng.choice(don[don != g], size=min(300, len(don) - 1), replace=False)
            r_null = np.mean([outcome(up[i], dn[i], A, B, (s.close[i] - s.open[i]) / s.scale[i], long) for i in pick])
            res_rows.append((t, st, r_obs, r_null, A / B))
    R = pd.DataFrame(res_rows, columns=["typ", "start", "r_obs", "r_null", "ratio"])
    near = {}
    for t in range(3):
        v = R[R.typ == t]
        dlt = v.r_obs - v.r_null
        near[TYPES[t]] = {"n": int(len(v)), "obs": round(float(v.r_obs.mean()), 3), "null": round(float(v.r_null.mean()), 3),
                          "t": round(float(dlt.mean() / (dlt.std(ddof=1) / np.sqrt(len(v)))), 2),
                          "win_obs": pct((v.r_obs > 0).mean())}
        for per, w in (("2021-2023", v[v.start < SPLIT]), ("2024-2026", v[v.start >= SPLIT])):
            dd = w.r_obs - w.r_null
            near[TYPES[t]][per] = {"n": int(len(w)), "obs": round(float(w.r_obs.mean()), 3),
                                   "null": round(float(w.r_null.mean()), 3),
                                   "t": round(float(dd.mean() / (dd.std(ddof=1) / np.sqrt(len(w)))), 2)}
    out["nearest_target"] = near

    # 2. Direction selon le modèle de l'EA : rendement de la session (clôture - ouverture, en portées)
    ev = u_pred[u_pred.pE_H.notna() & (u_pred.index >= u_pred.index[0] + EA_WINDOW)]
    diff = ev.pE_H - ev.pE_L
    dirs = {}
    for t in range(3):
        v = ev[ev.typ == t]
        dv = diff[v.index]
        lg, sh = v[dv > 0.10], v[dv < -0.10]
        sig = np.r_[lg.ret.to_numpy(), -sh.ret.to_numpy()]
        # Sans la tendance : rendements diminués de leur moyenne sur la période (l'or a beaucoup monté)
        mu = v.ret.mean()
        sig_dm = np.r_[lg.ret.to_numpy() - mu, -(sh.ret.to_numpy() - mu)]
        dirs[TYPES[t]] = {"n_long": int(len(lg)), "n_short": int(len(sh)),
                          "mean_ret_all": round(float(mu), 3),
                          "mean_ret_long": round(float(lg.ret.mean()), 3), "mean_ret_short_leg": round(float(-sh.ret.mean()), 3),
                          "mean_ret_signal": round(float(sig.mean()), 3) if len(sig) else None,
                          "t": round(float(sig.mean() / (sig.std(ddof=1) / np.sqrt(len(sig)))), 2) if len(sig) > 2 else None,
                          "mean_ret_signal_detrended": round(float(sig_dm.mean()), 3),
                          "t_detrended": round(float(sig_dm.mean() / (sig_dm.std(ddof=1) / np.sqrt(len(sig_dm)))), 2),
                          "corr_diff_ret": round(float(np.corrcoef(dv, v.ret)[0, 1]), 3)}
    out["ea_direction"] = dirs
    res["trading"] = out


def example_day(s, m1, res, figdir):
    """Journée réelle d'illustration (2026) : Asie, Londres, New York, avec les niveaux de la session précédente et
    l'état obtenu. On retient une journée où Londres prend un seul côté et New York les deux."""
    u = s[s.usable]
    cand = []
    for g in u.index:
        if s.typ[g] == 0 and g + 2 in u.index and s.start[g] >= pd.Timestamp("2026-01-01"):
            if s.typ[g + 1] == 1 and s.typ[g + 2] == 2 and s.state[g + 1] in ("H", "L") and s.state[g + 2] == "B":
                cand.append(g)
    if not cand:
        return
    g0 = cand[len(cand) // 2]
    seq = [g0 - 1, g0, g0 + 1, g0 + 2]
    t0, t1 = s.start[seq[0]], s.end[seq[-1]]
    d = m1[(m1.time >= t0) & (m1.time <= t1)].set_index("time")["close"].resample("5min").last().dropna()
    fig, ax = plt.subplots(figsize=(11, 4.6))
    ax.plot(d.index, d.values, color="#333333", lw=0.9)
    colors = [GREY, NAVY, ORANGE, GREEN]
    for k, g in enumerate(seq):
        ax.axvspan(s.start[g], s.end[g], color=colors[k], alpha=0.07)
        name = TYPES[s.typ[g]]
        ax.text(s.start[g] + (s.end[g] - s.start[g]) / 2, d.max() + 0.02 * (d.max() - d.min()),
                name + ("" if k == 0 else f"\nétat : {STATE_LABEL[s.state[g]]}"), ha="center", va="bottom", fontsize=8,
                color=colors[k])
        if k > 0:
            p = g - 1
            for lvl, lab, took in ((s.high[p], "haut", s.tookH[g]), (s.low[p], "bas", s.tookL[g])):
                ax.hlines(lvl, s.start[g], s.end[g], colors=colors[k - 1], linestyles="--", lw=1.2)
                ax.text(s.start[g], lvl, f" {lab} {TYPES[s.typ[p]]} {'pris' if took else 'intact'}", fontsize=7,
                        va="bottom" if lab == "haut" else "top", color=colors[k - 1])
    lows = [s.low[g - 1] for g in seq[1:]]
    lo_lim = min(d.min(), min(lows))
    ax.set_ylim(lo_lim - 0.10 * (d.max() - lo_lim), d.max() + 0.15 * (d.max() - lo_lim))
    ax.set_title(f"Exemple réel (XAUUSD, M5, heure UTC) : journée du {pd.Timestamp(s.start[g0 + 1]).date()}", fontsize=10)
    ax.grid(alpha=0.25)
    fig.autofmt_xdate()
    fig.tight_layout()
    fig.savefig(figdir / "fig_exemple.png", dpi=150)
    plt.close(fig)
    res["example"] = {"date": str(pd.Timestamp(s.start[g0 + 1]).date()),
                      "states": [STATE_LABEL[s.state[g]] for g in seq[1:]]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1_20261028.parquet"))
    ap.add_argument("--out", type=Path, default=Path("reports/etude_chaine_sessions"))
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    m1 = pd.read_parquet(a.data).sort_values("time").reset_index(drop=True)
    s, hi, lo = build_sessions(m1)
    up, dn = paths(s, hi, lo)
    res = {}
    descriptive(s, res)
    example_day(s, m1, res, a.out)
    print("sessions :", res["data"])
    nul = null_state_probs(s, up, dn)
    four_state(s, nul, res, a.out)
    print("4 états : fait")
    distance_curves(s, nul, up, dn, res, a.out)
    timing_and_order(s, up, dn, res, a.out)
    print("ordre et moment : fait")
    P = pools_six(s, up, dn, res, a.out)
    print("6 niveaux : fait")
    u_pred = prediction(s, up, dn, res, a.out)
    print("prévision : fait")
    trading_tests(s, P, up, dn, u_pred, res, a.out)
    print("trading : fait")
    (a.out / "resultats.json").write_text(json.dumps(res, ensure_ascii=False, indent=1, default=str), encoding="utf-8")
    print("résultats :", a.out / "resultats.json")


if __name__ == "__main__":
    main()
