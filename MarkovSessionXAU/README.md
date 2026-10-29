# claude_botMT5

Expert Advisors MetaTrader 5 développés et backtestés avec Claude Code, versionnés sur MQL5 Algo Forge.

## MarkovSessionXAU : or (XAUUSD) en intraday, EURUSD et GBPUSD acceptés

### Principe

1. **Entrée : deux stratégies** (`InpStrategy`).
   - **SMC / ICT (défaut depuis la v1.10)**, selon les règles de la compétence ICT XAUUSD :
     - Déclencheur : MSS sur M15, c'est-à-dire une clôture au-delà du dernier swing après un CHoCH.
     - Entrée : ordre limite au bord du FVG de l'impulsion, ou de l'Order Block s'il n'y a pas de FVG.
       L'ordre reste valable 2 h.
     - Stop (`InpSmcSLMode`) : au-delà de l'extrême du repli plus 0,2 ATR (défaut), au-delà de la zone
       d'entrée (plus serré), ou à x ATR de l'entrée.
     - Confluences comptées (7) : biais H4 (repli H1), POI H1/H4 non mitigé, sweep d'une liquidité de session,
       MSS, OTE 61,8-79 %, Kill Zone (UTC), discount/premium H1. Il en faut 3, 5 après 17h UTC, et le biais
       HTF doit être aligné.
     - Pas d'entrée de 0h à 3h ni de 15h à 16h UTC.
     - Filtre Markov optionnel (`InpMarkovFilter`) : chaîne sur les rendements, ou chaîne sur les états de
       session (probabilité que la session aille chercher le haut ou le bas de la précédente).
   - **Markov (v1.0x)** : chaque bougie fermée du TF signal reçoit un état Baisse, Neutre ou Hausse.
     - Une chaîne d'ordre N, estimée sur 3 000 transitions glissantes, donne l'entrée au marché :
       BUY si `P(Hausse | état) ≥ 0,40` et `P(Hausse) − P(Baisse) ≥ 0,10`, SELL dans le cas symétrique.
     - Le SL vaut 1,5 × ATR(14).
2. **Sortie** (`InpTPMode`).
   - **Défaut depuis la v1.20 : pas de TP.** La position sort au SL ou à la fermeture de fin de journée. C'est le
     meilleur résultat sur 2022-2024, confirmé sur 2021 et 2025-2026 (voir les résultats).
   - **`TP_SESSION` (v1.10) :** le TP est le plus haut (BUY) ou le plus bas (SELL) d'une session précédente (Asie
     22h, Londres 7h, New York 12h, heure serveur) que le prix n'a pas repris depuis. La session en cours n'est
     jamais utilisée ; sans niveau au R:R minimum, pas de trade.
   - **`TP_FIXED_R` / `TP_SESSION_CAP` :** TP à x fois le risque, ou niveau de session plafonné à x R.
   - **`TP_SESSION_OR_NONE` (v1.30) :** niveau de liquidité le plus proche s'il existe, sinon pas de TP.
   - **Options :** break-even, fermeture partielle (plan ICT : 50 % à 1R puis break-even) et stop suiveur (points,
     ATR, ou derrière chaque nouveau swing du TF signal).
3. **Intraday** : entrées entre 1h et 19h (heure serveur, `InpEntryStartHour` / `InpEntryEndHour`), fermeture
   forcée de toutes les positions à 20h45,
   aucune position gardée la nuit. Pour l'or, les jours fériés US où il ferme plus tôt (MLK, Presidents Day,
   Memorial Day, Juneteenth, 4 juillet, Labor Day, Thanksgiving, Black Friday, 24 décembre), il n'y a plus
   d'entrée après 14h et tout est fermé à 16h30.
   - **Annonces américaines (v1.30, `InpAvoidUSDataMinutes`) :** pas d'entrée, et ordre limite annulé, à ± X
     minutes de 8h30 heure de New York (NFP, CPI, PCE), changements d'heure d'été et d'hiver compris. 10 min par
     défaut depuis la v1.31 (0 = désactivé), contre le spread et le slippage de ces minutes.
4. **Régime HMM (v1.30, `InpHmmFilter`)** : un HMM à 3 états (calme, poussée haussière, poussée baissière),
   appris hors ligne sur 2022-2024 (`Experts/HmmParams.mqh`), est filtré à chaque bougie H1. Le régime est
   journalisé à chaque setup et affiché sur le panneau. Le filtre (calme, agité, poussée dans le sens du trade ou
   à contre-sens) est désactivé par défaut : aucun n'a amélioré les résultats.
