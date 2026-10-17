# Liquidité de session pendant les heures de volatilité (or)

Période : 2022-03-01 -> 2025-01-01 (exclu). Niveaux : plus hauts / plus bas non liquidés des sessions terminées (10 jours, celles du jour comprises). ATR = ATR(14) M15 au départ. Hasard = même distance, trajectoires réelles des autres départs. z > 2 : effet significatif.

## Départ à 12h00 UTC (ouverture de New York), un départ par jour

### Résultats

731 départs ; distance médiane au haut non liquidé le plus proche (H1) : 1.93 ATR, au bas le plus proche (L1) : 2.32 ATR. Niveaux non liquidés à moins de 2 ATR : 0.66 au-dessus, 0.55 en dessous en moyenne.

| Événement | Observé | Hasard (niveau fictif à même distance) | Écart (z) |
|---|---:|---:|---:|
| H1 pris avant 15h | 57.7 % | 60.0 % | -1.4 |
| L1 pris avant 15h | 57.2 % | 59.1 % | -1.2 |
| H1 pris avant 20h45 | 64.6 % | 67.1 % | -1.6 |
| L1 pris avant 20h45 | 68.0 % | 68.0 % | +0.0 |
| H1 pris avant L1 | 47.9 % | 49.3 % | -0.9 |
| L1 pris avant H1 | 48.2 % | 47.6 % | +0.4 |
| Le plus proche des deux pris en premier | 71.5 % | 71.8 % | -0.2 |

Niveaux pris (tous côtés, jusqu'à 15 ATR) : en moyenne 2.15 d'ici 15h (0 : 8.8 %, 1 : 31.3 %, 2 : 27.9 %, 3 ou plus : 32.0 %), 2.76 d'ici 20h45.

Après la première prise de H1 ou L1 :

| Suite | Observé | Hasard | Écart (z) |
|---|---:|---:|---:|
| Niveau suivant du même côté pris avant le niveau opposé (continuation) | 57.0 % | 59.0 % | -1.2 |
| Niveau opposé pris avant le suivant (retour) | 23.9 % | 25.7 % | -1.1 |

### Taux de prise selon la distance

| Niveau | Distance à 12h | Jours | Pris avant 20h45 | Hasard |
|---|---|---:|---:|---:|
| haut (H1) | 0-0.5 ATR | 50 | 98.0 % | 94.9 % |
| haut (H1) | 0.5-1 ATR | 116 | 87.9 % | 88.6 % |
| haut (H1) | 1-2 ATR | 211 | 77.7 % | 77.2 % |
| haut (H1) | 2-3 ATR | 141 | 58.2 % | 62.6 % |
| haut (H1) | 3-5 ATR | 162 | 41.4 % | 46.2 % |
| haut (H1) | 5-inf ATR | 51 | 15.7 % | 28.2 % |
| bas (L1) | 0-0.5 ATR | 46 | 93.5 % | 95.7 % |
| bas (L1) | 0.5-1 ATR | 71 | 87.3 % | 89.9 % |
| bas (L1) | 1-2 ATR | 206 | 80.1 % | 81.1 % |
| bas (L1) | 2-3 ATR | 153 | 69.9 % | 68.6 % |
| bas (L1) | 3-5 ATR | 194 | 50.5 % | 51.2 % |
| bas (L1) | 5-inf ATR | 61 | 36.1 % | 28.8 % |

![Premier niveau pris](premier_niveau.png)

## Départs à chaque clôture M15 de 12h00 à 14h45

Les départs d'un même jour se chevauchent : les z sont surestimés, seule la tendance compte ici.

### Résultats

7571 départs ; distance médiane au haut non liquidé le plus proche (H1) : 2.84 ATR, au bas le plus proche (L1) : 2.88 ATR. Niveaux non liquidés à moins de 2 ATR : 0.39 au-dessus, 0.36 en dessous en moyenne.

| Événement | Observé | Hasard (niveau fictif à même distance) | Écart (z) |
|---|---:|---:|---:|
| H1 pris avant 15h | 29.8 % | 28.0 % | +4.1 |
| L1 pris avant 15h | 31.3 % | 29.5 % | +4.0 |
| H1 pris avant 20h45 | 42.4 % | 44.0 % | -3.1 |
| L1 pris avant 20h45 | 47.0 % | 46.8 % | +0.5 |
| H1 pris avant L1 | 35.4 % | 36.9 % | -2.9 |
| L1 pris avant H1 | 39.6 % | 39.3 % | +0.5 |
| Le plus proche des deux pris en premier | 54.3 % | 55.1 % | -1.4 |

Niveaux pris (tous côtés, jusqu'à 15 ATR) : en moyenne 1.03 d'ici 15h (0 : 45.8 %, 1 : 26.8 %, 2 : 15.1 %, 3 ou plus : 12.3 %), 1.73 d'ici 20h45.

Après la première prise de H1 ou L1 :

| Suite | Observé | Hasard | Écart (z) |
|---|---:|---:|---:|
| Niveau suivant du même côté pris avant le niveau opposé (continuation) | 54.5 % | 55.1 % | -1.1 |
| Niveau opposé pris avant le suivant (retour) | 11.8 % | 13.6 % | -3.9 |

