# Monte Carlo 2027 : MarkovSessionXAU v1.30 (XAUUSDm M15)

Source : `build/runs/all_news10/trades.csv`  255 trades sur 64 mois (2021-07 → 2026-10). 20 000 années simulées par scénario (bootstrap par blocs de mois calendaires, graine fixe).

## Ce que dit l'historique

| Indicateur | Valeur |
|---|---|
| Trades par mois | 4.0 |
| Gagnants | 22.7 % |
| R moyen par trade | +0.193 (erreur type 0.191, t = 1.01) |
| R par mois en moyenne | +0.77 R |
| Plus longue série de pertes | 23 trades |
| Risque par trade pour faire 5 %/mois en moyenne | 6.5 % |

## 2027 sur un compte personnel

Capital de départ : 2 000 $. Rendement sur 12 mois, drawdown max sur le solde, part des mois à +5 % ou plus.

| Avantage | Risque/trade | Médiane | 5e centile | 95e centile | P(perte) | P(≥ +60 %/an) | Mois ≥ +5 % | DD max médian | P(DD ≥ 20 %) | P(DD ≥ 50 %) | Gain médian ($) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| historique | 0.5 % | 3.8 % | -10.2 % | 23.2 % | 34.6 % | 0.0 % | 6.3 % | 6.9 % | 0.0 % | 0.0 % | +75 |
| historique | 1.0 % | 6.7 % | -19.4 % | 48.3 % | 35.8 % | 2.3 % | 19.0 % | 13.4 % | 16.0 % | 0.0 % | +133 |
| historique | 2.0 % | 9.5 % | -35.8 % | 103.8 % | 39.9 % | 15.1 % | 29.6 % | 25.4 % | 73.0 % | 1.4 % | +189 |
| historique | 6.5 % | -6.5 % | -80.4 % | 433.3 % | 52.8 % | 30.0 % | 37.7 % | 63.4 % | 100.0 % | 79.3 % | -129 |
| 2026 | 0.5 % | 1.2 % | -6.9 % | 11.7 % | 41.7 % | 0.0 % | 0.0 % | 5.0 % | 0.0 % | 0.0 % | +23 |
| 2026 | 1.0 % | 2.0 % | -13.6 % | 23.6 % | 42.7 % | 0.0 % | 10.0 % | 9.8 % | 1.6 % | 0.0 % | +40 |
| 2026 | 2.0 % | 2.4 % | -25.9 % | 49.9 % | 45.5 % | 2.8 % | 20.0 % | 18.9 % | 43.8 % | 0.0 % | +48 |
| 2026 | 6.5 % | -8.4 % | -66.8 % | 196.8 % | 55.0 % | 21.0 % | 30.0 % | 51.9 % | 99.7 % | 55.2 % | -167 |
| sans avantage | 0.5 % | -1.0 % | -14.3 % | 17.1 % | 53.9 % | 0.0 % | 6.2 % | 9.0 % | 0.9 % | 0.0 % | -19 |
| sans avantage | 1.0 % | -3.0 % | -27.2 % | 35.5 % | 56.1 % | 0.8 % | 18.8 % | 17.5 % | 37.3 % | 0.0 % | -59 |
| sans avantage | 2.0 % | -8.4 % | -47.3 % | 70.4 % | 59.5 % | 7.0 % | 26.6 % | 32.2 % | 89.0 % | 7.9 % | -168 |
| sans avantage | 6.5 % | -49.9 % | -89.8 % | 189.4 % | 74.1 % | 13.6 % | 34.4 % | 74.7 % | 100.0 % | 92.7 % | -998 |

## Challenge en 2 phases (règles FundedNext Stellar 2-Step)

Phase 1 : +8 %, phase 2 : +5 %, perte max journalière 5 % et perte max 10 % du solde initial (perte latente comprise), 5 jours de trading minimum par phase, simulation arrêtée à 36 mois.

| Avantage | Risque/trade | Réussite (2 phases) | Phase 1 seule | Échec | Toujours en cours à 36 mois | Durée médiane d'une réussite |
|---|---:|---:|---:|---:|---:|---:|
| historique | 0.25 % | 27.9 % | 0.7 % | 4.0 % | 67.4 % | 25 mois |
| historique | 0.50 % | 53.1 % | 13.2 % | 22.9 % | 10.8 % | 15 mois |
| historique | 1.00 % | 39.9 % | 22.3 % | 37.8 % | 0.0 % | 6 mois |
| historique | 1.50 % | 29.8 % | 24.8 % | 45.4 % | 0.0 % | 4 mois |
| historique | 2.00 % | 22.7 % | 25.9 % | 51.4 % | 0.0 % | 4 mois |
| historique | 3.00 % | 11.9 % | 25.7 % | 62.4 % | 0.0 % | 3 mois |
| 2026 | 0.25 % | 2.6 % | 0.0 % | 0.4 % | 97.0 % | 30 mois |
| 2026 | 0.50 % | 27.4 % | 3.8 % | 13.2 % | 55.6 % | 23 mois |
| 2026 | 1.00 % | 44.8 % | 19.8 % | 33.1 % | 2.3 % | 11 mois |
| 2026 | 1.50 % | 37.8 % | 23.9 % | 38.2 % | 0.0 % | 6 mois |
| 2026 | 2.00 % | 34.2 % | 22.5 % | 43.3 % | 0.0 % | 4 mois |
| 2026 | 3.00 % | 24.8 % | 24.8 % | 50.4 % | 0.0 % | 4 mois |
| sans avantage | 0.25 % | 9.8 % | 2.4 % | 20.6 % | 67.2 % | 25 mois |
| sans avantage | 0.50 % | 27.2 % | 19.8 % | 46.0 % | 7.0 % | 15 mois |
| sans avantage | 1.00 % | 23.2 % | 24.6 % | 52.2 % | 0.0 % | 6 mois |
| sans avantage | 1.50 % | 18.2 % | 24.8 % | 57.0 % | 0.0 % | 4 mois |
| sans avantage | 2.00 % | 14.2 % | 24.3 % | 61.5 % | 0.0 % | 3 mois |
| sans avantage | 3.00 % | 5.5 % | 20.7 % | 73.8 % | 0.0 % | 3 mois |

