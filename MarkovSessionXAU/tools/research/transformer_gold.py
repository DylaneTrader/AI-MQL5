#!/usr/bin/env python3
"""
Transformer (attention) sur les séquences de bougies M15 de l'or, comparé au gradient boosting.

Entrée : les L dernières bougies M15 (forme de la bougie en ATR, rendement, heure, session, spread) et un vecteur de
contexte (les variables tabulaires de ml_gold.py à la dernière bougie : jour, session précédente, structure, chaîne
de Markov...). Deux cibles apprises ensemble :
  - direction : la triple barrière de ml_gold.py (+/- 1 ATR en 16 bougies, avant 20h45) ;
  - volatilité : log de l'amplitude des 4 bougies suivantes, en ATR.

Validation : walk-forward identique à ml_gold.py (4 périodes de test de 6 mois en 2023-2024, apprentissage sur tout
ce qui précède depuis le 01/03/2022, embargo d'un jour), arrêt précoce sur les 15 % les plus récents de
l'apprentissage. Référence : gradient boosting (classification et régression) sur les variables tabulaires.

Usage :
    python tools/research/transformer_gold.py --data build/data/XAUUSDm_M1.parquet --out reports/transformer_or
"""

import argparse
import sys
import time
from pathlib import Path

import numpy as np
import pandas as pd
import torch
from numpy.lib.stride_tricks import sliding_window_view
from scipy.stats import spearmanr
from sklearn.ensemble import HistGradientBoostingClassifier, HistGradientBoostingRegressor
from sklearn.metrics import roc_auc_score
from torch import nn

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ml_gold import (DAY_SHIFT, EMBARGO, END_MIN, FOLDS, IS_START, START_MIN, auc_ci, build_features,  # noqa: E402
                     econ_row, load, md_table, point_of, simulate, triple_barrier)

SEQ_LEN = 64
torch.set_num_threads(max(1, torch.get_num_threads()))


def bar_features(m15: pd.DataFrame, atr: np.ndarray, point: float) -> np.ndarray:
    o, h, l, c = (m15[k].to_numpy() for k in ("open", "high", "low", "close"))
    prev = np.r_[c[0], c[:-1]]
    a = np.where(atr > 0, atr, np.nan)
    close_t = m15.index + pd.Timedelta(minutes=15)
    hour = close_t.hour + close_t.minute / 60
    sess = np.where((m15.index.hour >= 22) | (m15.index.hour < 7), 0, np.where(m15.index.hour < 12, 1, 2))
    feats = np.column_stack([
        np.clip((c - prev) / a, -10, 10),                    # rendement de la bougie
        np.clip((h - l) / a, 0, 10),                          # amplitude
        np.clip((c - o) / a, -10, 10),                        # corps
        np.clip((h - np.maximum(o, c)) / a, 0, 10),           # mèche haute
        np.clip((np.minimum(o, c) - l) / a, 0, 10),           # mèche basse
        np.log(np.clip(a / c * 1e4, 1e-3, None)),             # niveau de volatilité
        np.sin(2 * np.pi * hour / 24), np.cos(2 * np.pi * hour / 24),
        (sess == 0).astype(float), (sess == 1).astype(float), (sess == 2).astype(float),
        np.clip(m15["spread"].to_numpy() * point / a, 0, 2),
    ])
    return np.nan_to_num(feats.astype(np.float32))


class SeqModel(nn.Module):
    def __init__(self, n_bar, n_ctx, d=32, heads=4, layers=2, dropout=0.1):
        super().__init__()
        self.inp = nn.Linear(n_bar, d)
        self.pos = nn.Parameter(torch.zeros(1, SEQ_LEN, d))
        enc = nn.TransformerEncoderLayer(d_model=d, nhead=heads, dim_feedforward=2 * d, dropout=dropout,
                                         batch_first=True, norm_first=True)
        self.enc = nn.TransformerEncoder(enc, num_layers=layers)
        self.ctx = nn.Sequential(nn.Linear(n_ctx, d), nn.GELU())
        self.head = nn.Sequential(nn.LayerNorm(2 * d), nn.Linear(2 * d, d), nn.GELU(), nn.Dropout(dropout),
                                  nn.Linear(d, 2))

    def forward(self, seq, ctx):
        z = self.enc(self.inp(seq) + self.pos)
        z = torch.cat([z[:, -1], self.ctx(ctx)], dim=1)     # dernière bougie (masque inutile : rien n'est futur)
        out = self.head(z)
        return out[:, 0], out[:, 1]                          # logit direction, volatilité standardisée


def batches(idx, bs, rng=None):
    idx = idx.copy()
    if rng is not None:
        rng.shuffle(idx)
    for k in range(0, len(idx), bs):
        yield idx[k:k + bs]