5. **Sécurité et taille**
   - **Risque :** 0,5 % du solde par trade (défaut depuis la v1.20), avec réduction optionnelle pendant un
     drawdown (`InpDDRiskThreshold`).
   - **Limites :** DD quotidien max 5 %, DD global max 10 %, filtre de spread (réglé automatiquement selon le
     symbole).
   - **Portefeuille :** plafond optionnel de positions et d'ordres pour l'ensemble des instances
     (`InpMaxPortfolioPositions`).
   - **Suivi :** journal CSV par symbole (avec confluences, géométrie du setup, excursions MFE/MAE), panneau et
     tracé des niveaux de liquidité.

**Symboles.** L'EA accepte l'or (XAUUSD, XAUUSDm, GOLD…), EURUSD et GBPUSD, une instance par graphique avec le
même magic number. Sur EURUSD et GBPUSD, la stratégie SMC perd en 2022-2024 : ne les tradez pas en l'état
(voir la recherche).

## MarkovSessionXAU_Signal : la version indicateur (prop firms)

Pour les comptes où les EA sont interdits (FundedNext à partir de 50 000 $, par exemple), l'indicateur affiche les
setups de l'EA sans jamais passer d'ordre : c'est le trader qui place l'ordre limite et le stop.

- **Mêmes setups que l'EA.** `Indicators/MarkovSessionXAU_Signal.mq5` inclut le source de l'EA avec
  `MSX_INDICATOR`, qui en retire tout le code de trading. Il n'y a qu'une logique de détection à maintenir.
- **Tableau de bord** : heure serveur et décalage UTC, fenêtre d'entrée (ou la raison de sa fermeture), biais
  H4 / H1, structure M15, dernière cassure, **recommandation** (BUY / SELL LIMIT, prix, SL, lot pour le risque
  choisi, validité, confluences), règle de sortie (pas de TP, fermeture forcée), suivi du setup comme l'EA
  (exécution, stop, expiration, fin de journée), pertes du jour et totale face aux limites de la prop firm,
  régime HMM, directives de l'analyste.
- **Alertes** (fenêtre, son, notification sur le téléphone) : nouveau setup, prix d'entrée atteint, ordre à
  annuler, stop, position à fermer en fin de journée.
- **Heure du serveur.** Les heures de l'EA sont réglées pour Exness (UTC+0). L'indicateur mesure le décalage du
  serveur et refuse de proposer des setups s'il ne correspond pas aux réglages : charger alors le preset
  `MarkovSessionXAU_Signal_UTC+2.set` ou `UTC+3.set` (générés par `tools/indicator_presets.py`). Les
  serveurs qui passent d'UTC+2 à UTC+3 au changement d'heure demandent de changer de preset deux fois par an.
- Le setup n'est évalué qu'à la clôture d'une bougie M15, à partir du moment où l'indicateur est attaché :
  il n'affiche pas les setups passés.



