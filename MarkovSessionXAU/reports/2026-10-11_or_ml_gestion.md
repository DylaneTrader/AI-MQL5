# Recherche du 11/10/2026 (3) : comportement de l'or, machine learning, gestion des positions et portefeuille

Code : MarkovSessionXAU v1.20. Données : Exness (compte démo), barres M1 de janvier 2021 à octobre 2026, heure serveur = UTC.

**Protocole.**
- **Apprentissage :** toutes les études et tous les choix se font sur l'échantillon d'apprentissage, du 01/03/2022 au 31/12/2024.
- **Validation :** deux périodes restent intactes jusqu'au test final, 02/2021 → 02/2022 et 01/2025 → 10/2026.
- **Règle de sélection, fixée à l'avance :** au moins 100 trades et un PF supérieur à 1 en apprentissage, puis un seul test sur chaque période de validation.

## En bref

1. **Comportement de l'or : une marche aléatoire de 5 minutes à 4 heures.** La volatilité est très prévisible (heure, annonces, persistance), mais la direction ne l'est pas.
2. **Les concepts de liquidité ne se vérifient pas statistiquement.**
   - Après la prise du haut ou du bas d'une session, le prix ne continue pas et ne se retourne pas plus que par hasard.
   - Les niveaux de session non liquidés ne sont pas atteints plus souvent qu'un niveau quelconque à la même distance. C'est pourquoi le TP de session n'apportait rien.
3. **Machine learning, HMM et chaîne de Markov font tous jeu égal avec le hasard** pour prédire la direction (AUC 0,49 à 0,51). Le gradient boosting et la régression logistique gagnent un peu plus souvent sur leurs signaux extrêmes, mais pas assez pour payer le spread.
4. **Gestion des positions : la meilleure sortie est l'absence de TP**, avec sortie au SL ou en fin de journée.
   - **Apprentissage :** +0,14 R par trade (PF 1,13).
   - **Validation :** +0,18 R en 2025-2026 et +0,03 R en 2021-2022.
   - **Robustesse : faible.** Sur 283 trades, t = 0,8 et une probabilité de 21 % que le vrai résultat soit nul ou négatif. Les 10 meilleurs trades font plus de trois fois le gain total.
   - **Autres sorties :** TP fixes, break-even, fermeture partielle et stops suiveurs font tous moins bien.
5. **Taille de position :** elle ne crée pas d'avantage, elle règle seulement le drawdown. 0,5 % par trade divise le drawdown par deux. La réduction du risque en drawdown et le Kelly fractionnaire font moins bien.
6. **Portefeuille :** la stratégie SMC perd sur EURUSD (−0,24 à −0,27 R par trade) et sur GBPUSD (−0,17 à −0,19 R). L'EA accepte désormais ces symboles, mais ne les trade pas de façon rentable en l'état.

## 1. Comportement de l'or (2022-2024)

Script : [`tools/research/gold_behavior.py`](../tools/research/gold_behavior.py) ; résultats complets : [etude_or/resultats.md](etude_or/resultats.md).

![Volatilité et dérive par heure](etude_or/heures.png)

| Question | Résultat |
|---|---|
| Tendance ou retour à la moyenne ? | Ni l'un ni l'autre. Autocorrélations nulles (M5 −0,003, M15 −0,006, H1 −0,002) et ratios de variance de 0,99 à 1,02 de 10 min à 8 h (\|z\| < 1). |
| Quand l'or bouge-t-il ? | De 12h à 15h UTC (ouverture de New York et annonces), avec une amplitude horaire de 37 à 48 pb, contre 14 à 26 pb le reste du temps. Les minutes les plus agitées sont 12h30, 14h00 et 13h30 (CPI, NFP, ISM), soit 4 à 5 fois la minute médiane. |
| La volatilité est-elle prévisible ? | Oui. L'autocorrélation de \|rendement\| H1 vaut 0,24 (une heure) et 0,14 (même heure la veille), et celle de l'amplitude du jour 0,24. |
| Une session prédit-elle la suivante ? | Très peu. Asie → New York : corrélation +0,08 (t 2,1). Les autres relations ne sont pas significatives. |
| Après la prise du haut ou du bas d'une session ? | Rien de significatif à 30 min, 2 h ou en fin de journée (\|t\| ≤ 1,2 dans les six cas). Le « Judas swing » n'apparaît pas statistiquement. |
| Quand se forment les extrêmes du jour ? | Le plus haut se forme à New York dans 58 % des cas, en Asie dans 27 % et à Londres dans 16 %. Le plus bas : 55 %, 32 % et 13 %. |
| Journées de tendance | 44 % des jours clôturent dans les 20 % extrêmes de leur amplitude, et un tiers ont un corps supérieur à 60 % de l'amplitude. |
| Dérive par heure | La hausse de l'or en 2022-2024 s'est faite surtout hors séance américaine : 20h, 21h, 23h et 2h UTC, de +0,9 à +1,5 pb par heure, t de 2,1 à 3,1. Le lundi est négatif (−15 pb, t −2,2). C'est faible au regard du spread. |

