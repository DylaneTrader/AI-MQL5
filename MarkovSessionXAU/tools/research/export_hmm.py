#!/usr/bin/env python3
"""
Apprend le HMM de régime (3 états gaussiens sur les bougies H1 : rendement et log-amplitude, comme ml_gold.py) sur
l'échantillon d'apprentissage et écrit ses paramètres dans Experts/HmmParams.mqh, inclus par l'EA.

L'EA refait le filtrage (algorithme forward, causal) à chaque bougie H1 avec ces paramètres figés. Les états sont
réordonnés : 0 = calme (plus faible amplitude), 1 = poussée haussière, 2 = poussée baissière.

Usage :
    python tools/research/export_hmm.py --data build/data/XAUUSDm_M1.parquet --out Experts/HmmParams.mqh
"""

import argparse
from pathlib import Path

import numpy as np
import pandas as pd
from hmmlearn.hmm import GaussianHMM

IS_START, IS_END = "2022-03-01", "2024-12-31"


def h1_inputs(path: Path) -> pd.DataFrame:
    m1 = pd.read_parquet(path).set_index("time").sort_index()
    h1 = m1.resample("1h", label="left", closed="left").agg(
        {"open": "first", "high": "max", "low": "min", "close": "last"}).dropna()
    return pd.DataFrame({"r": np.log(h1.close / h1.open) * 1e4,
                         "lr": np.log(np.maximum((h1.high - h1.low) / h1.open * 1e4, 0.5))}, index=h1.index)


def fmt(values) -> str:
    return ", ".join(f"{v:.10g}" for v in np.ravel(values))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("build/data/XAUUSDm_M1.parquet"))
    ap.add_argument("--out", type=Path, default=Path("Experts/HmmParams.mqh"))
    args = ap.parse_args()

    x = h1_inputs(args.data)
    tr = x.loc[IS_START:IS_END]
    mu, sd = tr.mean(), tr.std()
    model = GaussianHMM(n_components=3, covariance_type="full", n_iter=300, tol=1e-4, random_state=0)
    model.fit(((tr - mu) / sd).to_numpy())

    amp = model.means_[:, 1]
    calm = int(np.argmin(amp))
    others = [k for k in range(3) if k != calm]
    up = others[int(np.argmax(model.means_[others, 0]))]
    down = [k for k in others if k != up][0]
    order = [calm, up, down]
    start = model.startprob_[order]
    trans = model.transmat_[np.ix_(order, order)]
    means = model.means_[order]
    covs = model.covars_[order]

    labels = ["calme", "poussée haussière", "poussée baissière"]
    desc = []
    for k, name in enumerate(labels):
        r_bp = means[k, 0] * sd["r"] + mu["r"]
        amp_bp = np.exp(means[k, 1] * sd["lr"] + mu["lr"])
        desc.append(f"//   {k} {name} : rendement H1 {r_bp:+.1f} pb, amplitude typique {amp_bp:.0f} pb, "
                    f"P(rester) {trans[k, k]:.2f}")
    text = "\n".join([
        "//+------------------------------------------------------------------+",
        "//| HmmParams.mqh : HMM de régime de l'or (fichier généré)            |",
        "//+------------------------------------------------------------------+",
        "// Généré par tools/research/export_hmm.py ; ne pas modifier à la main.",
        f"// Apprentissage : bougies H1 {args.data.stem.split('_')[0]} du {IS_START} au {IS_END} ({len(tr)} bougies).",
        "// Entrées : r = ln(clôture / ouverture) x 1e4, lr = ln(max(amplitude / ouverture x 1e4 ; 0,5)), standardisées.",
        "// États :",
        *desc,
        "#define HMM_STATES 3",
        f"const double HMM_IN_MEAN[2]  = {{{fmt(mu.to_numpy())}}};",
        f"const double HMM_IN_SD[2]    = {{{fmt(sd.to_numpy())}}};",
        f"const double HMM_START[3]    = {{{fmt(start)}}};",
        f"const double HMM_TRANS[9]    = {{{fmt(trans)}}};   // [i * 3 + j] = P(j | i)",
        f"const double HMM_MEAN[6]     = {{{fmt(means)}}};   // [k * 2 + entrée]",
        f"const double HMM_COV[12]     = {{{fmt(covs)}}};   // [k * 4 + i * 2 + j]",
        f'const string HMM_TRAINED     = "{IS_START} -> {IS_END}";',
        ""])
    args.out.write_text(text, encoding="utf-8-sig")
    print(text)


if __name__ == "__main__":
    main()
