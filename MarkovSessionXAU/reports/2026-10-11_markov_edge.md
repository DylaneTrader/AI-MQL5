# Sortie de tools/research/markov_edge.py (11/10/2026)

Commande : `python tools/research/markov_edge.py --tf M15 H1 --orders 1 2` (XAUUSDm, janvier 2022 à octobre 2026).
Rendements en points de base, dans le sens du signal. "abs" = critère de l'EA ; "excess" = écart à la fréquence de base de la fenêtre.

### XAUUSDm M15, ordre 1

| Critère | Signaux (achat / vente) | h | Rendement moyen dans le sens du signal (pb) | t | Dérive du marché (pb) |
|---|---|---:|---:|---:|---:|
| abs | 2132 / 0 | 1 | -0.21 | -0.40 | +0.07 |
| abs | 2132 / 0 | 4 | +0.83 | +0.79 | +0.29 |
| abs | 2132 / 0 | 16 | +2.56 | +1.43 | +1.18 |
| excess | 52 / 0 | 1 | +0.10 | +0.08 | +0.07 |
| excess | 52 / 0 | 4 | +2.59 | +1.12 | +0.29 |
| excess | 52 / 0 | 16 | -1.76 | -0.18 | +1.18 |

- abs, rendement à 4 bougies dans le sens du signal, par année : 2022 : +1.12 (n=481), 2023 : -0.56 (n=132), 2024 : +0.70 (n=92), 2025 : -0.43 (n=275), 2026 : +1.19 (n=1152)
- excess, rendement à 4 bougies dans le sens du signal, par année : 2022 : +2.59 (n=52)

### XAUUSDm M15, ordre 2

| Critère | Signaux (achat / vente) | h | Rendement moyen dans le sens du signal (pb) | t | Dérive du marché (pb) |
|---|---|---:|---:|---:|---:|
| abs | 3338 / 1186 | 1 | -0.19 | -0.70 | +0.07 |
| abs | 3338 / 1186 | 4 | +0.08 | +0.15 | +0.29 |
| abs | 3338 / 1186 | 16 | +0.49 | +0.49 | +1.18 |
| excess | 1823 / 2015 | 1 | -0.01 | -0.06 | +0.07 |
| excess | 1823 / 2015 | 4 | +0.16 | +0.40 | +0.29 |
| excess | 1823 / 2015 | 16 | +0.29 | +0.38 | +1.18 |

- abs, rendement à 4 bougies dans le sens du signal, par année : 2022 : +1.10 (n=993), 2023 : -0.28 (n=913), 2024 : +0.77 (n=472), 2025 : +0.51 (n=857), 2026 : -0.97 (n=1289)
- excess, rendement à 4 bougies dans le sens du signal, par année : 2022 : +0.71 (n=804), 2023 : -0.67 (n=1107), 2024 : +1.04 (n=576), 2025 : +0.22 (n=730), 2026 : +0.05 (n=621)

### XAUUSDm H1, ordre 1

| Critère | Signaux (achat / vente) | h | Rendement moyen dans le sens du signal (pb) | t | Dérive du marché (pb) |
|---|---|---:|---:|---:|---:|
| abs | 807 / 0 | 1 | -0.49 | -0.29 | +0.29 |
| abs | 807 / 0 | 4 | -3.76 | -1.28 | +1.18 |
| abs | 807 / 0 | 16 | -5.06 | -0.80 | +4.71 |

- abs, rendement à 4 bougies dans le sens du signal, par année : 2024 : -4.00 (n=316), 2025 : -9.47 (n=89), 2026 : -2.31 (n=402)

### XAUUSDm H1, ordre 2

| Critère | Signaux (achat / vente) | h | Rendement moyen dans le sens du signal (pb) | t | Dérive du marché (pb) |
|---|---|---:|---:|---:|---:|
| abs | 1450 / 156 | 1 | -0.95 | -0.99 | +0.29 |
| abs | 1450 / 156 | 4 | -1.74 | -0.91 | +1.18 |
| abs | 1450 / 156 | 16 | +1.57 | +0.39 | +4.71 |
| excess | 392 / 116 | 1 | -1.80 | -1.87 | +0.29 |
| excess | 392 / 116 | 4 | -3.53 | -1.83 | +1.18 |
| excess | 392 / 116 | 16 | -10.38 | -2.58 | +4.71 |

- abs, rendement à 4 bougies dans le sens du signal, par année : 2022 : -1.34 (n=153), 2023 : -7.43 (n=114), 2024 : -5.49 (n=188), 2025 : -0.59 (n=483), 2026 : -0.64 (n=668)
- excess, rendement à 4 bougies dans le sens du signal, par année : 2022 : -1.10 (n=204), 2023 : -2.72 (n=146), 2024 : -45.87 (n=4), 2025 : -7.03 (n=45), 2026 : -6.16 (n=109)