def train_transformer(windows, ctx, y_dir, y_vol, tr_idx, va_idx, seed=0, epochs=20, patience=4, bs=256):
    torch.manual_seed(seed)
    rng = np.random.default_rng(seed)
    model = SeqModel(windows.shape[2], ctx.shape[1])
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-2)
    bce, mse = nn.BCEWithLogitsLoss(), nn.MSELoss()

    def tensors(ix):
        return (torch.from_numpy(np.ascontiguousarray(windows[ix])), torch.from_numpy(ctx[ix]),
                torch.from_numpy(y_dir[ix]), torch.from_numpy(y_vol[ix]))

    best, best_state, bad = np.inf, None, 0
    for ep in range(epochs):
        model.train()
        for b in batches(tr_idx, bs, rng):
            s, c, yd, yv = tensors(b)
            ld, lv = model(s, c)
            loss = bce(ld, yd) + mse(lv, yv)
            opt.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
        model.eval()
        with torch.no_grad():
            tot = 0.0
            for b in batches(va_idx, 2048):
                s, c, yd, yv = tensors(b)
                ld, lv = model(s, c)
                tot += (bce(ld, yd) + mse(lv, yv)).item() * len(b)
            val = tot / len(va_idx)
        if val < best - 1e-4:
            best, bad = val, 0
            best_state = {k: v.clone() for k, v in model.state_dict().items()}
        else:
            bad += 1
            if bad >= patience:
                break
    model.load_state_dict(best_state)
    return model, ep + 1