| Chemin | Rôle |
|---|---|
| `Experts/MarkovSessionXAU.mq5` | L'Expert Advisor |
| `Experts/HmmParams.mqh` | Paramètres du HMM de régime (fichier généré par `export_hmm.py`) |
| `Presets/MarkovSessionXAU.set` | Paramètres par défaut et plages d'optimisation (testeur MT5) |
| `tools/build.ps1` | Compilation avec MetaEditor |
| `tools/backtest.ps1` | Backtest en ligne de commande : rapport, journal des trades, résumé |
| `tools/mt5_inputs.py` | Génère le `.set` et les paramètres du testeur depuis les inputs de l'EA |
| `tools/parse_report.py` | Résume le rapport du testeur et le journal CSV de l'EA (sorties partielles regroupées, excursions) |
| `tools/research/fetch_rates.py` | Télécharge l'historique M1 en cache (`build/data`, hors dépôt) |
| `tools/research/gold_behavior.py` | Comportement intraday de l'or : volatilité, tendance, sessions, liquidité, extrêmes |
| `tools/research/ml_gold.py` | Machine learning et HMM comparés à la chaîne de Markov, méta-labeling des setups SMC |
| `tools/research/exit_study.py` | Rejeu d'autres take profits sur un backtest sans TP |
| `tools/research/liquidity_draw.py` | Niveaux de session non liquidés pendant la fenêtre de New York : prises, ordre, hasard |
| `tools/research/nearest_level_tp.py` | Le niveau de liquidité le plus proche comme take profit |
| `tools/research/hmm_regime.py` | Ce que le HMM prédit (volatilité, direction, trades selon le régime) |
| `tools/research/export_hmm.py` | Apprend le HMM et écrit `Experts/HmmParams.mqh` pour l'EA |
| `tools/research/setup_mining.py` | Recherche de configurations autour de la fenêtre de volatilité (M3, M5, M15, annonces) |
| `tools/research/transformer_gold.py` | Transformer (attention) sur les séquences de bougies, comparé au gradient boosting |
| `tools/research/sizing_study.py` | Règles de taille de position sur une même série de trades, avec bootstrap |
| `Indicators/MarkovSessionXAU_Signal.mq5` | Version indicateur : setups de l'EA affichés, sans ordre |
| `tools/indicator_presets.py` | Presets de l'indicateur pour des serveurs en UTC+0, UTC+2, UTC+3 |
| `analyste/` | Analyste Claude : directives du jour (matin) et journal (soir), voir son README |
| `tools/research/session_chain_study.py` | Chaîne de sessions et probabilité de prise de la liquidité, contre un modèle nul de même géométrie |
| `tools/research/build_session_doc.js` | Rapport Word de cette étude (bibliothèque npm docx) |
| `tools/tester/SignalHarness.mq5` | Banc d'essai de l'indicateur dans le testeur (aucun ordre) |
| `tools/research/montecarlo_2027.py` | Monte Carlo 2027 : rendement sur compte personnel et réussite d'un challenge en 2 phases |
| `tools/research/markov_edge.py` | Pouvoir prédictif du signal Markov, mesuré hors testeur |
| `tools/research/verify_tp.py` | Vérification indépendante des TP de session posés pendant un backtest |
| `reports/` | Résumés des backtests de chaque version et comptes rendus de recherche |

### Installation

Le dépôt est cloné dans `MQL5\Shared Projects\claude_botMT5` (dossier des projets Algo Forge de MetaEditor).

