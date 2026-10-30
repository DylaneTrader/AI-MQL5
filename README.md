# AI-MQL5

Expert Advisors MetaTrader 5 développés avec Claude.

| Dossier | Bot | État |
|---|---|---|
| [MarkovSessionXAU/](MarkovSessionXAU/README.md) | Or (XAUUSD) en intraday : entrées SMC/ICT sur M15, filtres Markov et HMM, sortie au SL ou en fin de journée | v1.30. Backtest 2022-2026 : PF 1,15, +12 %, DD 12 % (avantage fragile, à valider en démo) |
| [ClaudeSignalEA/](ClaudeSignalEA/README.md) | Signal de l'API Claude confirmé par la stochastique et un HMM de régime | v4.10. Pas de backtest possible (`WebRequest` est désactivé dans le testeur MT5) |
| [SRZones/](SRZones/README.md) | Indicateur de zones de supports et résistances multi-unités de temps (aucun ordre), tableau de bord et alertes, pour Exness et FundedNext | v1.10 : profil de volume, volume par journée, lecture en quatre niveaux et setups. Étude 2022-2026 (or, EURUSD, GBPUSD) : ni les zones ni les nœuds de volume ne font mesurablement mieux que des niveaux témoins, c'est une carte et non un signal |
| [docs/](docs/) | Manuels MT5 Exness et PyMT5, article sur un agent de trading IA avec Claude Code | |

Conventions de code et règles de sécurité : [CLAUDE.md](CLAUDE.md).
