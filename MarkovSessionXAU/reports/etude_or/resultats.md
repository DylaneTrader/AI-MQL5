# Comportement intraday de l'or

Données : XAUUSDm_M1.parquet, 1,002,998 barres M1 du 01/03/2022 au 31/12/2024 (heure serveur = UTC). pb = point de base (0,01 %).

## 1. Volatilité et dérive par heure (UTC)

![Profil horaire](heures.png)

| heure UTC | bougies | amplitude moy. (pb) | écart-type (pb) | dérive moy. (pb) | t | dérive 2022 | dérive 2023 | dérive 2024 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | 733 | 18.15 | 13.41 | -0.37 | -0.8 | -1.42 | 0.39 | -0.25 |
| 1 | 733 | 26.32 | 19.72 | 0.43 | +0.6 | -1.46 | 1.23 | 1.21 |
| 2 | 729 | 20.07 | 13.80 | 1.05 | +2.1 | 1.28 | 0.84 | 1.08 |
| 3 | 733 | 16.60 | 10.98 | -0.16 | -0.4 | -0.25 | -0.81 | 0.56 |
| 4 | 733 | 14.23 | 9.42 | -0.61 | -1.7 | -2.28 | -0.54 | 0.73 |
| 5 | 733 | 19.19 | 13.05 | -0.36 | -0.7 | 0.55 | -0.35 | -1.12 |
| 6 | 733 | 23.28 | 15.87 | 0.70 | +1.2 | 1.73 | -0.30 | 0.82 |
| 7 | 733 | 26.36 | 17.19 | 0.53 | +0.8 | -0.38 | 1.00 | 0.82 |
| 8 | 733 | 25.35 | 16.54 | -0.53 | -0.9 | -0.56 | -0.87 | -0.17 |
| 9 | 733 | 22.62 | 14.78 | 0.97 | +1.8 | 0.47 | 1.01 | 1.35 |
| 10 | 733 | 22.18 | 15.43 | 0.27 | +0.5 | -1.61 | 0.06 | 2.06 |
| 11 | 733 | 23.15 | 15.19 | -0.09 | -0.2 | 0.74 | 0.25 | -1.13 |
| 12 | 733 | 39.57 | 28.18 | -0.33 | -0.3 | -1.22 | -0.57 | 0.66 |
| 13 | 733 | 48.45 | 31.32 | -0.41 | -0.4 | -0.06 | -0.80 | -0.33 |
| 14 | 733 | 46.80 | 32.48 | 0.20 | +0.2 | 3.16 | -0.02 | -2.08 |
| 15 | 733 | 37.27 | 25.26 | -0.68 | -0.7 | 0.15 | -1.34 | -0.73 |
| 16 | 733 | 26.92 | 17.67 | 0.42 | +0.6 | -0.90 | 0.35 | 1.59 |
| 17 | 733 | 24.10 | 17.16 | -0.67 | -1.1 | -2.80 | 0.70 | -0.24 |
| 18 | 722 | 23.08 | 17.78 | 1.09 | +1.6 | 1.05 | 0.69 | 1.52 |
| 19 | 715 | 20.50 | 16.92 | -0.28 | -0.4 | -0.63 | 0.16 | -0.42 |
| 20 | 710 | 14.74 | 10.89 | 0.90 | +2.2 | 2.13 | 0.09 | 0.67 |
| 21 | 215 | 11.14 | 7.00 | 1.48 | +3.1 | 3.10 | 0.06 | 2.00 |
| 22 | 504 | 13.77 | 9.52 | 0.29 | +0.7 | -1.32 | 1.28 | 0.93 |
| 23 | 732 | 13.87 | 11.87 | 1.30 | +3.0 | 0.70 | 1.82 | 1.29 |

### Par jour de la semaine (jour de trading de 22h à 22h)

| jour | jours | rendement moy. (pb) | t | amplitude moy. (pb) |
|---|---:|---:|---:|---:|
| lundi | 144 | -15.21 | -2.2 | 128.20 |
| mardi | 149 | 9.53 | +1.4 | 129.52 |
| mercredi | 147 | -0.78 | -0.1 | 133.43 |
| jeudi | 148 | 13.06 | +1.8 | 136.37 |
| vendredi | 145 | 12.96 | +1.5 | 144.96 |

## 2. Tendance ou retour à la moyenne

VR(q) > 1 : les mouvements se prolongent (tendance) ; VR(q) < 1 : ils se corrigent. z de Lo-MacKinlay robuste à l'hétéroscédasticité (|z| > 2 : significatif).

| TF | rendements | autocorr. lag 1 | t (autocorr.) | VR(2) | VR(4) | VR(12) | VR(48) | VR(16) | VR(8) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 5min | 200293 | -0.0028 | -1.3 | 0.997 (z -0.5) | 1.000 (z -0.0) | 1.004 (z +0.2) | 0.999 (z -0.0) | nan | nan |
| 15min | 66335 | -0.0058 | -1.5 | 0.994 (z -0.8) | 0.997 (z -0.2) | nan | nan | 0.992 (z -0.3) | nan |
| 1h | 16051 | -0.0015 | -0.2 | 0.999 (z -0.1) | 1.000 (z +0.0) | nan | nan | nan | 1.015 (z +0.5) |

## 3. Une session prédit-elle la suivante ?

