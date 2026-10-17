# Backtest all_news10_2000 : MarkovSessionXAU XAUUSDm M15, 2021.02.01 - 2026.10.16 (modèle 1)

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 2 000.00 |
| Profit net total | 365.00 |
| Profit brut | 1 999.62 |
| Perte brute | -1 634.62 |
| Facteur de profit | 1.22 |
| Espérance par trade | 1.50 |
| Facteur de récupération | 1.01 |
| Ratio de Sharpe | 2.14 |
| DD max (solde) | 221.31 (10.68%) |
| DD max (equity) | 362.29 (16.41%) |
| Trades | 243 |
| Achats (gagnés %) | 122 (25.41%) |
| Ventes (gagnées %) | 121 (18.18%) |
| Trades gagnants | 53 (21.81%) |
| Gain moyen | 37.73 |
| Perte moyenne | -8.60 |
| Durée max d'une position | 14:23:20 |
| Qualité de l'historique | 91% |

## Journal de l'EA

- Trades : 243 ; gagnants : 21.8% ; R moyen : +0.183

- Durée moyenne : 3.6 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 65 | 82% | 1,972.19 | +3.42 |
| SL | 178 | 0% | -1,607.19 | -1.00 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 122 | 25% | 452.07 | +0.46 |
| SELL | 121 | 18% | -87.07 | -0.10 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2021 | 22 | 36% | 23.33 | +0.25 |
| 2022 | 56 | 20% | -48.59 | -0.02 |
| 2023 | 53 | 19% | 345.09 | +0.62 |
| 2024 | 50 | 18% | -87.50 | -0.16 |
| 2025 | 36 | 25% | 150.43 | +0.48 |
| 2026 | 26 | 23% | -17.76 | -0.10 |

| Cible | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| sans TP | 243 | 22% | 365.00 | +0.18 |

## Excursions maximales (multiples du risque initial)

MFE : plus grand gain latent atteint ; MAE : plus grande perte latente.

| Sortie | Trades | MFE moyen | MFE médian | MAE moyen | ≥ 0.5 R | ≥ 1 R | ≥ 1.5 R | ≥ 2 R | ≥ 3 R |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 65 | 4.88 | 3.05 | 0.53 | 94% | 77% | 68% | 63% | 51% |
| SL | 178 | 1.09 | 0.37 | 1.00 | 44% | 26% | 20% | 16% | 10% |
| Tous | 243 | 2.10 | 0.70 | 0.87 | 57% | 40% | 33% | 28% | 21% |

## Détail SMC

- Ordres limites posés : 460 ; exécutés : 239 ; annulés : 221 (EXPIRE 175, HORS_PLAGE 46)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 3 | 140 | 18% | -39.58 | -0.05 |
| 4 | 77 | 31% | 395.61 | +0.64 |
| 5 | 20 | 15% | 30.49 | +0.12 |
| 6 | 6 | 17% | -21.52 | -0.10 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 88 | 22% | 15.67 | +0.07 |
| MARCHE | 4 | 0% | -22.54 | -0.85 |
| OB | 151 | 23% | 371.87 | +0.27 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 25 | 32% | +1.04 | 218 | 21% | +0.08 |
| HTF | 243 | 22% | +0.18 | 0 | - | - |
| KZ | 137 | 27% | +0.39 | 106 | 15% | -0.08 |
| LIQ | 47 | 34% | +0.40 | 196 | 19% | +0.13 |
| MSS | 243 | 22% | +0.18 | 0 | - | - |
| OTE | 55 | 25% | +1.12 | 188 | 21% | -0.09 |
| POI | 79 | 10% | -0.47 | 164 | 27% | +0.50 |
| PREMIUM | 35 | 9% | -0.70 | 208 | 24% | +0.33 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 43 | 19% | 127.57 | +0.32 |
| 0.3-0.4 | 15 | 13% | -68.43 | -0.64 |
| 0.4-0.5 | 15 | 7% | -117.69 | -0.91 |
| 0.5-0.6 | 21 | 24% | 70.45 | +0.40 |
| 0.6-1.0 | 18 | 22% | 65.94 | +0.61 |
| 1.00 (déjà prise) | 131 | 25% | 287.16 | +0.26 |

