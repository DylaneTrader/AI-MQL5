# Backtest v1.20_baseline : MarkovSessionXAU XAUUSDm M15, 2022.03.01 - 2026.10.09 (modèle 1)

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 100 000.00 |
| Profit net total | 17 732.05 |
| Profit brut | 117 715.48 |
| Perte brute | -99 983.43 |
| Facteur de profit | 1.18 |
| Espérance par trade | 71.21 |
| Facteur de récupération | 1.22 |
| Ratio de Sharpe | 1.89 |
| DD max (solde) | 12 561.63 (11.76%) |
| DD max (equity) | 14 498.38 (13.73%) |
| Trades | 249 |
| Achats (gagnés %) | 128 (25.78%) |
| Ventes (gagnées %) | 121 (15.70%) |
| Trades gagnants | 52 (20.88%) |
| Gain moyen | 2 263.76 |
| Perte moyenne | -507.53 |
| Durée max d'une position | 16:03:20 |
| Qualité de l'historique | 98% |

## Journal de l'EA

- Trades : 249 ; gagnants : 20.9% ; R moyen : +0.154

- Durée moyenne : 3.5 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 66 | 79% | 115,652.70 | +3.35 |
| SL | 183 | 0% | -97,920.65 | -1.00 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 128 | 26% | 29,793.44 | +0.48 |
| SELL | 121 | 16% | -12,061.39 | -0.19 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2022 | 55 | 20% | -509.67 | -0.00 |
| 2023 | 62 | 19% | 17,056.71 | +0.55 |
| 2024 | 56 | 18% | -5,787.91 | -0.17 |
| 2025 | 39 | 23% | 7,597.33 | +0.36 |
| 2026 | 37 | 27% | -624.41 | -0.02 |

| Cible | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| sans TP | 249 | 21% | 17,732.05 | +0.15 |

## Excursions maximales (multiples du risque initial)

MFE : plus grand gain latent atteint ; MAE : plus grande perte latente.

| Sortie | Trades | MFE moyen | MFE médian | MAE moyen | ≥ 0.5 R | ≥ 1 R | ≥ 1.5 R | ≥ 2 R | ≥ 3 R |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 66 | 4.86 | 2.97 | 0.51 | 91% | 76% | 68% | 62% | 50% |
| SL | 183 | 1.07 | 0.41 | 1.00 | 46% | 29% | 21% | 16% | 9% |
| Tous | 249 | 2.08 | 0.74 | 0.87 | 58% | 41% | 34% | 29% | 20% |

## Détail SMC

- Ordres limites posés : 434 ; exécutés : 245 ; annulés : 189 (EXPIRE 180, HORS_PLAGE 9)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 3 | 138 | 18% | -2,491.51 | -0.03 |
| 4 | 76 | 28% | 21,762.80 | +0.61 |
| 5 | 26 | 19% | 319.56 | +0.02 |
| 6 | 9 | 11% | -1,858.80 | -0.40 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 91 | 23% | 7,876.08 | +0.19 |
| MARCHE | 4 | 0% | -1,754.07 | -0.85 |
| OB | 154 | 20% | 11,610.04 | +0.16 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 29 | 34% | +1.06 | 220 | 19% | +0.04 |
| HTF | 249 | 21% | +0.15 | 0 | - | - |
| KZ | 148 | 25% | +0.30 | 101 | 15% | -0.05 |
| LIQ | 49 | 33% | +0.39 | 200 | 18% | +0.10 |
| MSS | 249 | 21% | +0.15 | 0 | - | - |
| OTE | 63 | 22% | +0.88 | 186 | 20% | -0.09 |
| POI | 81 | 10% | -0.54 | 168 | 26% | +0.49 |
| PREMIUM | 34 | 3% | -0.89 | 215 | 24% | +0.32 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 44 | 16% | 6,588.68 | +0.36 |
| 0.3-0.4 | 12 | 17% | -3,238.71 | -0.55 |
| 0.4-0.5 | 16 | 6% | -7,052.50 | -0.86 |
| 0.5-0.6 | 15 | 20% | 3,123.18 | +0.46 |
| 0.6-1.0 | 25 | 24% | 5,366.29 | +0.44 |
| 1.00 (déjà prise) | 137 | 24% | 12,945.11 | +0.18 |


![Courbe de solde](balance.png)
