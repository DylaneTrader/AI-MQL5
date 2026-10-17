# Recherche du 11/10/2026 (4) : fenêtre de volatilité de New York, liquidité, HMM, unités de temps, annonces

Code : MarkovSessionXAU v1.30. Or (XAUUSDm, Exness démo), barres M1 de 2021 à 2026, heure serveur = UTC.

**Protocole**
- **Apprentissage :** du 01/03/2022 au 31/12/2024.
- **Validation :** 02/2021 → 02/2022 et 01/2025 → 10/2026.
- **Règle fixée avant les tests de la grille de l'EA :** au moins 60 positions en apprentissage, un PF supérieur à 1, et le meilleur t. La configuration retenue passe un seul test sur chaque période de validation, avec un PF supérieur à 1 et un R moyen positif exigés sur les deux.
- **Limite :** la répartition par heure des trades v1.20 sur les périodes de validation avait été regardée avant cette série. Les variantes M15 de la fenêtre ne sont donc pas tout à fait « aveugles » ; les variantes M5 et M3 le sont.

## En bref

1. **Liquidité.**
   - **Fréquence :** à 12h UTC, le niveau non liquidé le plus proche (haut ou bas) est pris en premier dans 71,5 % des cas, et au moins un niveau tombe avant 15h dans 91 % des jours.
   - **Cause :** c'est exactement ce que donne la distance seule (71,8 % pour un niveau fictif au même endroit).
   - **Comme TP :** il est réaliste, mais ne crée pas d'avantage (−0,03 R avec le SL au niveau opposé).
2. **HMM.**
   - **Régimes :** il distingue bien un régime calme (48 % du temps) et des poussées agitées. Il prédit la volatilité de l'heure suivante (corrélation de rang 0,56), mais pas mieux que l'amplitude de l'heure écoulée.
   - **Direction :** il ne la prédit pas.
   - **Comme filtre :** aucun gain cohérent sur les trades.
3. **Fenêtre 12h-15h UTC et unité de temps** (entrées SMC de l'EA).
   - **En apprentissage :** M5 sort du lot (+0,95 R par trade sans TP, t 2,8 ; +0,39 R avec le plan ICT et un runner, t 2,3).
   - **En 2025-2026 :** **la validation échoue nettement** (−0,55 R, t −4,1). C'était un faux positif.
   - **Autres unités de temps :** M3 tourne autour de zéro, M15 donne +0,33 R sur 57 trades (t 1,0).
4. **Recherche de configurations autour de la fenêtre** (5 familles × M3/M5/M15 × 3 sorties, soit 57 évaluations).
   - **Résultat :** rien de significatif.
   - **M3 et M5 font moins bien que M15 :** le spread y pèse 2 à 3 fois plus lourd en R.
   - **Plan ICT :** il fait moins bien que l'absence de TP.
   - **Continuation après annonce :** la seule famille positive en apprentissage (t ≤ 1,2) n'est pas confirmée en validation.
5. **Annonces de 8h30 heure de New York.**
   - **Fréquence :** une réaction forte un jour sur trois environ (29 % des jours).
   - **Évitement :** éviter d'entrer autour de la publication n'a pas d'effet net en backtest. Il reste une option de protection pour le réel (spread, slippage).
6. **Transformer (attention).** Il ne prédit pas la direction (AUC 0,505, intervalle contenant 0,5). Il prédit bien la volatilité (rang 0,68), mais pas mieux que le gradient boosting.
7. **v1.30.** Par défaut, elle reproduit exactement la v1.20. Elle ajoute :
   - le filtre HMM ;
   - un TP au niveau de liquidité s'il existe ;
   - l'évitement des annonces américaines (heure d'été comprise) ;
   - les outils de recherche.

## 1. Liquidité de session pendant les heures de volatilité

Script : [`tools/research/liquidity_draw.py`](../tools/research/liquidity_draw.py) ; résultats : [etude_liquidite/resultats.md](etude_liquidite/resultats.md).

Niveaux : plus hauts et plus bas des sessions terminées (Asie, Londres, New York, sur 10 jours, celles du jour comprises), pas encore dépassés. Départ à 12h00 UTC, 731 jours (2022-2024).
« Hasard » : un niveau fictif à la même distance (en ATR), sur les trajectoires réelles des autres jours.

| Événement | Observé | Hasard |
|---|---:|---:|
| Haut le plus proche (H1) pris avant 15h | 57,7 % | 60,0 % |
| Bas le plus proche (L1) pris avant 15h | 57,2 % | 59,1 % |
| H1 pris avant 20h45 | 64,6 % | 67,1 % |
| L1 pris avant 20h45 | 68,0 % | 68,0 % |
| **Le plus proche des deux pris en premier** | **71,5 %** | **71,8 %** |
| Après la première prise, niveau suivant du même côté pris avant le niveau opposé | 57,0 % | 59,0 % |

