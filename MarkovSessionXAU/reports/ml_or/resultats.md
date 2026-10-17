# Machine learning et HMM : XAUUSDm

Cible : +/-1 ATR(14) M15 en 16 bougies au plus (avant 20h45), départ à chaque clôture M15 de 3h à 19h UTC. Échantillon d'apprentissage : 47,514 points, hausse d'abord dans 49.3% des cas ; échéance sans contact : 6.5%. Spread moyen : 0.090 R.

## Walk-forward dans l'échantillon d'apprentissage (2023 -> 2024)

### AUC par période de test (0,5 = hasard)

| période de test | points | Markov (EA) | HMM | Momentum 4 h | Logistique | Gradient boosting | Gradient boosting sans HMM |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2023-01 -> 2023-07 | 8304 | 0.501 | 0.488 | 0.507 | 0.500 | 0.510 | 0.515 |
| 2023-07 -> 2024-01 | 8366 | 0.501 | 0.503 | 0.493 | 0.517 | 0.505 | 0.501 |
| 2024-01 -> 2024-07 | 8304 | 0.476 | 0.511 | 0.507 | 0.504 | 0.501 | 0.502 |
| 2024-07 -> 2025-01 | 8487 | 0.501 | 0.501 | 0.492 | 0.497 | 0.496 | 0.503 |

### Toutes périodes de test réunies

AUC avec intervalle de confiance (bootstrap de journées). Test économique : un trade à la fois, achat quand le score est dans les 10 % les plus hauts de l'apprentissage, vente dans les 10 % les plus bas ; SL = TP = 1 ATR ou sortie à l'échéance, spread déduit, résultat en R.

| prédicteur | AUC | IC 95 % bas | IC 95 % haut | trades | gagnants | R moyen | t | PF |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Markov (EA) | 0.498 | 0.491 | 0.505 | 3917 | 49.0% | -0.105 | -6.67 | 0.81 |
| HMM | 0.492 | 0.480 | 0.502 | 2568 | 49.0% | -0.125 | -6.43 | 0.77 |
| Momentum 4 h | 0.501 | 0.488 | 0.512 | 2461 | 49.0% | -0.103 | -5.21 | 0.81 |
| Logistique | 0.503 | 0.490 | 0.516 | 2598 | 52.7% | -0.043 | -2.27 | 0.91 |
| Gradient boosting | 0.505 | 0.494 | 0.514 | 2422 | 52.0% | -0.043 | -2.20 | 0.91 |
| Gradient boosting sans HMM | 0.506 | 0.495 | 0.517 | 2388 | 52.0% | -0.043 | -2.15 | 0.91 |

### Variables les plus utiles au gradient boosting (importance par permutation)

| variable | perte d'AUC si mélangée |
|---|---:|
| atr_bp | +0.0030 |
| h_sin | +0.0025 |
| dow | +0.0017 |
| event | +0.0015 |
| r16 | +0.0010 |
| mk_edge | +0.0010 |
| rng_day | +0.0010 |
| r_day | +0.0010 |
| ema50 | +0.0008 |
| atr_ratio | +0.0005 |
| r4 | +0.0004 |
| r32 | +0.0003 |

### Régimes du HMM (dernier apprentissage)

| régime | rendement H1 moy. (pb) | amplitude H1 typique (pb) | persistance P(rester) | part du temps (apprentissage) |
|---|---:|---:|---:|---:|
| régime 0 (calme) | +0.06 | 12.3 | 0.817 | 47.9% |
| régime 1 (moyen) | +14.32 | 30.1 | 0.385 | 25.4% |
| régime 2 (agité) | -13.31 | 30.8 | 0.444 | 26.7% |

## Méta-labeling des setups SMC

439 trades du journal is_diag_notp_all ; cible : le trade finit-il gagnant ? Les variables de prix sont orientées dans le sens du trade. Apprentissage sur les trades antérieurs à chaque période de test.

| modèle | trades testés | AUC | R moyen (tous) | gardés | R moyen gardés | R moyen écartés |
|---|---:|---:|---:|---:|---:|---:|
| Gradient boosting | 296 | 0.551 | +0.095 | 193 | +0.010 | +0.254 |
| Logistique | 296 | 0.587 | +0.095 | 161 | +0.085 | +0.107 |

