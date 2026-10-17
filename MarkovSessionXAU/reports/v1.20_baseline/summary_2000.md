# Backtest v1.20_baseline_2000 : MarkovSessionXAU XAUUSDm M15, 2022.03.01 - 2026.10.09 (modèle 1)

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 2 000.00 |
| Profit net total | 237.09 |
| Profit brut | 1 852.17 |
| Perte brute | -1 615.08 |
| Facteur de profit | 1.15 |
| Espérance par trade | 1.01 |
| Facteur de récupération | 0.95 |
| Ratio de Sharpe | 1.61 |
| DD max (solde) | 221.23 (10.88%) |
| DD max (equity) | 250.20 (11.86%) |
| Trades | 235 |
| Achats (gagnés %) | 121 (25.62%) |
| Ventes (gagnées %) | 114 (13.16%) |
| Trades gagnants | 46 (19.57%) |
| Gain moyen | 40.26 |
| Perte moyenne | -8.55 |
| Durée max d'une position | 14:23:20 |
| Qualité de l'historique | 98% |

## Journal de l'EA

- Trades : 235 ; gagnants : 19.6% ; R moyen : +0.140

- Durée moyenne : 3.3 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 58 | 79% | 1,822.31 | +3.62 |
| SL | 177 | 0% | -1,585.22 | -1.00 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 121 | 26% | 476.46 | +0.52 |
| SELL | 114 | 13% | -239.37 | -0.26 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2022 | 55 | 20% | -43.05 | -0.00 |
| 2023 | 61 | 20% | 323.47 | +0.57 |
| 2024 | 56 | 18% | -97.75 | -0.17 |
| 2025 | 39 | 23% | 121.35 | +0.36 |
| 2026 | 24 | 17% | -66.93 | -0.26 |

| Cible | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| sans TP | 235 | 20% | 237.09 | +0.14 |

## Excursions maximales (multiples du risque initial)

MFE : plus grand gain latent atteint ; MAE : plus grande perte latente.

| Sortie | Trades | MFE moyen | MFE médian | MAE moyen | ≥ 0.5 R | ≥ 1 R | ≥ 1.5 R | ≥ 2 R | ≥ 3 R |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 58 | 5.14 | 3.05 | 0.52 | 93% | 76% | 69% | 64% | 52% |
| SL | 177 | 1.08 | 0.41 | 1.00 | 46% | 29% | 22% | 17% | 9% |
| Tous | 235 | 2.08 | 0.74 | 0.88 | 58% | 40% | 34% | 29% | 20% |

## Détail SMC

- Ordres limites posés : 408 ; exécutés : 231 ; annulés : 177 (EXPIRE 168, HORS_PLAGE 9)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 3 | 128 | 17% | -2.85 | -0.03 |
| 4 | 74 | 27% | 292.49 | +0.57 |
| 5 | 24 | 12% | -4.12 | -0.06 |
| 6 | 9 | 11% | -48.43 | -0.40 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 80 | 20% | 51.37 | +0.15 |
| MARCHE | 4 | 0% | -22.54 | -0.85 |
| OB | 151 | 20% | 208.26 | +0.16 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 28 | 32% | +1.00 | 207 | 18% | +0.02 |
| HTF | 235 | 20% | +0.14 | 0 | - | - |
| KZ | 141 | 24% | +0.31 | 94 | 13% | -0.11 |
| LIQ | 45 | 29% | +0.28 | 190 | 17% | +0.11 |
| MSS | 235 | 20% | +0.14 | 0 | - | - |
| OTE | 62 | 21% | +0.81 | 173 | 19% | -0.10 |
| POI | 75 | 7% | -0.60 | 160 | 26% | +0.49 |
| PREMIUM | 33 | 3% | -0.88 | 202 | 22% | +0.31 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 42 | 14% | 98.16 | +0.28 |
| 0.3-0.4 | 11 | 9% | -70.57 | -0.75 |
| 0.4-0.5 | 15 | 7% | -110.25 | -0.91 |
| 0.5-0.6 | 14 | 21% | 29.33 | +0.56 |
| 0.6-1.0 | 23 | 22% | 49.41 | +0.41 |
| 1.00 (déjà prise) | 130 | 23% | 241.01 | +0.20 |


![Courbe de solde](balance_2000.png)
