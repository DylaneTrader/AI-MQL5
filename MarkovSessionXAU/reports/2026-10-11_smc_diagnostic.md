# Diagnostic SMC en échantillon (01/03/2022 → 31/12/2024)

Tous les MSS acceptés (`InpMinConfluences=1`, `InpRequireHTFBias=false`), pour mesurer ce que chaque concept apporte.
Analyse : [2026-10-11_smc.md](2026-10-11_smc.md).

## Statistiques du testeur

| Indicateur | Valeur |
|---|---|
| Dépôt initial | 2 000.00 |
| Profit net total | -799.29 |
| Profit brut | 2 677.84 |
| Perte brute | -3 477.13 |
| Facteur de profit | 0.77 |
| Espérance par trade | -2.14 |
| Facteur de récupération | -0.79 |
| Ratio de Sharpe | -3.79 |
| DD max (solde) | 966.54 (45.38%) |
| DD max (equity) | 1 005.83 (46.68%) |
| Trades | 373 |
| Achats (gagnés %) | 192 (33.33%) |
| Ventes (gagnées %) | 181 (22.65%) |
| Trades gagnants | 105 (28.15%) |
| Gain moyen | 25.50 |
| Perte moyenne | -12.97 |
| Durée max d'une position | 16:50:20 |
| Qualité de l'historique | 98% |

## Journal de l'EA

- Trades : 371 ; gagnants : 28.3% ; R moyen : -0.093
- R:R visé moyen (TP de session / SL) : 3.82
- Durée moyenne : 2.6 h

| Sortie | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FIN_DE_JOURNEE | 53 | 66% | 360.93 | +0.63 |
| SL | 248 | 0% | -3,230.75 | -1.00 |
| TP | 70 | 100% | 2,235.55 | +2.57 |

| Sens | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| BUY | 191 | 34% | 73.98 | +0.07 |
| SELL | 180 | 23% | -708.25 | -0.26 |

| Année | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 2022 | 122 | 26% | -504.87 | -0.25 |
| 2023 | 120 | 29% | -32.36 | -0.01 |
| 2024 | 129 | 29% | -97.04 | -0.02 |

| Cible (session) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| Asie bas | 47 | 28% | -106.63 | -0.12 |
| Asie haut | 39 | 41% | 84.75 | +0.18 |
| Londres bas | 23 | 35% | -75.05 | -0.21 |
| Londres haut | 27 | 33% | -38.51 | -0.14 |
| NY bas | 110 | 18% | -526.57 | -0.33 |
| NY haut | 125 | 31% | 27.74 | +0.08 |

## Détail SMC

- Ordres limites posés : 717 ; exécutés : 366 ; annulés : 351 (CIBLE_ATTEINTE 142, DD_JOUR 2, EXPIRE 166, HORS_PLAGE 41)

| Confluences (sur 7) | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 1 | 41 | 34% | 14.06 | +0.05 |
| 2 | 118 | 22% | -428.12 | -0.25 |
| 3 | 129 | 29% | -202.39 | -0.08 |
| 4 | 59 | 32% | -122.58 | -0.12 |
| 5 | 16 | 38% | 99.29 | +0.53 |
| 6 | 8 | 38% | 5.47 | +0.15 |

| Entrée | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| FVG | 146 | 25% | -528.41 | -0.26 |
| MARCHE | 5 | 40% | -6.39 | -0.10 |
| OB | 220 | 30% | -99.47 | +0.01 |

| Confluence | Présente : trades | gagnants | R moyen | Absente : trades | gagnants | R moyen |
|---|---:|---:|---:|---:|---:|---:|
| DISCOUNT | 37 | 38% | +0.01 | 334 | 27% | -0.10 |
| HTF | 168 | 32% | +0.04 | 203 | 26% | -0.21 |
| KZ | 177 | 31% | -0.12 | 194 | 26% | -0.07 |
| LIQ | 60 | 33% | -0.20 | 311 | 27% | -0.07 |
| MSS | 371 | 28% | -0.09 | 0 | - | - |
| OTE | 66 | 30% | +0.31 | 305 | 28% | -0.18 |
| POI | 111 | 23% | -0.21 | 260 | 31% | -0.04 |
| PREMIUM | 38 | 24% | -0.05 | 333 | 29% | -0.10 |

| P(chaîne de sessions) dans le sens du trade | Trades | Gagnants | P&L ($) | R moyen |
|---|---:|---:|---:|---:|
| 0.0-0.3 | 79 | 24% | -144.26 | -0.03 |
| 0.3-0.4 | 37 | 24% | -99.34 | -0.14 |
| 0.4-0.5 | 21 | 29% | -65.16 | -0.17 |
| 0.5-0.6 | 20 | 55% | 201.75 | +0.71 |
| 0.6-1.0 | 20 | 40% | 16.03 | +0.03 |
| 1.00 (déjà prise) | 194 | 27% | -543.29 | -0.19 |

