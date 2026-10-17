# Recherche du 11/10/2026 : le signal Markov a-t-il un pouvoir prédictif sur l'or ?

Code : MarkovSessionXAU v1.01. Données : XAUUSDm (Exness démo), dépôt 2 000 $, levier 1:200,
modèle OHLC M1, spreads historiques, DD global désactivé.

## 1. Version de référence sur toute la période (01/03/2022 → 09/10/2026)

1 228 trades, 29,6 % de gagnants, facteur de profit 0,91, −964 $ (−48 %), DD max (equity) 67 %.
Résultat moyen : −0,04 R par trade. Détail : [v1.01_baseline](v1.01_baseline/summary.md).

## 2. Variantes, en échantillon seulement (01/03/2022 → 31/12/2024)

Protocole fixé avant les tests : chaque variante ne change que des paramètres. La meilleure (au moins
150 trades et un PF supérieur à 1) devait être validée une seule fois hors échantillon (2025-2026).

| Variante | Paramètres | Trades | PF | Net | DD equity | R moyen |
|---|---|---:|---:|---:|---:|---:|
| A. Référence | M15, ordre 2 | 797 | 0,87 | −1 010 $ | 67 % | −0,08 |
| B. Dérive | + filtre de dérive Markov (H = 16) | 753 | 0,87 | −987 $ | 66 % | −0,09 |
| C. H1 | signal et ATR en H1 | 254 | 0,89 | −225 $ | 17 % | −0,05 |
| D. H1 + dérive | C + filtre de dérive | 237 | 0,86 | −255 $ | 20 % | −0,07 |
| E. TP proche | TP ≤ 4 ATR | 397 | 0,84 | −608 $ | 34 % | −0,09 |
| F. Confluence | M15 + H1/H4, mode souple | 15 | 1,14 | +17 $ | 4 % | −0,05 |

Aucune variante n'est rentable ; F (15 trades en presque 3 ans) n'est pas interprétable.
Aucune n'atteint le seuil : pas de test hors échantillon.

## 3. Pouvoir prédictif du signal, hors testeur

Script : [`tools/research/markov_edge.py`](../tools/research/markov_edge.py) (même construction que l'EA).
Rendement moyen des bougies suivantes **dans le sens du signal**, en points de base, de janvier 2022 à octobre 2026,
comparé à la dérive moyenne du marché sur le même horizon. Sortie complète : [2026-10-11_markov_edge.md](2026-10-11_markov_edge.md).

| TF, ordre | Critère | Signaux | 1 bougie | 4 bougies | 16 bougies | Dérive marché à 16 |
|---|---|---:|---:|---:|---:|---:|
| M15, 2 (EA) | probabilité (EA) | 4 524 | −0,19 (t −0,7) | +0,08 (t 0,2) | +0,49 (t 0,5) | +1,18 |
| M15, 2 | écart à la base | 3 838 | −0,01 | +0,16 | +0,29 | +1,18 |
| H1, 2 | probabilité | 1 606 | −0,95 | −1,74 | +1,57 | +4,71 |
| H1, 2 | écart à la base | 508 | −1,80 (t −1,9) | −3,53 (t −1,8) | −10,38 (t −2,6) | +4,71 |

- **M15** : après un signal, le prix ne va pas plus dans le sens annoncé que s'il n'y avait pas de signal.
  Le rendement à 16 bougies (+0,5 pb) est même inférieur à la simple dérive haussière de l'or (+1,2 pb).
- **H1** : les signaux sont plutôt suivis d'un mouvement **inverse**, à toutes les années.
  C'est une piste contrarienne, pas une découverte : elle a été trouvée sur les mêmes données, parmi
  plusieurs dizaines de statistiques testées, et un t de 2,6 reste compatible avec le hasard dans ces conditions.

## 4. Vérification de la logique de TP

Script : [`tools/research/verify_tp.py`](../tools/research/verify_tp.py). Pour des entrées tirées au hasard,
le niveau de session non liquidé attendu est recalculé depuis l'historique M1, puis comparé au TP posé par l'EA.
Résultat : **60/60 conformes (v1.00) et 80/80 (v1.01)**. Les pertes ne viennent pas d'une erreur de TP.

## 5. Conclusion

Le module de TP sur la liquidité de session, l'intraday et la gestion du risque fonctionnent comme prévu.
En revanche, la chaîne de Markov sur les rendements discrétisés (Baisse / Neutre / Hausse) ne prédit pas la
direction de l'or en M15 ou en H1 : pas d'edge à exploiter sous cette forme.

Pistes, à valider hors échantillon ou en démo avant toute utilisation :

1. **États de structure de marché** au lieu des rendements : chaîne de Markov sur les événements de session
   (l'Asie reste en range, Londres prend le haut de l'Asie, New York reprend le bas de Londres…), cohérente
   avec les TP de liquidité.
2. **Hypothèse contrarienne en H1** (inverser le signal « écart à la base ») : à tester en forward sur démo
   uniquement, puisqu'elle a été repérée sur les données historiques.
3. **Markov comme filtre de régime** (volatilité, tendance ou range) plutôt que comme signal de direction.