- **Nombre de niveaux pris avant 15h :** 2,15 en moyenne. Au moins un tombe dans 91 % des jours, trois ou plus dans 32 %.
- **Selon la distance du niveau,** il est pris avant 20h45 dans 88 % des cas à 0,5-1 ATR, 78 % à 1-2 ATR, 60 % à 2-3 ATR et 45 % à 3-5 ATR, comme le hasard.

![Premier niveau pris](etude_liquidite/premier_niveau.png)

**Comme take profit** ([niveau_proche_tp.md](etude_liquidite/niveau_proche_tp.md)). Chaque jour à 12h, un trade est pris vers le niveau le plus proche, avec ce niveau pour TP :

| SL | TP atteint | R:R moyen | R moyen (spread déduit) |
|---|---:|---:|---:|
| Au niveau opposé | 71,8 % | 0,41 | −0,03 |
| À même distance que le TP (1:1) | 47,6 % | 1,00 | −0,19 |
| À 1 ATR | 46,5 % | 1,28 | −0,13 |

Le niveau le plus proche est un TP probable parce qu'il est proche, mais le gain est petit face au SL. Il convient comme deuxième objectif d'un plan de gestion, pas comme raison d'entrer.

## 2. Le HMM prédit-il le régime ?

Script : [`tools/research/hmm_regime.py`](../tools/research/hmm_regime.py) ; résultats : [etude_hmm/resultats.md](etude_hmm/resultats.md). HMM gaussien à 3 états sur les bougies H1, probabilités filtrées (causales), en walk-forward sur 2023-2024.

| Régime | Rendement H1 moyen | Amplitude H1 typique | Durée moyenne | Part du temps |
|---|---:|---:|---:|---:|
| Calme | +0,1 pb | 12 pb | 5,5 h | 48 % |
| Poussée haussière | +14,3 pb | 30 pb | 1,6 h | 25 % |
| Poussée baissière | −13,3 pb | 31 pb | 1,8 h | 27 % |

- **Volatilité.** Le régime agité persiste (environ 81 % de chances de le rester), mais la direction de la poussée change souvent : depuis une poussée haussière, la suivante est aussi souvent baissière.
- **Comparaison avec des mesures simples.**

  | Prédicteur de l'amplitude de l'heure suivante | Corrélation de rang |
  |---|---:|
  | Amplitude de l'heure écoulée | 0,58 |
  | P(régime agité) du HMM | 0,56 |
  | Profil horaire | 0,46 |
  | ATR | 0,19 |

  Le HMM n'ajoute rien à une régression qui utilise déjà l'amplitude de l'heure écoulée, le profil horaire et l'ATR (R² de 0,375 avec ou sans lui).
- **Direction des 3 heures suivantes :** AUC de 0,49 à 0,50, c'est-à-dire le hasard.
- **Trades selon le régime à l'entrée :** les résultats sont contradictoires.

  | Sortie | Calme | Poussée dans le sens du trade | Poussée à contre-sens |
  |---|---:|---:|---:|
  | Sans TP (v1.20) | +0,16 R (63 trades) | −0,09 R (43) | +1,57 R (12) |
  | Plan ICT | −0,28 R (57) | +0,01 R (39) | +0,46 R (10) |

  Dans la fenêtre M5, tous les régimes sont positifs en apprentissage. Aucun filtre ne s'impose.

