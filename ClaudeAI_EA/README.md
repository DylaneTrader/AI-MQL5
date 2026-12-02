# ClaudeAI_EA : signal Claude, HMM, stochastique et contexte D1/W1

Expert Advisor MetaTrader 5 qui combine une analyse des bougies par l'API Claude (Anthropic) avec
trois couches techniques, réunies dans un score composite pondéré :

- **HMM** (modèle de Markov caché) à 5 niveaux, Forward-Backward, recalibré par Baum-Welch ;
- **stochastique** (filtre de surachat et de survente) ;
- **contexte multi-unités de temps** (tendance D1 et W1).

Gestion du risque : stop et objectif fixes ou en multiples d'ATR, break even, stop suiveur ATR,
plafond de trades et de perte par jour, sessions Asie, Londres et New York, arrêt le vendredi.
Les trades, statistiques et prompts sont journalisés dans `MQL5/Files/ClaudeEA/`.

Sources retrouvées sur le PC et versées telles quelles (encodage et fins de ligne d'origine).
C'est une lignée distincte de [ClaudeSignalEA](../ClaudeSignalEA/README.md) (v4.10).

## Fichiers

| Fichier | Version | Réglages par défaut |
|---|---|---|
| `ClaudeAI_EA.mq5` | 5.10 | Optimisés pour XAUUSD en M5 : SL 2,5 ATR, TP 3 ATR, lot dynamique, un trade à la fois, 10 trades et 10 % de perte max par jour, filtre stochastique désactivé |
| `variantes/HMM_ATR_ClaudeAI_EA.mq5` | 5.00 | Réglages génériques en M3 : SL 1,5 ATR, TP 2,5 ATR, lot fixe, 20 trades et 30 % de perte max par jour |

Hors réglages, la v5.10 ajoute le **mode backtest sans API** : avec `Claude_Enable = false`, la
clé API n'est plus exigée et le score repose sur le HMM, la stochastique et le contexte D1/W1
(poids redistribués). La v5.00 exige une clé même en backtest.

## Mise en route

1. Copier le fichier `.mq5` dans `MQL5\Experts\` et le compiler dans MetaEditor.
2. En trading avec Claude : *Outils > Options > Expert Advisors*, cocher « Autoriser les requêtes
   Web » et ajouter `https://api.anthropic.com`.
3. Saisir la clé dans le paramètre `ApiKey` au lancement. Elle ne doit jamais être écrite dans le
   code source.

## Limites

- Avec Claude actif, aucun backtest n'est possible : `WebRequest` est désactivé dans le testeur
  MT5. Seul le mode technique (`Claude_Enable = false`) se teste sur l'historique.
- Les réglages « optimisés XAUUSD M5 » de la v5.10 ont été choisis sur l'historique : sans test
  hors échantillon, ils ne prouvent pas un avantage.
- Compte démo d'abord. Le trading sur CFD à effet de levier comporte un risque élevé de perte en
  capital.
