#!/usr/bin/env python3
"""
Le HMM prédit-il le régime de l'or ? HMM gaussien à 3 états sur les bougies H1 (rendement, amplitude), probabilités
filtrées (causales), appris en walk-forward dans l'échantillon d'apprentissage (mêmes périodes que ml_gold.py).

Questions :
  1. Les régimes : durée moyenne, volatilité, persistance.
  2. Volatilité à venir (amplitude de l'heure suivante et des 3 heures suivantes) : corrélation de rang avec la
     probabilité du régime agité, comparée à l'ATR H1 et à la moyenne de l'heure de la journée ; R² ajouté par le
     HMM à un modèle ATR + heure.
  3. Direction (3 heures suivantes) : AUC de P(poussée haussière) - P(poussée baissière).
  4. À 12h UTC : le régime de l'heure 11h-12h annonce-t-il l'amplitude 12h-15h et le nombre de niveaux de
     session pris (étude de liquidité) ?
  5. Trades d'un journal de l'EA selon le régime à l'entrée (--trades).

Usage :
    python tools/research/hmm_regime.py --data build/data/XAUUSDm_M1.parquet --out reports/etude_hmm \
        --trades "Sans TP=build/runs/is_diag_notp" --liquidity build/etude_liquidite/departs_12h.csv
"""

import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from scipy.stats import spearmanr
from sklearn.linear_model import LinearRegression
from sklearn.metrics import roc_auc_score

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from ml_gold import FOLDS, IS_START, fit_hmm, hmm_inputs  # noqa: E402
from parse_report import analyse_trades  # noqa: E402


def h1_bars(m1: pd.DataFrame) -> pd.DataFrame:
    h1 = m1.resample("1h", label="left", closed="left").agg(
        {"open": "first", "high": "max", "low": "min", "close": "last"}).dropna()
    h1["rng"] = (h1.high - h1.low) / h1.open * 1e4
    pc = h1.close.shift(1)
    tr = np.maximum(h1.high - h1.low, np.maximum((h1.high - pc).abs(), (h1.low - pc).abs())) / h1.open * 1e4
    h1["atr"] = tr.rolling(14).mean()
    nxt = h1.rng.shift(-1)
    h1["next_rng"] = nxt
    h1["next3_rng"] = (h1.high.rolling(3).max().shift(-3) - h1.low.rolling(3).min().shift(-3)) / h1.close * 1e4
    h1["next3_ret"] = np.log(h1.close.shift(-3) / h1.close) * 1e4
    h1["hour"] = h1.index.hour
    return h1


def walk_forward(h1: pd.DataFrame, hmm_x: pd.DataFrame):
    """Probabilités filtrées des périodes de test ; régimes réétiquetés à chaque pli (l'ordre des états d'un HMM
    est arbitraire) : calme = plus faible amplitude, hausse / baisse = rendement moyen des deux autres."""
    parts, infos = [], []
    for a, b in FOLDS:
        probs, info = fit_hmm(hmm_x, pd.Timestamp(a))
        amp = info["amplitude H1 typique (pb)"].to_numpy()
        ret = info["rendement H1 moy. (pb)"].to_numpy()
        calm = int(np.argmin(amp))
        others = [k for k in range(len(amp)) if k != calm]
        up = others[int(np.argmax(ret[others]))]
        down = [k for k in others if k != up][0]
        seg = probs.loc[a:pd.Timestamp(b) - pd.Timedelta(hours=1)]
        parts.append(pd.DataFrame({"p_calm": seg[f"hmm_p{calm}"], "p_up": seg[f"hmm_p{up}"],
                                   "p_down": seg[f"hmm_p{down}"], "hmm_pred": seg["hmm_pred"]}))
        info = info.iloc[[calm, up, down]].copy()
        info.index = ["calme", "poussée haussière", "poussée baissière"]
        infos.append(info)
    return pd.concat(parts), infos[-1]