Le HMM est intégré à la v1.30 : paramètres appris sur 2022-2024 ([`export_hmm.py`](../tools/research/export_hmm.py) → `Experts/HmmParams.mqh`), filtre forward à chaque bougie H1. Ses probabilités sont identiques à celles de Python (écart ≤ 0,005, l'arrondi du journal). Il sert de filtre optionnel (`InpHmmFilter`, désactivé par défaut) et le régime est journalisé à chaque setup.

## 3. Fenêtre 12h-15h UTC, unité de temps et gestion (testeur MT5)

Entrées SMC de la v1.10 (MSS, FVG/OB, confluences), autorisées seulement de 12h à 15h UTC. Période 2022-2024, risque 0,5 %.

| Unité de temps | Sortie | Positions | Gagnantes | R moyen | Médiane | t | PF |
|---|---|---:|---:|---:|---:|---:|---:|
| M15 | sans TP | 57 | 32 % | +0,33 | −1,00 | +1,0 | 1,54 |
| M15 | plan ICT, reste au niveau suivant | 54 | 50 % | +0,08 | −0,02 | +0,5 | 1,18 |
| M15 | plan ICT, reste jusqu'au soir | 57 | 51 % | +0,18 | 0,00 | +1,0 | 1,40 |
| **M5** | **sans TP** | **128** | 36 % | **+0,95** | −1,00 | **+2,8** | 2,52 |
| M5 | plan ICT, reste au niveau suivant | 114 | 51 % | +0,18 | +0,36 | +1,5 | 1,38 |
| M5 | plan ICT, reste jusqu'au soir | 128 | 52 % | +0,39 | +0,38 | +2,3 | 1,82 |
| M3 | sans TP | 222 | 23 % | +0,06 | −1,00 | +0,4 | 1,07 |
| M3 | plan ICT, reste au niveau suivant | 209 | 47 % | +0,01 | −1,00 | +0,1 | 1,02 |
| M3 | plan ICT, reste jusqu'au soir | 223 | 47 % | −0,03 | −1,00 | −0,3 | 0,94 |

**Validation de M5** (configuration retenue, sans TP ; le plan ICT avec runner est montré à titre indicatif) :

| Période | Positions | Sans TP : R moyen (t) | Plan ICT, runner : R moyen (t) |
|---|---:|---:|---:|
| 2022-2024 (apprentissage) | 128 | +0,95 (+2,8) | +0,39 (+2,3) |
| 01/2025 → 10/2026 | 82 | **−0,55 (−4,1)** | −0,23 (−2,0) |
| 02/2021 → 02/2022 | 29 | +0,60 (+1,3) | +0,43 (+1,5) |

Le critère échoue sur 2025-2026. Ce n'est pas un artefact d'exécution : le SL médian reste à 1,5 ATR M5 (7,4 $ en 2025-2026 contre 2,5 $), et le spread ne représente que 3,5 % du SL.
- **Pourquoi l'apprentissage semblait si bon :** les excursions sont les mêmes qu'en apprentissage (39 % des trades atteignent +1 R), mais le résultat tient au petit nombre de trades qui courent jusqu'au soir. En 2022-2024, quelques trades à +14, +19 et +24 R faisaient le résultat ; en 2025-2026, seuls 12 trades sur 82 ont tenu jusqu'au soir.
- **C'est le faux positif attendu** après de nombreuses variantes : un t de 2,8 en apprentissage, puis une perte nette sur des données neuves.

## 4. Recherche de configurations autour de la fenêtre

Script : [`tools/research/setup_mining.py`](../tools/research/setup_mining.py). Résultats :
- [apprentissage](etude_setups/resultats_2022-03_2025-01.md) ;
- validation [2025-2026](etude_setups/resultats_2025-01_2026-10.md) et [2021-2022](etude_setups/resultats_2021-02_2022-03.md).

**Méthode.** Fenêtre de déclenchement : 8h-11h heure de New York (12h-15h UTC l'été, 13h-16h UTC l'hiver), calée sur les publications de 8h30. Les sorties sont simulées minute par minute selon l'ordre des prix du testeur, avec le spread compté et deux spreads de plus dans les minutes d'annonce.

| Famille | Meilleure unité de temps | R moyen, plan ICT | R moyen, sans TP | Commentaire |
|---|---|---:|---:|---|
| Prise du niveau le plus proche puis retour (clôture ou MSS) | M15 | −0,07 | −0,03 | perd en M3 et M5 (t jusqu'à −3,7) |
| Cassure du niveau puis retest | M15 | −0,03 | −0,04 | |
| Cassure du range de Londres | M15 | −0,04 à −0,08 | +0,03 à +0,08 | |
| Silver bullet (prise de liquidité, puis FVG entre 10h et 11h) | M5 | −0,08 | −0,10 | |
| Annonce : repli à 50 % de l'impulsion | M1 | −0,15 | +0,02 | |
| **Annonce : continuation à 8h45** | M1 | **+0,05** | **+0,17** | 148 trades, t ≤ 1,2, positif les trois années |

**Validation de la continuation après annonce :**

| Période | Trades | Plan ICT | Sans TP |
|---|---:|---:|---:|
| 2025-2026 | 42 | −0,19 R | +0,03 R |
| 2021-2022 | 16 | +0,23 R | +1,14 R |

Elle n'est pas confirmée.

**Constats généraux.**
- **Unités de temps courtes :** M3 et M5 font moins bien que M15 dans toutes les familles. Les SL y sont plus serrés, donc le spread pèse plus lourd en R.
- **Plan ICT :** fermer la moitié à 1R réduit la variance, mais coupe les grosses journées qui font le résultat ; il fait presque toujours moins bien que l'absence de TP.

## 5. Annonces macro (NFP, CPI, PCE, FOMC)

Le testeur MT5 n'a pas accès au calendrier économique. Les publications de 8h30 heure de New York sont donc repérées par la réaction du prix : l'amplitude de 8h30-8h35 doit être au moins 3 fois celle des blocs de 5 minutes de 8h00-8h25. Cela concerne 212 jours sur 733 (29 %) en 2022-2024.

| Trades sans les entrées de 8h15-9h15 (heure de NY) | Entrées retirées | R moyen avant | R moyen après |
|---|---:|---:|---:|
| v1.20 (M15, toute la journée) | 31 | +0,14 | +0,17 |
| Fenêtre, M15 | 27 | +0,33 | +0,47 |
| Fenêtre, M5 | 56 | +0,95 | +0,74 |

Les effets sont petits et de signes opposés. En revanche, les spreads historiques du testeur sous-estiment probablement le slippage réel de ces minutes. La v1.30 ajoute donc l'option `InpAvoidUSDataMinutes` : pas d'entrée, et ordre limite annulé, à ± X minutes de 8h30 heure de New York, changements d'heure d'été et d'hiver compris. Elle est conseillée en réel, avec par exemple 10 minutes.

Le FOMC (14h heure de NY, soit 18h ou 19h UTC) tombe après la fenêtre d'entrée ; une position encore ouverte le traverse jusqu'à la fermeture de 20h45.

## 6. Transformer (attention)

Script : [`tools/research/transformer_gold.py`](../tools/research/transformer_gold.py) ; résultats : [transformer_or/resultats.md](transformer_or/resultats.md).

**Modèle.**
- **Entrées :** les 64 dernières bougies M15 (16 h) — forme de la bougie en ATR, rendement, heure, session, spread — et 37 variables de contexte (celles de `ml_gold.py`).
- **Architecture :** 2 couches d'attention, 4 têtes, dimension 32.
- **Cibles apprises ensemble :** la direction (triple barrière à ± 1 ATR, 16 bougies) et la volatilité (amplitude des 4 bougies suivantes).

**Validation.** Même walk-forward que `ml_gold.py` (4 périodes de test de 6 mois en 2023-2024), avec arrêt précoce. Référence : gradient boosting sur les variables de contexte. Calcul : 113 min sur ce PC.

| Période de test | AUC direction : Transformer | Gradient boosting | Volatilité (rang) : Transformer | Gradient boosting | Dernière bougie seule |
|---|---:|---:|---:|---:|---:|
| 2023, 1er semestre | 0,516 | 0,515 | 0,68 | 0,67 | 0,46 |
| 2023, 2e semestre | 0,519 | 0,502 | 0,70 | 0,69 | 0,47 |
| 2024, 1er semestre | 0,491 | 0,500 | 0,66 | 0,66 | 0,42 |
| 2024, 2e semestre | 0,492 | 0,502 | 0,67 | 0,68 | 0,43 |

**Direction, toutes périodes réunies.**

| Modèle | AUC (IC 95 %) | Trades | R moyen, spread déduit |
|---|---:|---:|---:|
| Transformer | 0,505 (0,492-0,516) | 2 566 | −0,11 |
| Gradient boosting | 0,506 (0,495-0,516) | 2 415 | −0,05 |

- **Direction :** l'attention ne trouve pas d'avantage, comme les autres modèles.
- **Volatilité :** les deux modèles prédisent bien l'amplitude de l'heure suivante (corrélation de rang 0,68 contre 0,45 pour la dernière bougie seule), mais le Transformer n'apporte rien de plus que le gradient boosting.
- **Suite :** le critère fixé avant le résultat n'est pas rempli (borne basse de l'AUC au-dessus de 0,5 et test économique positif), donc pas de test hors échantillon.

## 7. Conclusion

- **Aucun avantage directionnel robuste en intraday.** Les idées de cette série (fenêtre de volatilité, liquidité la plus proche, HMM, unités de temps courtes, configurations ICT, annonces, Transformer) n'en donnent pas sur l'or une fois validées hors échantillon.
- **Ce qui est solide est descriptif.** On sait quand l'or bouge, quels niveaux seront probablement pris, et dans quel régime de volatilité on se trouve.
- **Ce qui ne l'est pas, c'est la direction.**
- **La v1.20 reste la version de référence** (sans TP, risque 0,5 %), positive sur les trois périodes mais fragile (t 0,8).
- **La leçon de M5 :** un t de 2,8 en apprentissage, obtenu après de nombreuses variantes, a perdu 0,55 R par trade sur 2025-2026. Sans la discipline de validation, cette configuration aurait été adoptée.
