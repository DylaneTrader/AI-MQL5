# Backtest v1.31_baseline_2000 : MarkovSessionXAU XAUUSDm M15, 2022.03.01 - 2026.10.09 (modèle 1)

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 2 000.00 |
| Profit net total | 375.49 |
| Profit brut | 1 812.44 |
| Perte brute | -1 436.95 |
| Facteur de profit | 1.26 |
| Espérance par trade | 1.79 |
| Facteur de récupération | 1.70 |
| Ratio de Sharpe | 2.75 |
| DD max (solde) | 201.82 (9.51%) |
| DD max (equity) | 221.37 (9.22%) |
| Trades | 210 |
| Achats (gagnés %) | 103 (26.21%) |
| Ventes (gagnées %) | 107 (14.95%) |
| Trades gagnants | 43 (20.48%) |
| Gain moyen | 42.15 |
| Perte moyenne | -8.60 |
| Durée max d'une position | 14:23:20 |
| Qualité de l'historique | 98% |

## Journal de l'EA

- Trades : 210 ; gagnants : 20.5% ; R moyen : +0.202

- Durée moyenne : 3.5 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 54 | 80% | 1,785.12 | +3.67 |
| SL | 156 | 0% | -1,409.63 | -1.00 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 103 | 26% | 524.37 | +0.61 |
| SELL | 107 | 15% | -148.88 | -0.19 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2022 | 48 | 21% | -16.40 | +0.06 |
| 2023 | 53 | 19% | 350.74 | +0.62 |
| 2024 | 50 | 18% | -88.91 | -0.16 |
| 2025 | 36 | 25% | 150.43 | +0.48 |
| 2026 | 23 | 22% | -20.37 | -0.12 |

| Cible | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| sans TP | 210 | 20% | 375.49 | +0.20 |

## Excursions maximales (multiples du risque initial)

MFE : plus grand gain latent atteint ; MAE : plus grande perte latente.

| Sortie | Trades | MFE moyen | MFE médian | MAE moyen | ≥ 0.5 R | ≥ 1 R | ≥ 1.5 R | ≥ 2 R | ≥ 3 R |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 54 | 5.16 | 2.97 | 0.52 | 93% | 74% | 69% | 63% | 50% |
| SL | 156 | 1.00 | 0.38 | 1.00 | 44% | 26% | 21% | 16% | 9% |
| Tous | 210 | 2.07 | 0.69 | 0.88 | 57% | 39% | 33% | 28% | 20% |

## Détail SMC

- Ordres limites posés : 395 ; exécutés : 206 ; annulés : 189 (EXPIRE 150, HORS_PLAGE 39)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 3 | 119 | 18% | 4.65 | -0.03 |
| 4 | 66 | 27% | 350.20 | +0.66 |
| 5 | 19 | 16% | 42.16 | +0.18 |
| 6 | 6 | 17% | -21.52 | -0.10 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 72 | 19% | 63.02 | +0.12 |
| MARCHE | 4 | 0% | -22.54 | -0.85 |
| OB | 134 | 22% | 335.01 | +0.28 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 23 | 30% | +1.17 | 187 | 19% | +0.08 |
| HTF | 210 | 20% | +0.20 | 0 | - | - |
| KZ | 121 | 26% | +0.40 | 89 | 13% | -0.06 |
| LIQ | 39 | 33% | +0.48 | 171 | 18% | +0.14 |
| MSS | 210 | 20% | +0.20 | 0 | - | - |
| OTE | 52 | 25% | +1.16 | 158 | 19% | -0.11 |
| POI | 68 | 7% | -0.55 | 142 | 27% | +0.56 |
| PREMIUM | 29 | 3% | -0.87 | 181 | 23% | +0.37 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 40 | 15% | 131.13 | +0.35 |
| 0.3-0.4 | 12 | 17% | -42.68 | -0.55 |
| 0.4-0.5 | 14 | 7% | -100.97 | -0.90 |
| 0.5-0.6 | 14 | 21% | 61.11 | +0.56 |
| 0.6-1.0 | 17 | 24% | 72.88 | +0.71 |
| 1.00 (déjà prise) | 113 | 24% | 254.02 | +0.25 |

