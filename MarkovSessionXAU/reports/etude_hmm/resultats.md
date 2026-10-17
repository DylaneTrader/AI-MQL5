# Le HMM prédit-il le régime de l'or ?

HMM gaussien à 3 états sur les bougies H1 (rendement, log-amplitude), probabilités filtrées (le HMM ne voit que le passé), appris en walk-forward : 4 périodes de test de 6 mois en 2023-2024, apprentissage à partir du 2022-03-01. Résultats sur 11,819 bougies H1 de test.

## 1. Les régimes (dernier apprentissage)

| Régime | Rendement H1 moyen (pb) | Amplitude H1 typique (pb) | P(rester) | Durée moyenne | Part du temps |
|---|---:|---:|---:|---:|---:|
| calme | +0.1 | 12 | 0.82 | 5.5 h | 48% |
| poussée haussière | +14.3 | 30 | 0.39 | 1.6 h | 25% |
| poussée baissière | -13.3 | 31 | 0.44 | 1.8 h | 27% |

## 2. Volatilité à venir

| Prédicteur | Amplitude de l'heure suivante (rang) | Amplitude des 3 heures suivantes (rang) |
|---|---:|---:|
| P(régime agité) du HMM | +0.559 | +0.399 |
| ATR H1 (14) | +0.190 | +0.115 |
| Amplitude moyenne de l'heure (profil) | +0.459 | +0.239 |
| Amplitude de l'heure écoulée | +0.580 | +0.414 |

Régression de log(amplitude de l'heure suivante) : R² = 0.375 avec ATR + profil horaire + heure écoulée, 0.375 en ajoutant les probabilités du HMM (même échantillon de test).

## 3. Direction

Direction des 3 heures suivantes : AUC 0.493 pour P(poussée haussière) - P(poussée baissière), 0.499 pour le rendement prédit par le HMM (0,5 = hasard).

## 4. À l'ouverture de New York (12h UTC)

Corrélation de rang entre P(régime agité) à 12h et l'amplitude 12h-15h : +0.188 (516 jours).

| Régime à 12h | Jours | Amplitude 12h-15h médiane (pb) | Niveaux de session pris avant 15h |
|---|---:|---:|---:|
| calme | 292 | 67 | 2.43 |
| poussée baissière | 114 | 76 | 2.09 |
| poussée haussière | 110 | 71 | 1.80 |

## 5. Trades selon le régime

**SMC sans TP** (is_diag_notp, trades des périodes de test du walk-forward) :

| Régime à l'entrée | Trades | Gagnants | R moyen |
|---|---:|---:|---:|
| agité, dans le sens | 43 | 30% | -0.091 |
| agité, à contre-sens | 12 | 33% | +1.570 |
| calme | 63 | 8% | +0.158 |

**SMC plan ICT** (x_ict, trades des périodes de test du walk-forward) :

| Régime à l'entrée | Trades | Gagnants | R moyen |
|---|---:|---:|---:|
| agité, dans le sens | 39 | 46% | +0.009 |
| agité, à contre-sens | 10 | 60% | +0.457 |
| calme | 57 | 35% | -0.279 |

**SMC tous les MSS sans TP** (is_diag_notp_all, trades des périodes de test du walk-forward) :

| Régime à l'entrée | Trades | Gagnants | R moyen |
|---|---:|---:|---:|
| agité, dans le sens | 106 | 26% | -0.117 |
| agité, à contre-sens | 31 | 23% | +0.189 |
| calme | 159 | 16% | +0.218 |

