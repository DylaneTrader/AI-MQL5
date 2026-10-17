# Backtest all_news10 : MarkovSessionXAU XAUUSDm M15, 2021.02.01 - 2026.10.16 (modèle 1)

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 100 000.00 |
| Profit net total | 24 219.26 |
| Profit brut | 125 784.40 |
| Perte brute | -101 565.14 |
| Facteur de profit | 1.24 |
| Espérance par trade | 94.98 |
| Facteur de récupération | 1.32 |
| Ratio de Sharpe | 2.29 |
| DD max (solde) | 11 716.86 (10.87%) |
| DD max (equity) | 18 355.11 (16.33%) |
| Trades | 255 |
| Achats (gagnés %) | 129 (25.58%) |
| Ventes (gagnées %) | 126 (19.84%) |
| Trades gagnants | 58 (22.75%) |
| Gain moyen | 2 168.70 |
| Perte moyenne | -515.56 |
| Durée max d'une position | 16:03:20 |
| Qualité de l'historique | 91% |

## Journal de l'EA

- Trades : 255 ; gagnants : 22.7% ; R moyen : +0.193

- Durée moyenne : 3.7 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 72 | 81% | 123,918.85 | +3.23 |
| SL | 183 | 0% | -99,699.59 | -1.00 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 129 | 26% | 27,239.83 | +0.42 |
| SELL | 126 | 20% | -3,020.57 | -0.04 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2021 | 22 | 36% | 2,705.09 | +0.25 |
| 2022 | 56 | 20% | -1,005.67 | -0.02 |
| 2023 | 54 | 19% | 16,618.82 | +0.61 |
| 2024 | 50 | 18% | -5,090.49 | -0.16 |
| 2025 | 36 | 25% | 9,544.58 | +0.48 |
| 2026 | 37 | 30% | 1,446.93 | +0.07 |

| Cible | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| sans TP | 255 | 23% | 24,219.26 | +0.19 |

## Excursions maximales (multiples du risque initial)

MFE : plus grand gain latent atteint ; MAE : plus grande perte latente.

| Sortie | Trades | MFE moyen | MFE médian | MAE moyen | ≥ 0.5 R | ≥ 1 R | ≥ 1.5 R | ≥ 2 R | ≥ 3 R |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 72 | 4.67 | 2.88 | 0.52 | 92% | 76% | 67% | 61% | 49% |
| SL | 183 | 1.08 | 0.40 | 1.00 | 44% | 27% | 20% | 15% | 9% |
| Tous | 255 | 2.09 | 0.72 | 0.87 | 58% | 41% | 33% | 28% | 20% |

## Détail SMC

- Ordres limites posés : 483 ; exécutés : 251 ; annulés : 232 (EXPIRE 185, HORS_PLAGE 47)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 3 | 148 | 18% | -4,686.62 | -0.06 |
| 4 | 79 | 32% | 26,712.70 | +0.69 |
| 5 | 22 | 23% | 2,553.33 | +0.20 |
| 6 | 6 | 17% | -360.15 | -0.10 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 98 | 24% | 5,853.37 | +0.13 |
| MARCHE | 4 | 0% | -1,790.42 | -0.85 |
| OB | 153 | 22% | 20,156.31 | +0.26 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 26 | 35% | +1.10 | 229 | 21% | +0.09 |
| HTF | 255 | 23% | +0.19 | 0 | - | - |
| KZ | 143 | 27% | +0.36 | 112 | 17% | -0.02 |
| LIQ | 51 | 37% | +0.50 | 204 | 19% | +0.12 |
| MSS | 255 | 23% | +0.19 | 0 | - | - |
| OTE | 56 | 27% | +1.18 | 199 | 22% | -0.09 |
| POI | 85 | 13% | -0.43 | 170 | 28% | +0.51 |
| PREMIUM | 35 | 9% | -0.70 | 220 | 25% | +0.34 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 45 | 20% | 7,718.57 | +0.39 |
| 0.3-0.4 | 15 | 13% | -4,766.32 | -0.64 |
| 0.4-0.5 | 16 | 6% | -7,280.09 | -0.86 |
| 0.5-0.6 | 21 | 24% | 4,086.11 | +0.40 |
| 0.6-1.0 | 20 | 25% | 6,439.51 | +0.63 |
| 1.00 (déjà prise) | 138 | 26% | 18,021.48 | +0.25 |