**Les niveaux de session non liquidés attirent-ils le prix ?**
- **Méthode :** à chaque clôture M15 de 1h à 19h, on compare le taux d'atteinte du niveau avant 20h45 à celui d'un niveau quelconque à la même distance.
- **Résultat :** les ratios vont de 0,90 à 1,07 entre 0 et 8 ATR, donc **aucun effet d'aimant**.
- **Niveaux très lointains (plus de 8 ATR) :** ils sont un peu plus souvent atteints que prévu (ratio 1,4), mais rarement en valeur absolue (16 à 18 %).

![Aimant](etude_or/aimant.png)

## 2. Machine learning, HMM et chaîne de Markov

Script : [`tools/research/ml_gold.py`](../tools/research/ml_gold.py) ; résultats complets : [ml_or/resultats.md](ml_or/resultats.md).

**Cible.** À chaque clôture M15 de 3h à 19h UTC, le prix touche-t-il +1 ATR avant −1 ATR, dans les 4 heures et avant 20h45 ? Un trade 1:1 sur ce signal coûte 0,09 R de spread en moyenne : il faut gagner plus de 54,5 % des trades pour être rentable.

**Validation.**
- **Walk-forward :** quatre périodes de test de 6 mois en 2023-2024, chacune apprise sur tout ce qui précède, avec un embargo d'un jour.
- **Variables :** une quarantaine, couvrant les rendements, la volatilité, l'heure, la session, la liquidité de session, la structure par swings et la chaîne de Markov de l'EA.

| Prédicteur | AUC (IC 95 %) | Trades simulés | Gagnants | R moyen (spread déduit) |
|---|---:|---:|---:|---:|
| Chaîne de Markov de l'EA | 0,498 (0,491-0,505) | 3 917 | 49,0 % | −0,105 |
| HMM gaussien à 3 régimes (H1) | 0,492 (0,480-0,502) | 2 568 | 49,0 % | −0,125 |
| Momentum 4 h | 0,501 (0,488-0,512) | 2 461 | 49,0 % | −0,103 |
| Régression logistique | 0,503 (0,490-0,516) | 2 598 | 52,7 % | −0,043 |
| Gradient boosting | 0,505 (0,494-0,514) | 2 422 | 52,0 % | −0,043 |
| Gradient boosting sans HMM | 0,506 (0,495-0,517) | 2 388 | 52,0 % | −0,043 |

- **Direction :** aucun modèle ne prédit mieux que le hasard. Les intervalles de confiance contiennent tous 0,5.
- **Signaux extrêmes :** les deux modèles d'apprentissage y gagnent 52 à 53 % du temps (contre 49 %), ce qui reste sous le seuil de 54,5 %.
- **Variables :** les plus utiles sont le niveau de volatilité, l'heure et le jour, mais leur apport est minime (perte d'AUC ≤ 0,003 quand on les mélange).
- **HMM :** il sépare un régime calme (48 % du temps, persistant) de deux régimes agités, l'un haussier (+14 pb/h) et l'autre baissier (−13 pb/h). Ces poussées durent peu (probabilité de rester de 0,39 à 0,44) : on ne les reconnaît qu'une fois commencées, et elles n'aident pas à prédire.
- **Méta-labeling des setups SMC** (439 setups, 296 testés en walk-forward) :
  - **Tri gagnant/perdant :** les modèles font un peu mieux que le hasard (AUC 0,55 à 0,59).
  - **Résultat :** les trades retenus ne rapportent pas plus que les trades écartés (+0,01 à +0,09 R contre +0,11 à +0,25 R). Les modèles reconnaissent les petits gains, pas les grosses journées qui font le résultat.

Aucun modèle ne passant le critère en apprentissage, aucun n'a été testé sur les périodes de validation.

## 3. Gestion des positions (SMC v1.10, or)

