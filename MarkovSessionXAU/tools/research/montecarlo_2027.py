#!/usr/bin/env python3
"""
Monte Carlo 2027 : perspectives de gains et de pertes à partir des trades d'un backtest (résultats en R).

Méthode : bootstrap par blocs de mois calendaires. Chaque année simulée tire 12 mois au hasard parmi les mois
du backtest (mois sans trade compris), avec leurs trades dans l'ordre. Le regroupement des séries gagnantes
et perdantes d'un même mois est donc conservé. Le risque est un pourcentage du solde courant, comme dans l'EA.

Trois hypothèses sur l'avantage :
  - historique : tous les mois du backtest ;
  - 2026 : seulement les mois de 2026 (l'avantage récent, à peu près nul) ;
  - sans avantage : R moyen ramené à 0 (même dispersion), ce qui arrive si l'avantage passé était du hasard.

Deux usages :
  1. compte personnel (ex. 2 000 $ chez Exness) : rendement 2027, drawdown, probabilité de 5 % par mois ;
  2. challenge prop firm en 2 phases (FundedNext Stellar 2-Step) : +8 % puis +5 %, perte max journalière 5 %
     et perte max 10 % du solde initial (equity, perte latente comprise via le MAE), 5 jours de trading
     minimum par phase, sans limite de temps (simulation arrêtée à 36 mois).

Usage :
    python tools/research/montecarlo_2027.py --trades build/runs/all_v130/trades.csv --out reports/montecarlo_2027
"""

import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from parse_report import analyse_trades  # noqa: E402

N_SIM = 20_000
MONTHS = 12


def load_months(trades_csv: Path) -> tuple[pd.DataFrame, list[np.ndarray]]:
    """Trades (une ligne par position) et liste des mois : tableau (jour, r, mae) par mois calendaire."""
    t = pd.DataFrame(analyse_trades(trades_csv)["trades"])
    t["mae"] = t["mae"].fillna(1.0).clip(lower=0.0)
    t = t.sort_values("open").reset_index(drop=True)
    t["month"] = t["open"].dt.to_period("M")
    months = []
    for m in pd.period_range(t["month"].min(), t["month"].max(), freq="M"):
        sub = t[t["month"] == m]
        months.append(np.column_stack([sub["open"].dt.day.to_numpy(float), sub["r"].to_numpy(float),
                                       sub["mae"].to_numpy(float)]) if len(sub) else np.empty((0, 3)))
    return t, months


def pick_months(months, rng, n):
    return [months[i] for i in rng.integers(0, len(months), n)]


def simulate_year(months, risk, rng, n_sim=N_SIM):
    """Rendement annuel, drawdown max (sur le solde) et rendements mensuels de chaque simulation."""
    annual, max_dd, monthly = np.empty(n_sim), np.empty(n_sim), np.empty((n_sim, MONTHS))
    for s in range(n_sim):
        eq, peak, dd = 1.0, 1.0, 0.0
        for k, block in enumerate(pick_months(months, rng, MONTHS)):
            start = eq
            for _, r, _ in block:
                eq *= 1 + risk * r
                peak = max(peak, eq)
                dd = max(dd, 1 - eq / peak)
                if eq <= 0:
                    eq = 0.0
                    break
            monthly[s, k] = eq / start - 1 if start > 0 else -1.0
        annual[s], max_dd[s] = eq - 1, dd
    return annual, max_dd, monthly


def simulate_challenge(months, risk, rng, n_sim=N_SIM, targets=(0.08, 0.05), daily_lim=0.05, max_loss=0.10,
                       min_days=5, max_months=36):
    """Résultat de chaque simulation : 0 = échec, 1 = phase 1 seule, 2 = réussite, -1 = toujours en cours,
    et le nombre de mois écoulés à la fin."""
    status, elapsed = np.empty(n_sim, int), np.empty(n_sim)
    for s in range(n_sim):
        phase, res, month_idx = 0, -1, 0
        eq, days = 1.0, set()   # chaque phase repart d'un compte neuf au solde initial (1.0)
        while res == -1 and month_idx < max_months:
            block = months[rng.integers(0, len(months))]
            day_start, cur_day = eq, None
            for day, r, mae in block:
                if day != cur_day:
                    cur_day, day_start = day, eq
                # perte latente au pire du trade (MAE) puis résultat de clôture
                worst = eq - risk * eq * max(mae, -min(r, 0))
                if worst < 1 - max_loss or day_start - worst > daily_lim:
                    res = 0
                    break
                eq *= 1 + risk * r
                days.add((month_idx, day))
                if eq - 1 >= targets[phase] and len(days) >= min_days:
                    phase += 1
                    if phase == len(targets):
                        res = 2
                        break
                    eq, days, day_start = 1.0, set(), 1.0
            month_idx += 1
        status[s] = res if res != -1 else (-1 if phase == 0 else -1)
        if res == 0 and phase == 1:
            status[s] = 1          # phase 1 réussie, phase 2 échouée
        elapsed[s] = month_idx
    return status, elapsed