1. Compiler : `pwsh -File tools\build.ps1`, ou F7 dans MetaEditor. MetaEditor dépose le `.ex5` dans
   `MQL5\Experts\Shared Projects\claude_botMT5\Experts\`.
2. Dans MT5 : Navigateur → Expert Advisors → Shared Projects → claude_botMT5 → MarkovSessionXAU,
   à glisser sur un graphique XAUUSD (XAUUSDm chez Exness), en M15.
3. Activer « Trading algorithmique ».

Les heures de session sont en **heure serveur**. Exness utilise GMT+0 toute l'année ; chez un autre broker,
adaptez `InpAsiaStartHour`, `InpLondonStartHour`, `InpNYStartHour`, `InpServerGMTOffset` et les heures de fermeture.

**Petit compte.** Avec le risque par défaut de 0,5 %, le lot minimum (0,01) dépasse le risque visé quand le SL est
large, et l'EA ignore alors le trade. Sur l'or en 2026, prévoyez environ 5 000 à 10 000 $, ou augmentez
`InpRiskPercent`.

### Backtest en ligne de commande

Le terminal doit être fermé : avec `/config`, MT5 démarre, exécute le test puis se ferme.

```powershell
# identifiants facultatifs si le terminal est déjà connecté au compte ; jamais écrits dans le dépôt
$env:MT5_LOGIN = "..."; $env:MT5_PASSWORD = "..."; $env:MT5_SERVER = "..."
pwsh -File tools\backtest.ps1 -Name baseline
# plusieurs surcharges : appeler le script depuis PowerShell (pwsh -File passe la liste comme une seule chaîne)
& .\tools\backtest.ps1 -Name session_tp -Set @("InpTPMode=TP_SESSION", "InpRiskPercent=1")
& .\tools\backtest.ps1 -Name eurusd -Symbol EURUSDm -Deposit 100000
```

Les résultats bruts vont dans `build\runs\<nom>\` (ignoré par git) ; les résumés retenus sont copiés dans `reports/`.

Études hors testeur (après `fetch_rates.py`, qui lit les identifiants dans les mêmes variables d'environnement) :

```powershell
python tools\research\fetch_rates.py --symbols XAUUSDm EURUSDm GBPUSDm --from 2021-01-01
python tools\research\gold_behavior.py
python tools\research\ml_gold.py --trades build\runs\<backtest sans TP>\trades.csv
```

### Résultats

Conditions : XAUUSDm (Exness, compte démo), dépôt 2 000 $, levier 1:200, modèle « OHLC M1 », spreads historiques,
du 01/03/2022 au 09/10/2026. Le DD global est désactivé pour voir toute la courbe.

| Version | Trades | Gagnants | Facteur de profit | Profit net | DD max | Commentaire |
|---|---:|---:|---:|---:|---:|---|
| v1.00 | 1 237 | 29,6 % | 0,92 | −952 $ | 66 % | Pas d'edge : −0,04 R par trade ; positions gardées la nuit les jours fériés US |
| v1.01 | 1 228 | 29,6 % | 0,91 | −964 $ | 67 % | Jours fériés corrigés (durée max 19h45) ; toujours pas d'edge |
| v1.10 | 200 | 31,5 % | 0,99 | −24 $ | 16 % | Setups SMC, risque 1 % : à l'équilibre, DD divisé par 4 |
| v1.20 | 235 | 19,6 % | 1,15 | +237 $ | 12 % | Sans TP, risque 0,5 % : +0,14 R par trade, mais fragile (voir ci-dessous) |
| v1.30 | 235 | 19,6 % | 1,15 | +237 $ | 12 % | Identique à la v1.20 par défaut ; options HMM, annonces, TP de liquidité |
| v1.31 | 210 | 20,5 % | 1,26 | +375 $ | 9 % | Annonces de 8h30 New York évitées (± 10 min) ; seule variante sur 9 meilleure en apprentissage et en validation |

Détail : [v1.00](reports/v1.00_baseline/summary.md), [v1.01](reports/v1.01_baseline/summary.md),
[v1.10](reports/v1.10_baseline/summary.md), [v1.20](reports/v1.20_baseline/summary_2000.md). Avec un dépôt de
100 000 $, sans effet du lot minimum : 249 trades, PF 1,18, +17,7 %, DD 14 % ([détail](reports/v1.20_baseline/summary.md)).

**Chaîne de sessions et liquidité** ([rapport Word, 29/10/2026](reports/etude_chaine_sessions/Etude_chaine_sessions_XAUUSD.docx)) :

- Une session a 4 états vis-à-vis de la précédente (dedans, haut seul, bas seul, les deux). Les 6 niveaux de
  liquidité (haut et bas des 3 dernières sessions) sont emboîtés : le premier pris est toujours celui de la session
  précédente.
- La mémoire apparente de la chaîne vient de la géométrie : une fois la distance aux niveaux connue, l'état précédent
  n'apporte rien (prévision hors échantillon : AUC 0,84 pour la distance contre 0,67 pour la chaîne de l'EA).
- Les niveaux retiennent un peu le prix (prises moins fréquentes que le hasard, surtout en Asie) ; le « Judas
  swing » est moins fréquent que le hasard ; viser le niveau le plus proche n'a pas d'espérance positive.
  Filtre MKF_SESSIONS : à laisser désactivé.

**Fenêtre de volatilité de New York, liquidité, HMM, unités de temps, annonces**
([compte rendu du 11/10/2026 (4)](reports/2026-10-11_fenetre_ny.md)) :

- **Liquidité :** à 12h UTC, le niveau non liquidé le plus proche est pris en premier dans 71,5 % des cas, mais
  c'est l'effet de la distance (71,8 % pour un niveau fictif au même endroit). C'est un bon TP, pas une raison
  d'entrer (−0,03 R par trade).
- **HMM :** il reconnaît bien les régimes de volatilité, mais pas mieux que l'amplitude de l'heure écoulée, et ne
  prédit pas la direction.
- **Fenêtre 12h-15h UTC :** les entrées SMC en M5 semblaient excellentes en 2022-2024 (+0,95 R, t 2,8). Elles
  perdent 0,55 R par trade en 2025-2026 : c'était un faux positif. M3 et M5 souffrent du spread.
- **Configurations :** 5 familles × 3 unités de temps × 3 sorties autour de la fenêtre, rien de significatif. Le
  plan ICT fait moins bien que l'absence de TP.
- **Transformer :** l'attention ne prédit pas la direction (AUC 0,505). Elle prédit bien la volatilité de l'heure
  suivante (rang 0,68), mais pas mieux que le gradient boosting.

**Comportement de l'or, machine learning, gestion des positions et portefeuille**
([compte rendu du 11/10/2026 (3)](reports/2026-10-11_or_ml_gestion.md)) :

- **Comportement :** en intraday, l'or suit presque une marche aléatoire de 5 min à 4 h. Seule la volatilité est
  prévisible.
- **Liquidité :** les prises de liquidité de session ne sont suivies ni d'une continuation ni d'un retournement
  significatif, et les niveaux de session non liquidés n'attirent pas le prix.
- **Prédiction :** la chaîne de Markov, un HMM à 3 régimes, la régression logistique et le gradient boosting font
  jeu égal avec le hasard (AUC 0,49 à 0,51). Le méta-labeling des setups SMC n'améliore pas le résultat.
- **Sorties :** sortir au SL ou en fin de journée bat tous les TP fixes, le TP de session, le break-even, la
  fermeture partielle et les stops suiveurs. Le résultat est positif sur les trois périodes, mais tient à quelques
  grosses journées de tendance (t = 0,8 sur 283 trades).
- **Taille :** elle règle le drawdown sans créer d'avantage. 0,5 % par trade divise le drawdown par deux.
- **Forex :** EURUSD et GBPUSD perdent avec ces entrées (−0,17 à −0,27 R par trade).

**Les concepts SMC ont-ils une valeur ajoutée ?** ([compte rendu SMC](reports/2026-10-11_smc.md))
Oui par rapport au signal Markov, mais ils ne suffisent pas à rendre la stratégie rentable avec le TP de session.

**Signal Markov seul** ([compte rendu du 11/10/2026](reports/2026-10-11_recherche.md)) : les TP de session sont posés
correctement (80/80 vérifiés indépendamment), mais la chaîne de Markov sur les rendements discrétisés ne prédit
pas la direction de l'or.

### Historique des versions

- **v1.40 (indicateur)** : `MarkovSessionXAU_Signal`, mêmes setups que l'EA sans ordre, tableau de bord, alertes,
  presets par décalage horaire du serveur. Le code de trading de l'EA est encadré par `#ifndef MSX_INDICATOR`
  (source de l'EA inchangé par ailleurs).
- **v1.40** : directives du jour de l'analyste Claude (`InpUseDirectives`, fichier dans `Common\Files`) : arrêt
  des entrées, risque réduit, fenêtre d'annonces élargie, plafond de trades, fenêtres sans entrée. Elles ne peuvent
  que rendre l'EA plus prudent. Dossier [`analyste/`](analyste/README.md) : consignes, lancement non interactif de
  Claude Code et tâches planifiées. Désactivé par défaut : résultats identiques à la v1.31.
- **v1.31** : pas d'entrée à ± 10 min de 8h30 heure de New York par défaut (`InpAvoidUSDataMinutes = 10`).
  Sur 2021-2026 : 255 trades, +0,19 R par trade, PF 1,24 (dépôt 100 000 $). Recherche : variantes apprentissage
  2021-2024 / validation 2025-2026, Monte Carlo 2027 (compte personnel et challenge prop firm), voir
  [le plan 2027](reports/2026-10-17_plan_2027.md).
- **v1.30** : filtre de régime HMM (paramètres appris hors ligne, filtrage forward identique à Python) ; mode de
  TP « niveau de liquidité s'il existe, sinon aucun » ; évitement des annonces de 8h30 heure de New York (heure
  d'été comprise) ; outils de recherche (liquidité, HMM, configurations, Transformer). Réglages par défaut
  identiques à la v1.20 (tag `v1.20` conservé).
- **v1.20** : gestion des positions et portefeuille.
  - **Sorties :** sans TP par défaut (SL ou fin de journée) ; modes TP de session, multiple du risque ou niveau
    plafonné ; stop suiveur de structure ; break-even exprimé en R.
  - **Fermeture partielle :** le SL est protégé même quand le lot est indivisible.
  - **Stop loss SMC :** au choix swing, zone ou ATR, avec un minimum en ATR.
  - **Taille :** risque de 0,5 % par défaut, réduction optionnelle en drawdown.
  - **Symboles :** EURUSD et GBPUSD acceptés, spread et slippage réglés automatiquement, plafond de positions du
    portefeuille, journal par symbole.
  - **Journal :** excursions MFE/MAE et risque en devise.
  - **Recherche :** comportement de l'or, ML et HMM.
- **v1.10** : stratégie SMC/ICT (MSS, FVG/OB, 7 confluences de la compétence ICT XAUUSD, ordres limites),
  chaîne de Markov sur les états de session, filtre Markov au choix ; la stratégie Markov v1 reste disponible.
- **v1.01** : clôture anticipée les jours fériés US (aucune position ne passe la nuit) ; panneau signalant ces jours.
- **v1.00** : première version (signal Markov, TP de liquidité de session, SL ATR, intraday, sécurité capital).

Un backtest n'est pas une garantie : tout réglage doit être validé hors échantillon puis en démo avant le réel.