def predict(model, windows, ctx, idx):
    model.eval()
    pd_, pv = [], []
    with torch.no_grad():
        for b in batches(idx, 2048):
            ld, lv = model(torch.from_numpy(np.ascontiguousarray(windows[b])), torch.from_numpy(ctx[b]))
            pd_.append(torch.sigmoid(ld).numpy())
            pv.append(lv.numpy())
    return np.concatenate(pd_), np.concatenate(pv)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--out", type=Path, default=Path("reports/transformer_or"))
    ap.add_argument("--epochs", type=int, default=20)
    args = ap.parse_args()

    t0 = time.time()
    symbol = args.data.stem.split("_")[0]
    point = point_of(symbol)
    m1, m15 = load(args.data)
    feats = build_features(m15, point)
    atr = feats["atr"].to_numpy()
    outcome, exit_idx = triple_barrier(m1, m15, atr, 1.0, 16)
    hi, lo = m15.high.to_numpy(), m15.low.to_numpy()
    fut_rng = (pd.Series(hi).rolling(4).max().shift(-4) - pd.Series(lo).rolling(4).min().shift(-4)).to_numpy()
    y_vol_raw = np.log(np.clip(fut_rng / atr, 1e-3, None))

    bars = bar_features(m15, atr, point)
    windows = sliding_window_view(bars, (SEQ_LEN, bars.shape[1]))[:, 0]      # (N - L + 1, L, F), vue sans copie
    offset = SEQ_LEN - 1                                                       # échantillon i -> fenêtre i - offset
    ctx_cols = [c for c in feats.columns if c != "atr"]
    ctx_all = feats[ctx_cols].to_numpy(dtype=np.float32)

    close_t = m15.index + pd.Timedelta(minutes=15)
    mins = close_t.hour * 60 + close_t.minute
    td = (m15.index + DAY_SHIFT).normalize()
    eligible = ((mins >= START_MIN) & (mins <= END_MIN) & (td.dayofweek < 5) & np.isfinite(outcome)
                & np.isfinite(atr) & np.isfinite(y_vol_raw) & (np.arange(len(m15)) >= offset + 200)
                & np.isfinite(ctx_all).all(1))
    y_dir_all = (outcome > 0).astype(np.float32)
    days = td.asi8 // 86_400_000_000_000
    cost = feats["spread_atr"].to_numpy()

    md = [f"# Transformer et gradient boosting : {symbol}", "",
          f"Séquences de {SEQ_LEN} bougies M15 ({SEQ_LEN // 4} h) + {len(ctx_cols)} variables de contexte. Cibles : "
          "direction (triple barrière +/- 1 ATR, 16 bougies) et volatilité (amplitude des 4 bougies suivantes). "
          "Modèle : 2 couches d'attention, 4 têtes, dimension 32.", ""]
    rows, econ, pooled = [], {}, {}
    for a, b in FOLDS:
        start = pd.Timestamp(a)
        tr_mask = eligible & (m15.index >= IS_START) & (m15.index < start - EMBARGO)
        te_mask = eligible & (m15.index >= a) & (m15.index < b)
        tr_all = np.nonzero(tr_mask)[0]
        te = np.nonzero(te_mask)[0]
        cut = int(len(tr_all) * 0.85)
        tr, va = tr_all[:cut], tr_all[cut + 96:]                               # validation = la fin, après un jour
        # Standardisation sur l'apprentissage
        mu, sd = np.nanmean(ctx_all[tr], 0), np.nanstd(ctx_all[tr], 0) + 1e-6
        ctx = ((ctx_all - mu) / sd).astype(np.float32)
        vmu, vsd = y_vol_raw[tr].mean(), y_vol_raw[tr].std()
        y_vol = ((y_vol_raw - vmu) / vsd).astype(np.float32)
        # Indices de fenêtre : la fenêtre j couvre les bougies j .. j + offset, l'échantillon est la bougie j + offset ;
        # contexte et cibles sont décalés de la même façon
        win_idx = lambda ix: ix - offset   # noqa: E731
        ctx_w, ydir_w, yvol_w = ctx[offset:], y_dir_all[offset:], y_vol[offset:]
        model, n_ep = train_transformer(windows, ctx_w, ydir_w, yvol_w, win_idx(tr), win_idx(va), epochs=args.epochs)
        p_dir, p_vol = predict(model, windows, ctx_w, win_idx(te))
        p_dir_tr, _ = predict(model, windows, ctx_w, win_idx(tr_all))
        # Référence : gradient boosting sur les variables tabulaires
        gbc = HistGradientBoostingClassifier(learning_rate=0.04, max_iter=250, max_leaf_nodes=15, min_samples_leaf=400,
                                             l2_regularization=2.0, random_state=0).fit(ctx_all[tr_all], y_dir_all[tr_all])
        gbr = HistGradientBoostingRegressor(learning_rate=0.04, max_iter=250, max_leaf_nodes=15, min_samples_leaf=400,
                                            l2_regularization=2.0, random_state=0).fit(ctx_all[tr_all], y_vol_raw[tr_all])
        g_dir = gbc.predict_proba(ctx_all[te])[:, 1]
        g_dir_tr = gbc.predict_proba(ctx_all[tr_all])[:, 1]
        g_vol = gbr.predict(ctx_all[te])
        last_rng = np.log(np.clip((hi - lo) / atr, 1e-3, None))                # amplitude de la dernière bougie
        row = {"période de test": f"{a[:7]} -> {b[:7]}", "points": len(te), "époques": n_ep,
               "AUC Transformer": roc_auc_score(y_dir_all[te], p_dir), "AUC gradient boosting": roc_auc_score(y_dir_all[te], g_dir),
               "vol. Transformer (rang)": spearmanr(p_vol, y_vol_raw[te]).statistic,
               "vol. gradient boosting (rang)": spearmanr(g_vol, y_vol_raw[te]).statistic,
               "vol. dernière bougie (rang)": spearmanr(last_rng[te], y_vol_raw[te]).statistic}
        rows.append(row)
        for name, s_te, s_tr in (("Transformer", p_dir, p_dir_tr), ("Gradient boosting", g_dir, g_dir_tr)):
            lo_thr, hi_thr = np.quantile(s_tr, [0.1, 0.9])
            sc = np.full(len(m15), np.nan)
            sc[te] = s_te
            econ.setdefault(name, []).append(simulate(sc, lo_thr, hi_thr, outcome, exit_idx, cost))
            pooled.setdefault(name, [[], []])
            pooled[name][0].append(te)
            pooled[name][1].append(s_te)
        print(f"{row['période de test']} : {n_ep} époques, AUC {row['AUC Transformer']:.3f} / "
              f"{row['AUC gradient boosting']:.3f}, vol {row['vol. Transformer (rang)']:.3f} / "
              f"{row['vol. gradient boosting (rang)']:.3f} ({time.time() - t0:.0f} s)", flush=True)

    folds = pd.DataFrame(rows).set_index("période de test")
    md += ["## Par période de test", "", md_table(folds, {"points": "{:.0f}", "époques": "{:.0f}"}), "",
           "## Toutes périodes réunies : direction", "",
           "Test économique : un trade à la fois, achat dans les 10 % de scores les plus hauts de l'apprentissage, "
           "vente dans les 10 % les plus bas, SL = TP = 1 ATR ou sortie à l'échéance, spread déduit.", ""]
    prow = []
    for name in econ:
        idx = np.concatenate(pooled[name][0])
        sc = np.concatenate(pooled[name][1])
        auc, lo_, hi_ = auc_ci(y_dir_all[idx], sc, days[idx])
        r = np.concatenate(econ[name])
        prow.append({"modèle": name, "AUC": auc, "IC 95 % bas": lo_, "IC 95 % haut": hi_,
                     **{k: v for k, v in econ_row(name, r).items() if k != "modèle"}})
    md += [md_table(pd.DataFrame(prow).set_index("modèle"), {"trades": "{:.0f}", "gagnants": "{:.1%}",
                                                             "R moyen": "{:+.3f}", "t": "{:+.2f}", "PF": "{:.2f}"}),
           "", f"Durée totale : {(time.time() - t0) / 60:.0f} min.", ""]
    args.out.mkdir(parents=True, exist_ok=True)
    text = "\n".join(md) + "\n"
    (args.out / "resultats.md").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