def describe_states(info: pd.DataFrame) -> list:
    rows = ["| Régime | Rendement H1 moyen (pb) | Amplitude H1 typique (pb) | P(rester) | Durée moyenne | Part du temps |",
            "|---|---:|---:|---:|---:|---:|"]
    for name, r in info.iterrows():
        dur = 1 / (1 - r["persistance P(rester)"])
        rows.append(f"| {name} | {r['rendement H1 moy. (pb)']:+.1f} | {r['amplitude H1 typique (pb)']:.0f} | "
                    f"{r['persistance P(rester)']:.2f} | {dur:.1f} h | {r['part du temps (apprentissage)']:.0%} |")
    return rows


def vol_prediction(df: pd.DataFrame) -> list:
    """Corrélations de rang et R² hors échantillon (modèle appris sur le pli précédent : simple OLS par pli)."""
    df = df.dropna(subset=["next_rng", "next3_rng", "atr", "p_calm"])
    hour_mean = df.groupby("hour")["rng"].transform("mean")    # profil horaire (connu à l'avance, en moyenne)
    agit = 1 - df["p_calm"]
    rows = ["| Prédicteur | Amplitude de l'heure suivante (rang) | Amplitude des 3 heures suivantes (rang) |",
            "|---|---:|---:|"]
    for name, x in (("P(régime agité) du HMM", agit), ("ATR H1 (14)", df["atr"]),
                    ("Amplitude moyenne de l'heure (profil)", hour_mean), ("Amplitude de l'heure écoulée", df["rng"])):
        r1 = spearmanr(x, df["next_rng"]).statistic
        r3 = spearmanr(x, df["next3_rng"]).statistic
        rows.append(f"| {name} | {r1:+.3f} | {r3:+.3f} |")
    # R² ajouté par le HMM : log(amplitude suivante) ~ log ATR + profil horaire (+ probabilités HMM)
    y = np.log(df["next_rng"].clip(lower=1))
    base = pd.DataFrame({"atr": np.log(df["atr"]), "hour": np.log(hour_mean), "last": np.log(df["rng"].clip(lower=1))})
    full = base.assign(p_up=df["p_up"], p_down=df["p_down"])
    r2_base = LinearRegression().fit(base, y).score(base, y)
    r2_full = LinearRegression().fit(full, y).score(full, y)
    rows += ["", f"Régression de log(amplitude de l'heure suivante) : R² = {r2_base:.3f} avec ATR + profil horaire + "
             f"heure écoulée, {r2_full:.3f} en ajoutant les probabilités du HMM (même échantillon de test)."]
    return rows


def direction(df: pd.DataFrame) -> str:
    d = df.dropna(subset=["next3_ret"])
    score = d["p_up"] - d["p_down"]
    up = (d["next3_ret"] > 0).astype(int)
    auc_bursts = roc_auc_score(up, score)
    auc_pred = roc_auc_score(up, d["hmm_pred"])
    return (f"Direction des 3 heures suivantes : AUC {auc_bursts:.3f} pour P(poussée haussière) - P(poussée baissière), "
            f"{auc_pred:.3f} pour le rendement prédit par le HMM (0,5 = hasard).")


def at_noon(df: pd.DataFrame, h1: pd.DataFrame, liq: pd.DataFrame) -> list:
    """Régime de la bougie 11h-12h contre l'amplitude 12h-15h et la liquidité prise."""
    rows = []
    noon = df[df.index.hour == 11].copy()
    noon["day"] = noon.index.normalize()
    rng = h1[(h1.index.hour >= 12) & (h1.index.hour < 15)].copy()
    rng["day"] = rng.index.normalize()
    ny = rng.groupby("day").agg(hi=("high", "max"), lo=("low", "min"), op=("open", "first"))
    ny["rng"] = (ny.hi - ny.lo) / ny.op * 1e4
    noon = noon.join(ny["rng"].rename("ny_rng"), on="day")
    noon["agit"] = 1 - noon["p_calm"]
    noon["regime"] = np.where(noon["p_calm"] >= 0.5, "calme", np.where(noon["p_up"] >= noon["p_down"], "poussée haussière", "poussée baissière"))
    if liq is not None:
        liq = liq.assign(day=pd.to_datetime(liq["day"]))
        noon = noon.join(liq.set_index("day")[["n_taken_win", "a1", "b1"]], on="day")
    noon = noon.dropna(subset=["ny_rng"])
    rho = spearmanr(noon["agit"], noon["ny_rng"]).statistic
    rows += [f"Corrélation de rang entre P(régime agité) à 12h et l'amplitude 12h-15h : {rho:+.3f} "
             f"({len(noon)} jours).", "",
             "| Régime à 12h | Jours | Amplitude 12h-15h médiane (pb) | Niveaux de session pris avant 15h |",
             "|---|---:|---:|---:|"]
    for name, g in noon.groupby("regime"):
        taken = f"{g['n_taken_win'].mean():.2f}" if "n_taken_win" in g and g['n_taken_win'].notna().any() else "-"
        rows.append(f"| {name} | {len(g)} | {g['ny_rng'].median():.0f} | {taken} |")
    return rows


