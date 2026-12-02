# AI-MQL5

Expert Advisors MetaTrader 5 développés avec Claude.

| Dossier | Bot | État |
|---|---|---|
| [GoldTrendH4Regime/](GoldTrendH4Regime/README.md) | Or (XAUUSD) en H4 : suivi de tendance (cassure Donchian 55, stop suiveur 4 ATR), ventes seulement quand la tendance de fond est baissière | En démo chez Exness. 2003-2026 (Python, 3 % de risque) : PF 1,80, +10 %/an, baisse max 19 % contre 45 % pour l'or. Testeur MT5 2021-2026 : PF 2,24, +102 %, DD 11 % |
| [MarkovSessionXAU/](MarkovSessionXAU/README.md) | Or (XAUUSD) en intraday : entrées SMC/ICT sur M15, filtres Markov et HMM, sortie au SL ou en fin de journée | v1.30. Backtest 2022-2026 : PF 1,15, +12 %, DD 12 % (avantage fragile, à valider en démo) |
| [ClaudeSignalEA/](ClaudeSignalEA/README.md) | Signal de l'API Claude confirmé par la stochastique et un HMM de régime | v4.10. Pas de backtest possible (`WebRequest` est désactivé dans le testeur MT5) |
| [ClaudeAI_EA/](ClaudeAI_EA/README.md) | Signal de l'API Claude combiné à un HMM, la stochastique et la tendance D1/W1 dans un score pondéré (lignée distincte de ClaudeSignalEA) | v5.10 (réglages XAUUSD M5) et variante v5.00. Backtest possible seulement en mode technique (`Claude_Enable = false`) |
| [SRZones/](SRZones/README.md) | Indicateur de zones de supports et résistances multi-unités de temps (aucun ordre), tableau de bord et alertes, pour Exness et FundedNext | v1.10 : profil de volume, volume par journée, lecture en quatre niveaux et setups. Étude 2022-2026 (or, EURUSD, GBPUSD) : ni les zones ni les nœuds de volume ne font mesurablement mieux que des niveaux témoins, c'est une carte et non un signal |
| [indicateurs/](indicateurs/README.md) | Indicateurs retrouvés : ICT_Structures (structures ICT/SMC multi-TF, plan de trade, export JSON) et confluence RSI M15/H1/H4 avec niveaux ATR | Versés tels quels, non testés |
| [tiers/](tiers/README.md) | Fiches d'EA publics du Marché MQL5 à évaluer (Fibo 61,8 % sur l'or, Simple Trading Manager), sans binaires | À tester |
| [docs/](docs/) | Manuels MT5 Exness et PyMT5, article sur un agent de trading IA avec Claude Code | |

Conventions de code et règles de sécurité : [CLAUDE.md](CLAUDE.md).
