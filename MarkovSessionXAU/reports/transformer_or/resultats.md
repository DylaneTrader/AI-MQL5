# Transformer et gradient boosting : XAUUSDm

Séquences de 64 bougies M15 (16 h) + 37 variables de contexte. Cibles : direction (triple barrière +/- 1 ATR, 16 bougies) et volatilité (amplitude des 4 bougies suivantes). Modèle : 2 couches d'attention, 4 têtes, dimension 32.

## Par période de test

| période de test | points | époques | AUC Transformer | AUC gradient boosting | vol. Transformer (rang) | vol. gradient boosting (rang) | vol. dernière bougie (rang) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2023-01 -> 2023-07 | 8304 | 14 | 0.516 | 0.515 | 0.681 | 0.671 | 0.457 |
| 2023-07 -> 2024-01 | 8366 | 12 | 0.519 | 0.502 | 0.699 | 0.687 | 0.467 |
| 2024-01 -> 2024-07 | 8304 | 7 | 0.491 | 0.500 | 0.656 | 0.658 | 0.422 |
| 2024-07 -> 2025-01 | 8487 | 9 | 0.492 | 0.502 | 0.672 | 0.675 | 0.431 |

## Toutes périodes réunies : direction

Test économique : un trade à la fois, achat dans les 10 % de scores les plus hauts de l'apprentissage, vente dans les 10 % les plus bas, SL = TP = 1 ATR ou sortie à l'échéance, spread déduit.

| modèle | AUC | IC 95 % bas | IC 95 % haut | trades | gagnants | R moyen | t | PF |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Transformer | 0.505 | 0.492 | 0.516 | 2566 | 49.6% | -0.112 | -5.78 | 0.79 |
| Gradient boosting | 0.506 | 0.495 | 0.516 | 2415 | 52.1% | -0.045 | -2.27 | 0.91 |

Durée totale : 113 min.