def pct(x):
    return f"{100 * x:.1f} %"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--trades", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--capital", type=float, default=2000.0)
    ap.add_argument("--seed", type=int, default=2027)
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(a.seed)

    trades, months = load_months(a.trades)
    r = trades["r"].to_numpy()
    first = trades["month"].min()
    months_2026 = [m for i, m in enumerate(months) if (first + i).year == 2026]
    mean_r = r.mean()
    months_flat = [np.column_stack([m[:, 0], m[:, 1] - mean_r, m[:, 2]]) if len(m) else m for m in months]
    hyps = {"historique": months, "2026": months_2026, "sans avantage": months_flat}

    per_month = len(r) / len(months)
    se = r.std(ddof=1) / np.sqrt(len(r))
    risk_5pm = 0.05 / (mean_r * per_month)
    lines = [
        "# Monte Carlo 2027 : MarkovSessionXAU v1.30 (XAUUSDm M15)",
        "",
        f"Source : `{a.trades.as_posix()}`, {len(r)} trades sur {len(months)} mois "
        f"({first} → {trades['month'].max()}). {N_SIM:,} années simulées par scénario (".replace(",", " ")
        + "bootstrap par blocs de mois calendaires, graine fixe).",
        "",
        "## Ce que dit l'historique",
        "",
        "| Indicateur | Valeur |",
        "|---|---|",
        f"| Trades par mois | {per_month:.1f} |",
        f"| Gagnants | {pct((r > 0).mean())} |",
        f"| R moyen par trade | {mean_r:+.3f} (erreur type {se:.3f}, t = {mean_r / se:.2f}) |",
        f"| R par mois en moyenne | {mean_r * per_month:+.2f} R |",
        f"| Plus longue série de pertes | {max_streak(r)} trades |",
        f"| Risque par trade pour faire 5 %/mois en moyenne | {100 * risk_5pm:.1f} % |",
        "",
    ]

    # 1. Compte personnel
    risks = [0.005, 0.01, 0.02, round(risk_5pm, 3)]
    lines += ["## 2027 sur un compte personnel", "",
              f"Capital de départ : {a.capital:,.0f} $.".replace(",", " ")
              + " Rendement sur 12 mois, drawdown max sur le solde, part des mois à +5 % ou plus.", "",
              "| Avantage | Risque/trade | Médiane | 5e centile | 95e centile | P(perte) | P(≥ +60 %/an) "
              "| Mois ≥ +5 % | DD max médian | P(DD ≥ 20 %) | P(DD ≥ 50 %) | Gain médian ($) |",
              "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
    fan = {}
    for name, ms in hyps.items():
        for risk in risks:
            ann, dd, mon = simulate_year(ms, risk, rng)
            if name == "historique" and risk in (0.005, 0.01):
                fan[risk] = ann
            lines.append(
                f"| {name} | {100 * risk:.1f} % | {pct(np.median(ann))} | {pct(np.percentile(ann, 5))} | "
                f"{pct(np.percentile(ann, 95))} | {pct((ann < 0).mean())} | {pct((ann >= 0.60).mean())} | "
                f"{pct((mon >= 0.05).mean())} | {pct(np.median(dd))} | {pct((dd >= 0.20).mean())} | "
                f"{pct((dd >= 0.50).mean())} | {a.capital * np.median(ann):+,.0f} |".replace(",", " "))
    lines.append("")

    # 2. Challenge 2 phases
    lines += ["## Challenge en 2 phases (règles FundedNext Stellar 2-Step)", "",
              "Phase 1 : +8 %, phase 2 : +5 %, perte max journalière 5 % et perte max 10 % du solde initial "
              "(perte latente comprise), 5 jours de trading minimum par phase, simulation arrêtée à 36 mois.", "",
              "| Avantage | Risque/trade | Réussite (2 phases) | Phase 1 seule | Échec | Toujours en cours à 36 mois "
              "| Durée médiane d'une réussite |",
              "|---|---:|---:|---:|---:|---:|---:|"]
    curve = {}
    for name, ms in hyps.items():
        for risk in [0.0025, 0.005, 0.01, 0.015, 0.02, 0.03]:
            st, el = simulate_challenge(ms, risk, rng, n_sim=N_SIM // 2)
            ok = st == 2
            curve.setdefault(name, []).append((risk, ok.mean()))
            lines.append(f"| {name} | {100 * risk:.2f} % | {pct(ok.mean())} | {pct((st == 1).mean())} | "
                         f"{pct((st == 0).mean())} | {pct((st == -1).mean())} | "
                         f"{(f'{np.median(el[ok]):.0f} mois' if ok.any() else '-')} |")
    lines.append("")

    (a.out / "resultats.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    charts(a.out, fan, curve, a.capital)
    print("\n".join(lines))


def max_streak(r):
    best = cur = 0
    for x in r:
        cur = cur + 1 if x <= 0 else 0
        best = max(best, cur)
    return best


def charts(out: Path, fan, curve, capital):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, ax = plt.subplots(figsize=(8, 4.5))
    for risk, ann in fan.items():
        ax.hist(100 * ann, bins=80, alpha=0.55, label=f"risque {100 * risk:.1f} %")
    ax.axvline(60, color="k", ls="--", lw=1)
    ax.text(61, ax.get_ylim()[1] * 0.9, "+60 %/an (5 %/mois)", fontsize=8)
    ax.set_xlabel("Rendement 2027 (%)")
    ax.set_ylabel("Simulations")
    ax.set_title(f"Rendement 2027, avantage historique (capital {capital:,.0f} $)".replace(",", " "))
    ax.legend()
    fig.tight_layout()
    fig.savefig(out / "rendement_2027.png", dpi=110)
    plt.close(fig)

    fig, ax = plt.subplots(figsize=(8, 4.5))
    for name, pts in curve.items():
        xs, ys = zip(*pts)
        ax.plot([100 * x for x in xs], [100 * y for y in ys], marker="o", label=f"avantage {name}")
    ax.set_xlabel("Risque par trade (%)")
    ax.set_ylabel("Probabilité de réussir les 2 phases (%)")
    ax.set_title("Challenge 2 phases (+8 % / +5 %, DD 5 % jour / 10 % total)")
    ax.grid(alpha=0.3)
    ax.legend()
    fig.tight_layout()
    fig.savefig(out / "challenge_reussite.png", dpi=110)
    plt.close(fig)


if __name__ == "__main__":
    main()