### 3.1 Rejeu des TP fixes

- **Méthode :** l'EA journalise désormais, pour chaque trade, le gain latent maximal (MFE), la perte latente maximale (MAE) et l'avance prise par le prix avant l'exécution de l'ordre limite. À partir d'un backtest sans TP, on peut donc rejouer n'importe quel TP fixe ([`tools/research/exit_study.py`](../tools/research/exit_study.py)).
- **Fiabilité :** le rejeu retrouve exactement les résultats du testeur. Pour le TP de session v1.10, on obtient 140 trades à −0,013 R dans les deux cas, et de même pour les TP fixes de 1,5, 2 et 3 R.
- **Résultats complets :** [etude_sorties/resultats.md](etude_sorties/resultats.md).

![Courbe des TP](etude_sorties/courbe_tp.png)

Sur l'or (règles v1.10), tous les TP fixes de 0,5 à 5 R perdent. Un TP proche fait même pire, à cause d'un effet propre aux ordres limites : quand le prix part d'abord dans le bon sens, l'ordre est annulé (CIBLE_ATTEINTE) avant d'être exécuté. Ne restent que les setups où le prix revient chercher l'entrée, qui sont les moins bons.

### 3.2 Variantes testées dans le testeur (01/03/2022 → 31/12/2024, risque 1 %)

