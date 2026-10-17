# Backtest v1.10_baseline : MarkovSessionXAU XAUUSDm M15, 2022.03.01 - 2026.10.09 (modèle 1)

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 2 000.00 |
| Profit net total | -24.50 |
| Profit brut | 2 182.76 |
| Perte brute | -2 207.26 |
| Facteur de profit | 0.99 |
| Espérance par trade | -0.12 |
| Facteur de récupération | -0.07 |
| Ratio de Sharpe | -0.16 |
| DD max (solde) | 311.64 (15.39%) |
| DD max (equity) | 333.09 (16.41%) |
| Trades | 200 |
| Achats (gagnés %) | 105 (40.95%) |
| Ventes (gagnées %) | 95 (21.05%) |
| Trades gagnants | 63 (31.50%) |
| Gain moyen | 34.65 |
| Perte moyenne | -16.11 |
| Durée max d'une position | 13:38:20 |
| Qualité de l'historique | 98% |

## Journal de l'EA

- Trades : 200 ; gagnants : 31.5% ; R moyen : -0.001
- R:R visé moyen (TP de session / SL) : 3.75
- Durée moyenne : 2.4 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 26 | 69% | 334.83 | +0.79 |
| SL | 129 | 0% | -2,164.79 | -1.00 |
| TP | 45 | 100% | 1,805.46 | +2.40 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 105 | 41% | 296.63 | +0.17 |
| SELL | 95 | 21% | -321.13 | -0.19 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2022 | 46 | 33% | -115.03 | -0.12 |
| 2023 | 47 | 32% | 153.81 | +0.19 |
| 2024 | 47 | 30% | -107.44 | -0.11 |
| 2025 | 30 | 33% | -11.88 | -0.03 |
| 2026 | 30 | 30% | 56.04 | +0.09 |

| Cible (session) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| Asie bas | 32 | 34% | 92.97 | +0.17 |
| Asie haut | 31 | 48% | 103.94 | +0.20 |
| Londres bas | 9 | 11% | -87.30 | -0.57 |
| Londres haut | 19 | 42% | 22.25 | +0.08 |
| NY bas | 54 | 15% | -326.80 | -0.35 |
| NY haut | 55 | 36% | 170.44 | +0.19 |

## Détail SMC

- Ordres limites posés : 368 ; exécutés : 197 ; annulés : 171 (CIBLE_ATTEINTE 71, EXPIRE 93, HORS_PLAGE 7)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 3 | 113 | 29% | -157.77 | -0.07 |
| 4 | 58 | 34% | 15.51 | +0.01 |
| 5 | 20 | 35% | 110.33 | +0.34 |
| 6 | 9 | 33% | 7.43 | +0.02 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 71 | 30% | -202.33 | -0.16 |
| MARCHE | 3 | 0% | -38.10 | -0.79 |
| OB | 126 | 33% | 215.93 | +0.11 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 28 | 46% | +0.28 | 172 | 29% | -0.05 |
| HTF | 200 | 32% | -0.00 | 0 | - | - |
| KZ | 115 | 37% | +0.08 | 85 | 24% | -0.11 |
| LIQ | 41 | 41% | +0.20 | 159 | 29% | -0.05 |
| MSS | 200 | 32% | -0.00 | 0 | - | - |
| OTE | 46 | 33% | +0.46 | 154 | 31% | -0.14 |
| POI | 65 | 20% | -0.31 | 135 | 37% | +0.15 |
| PREMIUM | 30 | 17% | -0.38 | 170 | 34% | +0.07 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 42 | 26% | 162.53 | +0.23 |
| 0.3-0.4 | 11 | 36% | 39.47 | +0.20 |
| 0.4-0.5 | 15 | 33% | -64.67 | -0.29 |
| 0.5-0.6 | 13 | 38% | 18.78 | +0.13 |
| 0.6-1.0 | 21 | 38% | 30.39 | +0.07 |
| 1.00 (déjà prise) | 98 | 31% | -211.00 | -0.11 |


![Courbe de solde](balance.png)
