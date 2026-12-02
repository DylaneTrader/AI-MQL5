# Indicateurs MQL5 retrouvés

Deux indicateurs (aucun ordre passé) retrouvés sur le PC et versés tels quels, encodage et fins
de ligne d'origine. Les `.ex5` compilés restent hors dépôt (`.gitignore`) : recompiler dans
MetaEditor après copie dans `MQL5\Indicators\`.

| Fichier | Nom interne | Version | Ce qu'il fait |
|---|---|---|---|
| `ictEA.mq5` | ICT_Structures | 2.10 | Indicateur ICT / SMC multi-unités de temps : swings et structure HH/HL/LH/LL, BOS, CHoCH et MSS, order blocks, breaker blocks, FVG et FVG inversés avec seuil de mitigation, EQH/EQL, BSL/SSL, premium/discount, kill zones, biais H4/H1, plan de trade automatique (entrée, SL, TP1 à TP3) au-delà de N confluences, panneau, alertes (popup, son, e-mail, push) et export JSON facultatif |
| `Rsi_mtf_confluence.mq5` | RSI_MTF_Confluence | 1.00 | RSI sur trois unités de temps (M15, H1, H4 par défaut) ; alerte quand les trois sont ensemble en survente ou en surachat, avec entrée, stop à 1,5 ATR et objectifs à 1, 2 et 3 fois le risque |

Malgré son nom de fichier, `ictEA.mq5` est un indicateur et non un Expert Advisor. Ce n'est pas
non plus la source de `SignalEA.ex5` (« ICT Concepts EA v2.0 »), dont on n'a toujours que le binaire.

## Limites

- Aucun des deux n'a été testé statistiquement. Une confluence ou une structure ICT décrit le
  graphique ; elle ne devient un signal qu'après un test hors échantillon contre des niveaux ou
  des dates témoins, comme pour [SRZones](../SRZones/README.md).
- Le plan de trade et les niveaux SL/TP affichés sont des calculs, pas des recommandations.
  Compte démo d'abord.