| Variante | Trades | PF | R moyen | DD equity |
|---|---:|---:|---:|---:|
| TP de session (v1.10) | 140 | 0,96 | −0,013 | 17 % |
| **Sans TP : SL ou fin de journée** | **173** | **1,13** | **+0,143** | **21 %** |
| Sans TP, suiveur de structure dès 1 R (+ BE) | 173 | 1,00 | +0,023 | 22 % |
| Sans TP, suiveur 2 ATR dès 1 R (+ BE) | 173 | 0,95 | −0,013 | 23 % |
| Sans TP, break-even à 1 R | 173 | 0,90 | −0,033 | 25 % |
| TP 1 R | 96 | 0,76 | −0,129 | 14 % |
| TP 1,5 R | 123 | 0,95 | −0,023 | 14 % |
| TP 2 R | 142 | 0,91 | −0,048 | 18 % |
| TP 3 R | 160 | 0,82 | −0,116 | 25 % |
| TP de session plafonné à 2 R | 138 | 0,94 | −0,029 | 15 % |
| TP de session plafonné à 3 R | 154 | 0,86 | −0,077 | 22 % |
| Plan ICT : 50 % fermés à 1 R + BE, TP de session ≤ 3 R | 207 | 0,82 | −0,094 | 21 % |
| SL serré (bord de la zone d'entrée) + TP 2 R | 102 | 0,94 | −0,028 | 12 % |

Le break-even, la fermeture partielle et les stops suiveurs coupent justement les grosses journées de tendance qui font le résultat.

### 3.3 Validation de la variante retenue (sans TP)

| Période | Trades | PF | R moyen | DD equity | Référence v1.10 (TP de session) |
|---|---:|---:|---:|---:|---|
| 03/2022 → 12/2024 (apprentissage) | 173 | 1,13 | +0,143 | 21 % | 140 trades, −0,013 R |
| 01/2025 → 10/2026 (validation) | 76 | 1,21 | +0,180 | 14 % | 62 trades, +0,028 R |
| 02/2021 → 02/2022 (validation) | 34 | 1,02 | +0,028 | 20 % | 31 trades, +0,358 R |
| **Ensemble** | **283** | | **+0,139** (t 0,8) | | |

La variante remplit le critère sur les deux périodes de validation : PF supérieur à 1 et R moyen positif. Elle devient le réglage par défaut de la v1.20.
- **La prudence s'impose :** le résultat tient à quelques journées de tendance. Le meilleur trade vaut +18,8 R, les 10 meilleurs font plus de trois fois le gain total, et sans les 5 meilleurs le R moyen tombe à −0,15.
- **Validation par le bootstrap :** il laisse 21 % de chances que le résultat moyen réel soit nul ou négatif.
- **Indispensable avant tout argent réel :** un test sur compte démo.

### 3.4 Taille de position

Script : [`tools/research/sizing_study.py`](../tools/research/sizing_study.py). On applique plusieurs règles de risque aux 173 trades sans TP de l'apprentissage, puis on rejoue 2 000 séquences tirées au hasard. Résultats complets : [etude_taille/resultats.md](etude_taille/resultats.md).

| Règle | Rendement | DD max | Bootstrap : 5e centile | P(DD > 20 %) |
|---|---:|---:|---:|---:|
| Risque fixe 0,5 % | +10,8 % | 11,8 % | −19,9 % | 23 % |
| Risque fixe 1 % | +17,8 % | 22,3 % | −37,1 % | 86 % |
| Risque fixe 2 % | +20,1 % | 39,9 % | −63,1 % | 100 % |
| Réduit en drawdown (1 % → 0,5 % → 0,25 %) | −1,2 % | 13,7 % | −16,2 % | 7 % |
| Kelly / 4 (plafond 2 %) | −15,1 % | 21,8 % | −24,2 % | 62 % |
| Anti-martingale (1 % à 2 %) | +10,8 % | 23,6 % | −40,8 % | 92 % |

Le Kelly estimé (3 %) est trop incertain pour servir de base.
- **Réduire le risque en drawdown** coupe la taille juste avant les grosses journées qui rattrapent les pertes. La règle reste disponible (`InpDDRiskThreshold`) mais n'est pas activée.
- **Risque par défaut :** il passe à **0,5 %**. Même ainsi, il faut s'attendre à des drawdowns de 12 à 20 %. Le stop de sécurité à 10 % de DD global peut donc se déclencher.

### 3.5 Petit compte

Avec 2 000 $ et 0,5 % de risque (10 $), le lot minimum de 0,01 dépasse 1,5 fois le risque visé dès que le SL dépasse 15 $, et l'EA ignore alors le trade. Cela arrive de plus en plus avec la volatilité de 2026 :
- **Référence v1.20 à 2 000 $ :** 235 trades au lieu de 249, dont 24 au lieu de 37 en 2026.
- **Ordre de grandeur :** pour respecter 0,5 % de risque sur l'or en 2026, il faut environ 5 000 à 10 000 $.

## 4. Portefeuille XAUUSD / EURUSD / GBPUSD (01/03/2022 → 31/12/2024)

| Symbole | TP de session : trades, PF, R moyen | Sans TP : trades, PF, R moyen |
|---|---|---|
| XAUUSD | 140, 0,96, −0,013 | 173, 1,13, +0,143 |
| EURUSD | 88, 0,65, −0,267 | 129, 0,70, −0,244 |
| GBPUSD | 97, 0,75, −0,166 | 127, 0,71, −0,186 |

Sur le Forex, aucun TP fixe ne s'en sort non plus (rejeu, § 3.1).
- **Coût :** le spread y pèse plus lourd, à 7 à 15 % de l'ATR M15 contre 2,5 à 9 % pour l'or.
- **Journées de tendance :** elles y sont moins marquées que sur l'or (+2,0 à +2,2 R en moyenne pour les sorties de fin de journée, contre +3,7 R).

**Conclusion :** élargir le portefeuille n'apporte rien tant que les entrées n'ont pas d'avantage sur ces paires.

## 5. Conclusion

La gestion des positions améliore le résultat : supprimer le TP fait passer l'or de l'équilibre à environ +0,14 R par trade, y compris sur des données jamais vues. Mais elle ne crée pas d'avantage solide. Le fond du problème est ailleurs : en intraday, la direction de l'or n'est pas prévisible avec les prix seuls, et aucune des approches testées n'y parvient (règles SMC, chaîne de Markov, HMM, machine learning).

Pistes, par ordre de priorité :

1. **Forward test de la v1.20 sur le compte démo (or seulement).**
   - **Réglages :** sans TP, 0,5 % de risque.
   - **Pourquoi :** c'est le seul moyen d'accumuler des preuves sans risque. Le profil est celui d'un suivi de tendance (20 à 25 % de gagnants, longues séries de pertes).
2. **Exploiter ce qui est prévisible, la volatilité.** Concentrer les entrées sur les heures et les jours à forte expansion (ouverture de New York, annonces), où les grosses journées de tendance qui font le résultat ont lieu. Il faut alors choisir la taille et la sortie en fonction de la volatilité attendue.
3. **Dérive hors séance américaine.** La hausse de l'or de 2022-2024 s'est faite surtout entre 20h et 3h UTC. C'est une piste à tester sur les périodes de validation, mais elle dépend fortement de la tendance de fond.
4. **Horizons plus longs** (swing, plusieurs jours). Le suivi de tendance de l'or y est bien mieux documenté qu'en intraday, mais cela sort du cadre « intraday » fixé au départ.