def trades_by_regime(name: str, folder: Path, probs: pd.DataFrame) -> list:
    tr = analyse_trades(folder / "trades.csv")["trades"]
    rows = []
    for t in tr:
        h = pd.Timestamp(t["open"]).floor("1h") - pd.Timedelta(hours=1)   # dernière bougie H1 terminée
        if h not in probs.index:
            continue
        p = probs.loc[h]
        reg = "calme" if p["p_calm"] >= 0.5 else ("poussée haussière" if p["p_up"] >= p["p_down"] else "poussée baissière")
        aligned = "" if reg == "calme" else ("dans le sens" if (reg == "poussée haussière") == (t["side"] == "BUY") else "à contre-sens")
        rows.append({"regime": reg if reg == "calme" else f"agité, {aligned}", "r": t["r"], "win": t["r"] > 0})
    d = pd.DataFrame(rows)
    if d.empty:
        return []
    out = [f"**{name}** ({folder.name}, trades des périodes de test du walk-forward) :", "",
           "| Régime à l'entrée | Trades | Gagnants | R moyen |", "|---|---:|---:|---:|"]
    for reg, g in d.groupby("regime"):
        out.append(f"| {reg} | {len(g)} | {g.win.mean():.0%} | {g.r.mean():+.3f} |")
    return out + [""]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--out", type=Path, default=Path("reports/etude_hmm"))
    ap.add_argument("--trades", action="append", default=[], metavar="NOM=DOSSIER")
    ap.add_argument("--liquidity", type=Path, default=None, help="departs_12h.csv de liquidity_draw.py")
    args = ap.parse_args()

    m1 = pd.read_parquet(args.data).set_index("time").sort_index()
    h1 = h1_bars(m1)
    hmm_x = hmm_inputs(m1)
    probs, info = walk_forward(h1, hmm_x)
    df = h1.join(probs, how="inner")
    liq = pd.read_csv(args.liquidity) if args.liquidity and args.liquidity.exists() else None

    args.out.mkdir(parents=True, exist_ok=True)
    md = ["# Le HMM prédit-il le régime de l'or ?", "",
          "HMM gaussien à 3 états sur les bougies H1 (rendement, log-amplitude), probabilités filtrées (le HMM ne voit "
          f"que le passé), appris en walk-forward : 4 périodes de test de 6 mois en 2023-2024, apprentissage à partir "
          f"du {IS_START}. Résultats sur {len(df):,} bougies H1 de test.", "",
          "## 1. Les régimes (dernier apprentissage)", ""] + describe_states(info) + [
          "", "## 2. Volatilité à venir", ""] + vol_prediction(df) + [
          "", "## 3. Direction", "", direction(df), "",
          "## 4. À l'ouverture de New York (12h UTC)", ""] + at_noon(df, h1, liq) + ["", "## 5. Trades selon le régime", ""]
    for item in args.trades:
        name, folder = item.split("=", 1)
        md += trades_by_regime(name, Path(folder), probs)
    text = "\n".join(md) + "\n"
    (args.out / "resultats.md").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