| relation | jours | corrélation | t | même signe |
|---|---:|---:|---:|---:|
| Asie -> Londres | 715 | +0.019 | +0.5 | 49.9% |
| Asie -> New York | 715 | +0.078 | +2.1 | 51.9% |
| Londres -> New York | 715 | +0.013 | +0.4 | 48.8% |
| Asie + Londres -> New York | 715 | +0.064 | +1.7 | 53.0% |
| Londres 7h-8h -> Londres 8h-12h | 715 | -0.073 | -1.9 | 50.9% |
| New York 12h-13h -> 13h-20h45 | 715 | -0.044 | -1.2 | 45.7% |

## 4. Prise de la liquidité d'une session précédente

Niveaux encore intacts à l'ouverture de la session. Rendement mesuré depuis la clôture de la minute qui prend le niveau, dans le sens de la prise : positif = le prix continue, négatif = il se retourne (scénario ICT du « Judas swing »). « jours » = jours où le niveau était intact ; « prise » = part de ces jours où la session l'a pris.

| cas | jours | prise | +30 min (pb) | t 30 | +2 h (pb) | t 2h | à 20h45 (pb) | t 20h45 | continuation à 20h45 | prend aussi l'autre côté | heure médiane |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Londres prend l'Asie : haut | 715 | 50% | 0.39 | +0.6 | 0.86 | +0.7 | 2.35 | +0.6 | 48% | 9% | 7.8 |
| Londres prend l'Asie : bas | 715 | 43% | 0.04 | +0.0 | 1.94 | +1.2 | 0.06 | +0.0 | 51% | 12% | 7.8 |
| New York prend Londres : haut | 715 | 67% | -0.63 | -0.5 | 0.87 | +0.4 | 1.71 | +0.6 | 46% | 42% | 12.7 |
| New York prend Londres : bas | 715 | 69% | -0.83 | -0.7 | 1.13 | +0.6 | 0.18 | +0.1 | 49% | 35% | 13.2 |
| New York prend l'Asie : haut | 354 | 45% | 1.21 | +0.6 | 2.33 | +0.6 | 5.75 | +1.1 | 53% | 32% | 13.7 |
| New York prend l'Asie : bas | 405 | 41% | -0.28 | -0.1 | 1.51 | +0.5 | 3.51 | +0.8 | 52% | 26% | 13.8 |

## 5. Les niveaux de session non liquidés attirent-ils le prix ?

Points de départ : chaque clôture M15 de 1h à 19h. Niveau = plus haut (plus bas) non liquidé le plus proche d'une session précédente (règle des TP de la v1.10). « Attendu » = probabilité qu'un niveau quelconque à la même distance (en ATR M15) soit atteint avant 20h45.

![Aimant](aimant.png)

### Niveau haut (achat)

| distance | points | atteint | attendu | ratio |
|---|---:|---:|---:|---:|
| 0-1 ATR | 2168 | 82.7% | 82.6% | 1.00 |
| 1-2 ATR | 5966 | 67.2% | 65.7% | 1.02 |
| 2-3 ATR | 7431 | 50.5% | 52.7% | 0.96 |
| 3-5 ATR | 13694 | 36.6% | 40.7% | 0.90 |
| 5-8 ATR | 10565 | 27.7% | 27.3% | 1.02 |
| 8-inf ATR | 8455 | 17.8% | 12.1% | 1.47 |

### Niveau bas (vente)

| distance | points | atteint | attendu | ratio |
|---|---:|---:|---:|---:|
| 0-1 ATR | 1947 | 79.1% | 83.1% | 0.95 |
| 1-2 ATR | 5912 | 62.2% | 66.7% | 0.93 |
| 2-3 ATR | 7098 | 49.5% | 54.0% | 0.92 |
| 3-5 ATR | 12891 | 39.7% | 41.0% | 0.97 |
| 5-8 ATR | 11712 | 28.4% | 26.5% | 1.07 |
| 8-inf ATR | 9694 | 15.7% | 11.0% | 1.43 |

## 6. Heure des extrêmes du jour et journées de tendance

![Extrêmes](extremes.png)

| session | plus haut | plus bas |
|---|---:|---:|
| New York | 58% | 55% |
| Asie | 27% | 32% |
| Londres | 16% | 13% |

| Journées (jusqu'à 20h45) | Valeur |
|---|---:|
| jours | 733 |
| clôture dans les 20 % hauts | 21.8% |
| clôture dans les 20 % bas | 22.1% |
| corps > 60 % de l'amplitude | 33.4% |
| corps < 20 % de l'amplitude | 22.4% |
| amplitude médiane (pb) | 118 |

## 7. Persistance de la volatilité et minutes des annonces

| série | lag | autocorr. |
|---|---:|---:|
| |rendement| H1 | 1 | +0.241 |
| |rendement| H1 | 2 | +0.142 |
| |rendement| H1 | 24 | +0.137 |
| amplitude du jour | 1 | +0.239 |

| minute UTC | |rendement| M1 moy. (pb) | x minute médiane |
|---|---:|---:|
| 12:30 | 6.56 | 4.7 |
| 14:00 | 5.56 | 4.0 |
| 13:30 | 5.27 | 3.8 |
| 13:45 | 4.43 | 3.2 |
| 13:32 | 4.07 | 2.9 |
| 13:31 | 3.94 | 2.8 |
| 13:33 | 3.84 | 2.8 |
| 15:00 | 3.83 | 2.7 |
| 13:35 | 3.78 | 2.7 |
| 12:20 | 3.67 | 2.6 |

