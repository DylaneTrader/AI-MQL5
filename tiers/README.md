# Outils tiers à évaluer

Expert Advisors publics trouvés sur le Marché MQL5, gardés ici **en fiche seulement** : les règles
du Marché interdisent de redistribuer les produits, même gratuits, et un `.ex5` du Marché est lié au
compte et à la machine. Pour les tester, les installer depuis leur page sur le PC de test.

Ce ne sont pas des développements du dépôt : aucun code source disponible, les fichiers compilés
sont chiffrés. Leur description ci-dessous vient de leur nom ; elle est à compléter avec la page du
vendeur et le premier test.

| Outil | Auteur (vendeur MQL5) | Fichier | Ce qu'il semble faire | Statut |
|---|---|---|---|---|
| Fibo 61,8 % level gold scalping orders | Sherlock 1994, © 2026 : [page vendeur](https://www.mql5.com/en/users/sherlocks2002/seller) | `Fibo_61_8_percent_level_gold_scalping_orders.ex5` | Scalping sur l'or : ordres placés au retracement de Fibonacci de 61,8 % | À tester |
| Simple Trading Manager | Yahia, © 2025 : [page vendeur](https://www.mql5.com/en/users/yahia912/seller) | `Simple_Trading_Manager.ex5` | Gestionnaire de positions (a priori : lots, stop, objectif, sans signal propre) | À tester |

## Protocole de test proposé

1. Compte démo uniquement, puis testeur de stratégie MT5 sur 2022-2026 en « chaque tick basé sur
   des ticks réels », avec le spread réel du courtier.
2. Noter facteur de profit, nombre de trades, perte maximale, et comparer à une règle simple sur la
   même période (achat-conservation de l'or, ou croisement de moyennes mobiles).
3. Refaire le test sur une période non vue (par exemple 2019-2021) avant toute conclusion.
4. Consigner les résultats et les réglages utilisés dans ce fichier.
