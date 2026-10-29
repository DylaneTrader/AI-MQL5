//+------------------------------------------------------------------+
//|                                           MarkovSessionXAU.mq5   |
//|                                   Copyright 2026, DylaneTrader   |
//|                   https://forge.mql5.io/41810428/claude_botMT5   |
//+------------------------------------------------------------------+
//| EA intraday : or (XAUUSD), EURUSD et GBPUSD, une instance par     |
//| graphique, même magic number pour tout le portefeuille.           |
//|                                                                  |
//| 1. Entrée, deux stratégies (InpStrategy)                         |
//|    SMC (ICT) : cassure de structure sur le TF signal (MSS après  |
//|    un CHoCH), ordre limite au bord du FVG ou de l'Order Block de |
//|    l'impulsion, SL au-delà de l'extrême du repli. Sept           |
//|    confluences comptées : biais H4 (repli H1), POI HTF touché,   |
//|    sweep d'une liquidité de session, MSS, OTE, Kill Zone,        |
//|    discount / premium H1 ; trois minimum (cinq après 17h UTC).   |
//|    Filtre Markov optionnel : chaîne sur les rendements, ou       |
//|    chaîne sur les états de session (quelle liquidité la session  |
//|    va chercher).                                                 |
//|    Markov (v1.0x) : chaque bougie fermée reçoit un état Baisse,  |
//|    Neutre ou Hausse ; une chaîne d'ordre N estimée sur une       |
//|    fenêtre glissante donne le signal, entrée au marché.          |
//|                                                                  |
//| 2. Sortie (InpTPMode) : par défaut depuis la v1.20, aucun TP ;    |
//|    la position sort au SL ou à la fermeture de fin de journée    |
//|    (meilleur résultat 2022-2024, confirmé en 2021 et 2025-2026). |
//|    Mode v1.10 (TP_SESSION) : TP = plus haut (BUY) ou plus bas    |
//|    (SELL) d'une session précédente (Asie, Londres, New York) que |
//|    le prix n'a pas dépassé depuis ; la session en cours n'est    |
//|    jamais utilisée ; niveau le plus proche au R:R minimum, sinon |
//|    pas de trade. Autres modes : multiple fixe du risque, niveau  |
//|    de session plafonné. Break-even, fermeture partielle et stop  |
//|    suiveur (points, ATR ou structure) sont disponibles.          |
//|                                                                  |
//| 3. Stop loss : au-delà du swing, de la zone d'entrée ou à x ATR  |
//|    en SMC ; ATR x multiplicateur (ou fixe en points) en Markov.  |
//|    Taille : % du capital risqué, réduit pendant un drawdown.     |
//|                                                                  |
//| 4. Intraday : entrées dans une plage horaire, fermeture forcée   |
//|    de toutes les positions en fin de journée (aucun overnight),  |
//|    avancée à 16h30 les jours fériés US (clôture anticipée).      |
//|    Option : pas d'entrée autour de 8h30 heure de New York        |
//|    (NFP, CPI, PCE), heure d'été comprise.                        |
//|                                                                  |
//| 5. Régime HMM (option) : HMM à 3 états appris hors ligne         |
//|    (HmmParams.mqh), filtré à chaque bougie H1 : calme, poussée   |
//|    haussière, poussée baissière.                                 |
//+------------------------------------------------------------------+
#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
#property copyright   "Copyright 2026, DylaneTrader"
#property link        "https://forge.mql5.io/41810428/claude_botMT5"
#property version     "1.40"
#property description "EA intraday XAUUSD / EURUSD / GBPUSD : setups SMC/ICT (MSS, FVG, OB, 7 confluences) et filtre par chaîne de Markov."
#property description "Sortie au SL ou en fin de journée (défaut) ; autres modes : liquidité de session (v1.10), multiple du risque, plafond, stop suiveur."
#property description "Fermeture forcée en fin de journée : aucune position gardée la nuit."
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#endif // MSX_INDICATOR
#include "HmmParams.mqh"   // HMM de régime appris hors ligne (tools/research/export_hmm.py)

#define EA_NAME    "MarkovSessionXAU"
#define EA_VERSION "1.40"

// États élémentaires de la chaîne
#define MK_DOWN 0
#define MK_FLAT 1
#define MK_UP   2

// Événements de structure (SMC)
#define EV_BOS   1
#define EV_CHOCH 2
#define EV_MSS   3

// États d'une session par rapport à la précédente (chaîne de sessions)
#define SS_INSIDE 0   // ni le haut ni le bas de la session précédente pris
#define SS_HIGH   1   // haut pris seulement
#define SS_LOW    2   // bas pris seulement
#define SS_BOTH   3   // haut et bas pris

//+------------------------------------------------------------------+
//| Énumérations                                                      |
//+------------------------------------------------------------------+
enum ENUM_DISPLAY_MODE
{
   DISPLAY_CHART_ONLY = 0,   // Niveaux sur le graphique seulement
   DISPLAY_PANEL_ONLY = 1,   // Panneau seulement
   DISPLAY_BOTH       = 2    // Les deux
};

enum ENUM_SL_MODE
{
   SL_ATR          = 0,   // SL = ATR x multiplicateur
   SL_FIXED_POINTS = 1    // SL fixe en points
};

enum ENUM_LOT_MODE
{
   LOT_FIXED        = 0,   // Lot fixe
   LOT_BALANCE_STEP = 1,   // Palier de capital
   LOT_RISK_PERCENT = 2    // % du capital risqué
};

enum ENUM_TRAIL_MODE
{
   TRAIL_NONE         = 0,   // Pas de trailing
   TRAIL_FIXED_POINTS = 1,   // Distance fixe en points
   TRAIL_ATR          = 2,   // Distance = ATR x multiplicateur
   TRAIL_STRUCTURE    = 3    // Derrière chaque nouveau swing du TF signal
};

enum ENUM_TP_MODE
{
   TP_SESSION         = 0,   // Liquidité de session non liquidée la plus proche (sinon pas de trade)
   TP_FIXED_R         = 1,   // Multiple fixe du risque (InpTPRR)
   TP_SESSION_CAP     = 2,   // Liquidité de session, plafonnée à InpTPRR (InpTPRR sans niveau)
   TP_NONE            = 3,   // Aucun TP : stop (suiveur) ou fin de journée
   TP_SESSION_OR_NONE = 4    // Liquidité de session la plus proche si elle existe, sinon aucun TP
};

enum ENUM_HMM_FILTER
{
   HMM_OFF      = 0,   // Aucun
   HMM_CALM     = 1,   // Régime calme seulement
   HMM_AGITATED = 2,   // Régime agité seulement (poussée haussière ou baissière)
   HMM_ALIGNED  = 3,   // Poussée dans le sens du trade
   HMM_COUNTER  = 4    // Poussée contre le sens du trade
};

enum ENUM_SMC_SL
{
   SMC_SL_SWING = 0,   // Au-delà de l'extrême du repli (swing)
   SMC_SL_ZONE  = 1,   // Au-delà de la zone d'entrée (FVG / OB), plus serré
   SMC_SL_ATR   = 2    // Entrée -/+ ATR x InpSLAtrMult
};

enum ENUM_CONFLUENCE_MODE
{
   CONFLUENCE_STRICT      = 0,   // 3/3 TFs alignés
   CONFLUENCE_SOUPLE      = 1,   // Higher + (Medium ou Lower)
   CONFLUENCE_HIGHER_ONLY = 2,   // Higher seul
   CONFLUENCE_DISABLED    = 3    // Lower seul (pas de confluence)
};

enum ENUM_STRATEGY
{
   STRAT_MARKOV = 0,   // Markov seul (v1.0x) : entrée au marché sur signal
   STRAT_SMC    = 1    // SMC / ICT : MSS + FVG/OB + confluences
};

enum ENUM_SMC_TRIGGER
{
   TRIGGER_MSS       = 0,   // MSS uniquement (confirmation après un CHoCH)
   TRIGGER_CHOCH_MSS = 1    // CHoCH ou MSS
};

enum ENUM_SMC_ENTRY
{
   ENTRY_FVG    = 0,   // Limite au bord du FVG de l'impulsion (repli sur l'OB)
   ENTRY_OB     = 1,   // Limite au bord de l'Order Block
   ENTRY_OTE    = 2,   // Limite au niveau OTE 70,5 %
   ENTRY_MARKET = 3    // Au marché, à la clôture de la cassure
};

enum ENUM_MARKOV_FILTER
{
   MKF_OFF      = 0,   // Aucun
   MKF_RETURNS  = 1,   // Chaîne sur les rendements : doit pencher dans le sens du trade
   MKF_SESSIONS = 2    // Chaîne sur les états de session : proba d'aller chercher la liquidité visée
};

//+------------------------------------------------------------------+
//| STRATÉGIE                                                         |
//+------------------------------------------------------------------+
input group "=== Stratégie ==="
input ENUM_STRATEGY      InpStrategy     = STRAT_SMC;  // Stratégie d'entrée
input ENUM_MARKOV_FILTER InpMarkovFilter = MKF_OFF;    // Filtre Markov appliqué aux setups SMC

//+------------------------------------------------------------------+
//| 0. CHAÎNE DE MARKOV                                               |
//+------------------------------------------------------------------+
input group "=== 0. Chaîne de Markov ==="
input int    InpMarkovOrder    = 2;      // Ordre de la chaîne (nb de bougies dans l'état, 1 à 3)
input int    InpTrainBars      = 3000;   // Fenêtre d'apprentissage (nb de transitions)
input double InpNeutralK       = 0.4;    // Bande neutre = k x |rendement| moyen
input int    InpMinStateObs    = 50;     // Observations minimales de l'état courant
input double InpProbMin        = 0.40;   // Probabilité minimale de la direction
input double InpEdgeMin        = 0.10;   // Écart minimal P(direction) - P(opposé)
input double InpLaplaceAlpha   = 1.0;    // Lissage de Laplace des transitions
input bool   InpUseDriftFilter = false;  // Filtre : dérive Markov sur H bougies dans le sens du trade
input int    InpDriftHorizon   = 16;     // Horizon H de la dérive (bougies du TF signal)

//+------------------------------------------------------------------+
//| 0b. SESSIONS & CIBLES DE LIQUIDITÉ (TP)                           |
//+------------------------------------------------------------------+
input group "=== 0b. Sessions & cibles de liquidité (TP) ==="
input int    InpAsiaStartHour       = 22;   // Début session Asie (heure serveur)
input int    InpLondonStartHour     = 7;    // Début session Londres (heure serveur)
input int    InpNYStartHour         = 12;   // Début session New York (heure serveur)
input int    InpSessionLookbackDays = 10;   // Profondeur de recherche des sessions (jours)
input double InpMinRR               = 1.0;  // R:R minimum (distance TP / distance SL)
input double InpMaxTPAtrMult        = 0.0;  // Distance TP max en ATR (0 = illimitée)
input int    InpTPOffsetPoints      = 0;    // Décalage du TP en points (>0 = au-delà du niveau)

//+------------------------------------------------------------------+
//| 0c. CONCEPTS SMC / ICT                                            |
//+------------------------------------------------------------------+
input group "=== 0c. Concepts SMC / ICT ==="
input ENUM_SMC_TRIGGER InpSmcTrigger        = TRIGGER_MSS; // Déclencheur : cassure de structure du TF signal
input ENUM_SMC_ENTRY   InpSmcEntry          = ENTRY_FVG;   // Point d'entrée
input int              InpSwingLookbackLTF  = 3;           // Swings du TF signal : bougies de chaque côté
input int              InpSwingLookbackHTF  = 2;           // Swings H1 / H4 : bougies de chaque côté
input bool             InpRequireHTFBias    = true;        // Exiger le biais H4 (repli H1) dans le sens du trade
input int              InpMinConfluences    = 3;           // Confluences minimum (sur 7)
input int              InpMinConfluencesPM  = 5;           // Confluences minimum à partir de 17h UTC (NY PM)
input double           InpSmcSLBufferATR    = 0.2;         // Marge du SL au-delà de l'extrême (x ATR)
input double           InpSmcMaxSLAtr       = 4.0;         // Distance SL max (x ATR, 0 = illimitée)
input int              InpPendingBars       = 8;           // Durée de vie de l'ordre limite (bougies du TF signal)
input int              InpSweepLookbackBars = 16;          // Fenêtre du sweep de liquidité avant la cassure (bougies)
input int              InpServerGMTOffset   = 0;           // Heure serveur - UTC (h) pour les Kill Zones (0 chez Exness)
input int              InpSessionWindow     = 750;         // Chaîne de sessions : nb de sessions d'apprentissage
input double           InpSessionProbMin    = 0.50;        // Chaîne de sessions : proba min. d'aller chercher la liquidité visée

//+------------------------------------------------------------------+
//| 0d. RÉGIME HMM                                                    |
//+------------------------------------------------------------------+
// HMM gaussien à 3 états (calme, poussée haussière, poussée baissière) sur les bougies H1 (rendement,
// amplitude), appris hors ligne sur 2022-2024 (HmmParams.mqh) ; l'EA filtre en continu (algorithme forward).
input group "=== 0d. Régime HMM ==="
input ENUM_HMM_FILTER InpHmmFilter     = HMM_OFF; // Filtre de régime
input double          InpHmmCalmProb   = 0.5;     // Régime calme si P(calme) >= seuil
input int             InpHmmWarmupBars = 500;     // Bougies H1 de chauffe du filtre au démarrage

//+------------------------------------------------------------------+
//| 1. RISK MANAGEMENT                                                |
//+------------------------------------------------------------------+
// TP : aucun par défaut (sortie au SL ou en fin de journée) ; TP_SESSION = comportement v1.10 (voir le
// groupe 0b pour le R:R minimum et le plafond en ATR).
// SL : InpSmcSLMode pour les setups SMC ; InpSLMode / InpSLPoints / InpSLAtrMult pour le mode Markov.
input group "=== 1. Risk Management (SL / TP) ==="
input ENUM_TP_MODE InpTPMode      = TP_NONE;      // Take profit
input double       InpTPRR        = 2.0;          // TP en multiple du risque (modes R et plafond)
input ENUM_SMC_SL  InpSmcSLMode   = SMC_SL_SWING; // Stop loss des setups SMC
input double       InpSmcMinSLAtr = 0.0;          // SL SMC minimum (x ATR, 0 = aucun)
input ENUM_SL_MODE InpSLMode      = SL_ATR;       // Mode de calcul du SL (stratégie Markov)
input int          InpSLPoints    = 5000;         // SL fixe en points (5000 pts = 5 $ sur XAUUSD 3 décimales)
input int          InpATRPeriod   = 14;           // Période ATR (TF signal)
input double       InpSLAtrMult   = 1.5;          // SL = ATR x multiplicateur (Markov, et SMC en mode ATR)

//+------------------------------------------------------------------+
//| 2. POSITION SIZING                                                |
//+------------------------------------------------------------------+
input group "=== 2. Position Sizing ==="
input ENUM_LOT_MODE InpLotMode     = LOT_RISK_PERCENT; // Mode de calcul du lot
input double        InpLotFixed    = 0.01;             // Lot fixe
input double        InpLotPerStep  = 0.01;             // Lot par palier de capital
input double        InpStepBalance = 1000;             // Taille du palier ($)
input double        InpRiskPercent = 0.5;              // Risque par trade (% du solde)
input double        InpDDRiskThreshold = 0.0;          // Risque réduit si DD depuis le pic d'equity >= X % (0 = jamais)
input double        InpDDRiskFactor    = 0.5;          // Multiplicateur du risque pendant ce drawdown

//+------------------------------------------------------------------+
//| 3. POSITION MANAGEMENT                                            |
//+------------------------------------------------------------------+
input group "=== 3. Position Management ==="
input int             InpMaxTradesSameDirection = 1;     // Positions max dans le même sens
input int             InpMaxTradesPerDay        = 0;     // Trades max par jour (0 = illimité)
input bool            InpEnableBreakEven        = false; // Activer le break-even
input double          InpBETriggerR             = 1.0;   // BE déclenché à X fois le risque initial (R)
input double          InpBEOffsetR              = 0.0;   // Offset du BE au-delà de l'entrée (x R)
input ENUM_TRAIL_MODE InpTrailMode              = TRAIL_NONE; // Mode de trailing stop
input double          InpTrailStartR            = 1.0;   // Trailing actif à partir de X R
input int             InpTrailDistPoints        = 3000;  // Distance de trailing (points, mode fixe)
input double          InpTrailAtrMult           = 1.5;   // Distance de trailing = ATR x mult
input bool            InpEnablePartialClose     = false; // Activer la fermeture partielle
input double          InpPartialAtR             = 1.0;   // Fermeture partielle à X R
input double          InpPartialPercent         = 50.0;  // % du volume fermé
input bool            InpMoveSLAfterPartial     = true;  // SL au prix d'entrée après le partiel (aussi si le lot est indivisible)

//+------------------------------------------------------------------+
//| 4. MULTI-TIMEFRAME                                                |
//+------------------------------------------------------------------+
input group "=== 4. Multi-Timeframe ==="
input ENUM_TIMEFRAMES      InpTfLower        = PERIOD_M15;  // TF du signal Markov et de l'ATR (Lower)
input ENUM_TIMEFRAMES      InpTfMedium       = PERIOD_H1;   // TF Medium (confluence)
input ENUM_TIMEFRAMES      InpTfHigher       = PERIOD_H4;   // TF Higher (confluence)
input ENUM_CONFLUENCE_MODE InpConfluenceMode = CONFLUENCE_DISABLED; // Mode de confluence des signaux Markov

//+------------------------------------------------------------------+
//| 5. AFFICHAGE                                                      |
//+------------------------------------------------------------------+
input group "=== 5. Affichage ==="
input ENUM_DISPLAY_MODE InpDisplayMode = DISPLAY_BOTH;   // Mode d'affichage
input int               InpPanelX      = 20;             // Position X du panneau
input int               InpPanelY      = 30;             // Position Y du panneau
input color             InpColorHigh   = clrDeepSkyBlue; // Couleur des hauts non liquidés
input color             InpColorLow    = clrOrangeRed;   // Couleur des bas non liquidés

//+------------------------------------------------------------------+
//| 6. FILTRES TEMPORELS (INTRADAY)                                   |
//+------------------------------------------------------------------+
input group "=== 6. Filtres temporels (intraday) ==="
input int    InpEntryStartHour       = 1;     // Entrées autorisées à partir de (heure serveur)
input int    InpEntryEndHour         = 19;    // Plus aucune entrée à partir de (heure serveur)
input int    InpDailyCloseHour       = 20;    // Fermeture forcée quotidienne : heure (serveur)
input int    InpDailyCloseMinute     = 45;    // Fermeture forcée quotidienne : minute
input bool   InpEnableForceClose     = true;  // Fermer toutes les positions en fin de journée
input bool   InpTradeMonday          = true;  // Trader le lundi
input bool   InpTradeTuesday         = true;  // Trader le mardi
input bool   InpTradeWednesday       = true;  // Trader le mercredi
input bool   InpTradeThursday        = true;  // Trader le jeudi
input bool   InpTradeFriday          = true;  // Trader le vendredi
input string InpNewsExclusionWindows = "";    // Fenêtres sans entrée "HH:MM-HH:MM,HH:MM-HH:MM"
input int    InpAvoidUSDataMinutes   = 10;    // Pas d'entrée à +/- X min de 8h30 heure de New York (NFP, CPI, PCE ; 0 = non)
input bool   InpUSHolidayEarlyClose  = true;  // Jours fériés US : clôture anticipée de l'or
input int    InpHolidayLastEntryHour = 14;    // Jours fériés US : plus aucune entrée à partir de (heure serveur)
input int    InpHolidayCloseHour     = 16;    // Jours fériés US : fermeture forcée, heure (serveur)
input int    InpHolidayCloseMinute   = 30;    // Jours fériés US : fermeture forcée, minute

//+------------------------------------------------------------------+
//| 7. FILTRES MARCHÉ                                                 |
//+------------------------------------------------------------------+
input group "=== 7. Filtres marché ==="
input int    InpMaxSpreadPoints   = 0;            // Spread max en points (0 = auto : or 500 = 0,50 $, Forex 30 = 3 pips)
input int    InpMaxSlippagePoints = 0;            // Slippage max en points (0 = auto : or 100, Forex 20)
input int    InpMaxPortfolioPositions = 0;        // Positions + ordres en attente max, tous symboles du magic (0 = illimité)
input long   InpMagicNumber       = 20261011;     // Magic number de l'EA
input string InpComment           = "MarkovXAU";  // Commentaire des ordres

//+------------------------------------------------------------------+
//| 8. SÉCURITÉ CAPITAL                                               |
//+------------------------------------------------------------------+
input group "=== 8. Sécurité capital ==="
input bool   InpEnableDDLimit      = true;   // Activer les limites de drawdown
input double InpMaxDailyDDPercent  = 5.0;    // DD max quotidien (% du solde de début de jour)
input double InpMaxGlobalDDPercent = 10.0;   // DD max global (% du pic d'equity, 0 = désactivé)
input bool   InpEnableProfitTarget = false;  // Stopper les entrées après l'objectif du jour
input double InpDailyProfitPercent = 3.0;    // Objectif de profit quotidien (%)

//+------------------------------------------------------------------+
//| 9. LOGGING & NOTIFICATIONS                                        |
//+------------------------------------------------------------------+
input group "=== 9. Logging & Notifications ==="
input bool   InpEnableCsvLog      = true;                          // Journal CSV des trades
input string InpCsvLogFileName    = "MarkovSessionXAU_{symbol}_trades.csv"; // Fichier CSV dans MQL5/Files/ ({symbol} = symbole du graphique)
input bool   InpEnablePushOnEntry = false;                         // Notification push à l'entrée
input bool   InpEnablePushOnExit  = false;                         // Notification push à la sortie
input bool   InpEnablePushOnDD    = true;                          // Notification push si limite DD

//+------------------------------------------------------------------+
//| 10. DIRECTIVES DE L'ANALYSTE (Claude)                             |
//+------------------------------------------------------------------+
input group "=== 10. Directives de l'analyste ==="
input bool   InpUseDirectives  = false;                              // Lire les directives du jour (elles ne peuvent que réduire le risque)
input string InpDirectivesFile = "MarkovSessionXAU_directives.txt";  // Fichier dans Terminal\Common\Files

//+------------------------------------------------------------------+
//| Structures                                                        |
//+------------------------------------------------------------------+
struct MarkovResult
{
   bool   valid;    // calcul réussi
   int    state;    // état composé courant (bougie la plus récente = chiffre de poids faible)
   int    obs;      // occurrences de l'état courant dans la fenêtre
   double pDown;    // P(Baisse | état)
   double pFlat;    // P(Neutre | état)
   double pUp;      // P(Hausse | état)
   double drift;    // log-rendement cumulé attendu sur InpDriftHorizon bougies
   int    signal;   // 1 = BUY, -1 = SELL, 0 = neutre
};

struct SessionLevel
{
   double   price;   // plus haut ou plus bas de la session
   bool     isHigh;  // true = plus haut (liquidité au-dessus), false = plus bas
   int      type;    // 0 = Asie, 1 = Londres, 2 = New York
   datetime start;   // ouverture de la session
   datetime end;     // fin de la session
};

struct PositionMemo
{
   ulong  ticket;        // identifiant de la position
   int    dir;           // 1 = achat, -1 = vente
   double open;          // prix d'entrée
   double risk;          // distance initiale entrée -> SL (1 R)
   double volume;        // volume initial
   double maxFav;        // excursion favorable maximale (prix de sortie : bid pour un achat, ask pour une vente)
   double maxAdv;        // excursion défavorable maximale
   bool   partialDone;   // fermeture partielle faite (ou lot indivisible : SL déjà protégé)
};

struct SwingPoint
{
   double   price;
   datetime time;     // bougie du swing
   bool     broken;   // déjà cassé par une clôture
};

struct LtfStructure
{
   int        trend;          // +1 haussière, -1 baissière, 0 indéfinie
   bool       awaitConfirm;   // CHoCH vu, MSS attendu
   SwingPoint lastHigh;       // dernier swing high confirmé
   SwingPoint lastLow;        // dernier swing low confirmé
   datetime   lastBarTime;    // dernière bougie traitée
};

struct StructEvent
{
   int      dir;        // 1 = cassure haussière, -1 = baissière
   int      label;      // EV_BOS / EV_CHOCH / EV_MSS
   datetime time;       // bougie de cassure
   double   level;      // niveau cassé
   datetime levelTime;  // bougie du swing cassé
};

struct SmcSetup
{
   int    dir;         // 1 = BUY, -1 = SELL
   string event;       // MSS / CHoCH
   string entryType;   // FVG / OB / OTE / MARCHE
   double entry;
   double sl;
   double tp;
   int    score;       // nombre de confluences (sur 7)
   string conf;        // confluences présentes
   string target;      // niveau de session visé
   string detail;      // géométrie du setup, pour le journal
};

struct HtfZone
{
   double   lo;
   double   hi;
   bool     bullish;      // zone d'achat (FVG / OB haussier)
   datetime created;      // utilisable à partir de
   datetime firstTouch;   // bougie HTF du premier retour du prix dans la zone (mitigation)
   datetime invalidated;  // comblée ou traversée à partir de
   int      period;       // durée d'une bougie du TF de la zone (s)
};

struct SweepEvent
{
   double   price;
   bool     isHigh;   // true = plus haut de session pris (BSL), false = plus bas (SSL)
   datetime time;     // bougie H1 de la prise
};

//+------------------------------------------------------------------+
//| Variables globales                                                |
//+------------------------------------------------------------------+
#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
CTrade         g_Trade;
CPositionInfo  g_Position;
#endif // MSX_INDICATOR

ENUM_ACCOUNT_MARGIN_MODE g_MarginMode;
bool     g_IsGold            = true;    // or (clôture anticipée des jours fériés US, réglages auto en points)
int      g_MaxSpread         = 500;     // spread max effectif (points)
string   g_CsvName           = "";      // fichier du journal CSV
int      g_HandleATR         = INVALID_HANDLE;
datetime g_LastBarTime       = 0;
datetime g_TodayStart        = 0;
double   g_BalanceTodayStart = 0;
double   g_PeakEquity        = 0;
bool     g_DailyBlocked      = false;
bool     g_GlobalBlocked     = false;
int      g_TradesToday       = 0;
// Directives du jour de l'analyste (InpUseDirectives) : plus prudentes que les inputs, jamais moins
bool     g_DirTrading        = true;   // nouvelles entrées autorisées aujourd'hui
double   g_DirRiskFactor     = 1.0;    // multiplicateur du risque par trade, dans [0 ; 1]
int      g_DirNewsMinutes    = 0;      // fenêtre autour de 8h30 New York (min), retenue si > InpAvoidUSDataMinutes
int      g_DirMaxTrades      = 0;      // plafond de trades du jour (0 = aucun plafond supplémentaire)
string   g_DirWindows        = "";     // fenêtres sans entrée supplémentaires "HH:MM-HH:MM,..."
string   g_DirSummary        = "";     // résumé des directives appliquées (journal)
int      g_LogHandle         = INVALID_HANDLE;
bool     g_Display           = true;
string   g_Prefix            = "MkXAU_";
string   g_LastCloseReason   = "";

MarkovResult g_MkL;   // signal du TF Lower
MarkovResult g_MkM;   // TF Medium (confluence)
MarkovResult g_MkH;   // TF Higher (confluence)
int          g_LastSignal = 0;

SessionLevel g_Levels[];          // niveaux non liquidés des sessions précédentes
int          g_LevelCount     = 0;
int          g_CurSessionType = 0;

PositionMemo g_Memo[];

// Tampons de calcul de la chaîne (réutilisés pour éviter les réallocations)
double g_Close[];
double g_Ret[];
int    g_State[];
double g_Cnt[];
double g_Dist[];
double g_Dist2[];

// --- SMC : structure du TF signal, contexte H1 / H4, liquidité, ordre en attente ---
LtfStructure g_Ltf;
StructEvent  g_LastEvent;
int          g_BiasH1        = 0;
int          g_BiasH4        = 0;
double       g_H1RangeHigh   = 0;    // dernier swing high H1 (premium / discount)
double       g_H1RangeLow    = 0;    // dernier swing low H1
datetime     g_LastH1Bar     = 0;
HtfZone      g_Zones[];              // FVG et OB H1 / H4
SweepEvent   g_Sweeps[];             // niveaux de session pris au cours des dernières 24 h
double       g_CurSessHigh   = 0;    // session en cours, jusqu'ici
double       g_CurSessLow    = 0;
double       g_PrevSessHigh  = 0;    // session précédente
double       g_PrevSessLow   = 0;
int          g_PrevSessState = -1;
double       g_SessCnt[3][4][4];     // [type de session][état précédent][état]
long         g_SessModelKey  = -1;
ulong        g_PendingTicket = 0;
datetime     g_PendingExpiry = 0;
double       g_PendingLot    = 0;
double       g_PendingRunup  = 0;    // plus grand écart favorable au prix d'entrée avant exécution (prix)
SmcSetup     g_PendingSetup;
string       g_LastSetupText = "-";

// Statistiques de fonctionnement (affichées à l'arrêt)
int g_StatSignals   = 0;
int g_StatNoTarget  = 0;
int g_StatEntries   = 0;
int g_StatExitTP    = 0;
int g_StatExitSL    = 0;
int g_StatExitOther = 0;
int g_SmcTriggers   = 0;   // MSS (ou CHoCH) détectés pendant les heures d'entrée
int g_SmcRejTime    = 0;   // hors fenêtre ICT (Asie 0h-3h, London close 15h-16h UTC)
int g_SmcNoZone     = 0;   // ni FVG ni OB, ou SL hors limites
int g_SmcNoTarget   = 0;   // pas de liquidité de session à R:R suffisant
int g_SmcRejHTF     = 0;   // biais H4 / H1 non aligné
int g_SmcRejScore   = 0;   // confluences insuffisantes
int g_SmcRejMarkov  = 0;   // filtre Markov
int g_SmcOrders     = 0;   // ordres limites posés
int g_SmcFilled     = 0;   // entrées exécutées (limite ou marché)
int g_SmcCancelled  = 0;   // ordres limites annulés
int g_SmcRejHmm     = 0;   // filtre de régime HMM

// --- HMM de régime : filtre forward avec les paramètres de HmmParams.mqh ---
double   g_HmmLogAlpha[HMM_STATES];   // ln P(état | bougies H1 passées)
bool     g_HmmReady   = false;
datetime g_HmmLastBar = 0;            // dernière bougie H1 intégrée (heure d'ouverture)
double   g_HmmInv[12];                // inverses des covariances [k * 4 + i * 2 + j]
double   g_HmmLogNorm[HMM_STATES];    // -ln(2 pi) - 0,5 ln det(covariance)

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
//+------------------------------------------------------------------+
//| Initialisation                                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   // 0. Portefeuille : or, EURUSD, GBPUSD (suffixe du broker accepté) ; réglages en points selon l'instrument
   if(!IsSupportedSymbol(_Symbol))
   {
      Print("Erreur : ", EA_NAME, " trade XAUUSD (GOLD), EURUSD et GBPUSD uniquement. Symbole du graphique : ", _Symbol);
      return(INIT_FAILED);
   }
   g_IsGold    = IsGoldSymbol(_Symbol);
   g_MaxSpread = (InpMaxSpreadPoints > 0) ? InpMaxSpreadPoints : (g_IsGold ? 500 : 30);
   g_CsvName   = (InpCsvLogFileName != "") ? InpCsvLogFileName : EA_NAME + "_{symbol}_trades.csv";
   StringReplace(g_CsvName, "{symbol}", _Symbol);   // un journal par instance du portefeuille

   // 1. Validation des paramètres
   if(!ValidateInputs())
      return(INIT_PARAMETERS_INCORRECT);

   // 2. Détection du mode de compte
   g_MarginMode = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(g_MarginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("Mode compte : HEDGING");
   else if(g_MarginMode == ACCOUNT_MARGIN_MODE_RETAIL_NETTING)
      Print("Mode compte : NETTING (une seule position nette par symbole)");
   else
      Print("Mode compte : EXCHANGE");

   // 3. Configuration CTrade
   g_Trade.SetExpertMagicNumber((ulong)InpMagicNumber);
   g_Trade.SetMarginMode();
   g_Trade.SetTypeFillingBySymbol(_Symbol);
   g_Trade.SetDeviationInPoints((ulong)((InpMaxSlippagePoints > 0) ? InpMaxSlippagePoints : (g_IsGold ? 100 : 20)));
   g_Trade.LogLevel(LOG_LEVEL_ERRORS);

   // 4. Handles d'indicateurs
   g_HandleATR = iATR(_Symbol, InpTfLower, InpATRPeriod);
   if(g_HandleATR == INVALID_HANDLE)
   {
      Print("Erreur création handle ATR : ", GetLastError());
      return(INIT_FAILED);
   }

   // 5. Journal CSV
   InitCsvLog();

   // 6. Suivi du capital, état SMC (ordre limite éventuellement laissé par une instance précédente)
   ResetMarkov(g_MkL);
   ResetMarkov(g_MkM);
   ResetMarkov(g_MkH);
   ResetSmcState();
   HmmPrepare();
   g_TodayStart = 0;
   UpdateDayTracker();
   g_PeakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   LoadDirectives();

   // 7. Affichage (désactivé en backtest non visuel pour la vitesse)
   g_Display = !(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE));
   if(g_Display && InpDisplayMode != DISPLAY_CHART_ONLY)
      CreatePanel();

   PrintFormat("%s v%s initialisé sur %s | stratégie %s | filtre Markov %s | signal %s | magic %I64d | sessions Asie %02dh, Londres %02dh, New York %02dh (heure serveur)",
               EA_NAME, EA_VERSION, _Symbol, StrategyName(), MarkovFilterName(), TfName(InpTfLower), InpMagicNumber,
               InpAsiaStartHour, InpLondonStartHour, InpNYStartHour);
   PrintFormat("Gestion des positions : %s", ExitConfigText());
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Désinitialisation                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_HandleATR != INVALID_HANDLE)
   {
      IndicatorRelease(g_HandleATR);
      g_HandleATR = INVALID_HANDLE;
   }

   PrintFormat("%s arrêté (raison %d) | signaux %d | sans cible de session %d | entrées %d | sorties TP %d / SL %d / autres %d",
               EA_NAME, reason, g_StatSignals, g_StatNoTarget, g_StatEntries,
               g_StatExitTP, g_StatExitSL, g_StatExitOther);
   if(InpStrategy == STRAT_SMC)
      PrintFormat("SMC | déclencheurs %d | rejets : horaire %d, zone/SL %d, sans cible %d, biais HTF %d, confluences %d, Markov %d, HMM %d"
                  " | ordres limites %d | entrées %d | annulations %d",
                  g_SmcTriggers, g_SmcRejTime, g_SmcNoZone, g_SmcNoTarget, g_SmcRejHTF, g_SmcRejScore,
                  g_SmcRejMarkov, g_SmcRejHmm, g_SmcOrders, g_SmcFilled, g_SmcCancelled);

   CloseCsvLog();
   ObjectsDeleteAll(0, g_Prefix);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Tick                                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   // 1. Suivi du capital et coupe-circuits drawdown (à chaque tick)
   UpdateDayTracker();
   CheckCapitalLimits();

   // 2. Intraday : fermeture forcée en fin de journée
   CheckForceClose();

   // 3. Gestion des positions ouvertes (excursions, partiel, break-even, trailing) et de l'ordre limite SMC
   TrackExcursions();
   ManageOpenPositions();
   ManagePendingOrder();

   // 4. Logique d'entrée uniquement sur nouvelle bougie du TF signal
   if(!IsNewBar(InpTfLower, g_LastBarTime))
      return;

   LoadDirectives();   // relu à chaque bougie : l'analyste peut resserrer les règles en cours de journée
   bool canTrade = IsTradingAllowed() && IsSpreadAcceptable() && IsCapitalSafe() && IsDailyTradeLimitOk();
   if(InpStrategy == STRAT_SMC)
      OnNewBarSmc(canTrade);
   else
      OnNewBarMarkov(canTrade);
}

//! Stratégie Markov (v1.0x) : entrée au marché sur signal de la chaîne
void OnNewBarMarkov(const bool canTrade)
{
   if(InpTrailMode == TRAIL_STRUCTURE)
      UpdateLtfStructure();   // swings suivis pour le stop suiveur de structure
   HmmUpdate();

   if(!g_Display && (!canTrade || !CouldOpenAnyTrade()))
      return;   // backtest : rien à calculer si aucune entrée n'est possible

   // Signal Markov et niveaux de liquidité des sessions précédentes
   int signal   = CheckEntrySignal();
   g_LastSignal = signal;
   UpdateSessionLevels();

   if(g_Display)
      RefreshDisplay(canTrade);

   if(!canTrade || signal == 0)
      return;
   if(!CanOpenTrade(signal) || !HmmFilterOk(signal))
      return;
   ExecuteTrade(signal);
}

//! Stratégie SMC : structure suivie à chaque bougie, setup évalué sur cassure
void OnNewBarSmc(const bool canTrade)
{
   UpdateLtfStructure();   // structure incrémentale : chaque bougie doit être traitée
   HmmUpdate();            // régime : nouvelles bougies H1 fermées

   bool possible = canTrade && CouldOpenAnyTrade();
   if(!g_Display && !possible)
      return;   // backtest : rien à calculer si aucune entrée n'est possible

   UpdateHtfContext();
   UpdateSessionLevels();
   UpdateSessionModel();   // aussi sans filtre : sa probabilité est journalisée à chaque setup

   if(g_Display)
   {
      ComputeMarkov(InpTfLower, g_MkL);
      g_LastSignal = g_MkL.signal;
      RefreshDisplay(canTrade);
   }

   if(possible)
      EvaluateSmcSetup();
}

void RefreshDisplay(const bool canTrade)
{
   if(InpDisplayMode != DISPLAY_PANEL_ONLY)
      DrawLevels();
   if(InpDisplayMode != DISPLAY_CHART_ONLY)
      UpdatePanel(canTrade);
}

//+------------------------------------------------------------------+
//| Transactions : journalisation des sorties                         |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   ulong deal = trans.deal;
   if(deal == 0 || !HistoryDealSelect(deal))
      return;
   if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol)
      return;

   long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);

   // Exécution de l'ordre limite SMC en attente
   if(entry == DEAL_ENTRY_IN && g_PendingTicket != 0 && trans.order == g_PendingTicket)
   {
      RecordSmcEntry((ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID),
                     HistoryDealGetDouble(deal, DEAL_PRICE),
                     HistoryDealGetDouble(deal, DEAL_VOLUME), g_PendingSetup);
      g_PendingTicket = 0;
      return;
   }
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;

   ulong posId = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   if(HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber && FindMemo(posId) < 0)
      return;

   double price  = HistoryDealGetDouble(deal, DEAL_PRICE);
   double volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
   double profit = HistoryDealGetDouble(deal, DEAL_PROFIT)
                 + HistoryDealGetDouble(deal, DEAL_SWAP)
                 + HistoryDealGetDouble(deal, DEAL_COMMISSION);
   long   reason = HistoryDealGetInteger(deal, DEAL_REASON);
   long   dtype  = HistoryDealGetInteger(deal, DEAL_TYPE);
   string side   = (dtype == DEAL_TYPE_SELL) ? "BUY" : "SELL";   // côté de la position fermée

   string why;
   if(reason == DEAL_REASON_TP)
   {
      why = "TP";
      g_StatExitTP++;
   }
   else if(reason == DEAL_REASON_SL)
   {
      why = (profit >= 0.0) ? "SL_PROTEGE" : "SL";
      g_StatExitSL++;
   }
   else if(reason == DEAL_REASON_SO)
   {
      why = "STOP_OUT";
      g_StatExitOther++;
   }
   else
   {
      why = (g_LastCloseReason != "") ? g_LastCloseReason : "EXPERT";
      g_StatExitOther++;
   }

   // Excursions maximales de la position, prix de sortie compris (en multiples du risque initial)
   double mfeR = -1.0, maeR = -1.0;
   int k = FindMemo(posId);
   if(k >= 0 && g_Memo[k].risk > 0.0)
   {
      UpdateExcursion(k, price);
      mfeR = g_Memo[k].maxFav / g_Memo[k].risk;
      maeR = g_Memo[k].maxAdv / g_Memo[k].risk;
   }

   LogRow("EXIT", posId, side, price, volume, 0.0, 0.0, profit, false, "", why, "", -1, "", "", "", mfeR, maeR);
   if(InpEnablePushOnExit)
      SendNotification(StringFormat("[%s] sortie %s %s @ %s | %s | P&L %.2f",
                                    _Symbol, side, why, DoubleToString(price, _Digits),
                                    EA_NAME, profit));

   if(!PositionSelectByTicket(posId))
      RemoveMemo(posId);
}

//+------------------------------------------------------------------+
//| Critère personnalisé pour l'optimisation (facteur de récupération)|
//+------------------------------------------------------------------+
double OnTester()
{
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < 30)
      return(0.0);
   double dd = TesterStatistics(STAT_EQUITY_DD);
   if(dd <= 0.0)
      dd = 1.0;
   return(TesterStatistics(STAT_PROFIT) / dd);
}

//+------------------------------------------------------------------+
//| === VALIDATION ===                                                |
//+------------------------------------------------------------------+

#endif // MSX_INDICATOR

//! Vérifie que le symbole est de l'or (XAUUSD, XAUUSDm, GOLD...)
bool IsGoldSymbol(const string symbol)
{
   string s = symbol;
   StringToUpper(s);
   return(StringFind(s, "XAU") >= 0 || StringFind(s, "GOLD") >= 0);
}

//! Instruments du portefeuille : or, EURUSD, GBPUSD (EURUSDm, GBPUSD.pro... acceptés)
bool IsSupportedSymbol(const string symbol)
{
   string s = symbol;
   StringToUpper(s);
   return(IsGoldSymbol(symbol) || StringFind(s, "EURUSD") == 0 || StringFind(s, "GBPUSD") == 0);
}

bool IsValidHour(const int h)
{
   return(h >= 0 && h <= 23);
}

//! Valide tous les paramètres ; affiche chaque erreur trouvée
bool ValidateInputs()
{
   if(InpUseDirectives && StringLen(InpDirectivesFile) == 0)
   {
      Print("Erreur : InpDirectivesFile doit être renseigné si InpUseDirectives = true");
      return(false);
   }
   bool ok = true;

   if(InpMarkovOrder < 1 || InpMarkovOrder > 3)        { Print("Erreur : InpMarkovOrder doit être compris entre 1 et 3"); ok = false; }
   if(InpTrainBars < 300)                              { Print("Erreur : InpTrainBars doit être >= 300"); ok = false; }
   if(InpNeutralK < 0.0)                               { Print("Erreur : InpNeutralK doit être >= 0"); ok = false; }
   if(InpMinStateObs < 1)                              { Print("Erreur : InpMinStateObs doit être >= 1"); ok = false; }
   if(InpProbMin <= 0.0 || InpProbMin >= 1.0)          { Print("Erreur : InpProbMin doit être dans ]0 ; 1["); ok = false; }
   if(InpEdgeMin < 0.0 || InpEdgeMin >= 1.0)           { Print("Erreur : InpEdgeMin doit être dans [0 ; 1["); ok = false; }
   if(InpLaplaceAlpha < 0.0)                           { Print("Erreur : InpLaplaceAlpha doit être >= 0"); ok = false; }
   if(InpDriftHorizon < 1 || InpDriftHorizon > 500)    { Print("Erreur : InpDriftHorizon doit être compris entre 1 et 500"); ok = false; }

   if(!IsValidHour(InpAsiaStartHour) || !IsValidHour(InpLondonStartHour) || !IsValidHour(InpNYStartHour))
   {
      Print("Erreur : les heures de début de session doivent être comprises entre 0 et 23");
      ok = false;
   }
   else
   {
      int lonOff = (InpLondonStartHour - InpAsiaStartHour + 24) % 24;
      int nyOff  = (InpNYStartHour     - InpAsiaStartHour + 24) % 24;
      if(lonOff == 0 || nyOff <= lonOff)
      {
         Print("Erreur : les sessions doivent se suivre dans l'ordre Asie -> Londres -> New York");
         ok = false;
      }
   }
   if(InpSessionLookbackDays < 1 || InpSessionLookbackDays > 60) { Print("Erreur : InpSessionLookbackDays doit être compris entre 1 et 60"); ok = false; }
   if(InpMinRR < 0.0)                                  { Print("Erreur : InpMinRR doit être >= 0"); ok = false; }
   if(InpMaxTPAtrMult < 0.0)                           { Print("Erreur : InpMaxTPAtrMult doit être >= 0"); ok = false; }

   if(InpATRPeriod <= 0)                               { Print("Erreur : InpATRPeriod doit être > 0"); ok = false; }
   if(InpSLMode == SL_ATR && InpSLAtrMult <= 0.0)      { Print("Erreur : InpSLAtrMult doit être > 0"); ok = false; }
   if(InpSLMode == SL_FIXED_POINTS && InpSLPoints <= 0){ Print("Erreur : InpSLPoints doit être > 0"); ok = false; }

   if(InpLotMode == LOT_FIXED && InpLotFixed <= 0.0)   { Print("Erreur : InpLotFixed doit être > 0"); ok = false; }
   if(InpLotMode == LOT_BALANCE_STEP && (InpLotPerStep <= 0.0 || InpStepBalance <= 0.0))
                                                       { Print("Erreur : InpLotPerStep et InpStepBalance doivent être > 0"); ok = false; }
   if(InpLotMode == LOT_RISK_PERCENT && (InpRiskPercent <= 0.0 || InpRiskPercent > 10.0))
                                                       { Print("Erreur : InpRiskPercent doit être dans ]0 ; 10]"); ok = false; }

   if((InpTPMode == TP_FIXED_R || InpTPMode == TP_SESSION_CAP) && (InpTPRR <= 0.0 || InpTPRR > 20.0))
                                                       { Print("Erreur : InpTPRR doit être dans ]0 ; 20]"); ok = false; }
   if(InpSmcMinSLAtr < 0.0)                            { Print("Erreur : InpSmcMinSLAtr doit être >= 0"); ok = false; }
   if(InpSmcSLMode == SMC_SL_ATR && InpSLAtrMult <= 0.0) { Print("Erreur : InpSLAtrMult doit être > 0 (SL SMC en mode ATR)"); ok = false; }
   if(InpDDRiskThreshold < 0.0 || InpDDRiskFactor <= 0.0 || InpDDRiskFactor > 1.0)
                                                       { Print("Erreur : InpDDRiskThreshold doit être >= 0 et InpDDRiskFactor dans ]0 ; 1]"); ok = false; }
   if(InpAvoidUSDataMinutes < 0 || InpAvoidUSDataMinutes > 120) { Print("Erreur : InpAvoidUSDataMinutes doit être compris entre 0 et 120"); ok = false; }
   if(InpHmmCalmProb <= 0.0 || InpHmmCalmProb >= 1.0) { Print("Erreur : InpHmmCalmProb doit être dans ]0 ; 1["); ok = false; }
   if(InpHmmWarmupBars < 50 || InpHmmWarmupBars > 5000) { Print("Erreur : InpHmmWarmupBars doit être compris entre 50 et 5000"); ok = false; }
   if((InpTPMode == TP_NONE || InpTPMode == TP_SESSION_OR_NONE) && InpTrailMode == TRAIL_NONE && !InpEnableForceClose)
      Print("Attention : sans TP, sans stop suiveur et sans fermeture de fin de journée, seul le SL ferme les positions");

   if(InpMaxTradesSameDirection < 1)                   { Print("Erreur : InpMaxTradesSameDirection doit être >= 1"); ok = false; }
   if(InpMaxTradesPerDay < 0)                          { Print("Erreur : InpMaxTradesPerDay doit être >= 0"); ok = false; }
   if(InpEnableBreakEven && InpBETriggerR <= 0.0)      { Print("Erreur : InpBETriggerR doit être > 0"); ok = false; }
   if(InpTrailMode != TRAIL_NONE && InpTrailStartR < 0.0) { Print("Erreur : InpTrailStartR doit être >= 0"); ok = false; }
   if(InpTrailMode == TRAIL_FIXED_POINTS && InpTrailDistPoints <= 0) { Print("Erreur : InpTrailDistPoints doit être > 0"); ok = false; }
   if(InpTrailMode == TRAIL_ATR && InpTrailAtrMult <= 0.0)          { Print("Erreur : InpTrailAtrMult doit être > 0"); ok = false; }
   if(InpEnablePartialClose && (InpPartialAtR <= 0.0 || InpPartialPercent <= 0.0 || InpPartialPercent >= 100.0))
                                                       { Print("Erreur : paramètres de fermeture partielle invalides"); ok = false; }

   if(InpEntryStartHour < 0 || InpEntryStartHour > 23 || InpEntryEndHour < 1 || InpEntryEndHour > 24
      || InpEntryStartHour >= InpEntryEndHour)
                                                       { Print("Erreur : plage d'entrée invalide (0 <= début < fin <= 24)"); ok = false; }
   if(!IsValidHour(InpDailyCloseHour) || InpDailyCloseMinute < 0 || InpDailyCloseMinute > 59)
                                                       { Print("Erreur : heure de fermeture forcée invalide"); ok = false; }
   if(InpUSHolidayEarlyClose
      && (!IsValidHour(InpHolidayLastEntryHour) || !IsValidHour(InpHolidayCloseHour)
          || InpHolidayCloseMinute < 0 || InpHolidayCloseMinute > 59))
                                                       { Print("Erreur : horaires des jours fériés invalides"); ok = false; }

   if(InpMaxSpreadPoints < 0 || InpMaxSlippagePoints < 0) { Print("Erreur : spread / slippage max invalides (0 = auto)"); ok = false; }
   if(InpMaxPortfolioPositions < 0)                    { Print("Erreur : InpMaxPortfolioPositions doit être >= 0"); ok = false; }
   if(InpBEOffsetR < 0.0 || InpBEOffsetR >= InpBETriggerR) { Print("Erreur : InpBEOffsetR doit être dans [0 ; InpBETriggerR["); ok = false; }
   if(InpMagicNumber <= 0)                             { Print("Erreur : InpMagicNumber doit être > 0"); ok = false; }

   if(InpEnableDDLimit && (InpMaxDailyDDPercent <= 0.0 || InpMaxGlobalDDPercent < 0.0))
                                                       { Print("Erreur : limites de drawdown invalides"); ok = false; }
   if(InpEnableProfitTarget && InpDailyProfitPercent <= 0.0) { Print("Erreur : InpDailyProfitPercent doit être > 0"); ok = false; }

   if(InpSwingLookbackLTF < 1 || InpSwingLookbackLTF > 10 || InpSwingLookbackHTF < 1 || InpSwingLookbackHTF > 10)
                                                       { Print("Erreur : InpSwingLookbackLTF / HTF doivent être compris entre 1 et 10"); ok = false; }
   if(InpMinConfluences < 1 || InpMinConfluences > 7 || InpMinConfluencesPM < 1 || InpMinConfluencesPM > 7)
                                                       { Print("Erreur : les confluences minimum doivent être comprises entre 1 et 7"); ok = false; }
   if(InpSmcSLBufferATR < 0.0 || InpSmcMaxSLAtr < 0.0) { Print("Erreur : InpSmcSLBufferATR et InpSmcMaxSLAtr doivent être >= 0"); ok = false; }
   if(InpPendingBars < 1)                              { Print("Erreur : InpPendingBars doit être >= 1"); ok = false; }
   if(InpSweepLookbackBars < 1)                        { Print("Erreur : InpSweepLookbackBars doit être >= 1"); ok = false; }
   if(InpServerGMTOffset < -12 || InpServerGMTOffset > 14) { Print("Erreur : InpServerGMTOffset doit être compris entre -12 et 14"); ok = false; }
   if(InpSessionWindow < 50 || InpSessionWindow > 3000) { Print("Erreur : InpSessionWindow doit être compris entre 50 et 3000"); ok = false; }
   if(InpSessionProbMin <= 0.0 || InpSessionProbMin >= 1.0) { Print("Erreur : InpSessionProbMin doit être dans ]0 ; 1["); ok = false; }

   return(ok);
}

//+------------------------------------------------------------------+
//| === CHAÎNE DE MARKOV ===                                          |
//+------------------------------------------------------------------+

void ResetMarkov(MarkovResult &res)
{
   res.valid  = false;
   res.state  = -1;
   res.obs    = 0;
   res.pDown  = 0.0;
   res.pFlat  = 0.0;
   res.pUp    = 0.0;
   res.drift  = 0.0;
   res.signal = 0;
}

//! État composé de la bougie i : somme des états des `order` dernières bougies, en base 3
//! (la bougie la plus récente est le chiffre de poids faible)
int CompoundState(const int i, const int order)
{
   int s = 0, mult = 1;
   for(int j = 0; j < order; j++)
   {
      s    += g_State[i - j] * mult;
      mult *= 3;
   }
   return(s);
}

//+------------------------------------------------------------------+
//| Estime la chaîne de Markov sur le TF donné et produit un signal   |
//+------------------------------------------------------------------+
//! @param tf  Timeframe analysé (bougies fermées uniquement)
//! @param res Résultat : probabilités, dérive, signal
//! @return true si le calcul a pu être fait
bool ComputeMarkov(const ENUM_TIMEFRAMES tf, MarkovResult &res)
{
   ResetMarkov(res);
   const int order = InpMarkovOrder;

   // Clôtures nécessaires : fenêtre + bougies pour former le premier état + 1 pour le premier rendement
   int need  = InpTrainBars + order + 1;
   int avail = Bars(_Symbol, tf) - 1;
   if(avail < need)
      need = avail;
   if(need < 300 + order + 1)
      return(false);   // historique insuffisant

   if(CopyClose(_Symbol, tf, 1, need, g_Close) != need)
      return(false);

   // 1. Rendements logarithmiques
   const int nRet = need - 1;
   ArrayResize(g_Ret, nRet);
   ArrayResize(g_State, nRet);
   double sumAbs = 0.0;
   for(int i = 0; i < nRet; i++)
   {
      if(g_Close[i] <= 0.0 || g_Close[i + 1] <= 0.0)
         return(false);
      g_Ret[i] = MathLog(g_Close[i + 1] / g_Close[i]);
      sumAbs  += MathAbs(g_Ret[i]);
   }

   // 2. Discrétisation : Baisse / Neutre / Hausse
   const double theta = InpNeutralK * sumAbs / nRet;
   double sumR[3] = {0.0, 0.0, 0.0};
   int    nR[3]   = {0, 0, 0};
   for(int i = 0; i < nRet; i++)
   {
      int s = (g_Ret[i] > theta) ? MK_UP : ((g_Ret[i] < -theta) ? MK_DOWN : MK_FLAT);
      g_State[i] = s;
      sumR[s]   += g_Ret[i];
      nR[s]++;
   }

   // 3. Comptage des transitions état composé -> état suivant
   int nStates = 1;
   for(int k = 0; k < order; k++)
      nStates *= 3;
   ArrayResize(g_Cnt, nStates * 3);
   ArrayInitialize(g_Cnt, 0.0);
   for(int i = order - 1; i < nRet - 1; i++)
      g_Cnt[CompoundState(i, order) * 3 + g_State[i + 1]] += 1.0;

   // 4. Probabilités de transition depuis l'état courant (lissage de Laplace)
   const int    cur = CompoundState(nRet - 1, order);
   const double a   = InpLaplaceAlpha;
   double cD  = g_Cnt[cur * 3 + MK_DOWN];
   double cF  = g_Cnt[cur * 3 + MK_FLAT];
   double cU  = g_Cnt[cur * 3 + MK_UP];
   double tot = cD + cF + cU;
   double den = tot + 3.0 * a;
   if(den <= 0.0)
      return(false);

   res.state = cur;
   res.obs   = (int)tot;
   res.pDown = (cD + a) / den;
   res.pFlat = (cF + a) / den;
   res.pUp   = (cU + a) / den;
   res.valid = true;

   // 5. Dérive attendue sur H bougies : somme des rendements moyens pondérés par P^k
   double mu[3];
   for(int k = 0; k < 3; k++)
      mu[k] = (nR[k] > 0) ? sumR[k] / nR[k] : 0.0;
   int lowMod = nStates / 3;   // 3^(ordre-1) : partie de l'état conservée à la transition
   ArrayResize(g_Dist, nStates);
   ArrayResize(g_Dist2, nStates);
   ArrayInitialize(g_Dist, 0.0);
   g_Dist[cur] = 1.0;
   double drift = 0.0;
   for(int h = 0; h < InpDriftHorizon; h++)
   {
      ArrayInitialize(g_Dist2, 0.0);
      for(int S = 0; S < nStates; S++)
      {
         double w = g_Dist[S];
         if(w <= 0.0)
            continue;
         double t = g_Cnt[S * 3] + g_Cnt[S * 3 + 1] + g_Cnt[S * 3 + 2] + 3.0 * a;
         for(int c = 0; c < 3; c++)
         {
            double p = (t > 0.0) ? (g_Cnt[S * 3 + c] + a) / t : 1.0 / 3.0;
            drift += w * p * mu[c];
            g_Dist2[c + 3 * (S % lowMod)] += w * p;
         }
      }
      ArrayCopy(g_Dist, g_Dist2);
   }
   res.drift = drift;

   // 6. Signal
   if(res.obs >= InpMinStateObs)
   {
      if(res.pUp >= InpProbMin && res.pUp - res.pDown >= InpEdgeMin)
         res.signal = 1;
      else if(res.pDown >= InpProbMin && res.pDown - res.pUp >= InpEdgeMin)
         res.signal = -1;
   }
   if(InpUseDriftFilter && res.signal != 0)
   {
      if(res.signal > 0 && res.drift <= 0.0)
         res.signal = 0;
      else if(res.signal < 0 && res.drift >= 0.0)
         res.signal = 0;
   }
   return(true);
}

//! Combine les signaux des 3 TFs selon le mode de confluence
int CombineConfluence(const int sigL, const int sigM, const int sigH)
{
   switch(InpConfluenceMode)
   {
      case CONFLUENCE_STRICT:
         if(sigL == sigM && sigM == sigH && sigH != 0) return(sigH);
         return(0);
      case CONFLUENCE_SOUPLE:
         if(sigH == 0) return(0);
         if(sigL == sigH || sigM == sigH) return(sigH);
         return(0);
      case CONFLUENCE_HIGHER_ONLY:
         return(sigH);
      case CONFLUENCE_DISABLED:
         return(sigL);
   }
   return(0);
}

//! Signal d'entrée : 1 = BUY, -1 = SELL, 0 = neutre
int CheckEntrySignal()
{
   ComputeMarkov(InpTfLower, g_MkL);
   if(InpConfluenceMode == CONFLUENCE_DISABLED)
      return(g_MkL.signal);

   ComputeMarkov(InpTfMedium, g_MkM);
   ComputeMarkov(InpTfHigher, g_MkH);
   return(CombineConfluence(g_MkL.signal, g_MkM.signal, g_MkH.signal));
}

//+------------------------------------------------------------------+
//| === SESSIONS & LIQUIDITÉ ===                                      |
//+------------------------------------------------------------------+

//! Identifiant unique de la session contenant t (Asie à cheval sur minuit incluse)
//! @param type Reçoit 0 = Asie, 1 = Londres, 2 = New York
long SessionKey(const datetime t, int &type)
{
   long shifted = (long)t - (long)InpAsiaStartHour * 3600;   // le jour de session commence à l'ouverture de l'Asie
   long day     = shifted / 86400;
   int  hs      = (int)((shifted - day * 86400) / 3600);
   int  lonOff  = (InpLondonStartHour - InpAsiaStartHour + 24) % 24;
   int  nyOff   = (InpNYStartHour     - InpAsiaStartHour + 24) % 24;
   type = (hs < lonOff) ? 0 : ((hs < nyOff) ? 1 : 2);
   return(day * 3 + type);
}

string SessionName(const int type)
{
   if(type == 0) return("Asie");
   if(type == 1) return("Londres");
   return("NY");
}

string LevelLabel(const SessionLevel &lvl)
{
   return(StringFormat("%s %s %s", SessionName(lvl.type), lvl.isHigh ? "haut" : "bas",
                       TimeToString(lvl.end - 1, TIME_DATE)));
}

void AddLevel(const double price, const bool isHigh, const int type, const datetime start, const datetime end)
{
   int n = ArraySize(g_Levels);
   ArrayResize(g_Levels, n + 1, 64);
   g_Levels[n].price  = price;
   g_Levels[n].isHigh = isHigh;
   g_Levels[n].type   = type;
   g_Levels[n].start  = start;
   g_Levels[n].end    = end;
   g_LevelCount = n + 1;
}

//+------------------------------------------------------------------+
//| Recense les plus hauts / plus bas non liquidés des sessions       |
//| précédentes (la session en cours est exclue)                      |
//+------------------------------------------------------------------+
//! Un plus haut est liquidé dès qu'une bougie postérieure à sa session (session en cours comprise,
//! bougie H1 en formation incluse) le dépasse. Même logique pour un plus bas.
bool UpdateSessionLevels()
{
   ArrayResize(g_Levels, 0, 64);
   ArrayResize(g_Sweeps, 0, 16);
   g_LevelCount  = 0;
   g_CurSessHigh = 0.0;
   g_CurSessLow  = 0.0;

   int want = InpSessionLookbackDays * 24 + 48;
   MqlRates rt[];
   int got = CopyRates(_Symbol, PERIOD_H1, 0, want, rt);   // ordre chronologique, barre en cours incluse
   if(got < 2)
      return(false);

   int  curType = 0;
   long nowKey  = SessionKey(TimeCurrent(), curType);
   g_CurSessionType = curType;
   datetime sweepFrom = TimeCurrent() - 24 * 3600;   // prises de liquidité mémorisées (confluence SMC)

   double runMax = -DBL_MAX;   // plus haut de tout ce qui suit la session examinée
   double runMin =  DBL_MAX;   // plus bas de tout ce qui suit la session examinée
   int i = got - 1;
   while(i >= 0)
   {
      int  type = 0;
      long key  = SessionKey(rt[i].time, type);
      double   hi     = rt[i].high;
      double   lo     = rt[i].low;
      datetime tEnd   = rt[i].time + PeriodSeconds(PERIOD_H1);
      datetime tStart = rt[i].time;

      int j = i - 1;
      while(j >= 0)
      {
         int t2 = 0;
         if(SessionKey(rt[j].time, t2) != key)
            break;
         hi     = MathMax(hi, rt[j].high);
         lo     = MathMin(lo, rt[j].low);
         tStart = rt[j].time;
         j--;
      }

      bool complete = (j >= 0);   // la plus ancienne session copiée peut être tronquée : ignorée
      if(key == nowKey)
      {
         g_CurSessHigh = hi;
         g_CurSessLow  = lo;
      }
      else if(key < nowKey && complete)
      {
         if(runMax <= hi)
            AddLevel(hi, true, type, tStart, tEnd);
         else
            RecordSweep(rt, i + 1, got, hi, true, sweepFrom);
         if(runMin >= lo)
            AddLevel(lo, false, type, tStart, tEnd);
         else
            RecordSweep(rt, i + 1, got, lo, false, sweepFrom);
      }
      runMax = MathMax(runMax, hi);
      runMin = MathMin(runMin, lo);
      i = j;
   }
   return(true);
}

//! Mémorise la prise d'un niveau de session (première bougie H1 qui le dépasse) si elle date d'après `from`
void RecordSweep(const MqlRates &rt[], const int startIdx, const int got, const double level,
                 const bool isHigh, const datetime from)
{
   for(int m = startIdx; m < got; m++)
   {
      if(isHigh ? rt[m].high <= level : rt[m].low >= level)
         continue;
      if(rt[m].time >= from)
      {
         int n = ArraySize(g_Sweeps);
         ArrayResize(g_Sweeps, n + 1, 16);
         g_Sweeps[n].price  = level;
         g_Sweeps[n].isHigh = isHigh;
         g_Sweeps[n].time   = rt[m].time;
      }
      return;
   }
}

//! Prix du TP pour un niveau donné (décalage éventuel appliqué)
double TargetPrice(const int signal, const SessionLevel &lvl)
{
   double off = InpTPOffsetPoints * _Point;
   return((signal > 0) ? lvl.price + off : lvl.price - off);
}

//+------------------------------------------------------------------+
//| Choisit le niveau de session non liquidé le plus proche           |
//+------------------------------------------------------------------+
//! @param signal  1 = BUY (cherche un plus haut au-dessus), -1 = SELL (plus bas en dessous)
//! @param entry   Prix d'entrée
//! @param minDist Distance minimale entrée -> TP (R:R minimum)
//! @param maxDist Distance maximale (0 = illimitée)
//! @param best    Reçoit le niveau retenu
bool FindTarget(const int signal, const double entry, const double minDist, const double maxDist, SessionLevel &best)
{
   bool found = false;
   ZeroMemory(best);
   for(int k = 0; k < g_LevelCount; k++)
   {
      if((signal > 0) != g_Levels[k].isHigh)
         continue;
      double tp = TargetPrice(signal, g_Levels[k]);
      double d  = (signal > 0) ? tp - entry : entry - tp;
      if(d < minDist)
         continue;
      if(maxDist > 0.0 && d > maxDist)
         continue;
      if(!found
         || (signal > 0 && g_Levels[k].price < best.price)
         || (signal < 0 && g_Levels[k].price > best.price))
      {
         best  = g_Levels[k];
         found = true;
      }
   }
   return(found);
}

//+------------------------------------------------------------------+
//| Take profit selon InpTPMode                                       |
//+------------------------------------------------------------------+
//! @param dir     1 = BUY, -1 = SELL
//! @param entry   Prix d'entrée
//! @param risk    Distance entrée -> SL (1 R)
//! @param atr     ATR du TF signal (plafond éventuel des niveaux de session)
//! @param minStop Distance minimale imposée par le broker
//! @param tp      Reçoit le prix du TP (0 = aucun TP)
//! @param label   Reçoit la cible : niveau de session ou multiple du risque
//! @param sessRR  Reçoit le R:R du niveau de session qu'aurait visé la v1.10 (0 = aucun)
//! @return false si le mode exige un niveau de session et qu'aucun ne convient
bool ComputeTakeProfit(const int dir, const double entry, const double risk, const double atr,
                       const double minStop, double &tp, string &label, double &sessRR)
{
   tp     = 0.0;
   label  = "";
   sessRR = 0.0;
   if(risk <= 0.0)
      return(false);

   const double maxDist = (InpMaxTPAtrMult > 0.0) ? InpMaxTPAtrMult * atr : 0.0;
   SessionLevel lvl;
   const bool   hasLvl = FindTarget(dir, entry, MathMax(InpMinRR * risk, minStop), maxDist, lvl);
   const double lvlTP  = hasLvl ? TargetPrice(dir, lvl) : 0.0;
   if(hasLvl)
      sessRR = MathAbs(lvlTP - entry) / risk;
   const double rrDist = MathMax(InpTPRR * risk, minStop);
   const double rrTP   = (dir > 0) ? entry + rrDist : entry - rrDist;

   switch(InpTPMode)
   {
      case TP_SESSION:
         if(!hasLvl)
            return(false);
         tp    = lvlTP;
         label = LevelLabel(lvl);
         break;
      case TP_FIXED_R:
         tp    = rrTP;
         label = StringFormat("%.2f R", InpTPRR);
         break;
      case TP_SESSION_CAP:
         if(hasLvl && sessRR <= InpTPRR)
         {
            tp    = lvlTP;
            label = LevelLabel(lvl);
         }
         else
         {
            tp    = rrTP;
            label = StringFormat("%.2f R (plafond)", InpTPRR);
         }
         break;
      case TP_SESSION_OR_NONE:
         if(hasLvl)
         {
            tp    = lvlTP;
            label = LevelLabel(lvl);
         }
         else
            label = "sans TP (aucun niveau)";
         break;
      default:   // TP_NONE
         label = "sans TP";
         break;
   }
   if(tp > 0.0)
      tp = NormalizePrice(tp);
   return(true);
}

//! Résumé de la gestion des positions (panneau, journal du testeur)
string ExitConfigText()
{
   string s;
   switch(InpTPMode)
   {
      case TP_SESSION:     s = "TP session"; break;
      case TP_FIXED_R:     s = StringFormat("TP %.2f R", InpTPRR); break;
      case TP_SESSION_CAP: s = StringFormat("TP session <= %.2f R", InpTPRR); break;
      case TP_SESSION_OR_NONE: s = "TP session, sinon aucun"; break;
      default:             s = "sans TP"; break;
   }
   if(InpStrategy == STRAT_SMC)
   {
      string slName = (InpSmcSLMode == SMC_SL_ZONE) ? "zone" : ((InpSmcSLMode == SMC_SL_ATR) ? StringFormat("%.1f ATR", InpSLAtrMult) : "swing");
      s += " | SL " + slName;
      if(InpSmcMinSLAtr > 0.0)
         s += StringFormat(" (min %.1f ATR)", InpSmcMinSLAtr);
   }
   if(InpEnablePartialClose)
      s += StringFormat(" | partiel %.0f%% à %.1f R", InpPartialPercent, InpPartialAtR);
   if(InpEnableBreakEven)
      s += StringFormat(" | BE à %.1f R", InpBETriggerR);
   if(InpTrailMode == TRAIL_FIXED_POINTS)
      s += StringFormat(" | suiveur %d pts dès %.1f R", InpTrailDistPoints, InpTrailStartR);
   else if(InpTrailMode == TRAIL_ATR)
      s += StringFormat(" | suiveur %.1f ATR dès %.1f R", InpTrailAtrMult, InpTrailStartR);
   else if(InpTrailMode == TRAIL_STRUCTURE)
      s += StringFormat(" | suiveur structure dès %.1f R", InpTrailStartR);
   if(InpLotMode == LOT_RISK_PERCENT)
   {
      s += StringFormat(" | risque %.2f%%", InpRiskPercent);
      if(InpDDRiskThreshold > 0.0)
         s += StringFormat(" (x%.2f si DD >= %.1f%%)", InpDDRiskFactor, InpDDRiskThreshold);
   }
   if(InpHmmFilter != HMM_OFF)
      s += " | HMM : " + HmmFilterName();
   return(s);
}

//+------------------------------------------------------------------+
//| === SMC / ICT ===                                                 |
//+------------------------------------------------------------------+

string StrategyName()
{
   return((InpStrategy == STRAT_SMC) ? "SMC" : "Markov");
}

string MarkovFilterName()
{
   if(InpMarkovFilter == MKF_RETURNS)  return("rendements");
   if(InpMarkovFilter == MKF_SESSIONS) return("sessions");
   return("aucun");
}

string TrendText(const int trend)
{
   if(trend > 0) return("haussière");
   if(trend < 0) return("baissière");
   return("range");
}

//! Remet à zéro la structure suivie et reprend un ordre limite laissé par une instance précédente
void ResetSmcState()
{
   g_Ltf.trend           = 0;
   g_Ltf.awaitConfirm    = false;
   g_Ltf.lastBarTime     = 0;
   g_Ltf.lastHigh.price  = 0.0;
   g_Ltf.lastHigh.time   = 0;
   g_Ltf.lastHigh.broken = true;
   g_Ltf.lastLow.price   = 0.0;
   g_Ltf.lastLow.time    = 0;
   g_Ltf.lastLow.broken  = true;
   g_LastEvent.dir       = 0;
   g_LastEvent.label     = 0;
   g_LastEvent.time      = 0;
   g_LastEvent.level     = 0.0;
   g_LastEvent.levelTime = 0;
   g_LastH1Bar           = 0;
   g_SessModelKey        = -1;
   g_PrevSessState       = -1;
   g_PendingTicket       = 0;
   g_PendingRunup        = 0.0;

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagicNumber || OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type != ORDER_TYPE_BUY_LIMIT && type != ORDER_TYPE_SELL_LIMIT) continue;
      g_PendingTicket          = ticket;
      g_PendingExpiry          = TimeCurrent() + InpPendingBars * PeriodSeconds(InpTfLower);
      g_PendingLot             = OrderGetDouble(ORDER_VOLUME_CURRENT);
      g_PendingSetup.dir       = (type == ORDER_TYPE_BUY_LIMIT) ? 1 : -1;
      g_PendingSetup.event     = "";
      g_PendingSetup.entryType = "repris";
      g_PendingSetup.entry     = OrderGetDouble(ORDER_PRICE_OPEN);
      g_PendingSetup.sl        = OrderGetDouble(ORDER_SL);
      g_PendingSetup.tp        = OrderGetDouble(ORDER_TP);
      g_PendingSetup.score     = -1;
      g_PendingSetup.conf      = "";
      g_PendingSetup.target    = "";
      g_PendingSetup.detail    = "";
      PrintFormat("Ordre limite existant repris : #%I64u", ticket);
      break;
   }
#endif // MSX_INDICATOR
}

//! Swing high : plus haut strictement supérieur aux L bougies de chaque côté (règle de la compétence ICT)
bool IsSwingHigh(const MqlRates &r[], const int k, const int L)
{
   for(int m = k - L; m <= k + L; m++)
      if(m != k && r[m].high >= r[k].high)
         return(false);
   return(true);
}

//! Swing low : plus bas strictement inférieur aux L bougies de chaque côté
bool IsSwingLow(const MqlRates &r[], const int k, const int L)
{
   for(int m = k - L; m <= k + L; m++)
      if(m != k && r[m].low <= r[k].low)
         return(false);
   return(true);
}

//+------------------------------------------------------------------+
//| Suit la structure du TF signal, bougie fermée par bougie fermée   |
//+------------------------------------------------------------------+
//! Un swing est confirmé L bougies après sa formation. Cassure = clôture au-delà du dernier swing
//! encore intact. CHoCH = première cassure contre la tendance ; MSS = cassure suivante dans le même
//! sens (confirmation) ; BOS = cassure dans le sens de la tendance établie.
void UpdateLtfStructure()
{
   const int L = InpSwingLookbackLTF;
   int count = 800;   // chauffe au premier appel
   if(g_Ltf.lastBarTime > 0)
   {
      int sh = iBarShift(_Symbol, InpTfLower, g_Ltf.lastBarTime, true);
      if(sh >= 1)
         count = MathMin(sh - 1 + 2 * L, 800);   // bougies non traitées + contexte des swings
   }
   count = MathMax(count, 2 * L + 2);

   MqlRates r[];
   int got = CopyRates(_Symbol, InpTfLower, 1, count, r);   // bougies fermées, ordre chronologique
   if(got < 2 * L + 1)
      return;

   for(int j = 0; j < got; j++)
   {
      if(r[j].time <= g_Ltf.lastBarTime)
         continue;

      // 1. Confirmation d'un swing en j - L
      if(j >= 2 * L)
      {
         int k = j - L;
         if(IsSwingHigh(r, k, L))
         {
            g_Ltf.lastHigh.price  = r[k].high;
            g_Ltf.lastHigh.time   = r[k].time;
            g_Ltf.lastHigh.broken = false;
         }
         if(IsSwingLow(r, k, L))
         {
            g_Ltf.lastLow.price  = r[k].low;
            g_Ltf.lastLow.time   = r[k].time;
            g_Ltf.lastLow.broken = false;
         }
      }

      // 2. Cassure par clôture
      if(!g_Ltf.lastHigh.broken && r[j].close > g_Ltf.lastHigh.price)
      {
         g_Ltf.lastHigh.broken = true;
         RegisterBreak(1, r[j].time, g_Ltf.lastHigh.price, g_Ltf.lastHigh.time);
      }
      else if(!g_Ltf.lastLow.broken && r[j].close < g_Ltf.lastLow.price)
      {
         g_Ltf.lastLow.broken = true;
         RegisterBreak(-1, r[j].time, g_Ltf.lastLow.price, g_Ltf.lastLow.time);
      }
      g_Ltf.lastBarTime = r[j].time;
   }
}

//! Étiquette une cassure (BOS / CHoCH / MSS) et met à jour la tendance
void RegisterBreak(const int dir, const datetime t, const double level, const datetime levelTime)
{
   int label;
   if(g_Ltf.trend == -dir)
   {
      label              = EV_CHOCH;
      g_Ltf.trend        = dir;
      g_Ltf.awaitConfirm = true;
   }
   else if(g_Ltf.trend == dir && g_Ltf.awaitConfirm)
   {
      label              = EV_MSS;
      g_Ltf.awaitConfirm = false;
   }
   else
   {
      label              = EV_BOS;
      g_Ltf.trend        = dir;
      g_Ltf.awaitConfirm = false;
   }
   g_LastEvent.dir       = dir;
   g_LastEvent.label     = label;
   g_LastEvent.time      = t;
   g_LastEvent.level     = level;
   g_LastEvent.levelTime = levelTime;
}

//! Biais HTF : H4, ou H1 si H4 est en range (règle de la compétence ICT)
int HtfBias()
{
   return((g_BiasH4 != 0) ? g_BiasH4 : g_BiasH1);
}

//! Recalcule biais H1 / H4, range H1 et zones HTF à chaque nouvelle bougie H1
void UpdateHtfContext()
{
   datetime h1 = iTime(_Symbol, PERIOD_H1, 0);
   if(h1 == 0 || h1 == g_LastH1Bar)
      return;
   g_LastH1Bar = h1;
   double h4High = 0.0, h4Low = 0.0;
   g_BiasH1 = ComputeBias(PERIOD_H1, g_H1RangeHigh, g_H1RangeLow);
   g_BiasH4 = ComputeBias(PERIOD_H4, h4High, h4Low);
   ArrayResize(g_Zones, 0, 128);
   BuildHtfZones(PERIOD_H1);
   BuildHtfZones(PERIOD_H4);
}

//+------------------------------------------------------------------+
//| Biais de structure d'un TF supérieur                              |
//+------------------------------------------------------------------+
//! Sur les 6 derniers swings : haussier si HH + HL dépassent LL + LH d'au moins 2, baissier dans
//! le cas inverse, sinon range (règle de la compétence ICT).
//! @param lastHigh Reçoit le dernier swing high (range premium / discount)
//! @param lastLow  Reçoit le dernier swing low
int ComputeBias(const ENUM_TIMEFRAMES tf, double &lastHigh, double &lastLow)
{
   const int L = InpSwingLookbackHTF;
   lastHigh = 0.0;
   lastLow  = 0.0;
   MqlRates r[];
   int got = CopyRates(_Symbol, tf, 1, 200, r);
   if(got < 2 * L + 1)
      return(0);

   double swingPrice[];
   bool   swingIsHigh[];
   int    n = 0;
   for(int k = L; k < got - L; k++)
   {
      if(IsSwingHigh(r, k, L))
      {
         ArrayResize(swingPrice, n + 1, 64);
         ArrayResize(swingIsHigh, n + 1, 64);
         swingPrice[n]  = r[k].high;
         swingIsHigh[n] = true;
         n++;
         lastHigh = r[k].high;
      }
      if(IsSwingLow(r, k, L))
      {
         ArrayResize(swingPrice, n + 1, 64);
         ArrayResize(swingIsHigh, n + 1, 64);
         swingPrice[n]  = r[k].low;
         swingIsHigh[n] = false;
         n++;
         lastLow = r[k].low;
      }
   }

   int    bull = 0, bear = 0;
   bool   hasH = false, hasL = false;
   double prevH = 0.0, prevL = 0.0;
   for(int i = MathMax(0, n - 6); i < n; i++)
   {
      if(swingIsHigh[i])
      {
         if(hasH) { if(swingPrice[i] > prevH) bull++; else bear++; }   // HH ou LH
         prevH = swingPrice[i];
         hasH  = true;
      }
      else
      {
         if(hasL) { if(swingPrice[i] > prevL) bull++; else bear++; }   // HL ou LL
         prevL = swingPrice[i];
         hasL  = true;
      }
   }
   if(bull > bear + 1) return(1);
   if(bear > bull + 1) return(-1);
   return(0);
}

//! Ajoute une zone HTF ; premier retour et invalidation sont cherchés dans les bougies à partir de `from`
void AddZone(const MqlRates &r[], const int got, const int from, const double lo, const double hi,
             const bool bullish, const bool isFvg, const datetime created, const int period)
{
   const datetime never = D'3000.01.01';
   datetime touch = never, inv = never;
   for(int m = from; m < got && inv == never; m++)
   {
      if(touch == never && (bullish ? r[m].low <= hi : r[m].high >= lo))
         touch = r[m].time;
      // FVG neutralisé une fois entièrement comblé ; OB invalidé par une clôture au-delà
      if(isFvg ? (bullish ? r[m].low <= lo : r[m].high >= hi)
               : (bullish ? r[m].close < lo : r[m].close > hi))
         inv = r[m].time;
   }
   int n = ArraySize(g_Zones);
   ArrayResize(g_Zones, n + 1, 128);
   g_Zones[n].lo          = lo;
   g_Zones[n].hi          = hi;
   g_Zones[n].bullish     = bullish;
   g_Zones[n].created     = created;
   g_Zones[n].firstTouch  = touch;
   g_Zones[n].invalidated = inv;
   g_Zones[n].period      = period;
}

//+------------------------------------------------------------------+
//| FVG et Order Blocks d'un TF supérieur (POI HTF)                   |
//+------------------------------------------------------------------+
//! Chaque zone garde la date de son premier retour (mitigation) et de son invalidation.
void BuildHtfZones(const ENUM_TIMEFRAMES tf)
{
   const int L   = InpSwingLookbackHTF;
   const int per = PeriodSeconds(tf);
   MqlRates r[];
   int got = CopyRates(_Symbol, tf, 1, 150, r);
   if(got < 2 * L + 3)
      return;

   // Fair Value Gaps : le low de B3 au-dessus du high de B1 (haussier), ou l'inverse
   for(int i = 0; i + 2 < got; i++)
   {
      if(r[i + 2].low > r[i].high)
         AddZone(r, got, i + 3, r[i].high, r[i + 2].low, true, true, r[i + 2].time + per, per);
      if(r[i + 2].high < r[i].low)
         AddZone(r, got, i + 3, r[i + 2].high, r[i].low, false, true, r[i + 2].time + per, per);
   }

   // Order Blocks : dernière bougie opposée (10 bougies max) avant le swing d'où part l'impulsion
   for(int k = L; k < got - L; k++)
   {
      datetime avail = r[k + L].time + per;   // swing confirmé
      if(IsSwingLow(r, k, L))
         for(int j = k; j >= MathMax(k - 10, 0); j--)
            if(r[j].close < r[j].open)
            {
               AddZone(r, got, k + L + 1, r[j].low, r[j].high, true, false, avail, per);
               break;
            }
      if(IsSwingHigh(r, k, L))
         for(int j = k; j >= MathMax(k - 10, 0); j--)
            if(r[j].close > r[j].open)
            {
               AddZone(r, got, k + L + 1, r[j].low, r[j].high, false, false, avail, per);
               break;
            }
   }
}

//! Le repli a-t-il touché une zone HTF (FVG / OB H1-H4) du bon sens, non mitigée avant lui ?
//! La zone doit exister, ne pas être invalidée, et ce retour doit être le premier (règle ICT).
bool HtfPoiTouched(const int dir, const double price, const datetime t)
{
   for(int k = 0; k < ArraySize(g_Zones); k++)
   {
      if(g_Zones[k].bullish != (dir > 0)) continue;
      if(g_Zones[k].created > t || g_Zones[k].invalidated <= t) continue;
      datetime barStart = (datetime)(((long)t / g_Zones[k].period) * g_Zones[k].period);   // bougie HTF de l'extrême
      if(g_Zones[k].firstTouch < barStart) continue;     // déjà mitigée avant
      if(price >= g_Zones[k].lo && price <= g_Zones[k].hi)
         return(true);
   }
   return(false);
}

//! Une liquidité de session du côté opposé (SSL pour un achat, BSL pour une vente)
//! a-t-elle été prise dans la fenêtre précédant la cassure ?
bool RecentSweep(const int dir, const datetime now)
{
   datetime from = now - InpSweepLookbackBars * PeriodSeconds(InpTfLower) - PeriodSeconds(PERIOD_H1);
   for(int k = 0; k < ArraySize(g_Sweeps); k++)
      if(g_Sweeps[k].isHigh == (dir < 0) && g_Sweeps[k].time >= from && g_Sweeps[k].time <= now)
         return(true);
   return(false);
}

int UtcHour(const datetime t)
{
   MqlDateTime d;
   TimeToStruct(t - InpServerGMTOffset * 3600, d);
   return(d.hour);
}

//! Kill Zones ICT (UTC) : Londres 7h-10h, New York AM 12h-15h, New York PM 17h-20h
bool InKillZone(const int utcHour)
{
   return((utcHour >= 7 && utcHour < 10) || (utcHour >= 12 && utcHour < 15) || (utcHour >= 17 && utcHour < 20));
}

//! Discount pour un achat, premium pour une vente, dans le range H1 (dernier swing low -> dernier swing high)
bool InDiscountPremium(const int dir, const double price)
{
   if(g_H1RangeHigh <= g_H1RangeLow)
      return(false);
   double eq = (g_H1RangeHigh + g_H1RangeLow) / 2.0;
   return((dir > 0) ? price < eq : price > eq);
}

void AddConf(SmcSetup &st, const bool ok, const string name)
{
   if(!ok)
      return;
   st.score++;
   st.conf += (st.conf == "") ? name : "+" + name;
}

//+------------------------------------------------------------------+
//| Construit le setup SMC de la cassure qui vient de se produire     |
//+------------------------------------------------------------------+
//! Repli = bougies entre le swing cassé et la cassure ; son extrême est le 100 % de l'impulsion et
//! l'ancre du SL. Entrée au bord du FVG le plus récent de l'impulsion encore ouvert (repli sur
//! l'Order Block), TP = liquidité de session non liquidée la plus proche au R:R minimum.
//! @param why Reçoit la raison du rejet
bool BuildSmcSetup(const int dir, SmcSetup &st, string &why)
{
   st.dir       = dir;
   st.event     = (g_LastEvent.label == EV_MSS) ? "MSS" : "CHoCH";
   st.entryType = "";
   st.entry     = 0.0;
   st.sl        = 0.0;
   st.tp        = 0.0;
   st.score     = 0;
   st.conf      = "";
   st.target    = "";
   st.detail    = "";

   // 1. Bougies du swing cassé jusqu'à la cassure (+ 12 bougies avant, pour l'Order Block)
   int shSwing = iBarShift(_Symbol, InpTfLower, g_LastEvent.levelTime, true);
   MqlRates r[];
   int got = (shSwing >= 2) ? CopyRates(_Symbol, InpTfLower, 1, shSwing + 12, r) : 0;
   if(shSwing < 2 || got < shSwing)
   {
      why = "historique insuffisant";
      g_SmcNoZone++;
      return(false);
   }
   const int last = got - 1;         // bougie de cassure
   const int iSw  = got - shSwing;   // bougie du swing cassé

   // 2. Extrême du repli (100 %) puis fin de l'impulsion (0 %)
   int iExt = iSw;
   for(int k = iSw + 1; k <= last; k++)
      if((dir > 0 && r[k].low < r[iExt].low) || (dir < 0 && r[k].high > r[iExt].high))
         iExt = k;
   int iImp = iExt;
   for(int k = iExt + 1; k <= last; k++)
      if((dir > 0 && r[k].high > r[iImp].high) || (dir < 0 && r[k].low < r[iImp].low))
         iImp = k;
   const double ext   = (dir > 0) ? r[iExt].low  : r[iExt].high;
   const double imp   = (dir > 0) ? r[iImp].high : r[iImp].low;
   const double range = MathAbs(imp - ext);
   if(range <= 0.0)
   {
      why = "impulsion nulle";
      g_SmcNoZone++;
      return(false);
   }

   // 3. FVG le plus récent de l'impulsion encore ouvert, et Order Block à l'origine du mouvement
   bool   hasFvg = false, hasOb = false;
   double fvgLo = 0.0, fvgHi = 0.0, obLo = 0.0, obHi = 0.0;
   for(int i = last - 2; i >= iExt && !hasFvg; i--)
   {
      double lo = 0.0, hi = 0.0;
      if(dir > 0 && r[i + 2].low > r[i].high)      { lo = r[i].high;     hi = r[i + 2].low; }
      else if(dir < 0 && r[i + 2].high < r[i].low) { lo = r[i + 2].high; hi = r[i].low;     }
      else continue;
      bool filled = false;
      for(int m = i + 3; m <= last && !filled; m++)
         filled = (dir > 0) ? (r[m].low <= lo) : (r[m].high >= hi);
      if(!filled)
      {
         hasFvg = true;
         fvgLo  = lo;
         fvgHi  = hi;
      }
   }
   for(int k = iExt; k >= MathMax(iExt - 10, 0) && !hasOb; k--)
      if((dir > 0 && r[k].close < r[k].open) || (dir < 0 && r[k].close > r[k].open))
      {
         hasOb = true;
         obLo  = r[k].low;
         obHi  = r[k].high;
      }

   // 4. Entrée et stop
   const double atr = GetATR();
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(atr <= 0.0)
   {
      why = "ATR indisponible";
      g_SmcNoZone++;
      return(false);
   }
   // slBase : ancre du SL « swing » (extrême du repli, ou bas / haut de l'OB s'il est au-delà) ;
   // zoneFar : bord opposé de la zone d'entrée, ancre du SL « zone »
   double entry = 0.0, slBase = ext, zoneFar = ext;
   string etype = "";
   if(InpSmcEntry == ENTRY_FVG && hasFvg)
   {
      entry   = (dir > 0) ? fvgHi : fvgLo;
      zoneFar = (dir > 0) ? fvgLo : fvgHi;
      etype   = "FVG";
   }
   else if((InpSmcEntry == ENTRY_FVG || InpSmcEntry == ENTRY_OB) && hasOb)
   {
      entry   = (dir > 0) ? obHi : obLo;
      slBase  = (dir > 0) ? MathMin(ext, obLo) : MathMax(ext, obHi);
      zoneFar = (dir > 0) ? obLo : obHi;
      etype   = "OB";
   }
   else if(InpSmcEntry == ENTRY_OTE)
   {
      entry = (dir > 0) ? imp - 0.705 * range : imp + 0.705 * range;
      etype = "OTE";
   }
   else if(InpSmcEntry == ENTRY_MARKET)
   {
      entry = (dir > 0) ? ask : bid;
      etype = "MARCHE";
   }
   if(etype == "")
   {
      why = "ni FVG ni Order Block dans l'impulsion";
      g_SmcNoZone++;
      return(false);
   }

   if((dir > 0 && ask <= entry) || (dir < 0 && bid >= entry))
      etype = "MARCHE";   // prix déjà dans la zone : entrée immédiate
   if(etype == "MARCHE")
      entry = (dir > 0) ? ask : bid;

   double sl;
   if(InpSmcSLMode == SMC_SL_ATR)
      sl = (dir > 0) ? entry - InpSLAtrMult * atr : entry + InpSLAtrMult * atr;
   else
   {
      const double anchor = (InpSmcSLMode == SMC_SL_ZONE) ? zoneFar : slBase;
      sl = (dir > 0) ? anchor - InpSmcSLBufferATR * atr : anchor + InpSmcSLBufferATR * atr;
   }
   if(InpSmcMinSLAtr > 0.0 && MathAbs(entry - sl) < InpSmcMinSLAtr * atr && ((dir > 0) == (sl < entry)))
      sl = (dir > 0) ? entry - InpSmcMinSLAtr * atr : entry + InpSmcMinSLAtr * atr;

   const double risk    = (dir > 0) ? entry - sl : sl - entry;
   const double minStop = (SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) + 1) * _Point + (ask - bid);
   if(risk < minStop)
   {
      why = "SL trop proche";
      g_SmcNoZone++;
      return(false);
   }
   if(InpSmcMaxSLAtr > 0.0 && risk > InpSmcMaxSLAtr * atr)
   {
      why = StringFormat("SL trop large (%.1f ATR)", risk / atr);
      g_SmcNoZone++;
      return(false);
   }

   // 5. TP selon le mode : liquidité de session (v1.10), multiple du risque, plafond, ou aucun
   double tp = 0.0, sessRR = 0.0;
   string label = "";
   if(!ComputeTakeProfit(dir, entry, risk, atr, minStop, tp, label, sessRR))
   {
      why = "aucune liquidité de session à R:R suffisant";
      g_SmcNoTarget++;
      return(false);
   }

   // 6. Confluences ICT (sur 7)
   const double oteA = (dir > 0) ? imp - 0.618 * range : imp + 0.618 * range;
   const double oteB = (dir > 0) ? imp - 0.79  * range : imp + 0.79  * range;
   AddConf(st, HtfBias() == dir,                                                  "HTF");
   AddConf(st, HtfPoiTouched(dir, ext, r[iExt].time),                             "POI");
   AddConf(st, RecentSweep(dir, TimeCurrent()),                                   "LIQ");
   AddConf(st, true,                                                              st.event);
   AddConf(st, entry >= MathMin(oteA, oteB) && entry <= MathMax(oteA, oteB),      "OTE");
   AddConf(st, InKillZone(UtcHour(TimeCurrent())),                                "KZ");
   AddConf(st, InDiscountPremium(dir, entry), (dir > 0) ? "DISCOUNT" : "PREMIUM");

   st.entryType = etype;
   st.entry     = NormalizePrice(entry);
   st.sl        = NormalizePrice(sl);
   st.tp        = tp;
   st.target    = label;
   st.detail    = StringFormat("niv %s (%s) ; ext %s ; imp %s ; FVG %s ; OB %s ; ATR %.2f ; sessRR %s",
                               DoubleToString(g_LastEvent.level, _Digits), TimeToString(g_LastEvent.levelTime),
                               DoubleToString(ext, _Digits), DoubleToString(imp, _Digits),
                               hasFvg ? DoubleToString(fvgLo, _Digits) + "-" + DoubleToString(fvgHi, _Digits) : "-",
                               hasOb  ? DoubleToString(obLo, _Digits)  + "-" + DoubleToString(obHi, _Digits)  : "-",
                               atr, (sessRR > 0.0) ? DoubleToString(sessRR, 2) : "-");
   return(true);
}

//! Filtre Markov du mode SMC
bool MarkovFilterOk(const int dir, const double pSess)
{
   if(InpMarkovFilter == MKF_RETURNS)
      return(g_MkL.valid && ((dir > 0) ? g_MkL.pUp > g_MkL.pDown : g_MkL.pDown > g_MkL.pUp));
   if(InpMarkovFilter == MKF_SESSIONS)
      return(pSess >= InpSessionProbMin);
   return(true);
}

//+------------------------------------------------------------------+
//| Évalue un setup SMC sur la bougie qui vient de clôturer           |
//+------------------------------------------------------------------+
void EvaluateSmcSetup()
{
   if(g_LastEvent.time == 0 || g_LastEvent.time != iTime(_Symbol, InpTfLower, 1))
      return;   // pas de cassure sur cette bougie
   bool trigger = (g_LastEvent.label == EV_MSS)
               || (InpSmcTrigger == TRIGGER_CHOCH_MSS && g_LastEvent.label == EV_CHOCH);
   if(!trigger)
      return;

   const int dir  = g_LastEvent.dir;
   string    head = StringFormat("%s %s %s", (g_LastEvent.label == EV_MSS) ? "MSS" : "CHoCH",
                                 (dir > 0) ? "haussier" : "baissier", TimeToString(TimeCurrent(), TIME_MINUTES));
   g_SmcTriggers++;

   // Règles horaires ICT (UTC) : pas d'entrée pendant l'Asian Range (0h-3h) ni au London close (15h-16h)
   int h = UtcHour(TimeCurrent());
   if(h < 3 || h == 15)
   {
      g_SmcRejTime++;
      g_LastSetupText = head + " : hors fenêtre ICT";
      return;
   }
#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
   if(!CanOpenTrade(dir))
      return;
#endif // MSX_INDICATOR

   SmcSetup st;
   string   why = "";
   if(!BuildSmcSetup(dir, st, why))
   {
      g_LastSetupText = head + " : " + why;
      return;
   }
   string summary = StringFormat("%s : %d/7 %s", head, st.score, st.conf);

   if(InpRequireHTFBias && HtfBias() != dir)
   {
      g_SmcRejHTF++;
      g_LastSetupText = summary + " | biais HTF non aligné";
      return;
   }
   int minConf = (h >= 17) ? InpMinConfluencesPM : InpMinConfluences;
   if(st.score < minConf)
   {
      g_SmcRejScore++;
      g_LastSetupText = StringFormat("%s | moins de %d confluences", summary, minConf);
      return;
   }

   // Régime HMM (journalisé : calme / poussée haussière / poussée baissière), puis filtre éventuel
   st.detail += StringFormat(" ; hmm %.2f/%.2f/%.2f", HmmProb(0), HmmProb(1), HmmProb(2));
   if(!HmmFilterOk(dir))
   {
      g_SmcRejHmm++;
      g_LastSetupText = summary + " | filtre HMM (" + HmmRegimeText() + ")";
      return;
   }

   // Contexte Markov (journalisé), puis filtre éventuel
   ComputeMarkov(InpTfLower, g_MkL);
   double pSess = SessionDrawProbability(dir);
   st.detail += StringFormat(" ; pSess %.2f", pSess);
   if(!MarkovFilterOk(dir, pSess))
   {
      g_SmcRejMarkov++;
      g_LastSetupText = summary + " | filtre Markov";
      return;
   }

   g_LastSetupText = StringFormat("%s | %s %s", summary,
                                  (st.entryType == "MARCHE") ? "marché" : "limite " + st.entryType,
                                  DoubleToString(st.entry, _Digits));
#ifdef MSX_INDICATOR
   PublishSmcSignal(st);   // défini par l'indicateur
#else
   PlaceSmcOrder(st);
#endif
}

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
//! Pose l'ordre limite du setup, ou entre au marché
void PlaceSmcOrder(const SmcSetup &st)
{
   const double risk = MathAbs(st.entry - st.sl);
   double lot = CalculateLotSize(risk);
   if(lot > 0.0)
      lot = AdjustLotForMargin(st.dir, lot, st.entry);
   if(lot <= 0.0)
      return;
   const string side = (st.dir > 0) ? "BUY" : "SELL";

   if(st.entryType == "MARCHE")
   {
      if(!SendMarketOrder(st.dir, lot, st.sl, st.tp))
      {
         PrintFormat("Échec %s : %u - %s", side, g_Trade.ResultRetcode(), g_Trade.ResultRetcodeDescription());
         LogRow("FAIL", 0, side, st.entry, lot, st.sl, st.tp, 0.0, true, st.target,
                IntegerToString((int)g_Trade.ResultRetcode()), "SMC", st.score, st.conf, st.entryType, st.detail);
         return;
      }
      double fill = g_Trade.ResultPrice();
      RecordSmcEntry(g_Trade.ResultOrder(), (fill > 0.0) ? fill : st.entry, lot, st);
      return;
   }

   bool ok = (st.dir > 0) ? g_Trade.BuyLimit(lot, st.entry, _Symbol, st.sl, st.tp, ORDER_TIME_GTC, 0, InpComment)
                          : g_Trade.SellLimit(lot, st.entry, _Symbol, st.sl, st.tp, ORDER_TIME_GTC, 0, InpComment);
   uint code = g_Trade.ResultRetcode();
   if(!ok || (code != TRADE_RETCODE_DONE && code != TRADE_RETCODE_PLACED))
   {
      PrintFormat("Échec de l'ordre limite %s : %u - %s", side, code, g_Trade.ResultRetcodeDescription());
      LogRow("FAIL", 0, side, st.entry, lot, st.sl, st.tp, 0.0, true, st.target,
             IntegerToString((int)code), "SMC", st.score, st.conf, st.entryType, st.detail);
      return;
   }
   g_PendingTicket = g_Trade.ResultOrder();
   g_PendingExpiry = TimeCurrent() + InpPendingBars * PeriodSeconds(InpTfLower);
   g_PendingLot    = lot;
   g_PendingRunup  = 0.0;
   g_PendingSetup  = st;
   g_SmcOrders++;
   LogRow("LIMIT", g_PendingTicket, side, st.entry, lot, st.sl, st.tp, 0.0, true, st.target,
          RRText(st.entry, st.sl, st.tp), "SMC", st.score, st.conf, st.entryType, st.detail);
}

//! "RR x.xx" (distance TP / distance SL), "RR -" sans TP
string RRText(const double entry, const double sl, const double tp)
{
   const double risk = MathAbs(entry - sl);
   if(tp <= 0.0 || risk <= 0.0)
      return("RR -");
   return(StringFormat("RR %.2f", MathAbs(tp - entry) / risk));
}

//! Journalise une entrée SMC exécutée (au marché ou par l'ordre limite)
void RecordSmcEntry(const ulong ticket, const double fill, const double lot, const SmcSetup &st)
{
   const string side = (st.dir > 0) ? "BUY" : "SELL";
   const double risk = MathAbs(fill - st.sl);
   g_StatEntries++;
   g_TradesToday++;
   g_SmcFilled++;
   RegisterMemo(ticket, st.dir, fill, risk, lot);
   // Écart favorable atteint par le prix avant l'exécution (multiples du risque) : un TP plus proche
   // que cet écart aurait fait annuler l'ordre (CIBLE_ATTEINTE). Permet de rejouer d'autres TP hors testeur.
   const string detail = (st.entryType == "MARCHE") ? st.detail
                       : st.detail + StringFormat(" ; runup %.2f", (risk > 0.0) ? g_PendingRunup / risk : 0.0);
   LogRow(side, ticket, side, fill, lot, st.sl, st.tp, 0.0, true, st.target,
          RRText(fill, st.sl, st.tp), "SMC", st.score, st.conf, st.entryType, detail, -1.0, -1.0, RiskMoney(risk, lot));
   if(InpEnablePushOnEntry)
      SendNotification(StringFormat("[%s] %s %.2f @ %s | SL %s | TP %s (%s) | %s", _Symbol, side, lot,
                                    DoubleToString(fill, _Digits), DoubleToString(st.sl, _Digits),
                                    DoubleToString(st.tp, _Digits), st.target, st.conf));
}

//! Annule l'ordre limite s'il expire, si la cible est atteinte avant l'exécution, ou hors plage d'entrée
void ManagePendingOrder()
{
   if(g_PendingTicket == 0)
      return;
   if(!OrderSelect(g_PendingTicket))
   {
      // Plus actif : exécuté (la transaction peut arriver après ce tick) ou supprimé par le serveur.
      // En hedging, la position ouverte par l'ordre porte le ticket de l'ordre comme identifiant.
      double price = 0.0, volume = 0.0;
      if(FindEntryDeal(g_PendingTicket, price, volume))
         RecordSmcEntry(g_PendingTicket, price, volume, g_PendingSetup);
      g_PendingTicket = 0;
      return;
   }
   // Écart favorable maximal au prix d'entrée pendant l'attente (prix de sortie du trade : bid / ask)
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double run = (g_PendingSetup.dir > 0) ? bid - g_PendingSetup.entry : g_PendingSetup.entry - ask;
   if(run > g_PendingRunup)
      g_PendingRunup = run;

   string why = "";
   if(TimeCurrent() >= g_PendingExpiry)
      why = "EXPIRE";
   else if(g_PendingSetup.tp > 0.0 && g_PendingSetup.dir > 0 && bid >= g_PendingSetup.tp)
      why = "CIBLE_ATTEINTE";
   else if(g_PendingSetup.tp > 0.0 && g_PendingSetup.dir < 0 && ask <= g_PendingSetup.tp)
      why = "CIBLE_ATTEINTE";
   else if(!IsTradingAllowed() || !IsCapitalSafe())
      why = "HORS_PLAGE";
   if(why != "")
      CancelPending(why);
}

//! Prix et volume de la transaction d'entrée d'une position (historique)
bool FindEntryDeal(const ulong positionId, double &price, double &volume)
{
   if(!HistorySelectByPosition(positionId))
      return(false);
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0 || HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN)
         continue;
      price  = HistoryDealGetDouble(deal, DEAL_PRICE);
      volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
      return(true);
   }
   return(false);
}

void CancelPending(const string why)
{
   if(g_PendingTicket == 0)
      return;
   const ulong ticket = g_PendingTicket;
   if(OrderSelect(ticket) && !g_Trade.OrderDelete(ticket))
   {
      static datetime last_err = 0;
      if(TimeCurrent() - last_err > 300)
      {
         PrintFormat("Annulation de l'ordre #%I64u échouée : %u - %s", ticket,
                     g_Trade.ResultRetcode(), g_Trade.ResultRetcodeDescription());
         last_err = TimeCurrent();
      }
      return;
   }
   g_SmcCancelled++;
   LogRow("CANCEL", ticket, (g_PendingSetup.dir > 0) ? "BUY" : "SELL", g_PendingSetup.entry, g_PendingLot,
          g_PendingSetup.sl, g_PendingSetup.tp, 0.0, false, g_PendingSetup.target, why, "SMC",
          g_PendingSetup.score, g_PendingSetup.conf, g_PendingSetup.entryType, "");
   g_PendingTicket = 0;
}

//+------------------------------------------------------------------+
//| === CHAÎNE DE MARKOV SUR LES ÉTATS DE SESSION ===                 |
//+------------------------------------------------------------------+

#endif // MSX_INDICATOR

//! État d'une session : ce qu'elle a fait de la liquidité de la précédente
int SessionState(const double hi, const double lo, const double prevHi, const double prevLo)
{
   bool tookHigh = hi > prevHi;
   bool tookLow  = lo < prevLo;
   if(tookHigh && tookLow) return(SS_BOTH);
   if(tookHigh)            return(SS_HIGH);
   if(tookLow)             return(SS_LOW);
   return(SS_INSIDE);
}

//+------------------------------------------------------------------+
//| Estime la chaîne de sessions à chaque nouvelle session            |
//+------------------------------------------------------------------+
//! Transitions comptées par type de session (Asie, Londres, New York) : état de la session
//! précédente -> état de la session, sur les InpSessionWindow dernières sessions complètes.
void UpdateSessionModel()
{
   int  curType = 0;
   long nowKey  = SessionKey(TimeCurrent(), curType);
   if(nowKey == g_SessModelKey)
      return;
   g_SessModelKey = nowKey;

   for(int a = 0; a < 3; a++)
      for(int b = 0; b < 4; b++)
         for(int c = 0; c < 4; c++)
            g_SessCnt[a][b][c] = 0.0;
   g_PrevSessState = -1;

   MqlRates r[];
   int got = CopyRates(_Symbol, PERIOD_H1, 1, (InpSessionWindow + 30) * 9, r);   // bougies H1 fermées
   if(got < 50)
      return;

   // Sessions complètes en ordre chronologique (la session en cours est exclue)
   double hi[], lo[];
   int    sessType[];
   long   prevKey = -1;
   int    n = 0;
   for(int i = 0; i < got; i++)
   {
      int  t   = 0;
      long key = SessionKey(r[i].time, t);
      if(key >= nowKey)
         break;
      if(key != prevKey)
      {
         n++;
         ArrayResize(hi, n, 1024);
         ArrayResize(lo, n, 1024);
         ArrayResize(sessType, n, 1024);
         hi[n - 1]       = r[i].high;
         lo[n - 1]       = r[i].low;
         sessType[n - 1] = t;
         prevKey         = key;
      }
      else
      {
         hi[n - 1] = MathMax(hi[n - 1], r[i].high);
         lo[n - 1] = MathMin(lo[n - 1], r[i].low);
      }
   }
   if(n < 4)
      return;

   // La première session peut être tronquée : états fiables à partir de la 3e session copiée
   int st[];
   ArrayResize(st, n);
   st[0] = SS_INSIDE;
   for(int g = 1; g < n; g++)
      st[g] = SessionState(hi[g], lo[g], hi[g - 1], lo[g - 1]);
   for(int g = MathMax(3, n - InpSessionWindow); g < n; g++)
      g_SessCnt[sessType[g]][st[g - 1]][st[g]] += 1.0;

   g_PrevSessState = st[n - 1];
   g_PrevSessHigh  = hi[n - 1];
   g_PrevSessLow   = lo[n - 1];
}

//+------------------------------------------------------------------+
//| Probabilité que la session en cours prenne la liquidité visée     |
//+------------------------------------------------------------------+
//! Pour un achat : P(la session prend le haut de la précédente). Si elle a déjà pris le bas (sweep),
//! P(elle prend aussi le haut | elle a pris le bas) : le « Judas swing » de l'ICT. Symétrique en vente.
//! Lissage de Laplace ; 0,5 sans données.
double SessionDrawProbability(const int dir)
{
   if(g_PrevSessState < 0 || g_PrevSessHigh <= 0.0 || g_CurSessHigh <= 0.0)
      return(0.5);
   const int    tau = g_CurSessionType, sig = g_PrevSessState;
   const double a   = 1.0;
   double nI = g_SessCnt[tau][sig][SS_INSIDE];
   double nH = g_SessCnt[tau][sig][SS_HIGH];
   double nL = g_SessCnt[tau][sig][SS_LOW];
   double nB = g_SessCnt[tau][sig][SS_BOTH];
   bool tookHigh = g_CurSessHigh > g_PrevSessHigh;
   bool tookLow  = g_CurSessLow  < g_PrevSessLow;
   if(dir > 0)
   {
      if(tookHigh) return(1.0);
      if(tookLow)  return((nB + a) / (nL + nB + 2.0 * a));
      return((nH + nB + a) / (nI + nH + nL + nB + 2.0 * a));
   }
   if(tookLow)  return(1.0);
   if(tookHigh) return((nB + a) / (nH + nB + 2.0 * a));
   return((nL + nB + a) / (nI + nH + nL + nB + 2.0 * a));
}

//+------------------------------------------------------------------+
//| === EXÉCUTION ===                                                 |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| === RÉGIME HMM ===                                                |
//+------------------------------------------------------------------+

//! Inverses et normalisations des covariances (une fois au démarrage)
void HmmPrepare()
{
   for(int k = 0; k < HMM_STATES; k++)
   {
      double a = HMM_COV[k * 4], b = HMM_COV[k * 4 + 1], c = HMM_COV[k * 4 + 2], d = HMM_COV[k * 4 + 3];
      double det = a * d - b * c;
      if(det <= 1e-12)
         det = 1e-12;
      g_HmmInv[k * 4]     =  d / det;
      g_HmmInv[k * 4 + 1] = -b / det;
      g_HmmInv[k * 4 + 2] = -c / det;
      g_HmmInv[k * 4 + 3] =  a / det;
      g_HmmLogNorm[k]     = -MathLog(2.0 * M_PI) - 0.5 * MathLog(det);
      g_HmmLogAlpha[k]    = -MathLog((double)HMM_STATES);
   }
   g_HmmReady   = false;
   g_HmmLastBar = 0;
}

double LogSumExp3(const double &v[])
{
   double m = MathMax(v[0], MathMax(v[1], v[2]));
   return(m + MathLog(MathExp(v[0] - m) + MathExp(v[1] - m) + MathExp(v[2] - m)));
}

//! Intègre une bougie H1 fermée : P(état | passé) par l'algorithme forward
void HmmStep(const MqlRates &bar)
{
   if(bar.open <= 0.0 || bar.close <= 0.0)
      return;
   const double r  = MathLog(bar.close / bar.open) * 1e4;
   const double lr = MathLog(MathMax((bar.high - bar.low) / bar.open * 1e4, 0.5));
   const double z0 = (r  - HMM_IN_MEAN[0]) / HMM_IN_SD[0];
   const double z1 = (lr - HMM_IN_MEAN[1]) / HMM_IN_SD[1];
   double next[HMM_STATES], t[HMM_STATES];
   for(int j = 0; j < HMM_STATES; j++)
   {
      const double d0 = z0 - HMM_MEAN[j * 2], d1 = z1 - HMM_MEAN[j * 2 + 1];
      const double q  = g_HmmInv[j * 4] * d0 * d0 + (g_HmmInv[j * 4 + 1] + g_HmmInv[j * 4 + 2]) * d0 * d1
                      + g_HmmInv[j * 4 + 3] * d1 * d1;
      const double logb = g_HmmLogNorm[j] - 0.5 * q;
      if(!g_HmmReady)
         next[j] = MathLog(MathMax(HMM_START[j], 1e-300)) + logb;
      else
      {
         for(int i = 0; i < HMM_STATES; i++)
            t[i] = g_HmmLogAlpha[i] + MathLog(MathMax(HMM_TRANS[i * 3 + j], 1e-300));
         next[j] = LogSumExp3(t) + logb;
      }
   }
   const double norm = LogSumExp3(next);
   for(int j = 0; j < HMM_STATES; j++)
      g_HmmLogAlpha[j] = next[j] - norm;
   g_HmmReady = true;
}

//! Intègre les bougies H1 fermées depuis le dernier appel (chauffe sur InpHmmWarmupBars au premier appel)
void HmmUpdate()
{
   datetime last = iTime(_Symbol, PERIOD_H1, 1);   // dernière bougie H1 fermée
   if(last == 0 || last == g_HmmLastBar)
      return;
   int count = InpHmmWarmupBars;
   if(g_HmmLastBar > 0)
   {
      int sh = iBarShift(_Symbol, PERIOD_H1, g_HmmLastBar, true);
      if(sh >= 1)
         count = sh - 1;
      else
      {
         g_HmmReady   = false;   // historique décalé : nouvelle chauffe
         g_HmmLastBar = 0;
      }
   }
   if(count <= 0)
      return;
   MqlRates r[];
   int got = CopyRates(_Symbol, PERIOD_H1, 1, count, r);   // ordre chronologique
   for(int k = 0; k < got; k++)
      if(r[k].time > g_HmmLastBar)
         HmmStep(r[k]);
   if(got > 0)
      g_HmmLastBar = r[got - 1].time;
}

double HmmProb(const int k)
{
   return(g_HmmReady ? MathExp(g_HmmLogAlpha[k]) : 0.0);
}

//! Régime courant : 0 calme, 1 poussée haussière, 2 poussée baissière, -1 si le filtre n'est pas prêt
int HmmRegime()
{
   if(!g_HmmReady)
      return(-1);
   if(HmmProb(0) >= InpHmmCalmProb)
      return(0);
   return((g_HmmLogAlpha[1] >= g_HmmLogAlpha[2]) ? 1 : 2);
}

string HmmRegimeText()
{
   int reg = HmmRegime();
   if(reg < 0)  return("indisponible");
   if(reg == 0) return("calme");
   return((reg == 1) ? "poussée haussière" : "poussée baissière");
}

//! Le régime autorise-t-il un trade dans ce sens ?
bool HmmFilterOk(const int dir)
{
   if(InpHmmFilter == HMM_OFF)
      return(true);
   int reg = HmmRegime();
   if(reg < 0)
      return(false);
   switch(InpHmmFilter)
   {
      case HMM_CALM:     return(reg == 0);
      case HMM_AGITATED: return(reg != 0);
      case HMM_ALIGNED:  return((reg == 1 && dir > 0) || (reg == 2 && dir < 0));
      default:           return((reg == 1 && dir < 0) || (reg == 2 && dir > 0));   // HMM_COUNTER
   }
}

string HmmFilterName()
{
   switch(InpHmmFilter)
   {
      case HMM_CALM:     return("calme seulement");
      case HMM_AGITATED: return("agité seulement");
      case HMM_ALIGNED:  return("poussée dans le sens du trade");
      case HMM_COUNTER:  return("poussée à contre-sens");
      default:           return("aucun");
   }
}

//! Détecte une nouvelle bougie sur le TF spécifié
bool IsNewBar(const ENUM_TIMEFRAMES tf, datetime &last_time)
{
   datetime current = (datetime)SeriesInfoInteger(_Symbol, tf, SERIES_LASTBAR_DATE);
   if(current == 0 || current == last_time)
      return(false);
   last_time = current;
   return(true);
}

double GetATR()
{
   double buf[1];
   if(CopyBuffer(g_HandleATR, 0, 1, 1, buf) != 1)
      return(0.0);
   return(buf[0]);
}

double GetSLDistance(const double atr)
{
   if(InpSLMode == SL_FIXED_POINTS)
      return(InpSLPoints * _Point);
   return(atr * InpSLAtrMult);
}

double NormalizePrice(const double price)
{
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double p    = (tick > 0.0) ? MathRound(price / tick) * tick : price;
   return(NormalizeDouble(p, _Digits));
}

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
int CountPositions(const ENUM_POSITION_TYPE type)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == type) count++;
   }
   return(count);
}

//! Positions et ordres en attente de l'EA (même magic) sur tous les symboles du portefeuille
int CountPortfolioEngagements()
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket != 0 && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber) n++;
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket != 0 && OrderGetInteger(ORDER_MAGIC) == InpMagicNumber) n++;
   }
   return(n);
}

//! Le plafond du portefeuille (toutes instances de l'EA confondues) laisse-t-il la place à un trade ?
bool PortfolioRoomOk()
{
   return(InpMaxPortfolioPositions <= 0 || CountPortfolioEngagements() < InpMaxPortfolioPositions);
}

//! Perte en devise du compte si le SL (distance `dist`) est touché avec `lot`
double RiskMoney(const double dist, const double lot)
{
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   return((tickSize > 0.0) ? dist * tickValue / tickSize * lot : 0.0);
}

//! Vrai si au moins une direction peut encore recevoir une position
bool CouldOpenAnyTrade()
{
   if(g_PendingTicket != 0)
      return(false);   // un ordre limite SMC attend déjà
   if(!PortfolioRoomOk())
      return(false);
   int buys  = CountPositions(POSITION_TYPE_BUY);
   int sells = CountPositions(POSITION_TYPE_SELL);
   return((sells == 0 && buys < InpMaxTradesSameDirection) || (buys == 0 && sells < InpMaxTradesSameDirection));
}

bool CanOpenTrade(const int signal)
{
   ENUM_POSITION_TYPE same     = (signal > 0) ? POSITION_TYPE_BUY  : POSITION_TYPE_SELL;
   ENUM_POSITION_TYPE opposite = (signal > 0) ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
   if(CountPositions(opposite) > 0)
      return(false);
   if(CountPositions(same) >= InpMaxTradesSameDirection)
      return(false);
   if(!PortfolioRoomOk())
      return(false);
   if(g_MarginMode == ACCOUNT_MARGIN_MODE_RETAIL_NETTING && g_Position.Select(_Symbol))
   {
      if(g_Position.PositionType() != same)
         return(false);
   }
   return(true);
}

bool IsDailyTradeLimitOk()
{
   int limit = InpMaxTradesPerDay;
   if(g_DirMaxTrades > 0 && (limit <= 0 || g_DirMaxTrades < limit))
      limit = g_DirMaxTrades;
   return(limit <= 0 || g_TradesToday < limit);
}

#endif // MSX_INDICATOR

double NormalizeLotDown(const double lot)
{
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0)
      step = 0.01;
   double v = MathFloor(lot / step + 1e-9) * step;
   v = MathMin(v, maxLot);
   return(NormalizeDouble(v, 2));
}

//! Risque par trade (%) : InpRiskPercent, multiplié par InpDDRiskFactor tant que l'equity est à
//! InpDDRiskThreshold % ou plus sous son pic
double CurrentRiskPercent()
{
   if(InpDDRiskThreshold <= 0.0 || g_PeakEquity <= 0.0)
      return(InpRiskPercent * g_DirRiskFactor);
   double dd = (g_PeakEquity - AccountInfoDouble(ACCOUNT_EQUITY)) / g_PeakEquity * 100.0;
   double risk = (dd >= InpDDRiskThreshold) ? InpRiskPercent * InpDDRiskFactor : InpRiskPercent;
   return(risk * g_DirRiskFactor);
}

//! Taille de lot selon le mode configuré
double CalculateLotSize(const double sl_distance)
{
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double lot    = 0.0;

   if(InpLotMode == LOT_FIXED)
      lot = InpLotFixed;
   else if(InpLotMode == LOT_BALANCE_STEP)
   {
      double steps = MathFloor(AccountInfoDouble(ACCOUNT_BALANCE) / InpStepBalance);
      lot = MathMax(steps * InpLotPerStep, InpLotPerStep);
   }
   else
   {
      if(sl_distance <= 0.0)
         return(0.0);
      double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * CurrentRiskPercent() / 100.0;
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickValue <= 0.0 || tickSize <= 0.0)
         return(0.0);
      double lossPerLot = sl_distance * tickValue / tickSize;
      if(lossPerLot <= 0.0)
         return(0.0);
      lot = riskMoney / lossPerLot;
      if(lot < minLot)
      {
         // Le lot minimum dépasserait nettement le risque visé : pas de trade
         if(minLot * lossPerLot > riskMoney * 1.5)
         {
            PrintFormat("Lot minimum %.2f = risque %.2f > 1,5 x risque visé %.2f : trade ignoré",
                        minLot, minLot * lossPerLot, riskMoney);
            return(0.0);
         }
         lot = minLot;
      }
   }

   lot = NormalizeLotDown(lot);
   if(lot < minLot)
      lot = minLot;
   return(lot);
}

//! Réduit le lot si la marge libre ne suffit pas
double AdjustLotForMargin(const int signal, double lot, const double price)
{
   ENUM_ORDER_TYPE type = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double free   = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.9;
   double margin = 0.0;
   if(!OrderCalcMargin(type, _Symbol, lot, price, margin))
      return(0.0);
   if(margin > free && margin > 0.0)
   {
      lot = NormalizeLotDown(lot * free / margin);
      if(lot < minLot)
      {
         Print("Marge insuffisante pour le lot minimum : trade ignoré");
         return(0.0);
      }
   }
   return(lot);
}

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
//! Envoie l'ordre au marché, une nouvelle tentative en cas de requote
bool SendMarketOrder(const int signal, const double lot, const double sl, const double tp)
{
   for(int attempt = 0; attempt < 2; attempt++)
   {
      bool ok = (signal > 0) ? g_Trade.Buy(lot, _Symbol, 0.0, sl, tp, InpComment)
                             : g_Trade.Sell(lot, _Symbol, 0.0, sl, tp, InpComment);
      uint code = g_Trade.ResultRetcode();
      if(ok && (code == TRADE_RETCODE_DONE || code == TRADE_RETCODE_PLACED))
         return(true);
      if(code != TRADE_RETCODE_REQUOTE && code != TRADE_RETCODE_PRICE_CHANGED && code != TRADE_RETCODE_PRICE_OFF)
         break;
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Calcule SL / TP / lot et ouvre la position                        |
//+------------------------------------------------------------------+
void ExecuteTrade(const int signal)
{
   g_StatSignals++;

   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entry = (signal > 0) ? ask : bid;
   double atr   = GetATR();
   if(atr <= 0.0 && (InpSLMode == SL_ATR || InpMaxTPAtrMult > 0.0))
      return;

   // SL
   double slDist  = GetSLDistance(atr);
   double minStop = (SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) + 1) * _Point + (ask - bid);
   if(slDist < minStop)
      slDist = minStop;

   // TP selon le mode : niveau de session non liquidé (R:R minimum), multiple du risque, plafond, ou aucun
   double tp = 0.0, sessRR = 0.0;
   string label = "";
   if(!ComputeTakeProfit(signal, entry, slDist, atr, minStop, tp, label, sessRR))
   {
      g_StatNoTarget++;
      return;
   }

   double sl = NormalizePrice((signal > 0) ? entry - slDist : entry + slDist);

   // Lot
   double lot = CalculateLotSize(slDist);
   if(lot > 0.0)
      lot = AdjustLotForMargin(signal, lot, entry);
   if(lot <= 0.0)
      return;

   string side = (signal > 0) ? "BUY" : "SELL";
   if(!SendMarketOrder(signal, lot, sl, tp))
   {
      PrintFormat("Échec %s : %u - %s", side, g_Trade.ResultRetcode(), g_Trade.ResultRetcodeDescription());
      LogRow("FAIL", 0, side, entry, lot, sl, tp, 0.0, true, label,
             IntegerToString((int)g_Trade.ResultRetcode()), "MARKOV", -1, "", "MARCHE");
      return;
   }

   ulong ticket = g_Trade.ResultOrder();   // en hedging : ticket de position = ticket de l'ordre d'ouverture
   g_StatEntries++;
   g_TradesToday++;

   double fill = g_Trade.ResultPrice();
   if(fill <= 0.0)
      fill = entry;
   RegisterMemo(ticket, signal, fill, MathAbs(fill - sl), lot);
   LogRow(side, ticket, side, fill, lot, sl, tp, 0.0, true, label, RRText(fill, sl, tp), "MARKOV", -1, "", "MARCHE",
          StringFormat("sessRR %s", (sessRR > 0.0) ? DoubleToString(sessRR, 2) : "-"),
          -1.0, -1.0, RiskMoney(MathAbs(fill - sl), lot));

   if(InpEnablePushOnEntry)
      SendNotification(StringFormat("[%s] %s %.2f @ %s | SL %s | TP %s (%s)", _Symbol, side, lot,
                                    DoubleToString(fill, _Digits), DoubleToString(sl, _Digits),
                                    DoubleToString(tp, _Digits), label));
}

//+------------------------------------------------------------------+
//| === MÉMO DES POSITIONS (risque initial, volume initial) ===       |
//+------------------------------------------------------------------+

int FindMemo(const ulong ticket)
{
   for(int k = 0; k < ArraySize(g_Memo); k++)
      if(g_Memo[k].ticket == ticket)
         return(k);
   return(-1);
}

//! Crée (ou réinitialise) le mémo d'une position ; renvoie son index
int RegisterMemo(const ulong ticket, const int dir, const double open, const double risk, const double volume)
{
   int k = FindMemo(ticket);
   if(k < 0)
   {
      k = ArraySize(g_Memo);
      ArrayResize(g_Memo, k + 1, 16);
   }
   g_Memo[k].ticket      = ticket;
   g_Memo[k].dir         = dir;
   g_Memo[k].open        = open;
   g_Memo[k].risk        = risk;
   g_Memo[k].volume      = volume;
   g_Memo[k].maxFav      = 0.0;
   g_Memo[k].maxAdv      = 0.0;
   g_Memo[k].partialDone = false;
   return(k);
}

//! Met à jour les excursions maximales d'une position avec un prix de sortie (bid achat, ask vente)
void UpdateExcursion(const int k, const double exitPrice)
{
   const double move = (exitPrice - g_Memo[k].open) * g_Memo[k].dir;
   if(move > g_Memo[k].maxFav)
      g_Memo[k].maxFav = move;
   if(-move > g_Memo[k].maxAdv)
      g_Memo[k].maxAdv = -move;
}

//! Excursions de chaque position de l'EA, à chaque tick (journalisées en multiples de R à la sortie)
void TrackExcursions()
{
   if(PositionsTotal() == 0)
      return;
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber || PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int k = EnsureMemo(ticket);
      if(k < 0) continue;
      UpdateExcursion(k, (g_Memo[k].dir > 0) ? bid : ask);
   }
}

void RemoveMemo(const ulong ticket)
{
   int k = FindMemo(ticket);
   if(k < 0)
      return;
   int last = ArraySize(g_Memo) - 1;
   if(k != last)
      g_Memo[k] = g_Memo[last];
   ArrayResize(g_Memo, last);
}

//! Index du mémo d'une position ouverte ; recréé depuis l'ordre d'ouverture (historique) si l'EA a
//! été redémarré. -1 si la position est introuvable. Laisse la position sélectionnée.
int EnsureMemo(const ulong ticket)
{
   int k = FindMemo(ticket);
   if(k >= 0)
      return(k);

   if(!PositionSelectByTicket(ticket))
      return(-1);
   ulong  posId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   double open  = PositionGetDouble(POSITION_PRICE_OPEN);
   int    dir   = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   double risk  = 0.0, initVolume = 0.0;
   if(HistoryOrderSelect(posId))
   {
      double sl0 = HistoryOrderGetDouble(posId, ORDER_SL);
      initVolume = HistoryOrderGetDouble(posId, ORDER_VOLUME_INITIAL);
      if(sl0 > 0.0)
         risk = MathAbs(open - sl0);
   }
   if(!PositionSelectByTicket(ticket))
      return(-1);
   if(risk <= 0.0 && PositionGetDouble(POSITION_SL) > 0.0)
      risk = MathAbs(open - PositionGetDouble(POSITION_SL));
   if(initVolume <= 0.0)
      initVolume = PositionGetDouble(POSITION_VOLUME);
   return(RegisterMemo(ticket, dir, open, risk, initVolume));
}

//! Risque initial (1 R) et volume initial de la position (mémo, ou historique si l'EA a été redémarré)
bool GetPositionMemo(const ulong ticket, double &risk, double &initVolume)
{
   risk       = 0.0;
   initVolume = 0.0;
   int k = EnsureMemo(ticket);
   if(k < 0)
      return(false);
   risk       = g_Memo[k].risk;
   initVolume = g_Memo[k].volume;
   return(risk > 0.0);
}

//+------------------------------------------------------------------+
//| === GESTION DES POSITIONS OUVERTES ===                            |
//+------------------------------------------------------------------+

void ManageOpenPositions()
{
   if(!InpEnablePartialClose && !InpEnableBreakEven && InpTrailMode == TRAIL_NONE)
      return;
   if(PositionsTotal() == 0)
      return;
   ApplyPartialClose();
   ApplyBreakEven();
   ApplyTrailingStop();
}

void ApplyPartialClose()
{
   if(!InpEnablePartialClose)
      return;
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !g_Position.SelectByTicket(ticket)) continue;
      if(g_Position.Magic() != InpMagicNumber || g_Position.Symbol() != _Symbol) continue;

      int k = EnsureMemo(ticket);
      if(k < 0 || g_Memo[k].risk <= 0.0 || g_Memo[k].partialDone) continue;
      if(!g_Position.SelectByTicket(ticket)) continue;

      double vol = g_Position.Volume();
      if(vol < g_Memo[k].volume - minLot / 2.0)   // partiel déjà effectué (EA redémarré)
      {
         g_Memo[k].partialDone = true;
         continue;
      }

      double open   = g_Position.PriceOpen();
      double profit = (g_Position.PositionType() == POSITION_TYPE_BUY)
                    ? SymbolInfoDouble(_Symbol, SYMBOL_BID) - open
                    : open - SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(profit < InpPartialAtR * g_Memo[k].risk) continue;

      // Lot indivisible (petit compte) : pas de partiel, mais le SL est quand même protégé
      double part = NormalizeLotDown(vol * InpPartialPercent / 100.0);
      bool   done = true;
      if(part >= minLot && vol - part >= minLot)
      {
         g_LastCloseReason = "PARTIEL";
         done = g_Trade.PositionClosePartial(ticket, part);
      }
      if(!done)
         continue;
      g_Memo[k].partialDone = true;
      if(InpMoveSLAfterPartial && g_Position.SelectByTicket(ticket))
      {
         double beSL  = NormalizePrice(open);
         double curSL = g_Position.StopLoss();
         bool   better = (g_Position.PositionType() == POSITION_TYPE_BUY) ? (curSL < beSL - _Point / 2.0)
                                                                         : (curSL == 0.0 || curSL > beSL + _Point / 2.0);
         if(better)
            g_Trade.PositionModify(ticket, beSL, g_Position.TakeProfit());
      }
   }
}

void ApplyBreakEven()
{
   if(!InpEnableBreakEven)
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !g_Position.SelectByTicket(ticket)) continue;
      if(g_Position.Magic() != InpMagicNumber || g_Position.Symbol() != _Symbol) continue;

      double risk = 0.0, initVol = 0.0;
      if(!GetPositionMemo(ticket, risk, initVol)) continue;
      if(!g_Position.SelectByTicket(ticket)) continue;

      double offset = InpBEOffsetR * risk;
      double open  = g_Position.PriceOpen();
      double curSL = g_Position.StopLoss();
      double tp    = g_Position.TakeProfit();

      if(g_Position.PositionType() == POSITION_TYPE_BUY)
      {
         double bid  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double beSL = NormalizePrice(open + offset);
         if(bid - open >= InpBETriggerR * risk && curSL < beSL - _Point / 2.0 && beSL < bid)
            if(g_Trade.PositionModify(ticket, beSL, tp))
               LogRow("BE", ticket, "BUY", beSL, g_Position.Volume(), beSL, tp, 0.0, false, "", "break-even");
      }
      else
      {
         double ask  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double beSL = NormalizePrice(open - offset);
         if(open - ask >= InpBETriggerR * risk && (curSL == 0.0 || curSL > beSL + _Point / 2.0) && beSL > ask)
            if(g_Trade.PositionModify(ticket, beSL, tp))
               LogRow("BE", ticket, "SELL", beSL, g_Position.Volume(), beSL, tp, 0.0, false, "", "break-even");
      }
   }
}

//! Stop suiveur : distance fixe ou ATR derrière le prix, ou derrière chaque nouveau swing du TF signal
//! (swing low pour un achat, swing high pour une vente, confirmé après l'entrée), une fois X R atteints
void ApplyTrailingStop()
{
   if(InpTrailMode == TRAIL_NONE)
      return;
   double atr  = GetATR();
   double dist = 0.0;
   if(InpTrailMode == TRAIL_FIXED_POINTS)
      dist = InpTrailDistPoints * _Point;
   else if(atr <= 0.0)
      return;
   else if(InpTrailMode == TRAIL_ATR)
      dist = atr * InpTrailAtrMult;
   const double buffer = InpSmcSLBufferATR * atr;   // marge au-delà du swing (mode structure)

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !g_Position.SelectByTicket(ticket)) continue;
      if(g_Position.Magic() != InpMagicNumber || g_Position.Symbol() != _Symbol) continue;

      double risk = 0.0, initVol = 0.0;
      if(!GetPositionMemo(ticket, risk, initVol)) continue;
      if(!g_Position.SelectByTicket(ticket)) continue;

      double   open   = g_Position.PriceOpen();
      double   curSL  = g_Position.StopLoss();
      double   tp     = g_Position.TakeProfit();
      datetime opened = g_Position.Time();

      if(g_Position.PositionType() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(bid - open < InpTrailStartR * risk) continue;
         double newSL;
         if(InpTrailMode == TRAIL_STRUCTURE)
         {
            if(g_Ltf.lastLow.time <= opened || g_Ltf.lastLow.price <= 0.0) continue;   // pas de nouveau swing low
            newSL = NormalizePrice(g_Ltf.lastLow.price - buffer);
         }
         else
            newSL = NormalizePrice(bid - dist);
         if(newSL > curSL + _Point && newSL < bid)
            g_Trade.PositionModify(ticket, newSL, tp);
      }
      else
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(open - ask < InpTrailStartR * risk) continue;
         double newSL;
         if(InpTrailMode == TRAIL_STRUCTURE)
         {
            if(g_Ltf.lastHigh.time <= opened || g_Ltf.lastHigh.price <= 0.0) continue;
            newSL = NormalizePrice(g_Ltf.lastHigh.price + buffer);
         }
         else
            newSL = NormalizePrice(ask + dist);
         if((curSL == 0.0 || newSL < curSL - _Point) && newSL > ask)
            g_Trade.PositionModify(ticket, newSL, tp);
      }
   }
}

//+------------------------------------------------------------------+
//| === FILTRES ===                                                   |
//+------------------------------------------------------------------+

#endif // MSX_INDICATOR

//! Directives du jour écrites par l'analyste (Claude) dans Terminal\Common\Files, format "clé = valeur" :
//!   date = 2026.10.19        jour de validité (heure serveur) ; un fichier d'un autre jour est ignoré
//!   trading = 0              0 = aucune nouvelle entrée aujourd'hui
//!   risk_factor = 0.5        multiplicateur du risque, ramené dans [0 ; 1]
//!   news_minutes = 30        fenêtre autour de 8h30 New York, retenue si plus large que l'input
//!   max_trades = 2           plafond de trades du jour, retenu s'il est plus bas que l'input
//!   no_entry = 13:00-15:00   fenêtres sans entrée en plus de InpNewsExclusionWindows
//! Les directives ne peuvent que rendre l'EA plus prudent : stops, sorties et limites de DD ne changent pas.
void LoadDirectives()
{
   bool   trading = true;
   double factor  = 1.0;
   int    news = 0, maxTrades = 0;
   string windows = "", status = "aucune directive";

   if(InpUseDirectives)
   {
      int h = FileOpen(InpDirectivesFile, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE)
         status = "fichier de directives absent";
      else
      {
         string today = TimeToString(TimeCurrent(), TIME_DATE), date = "";
         bool   tr = true;
         double fa = 1.0;
         int    ne = 0, mt = 0;
         string wi = "";
         while(!FileIsEnding(h))
         {
            string line = FileReadString(h);
            int hash = StringFind(line, "#");
            if(hash >= 0)
               line = StringSubstr(line, 0, hash);
            int eq = StringFind(line, "=");
            if(eq < 0)
               continue;
            string key = StringSubstr(line, 0, eq), val = StringSubstr(line, eq + 1);
            StringTrimLeft(key); StringTrimRight(key); StringToLower(key);
            StringTrimLeft(val); StringTrimRight(val);
            if(key == "date")              { date = val; StringReplace(date, "-", "."); }
            else if(key == "trading")      tr = (StringToInteger(val) != 0);
            else if(key == "risk_factor")  fa = MathMax(0.0, MathMin(1.0, StringToDouble(val)));
            else if(key == "news_minutes") ne = (int)MathMax(0, MathMin(120, StringToInteger(val)));
            else if(key == "max_trades")   mt = (int)MathMax(0, StringToInteger(val));
            else if(key == "no_entry")     { wi = val; StringReplace(wi, " ", ""); }
         }
         FileClose(h);
         if(date != today)
            status = "directives périmées (" + (date == "" ? "sans date" : date) + ")";
         else
         {
            trading = tr; factor = fa; news = ne; maxTrades = mt; windows = wi;
            status = StringFormat("directives du %s : entrées %s, risque x%.2f, annonces ±%d min, max %d trades, fenêtres %s",
                                  date, trading ? "oui" : "non", factor, MathMax(news, InpAvoidUSDataMinutes),
                                  maxTrades, windows == "" ? "-" : windows);
         }
      }
   }
   g_DirTrading = trading; g_DirRiskFactor = factor; g_DirNewsMinutes = news;
   g_DirMaxTrades = maxTrades; g_DirWindows = windows;
   if(InpUseDirectives && status != g_DirSummary)
   {
      Print("Analyste : ", status);
      g_DirSummary = status;
   }
}

//! Jour et plage horaire autorisent-ils une nouvelle entrée ?
bool IsTradingAllowed()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   switch(dt.day_of_week)
   {
      case 1: if(!InpTradeMonday)    return(false); break;
      case 2: if(!InpTradeTuesday)   return(false); break;
      case 3: if(!InpTradeWednesday) return(false); break;
      case 4: if(!InpTradeThursday)  return(false); break;
      case 5: if(!InpTradeFriday)    return(false); break;
      default: return(false);   // samedi, dimanche
   }
   if(!g_DirTrading)
      return(false);
   if(dt.hour < InpEntryStartHour || dt.hour >= EntryEndHour(dt))
      return(false);
   int nowMin = dt.hour * 60 + dt.min;
   if(InpEnableForceClose && nowMin >= DayCloseMinutes(dt))
      return(false);
   if(IsInExcludedWindow(nowMin) || IsInWindowList(g_DirWindows, nowMin))
      return(false);
   if(NearUSDataRelease(TimeCurrent()))
      return(false);
   return(true);
}

//! N-ième dimanche d'un mois (00h00)
datetime NthSunday(const int year, const int month, const int n)
{
   MqlDateTime d;
   ZeroMemory(d);
   d.year = year;
   d.mon  = month;
   d.day  = 1;
   datetime first = StructToTime(d);
   TimeToStruct(first, d);
   int offset = (7 - d.day_of_week) % 7;   // jours jusqu'au premier dimanche
   return(first + (offset + 7 * (n - 1)) * 86400);
}

//! Heure d'été américaine : du 2e dimanche de mars (2h locale = 7h UTC) au 1er dimanche de novembre (6h UTC)
bool IsUSDaylightTime(const datetime utc)
{
   MqlDateTime d;
   TimeToStruct(utc, d);
   datetime start = NthSunday(d.year, 3, 2) + 7 * 3600;
   datetime end   = NthSunday(d.year, 11, 1) + 6 * 3600;
   return(utc >= start && utc < end);
}

//! Sommes-nous à +/- InpAvoidUSDataMinutes de 8h30 heure de New York (NFP, CPI, PCE, PPI, ventes au détail) ?
//! Spread, slippage et retournements brutaux y sont fréquents.
bool NearUSDataRelease(const datetime serverTime)
{
   int minutes = MathMax(InpAvoidUSDataMinutes, g_DirNewsMinutes);
   if(minutes <= 0)
      return(false);
   datetime utc = serverTime - InpServerGMTOffset * 3600;
   MqlDateTime d;
   TimeToStruct(utc, d);
   if(d.day_of_week < 1 || d.day_of_week > 5)
      return(false);
   int release = IsUSDaylightTime(utc) ? 12 * 60 + 30 : 13 * 60 + 30;   // 8h30 heure de New York, en UTC
   int nowMin  = d.hour * 60 + d.min;
   return(MathAbs(nowMin - release) <= minutes);
}

//! Jour de clôture anticipée de l'or (jours fériés US du CME) : MLK, Presidents Day, Memorial Day,
//! Juneteenth, Independence Day, Labor Day, Thanksgiving, Black Friday, veille de Noël.
//! Historique Exness 2022-2026 : ces jours-là, la dernière cotation tombe entre 16h44 et 19h44 GMT.
bool IsUSEarlyCloseDay(const MqlDateTime &dt)
{
   int m = dt.mon, d = dt.day, w = dt.day_of_week;   // w : 0 = dimanche ... 6 = samedi
   if(m == 1  && w == 1 && d >= 15 && d <= 21) return(true);   // Martin Luther King Day (3e lundi)
   if(m == 2  && w == 1 && d >= 15 && d <= 21) return(true);   // Presidents Day (3e lundi)
   if(m == 5  && w == 1 && d >= 25)            return(true);   // Memorial Day (dernier lundi)
   if(m == 6  && ((d == 19 && w >= 1 && w <= 5) || (d == 18 && w == 5) || (d == 20 && w == 1)))
      return(true);                                            // Juneteenth (jour observé)
   if(m == 7  && ((d == 4 && w >= 1 && w <= 5) || (d == 3 && w == 5) || (d == 5 && w == 1)))
      return(true);                                            // Independence Day (jour observé)
   if(m == 9  && w == 1 && d <= 7)             return(true);   // Labor Day (1er lundi)
   if(m == 11 && w == 4 && d >= 22 && d <= 28) return(true);   // Thanksgiving (4e jeudi)
   if(m == 11 && w == 5 && d >= 23 && d <= 29) return(true);   // Black Friday (lendemain)
   if(m == 12 && d == 24 && w >= 1 && w <= 5)  return(true);   // Veille de Noël
   return(false);
}

//! Clôture anticipée ce jour-là ? Seulement pour l'or (métaux du CME) : le Forex au comptant cote
//! normalement les jours fériés US.
bool HolidayEarlyClose(const MqlDateTime &dt)
{
   return(g_IsGold && InpUSHolidayEarlyClose && IsUSEarlyCloseDay(dt));
}

//! Heure à partir de laquelle plus aucune entrée n'est permise ce jour-là
int EntryEndHour(const MqlDateTime &dt)
{
   if(HolidayEarlyClose(dt) && InpHolidayLastEntryHour < InpEntryEndHour)
      return(InpHolidayLastEntryHour);
   return(InpEntryEndHour);
}

//! Minute du jour (heure serveur) de la fermeture forcée ce jour-là
int DayCloseMinutes(const MqlDateTime &dt)
{
   int normal  = InpDailyCloseHour * 60 + InpDailyCloseMinute;
   int holiday = InpHolidayCloseHour * 60 + InpHolidayCloseMinute;
   if(HolidayEarlyClose(dt) && holiday < normal)
      return(holiday);
   return(normal);
}

int ParseHHMM(const string s)
{
   string p[];
   if(StringSplit(s, ':', p) != 2)
      return(-1);
   return((int)StringToInteger(p[0]) * 60 + (int)StringToInteger(p[1]));
}

//! Fenêtres d'exclusion (annonces économiques), format "HH:MM-HH:MM,HH:MM-HH:MM"
bool IsInExcludedWindow(const int nowMin)
{
   return(IsInWindowList(InpNewsExclusionWindows, nowMin));
}

//! L'heure (minutes depuis minuit) tombe-t-elle dans une des fenêtres "HH:MM-HH:MM,HH:MM-HH:MM" ?
bool IsInWindowList(const string list, const int nowMin)
{
   if(StringLen(list) == 0)
      return(false);
   string windows[];
   int n = StringSplit(list, ',', windows);
   for(int i = 0; i < n; i++)
   {
      string parts[];
      if(StringSplit(windows[i], '-', parts) != 2) continue;
      int start = ParseHHMM(parts[0]);
      int end   = ParseHHMM(parts[1]);
      if(start >= 0 && end >= 0 && nowMin >= start && nowMin < end)
         return(true);
   }
   return(false);
}

bool IsSpreadAcceptable()
{
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spread > g_MaxSpread)
   {
      static datetime last_warn = 0;
      if(TimeCurrent() - last_warn > 3600)
      {
         PrintFormat("Spread trop élevé : %d points (max %d)", spread, g_MaxSpread);
         last_warn = TimeCurrent();
      }
      return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| === INTRADAY & SÉCURITÉ CAPITAL ===                               |
//+------------------------------------------------------------------+

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
//! Ferme toutes les positions à l'heure de fin de journée, et toute position d'un jour précédent
void CheckForceClose()
{
   if(!InpEnableForceClose)
      return;
   datetime now = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   int      nowMin   = dt.hour * 60 + dt.min;
   int      closeMin = DayCloseMinutes(dt);
   datetime today    = (datetime)(((long)now / 86400) * 86400);

   if(nowMin >= closeMin)
      CancelPending("FIN_DE_JOURNEE");
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
      if(nowMin >= closeMin || opened < today)
      {
         g_LastCloseReason = "FIN_DE_JOURNEE";
         if(!g_Trade.PositionClose(ticket))
         {
            static datetime last_err = 0;
            if(now - last_err > 300)
            {
               PrintFormat("Fermeture de fin de journée échouée #%I64u : %u - %s", ticket,
                           g_Trade.ResultRetcode(), g_Trade.ResultRetcodeDescription());
               last_err = now;
            }
         }
      }
   }
}

void CloseAllPositions(const string reason)
{
   g_LastCloseReason = reason;
   CancelPending(reason);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      g_Trade.PositionClose(ticket);
   }
}

#endif // MSX_INDICATOR

//! Remet à zéro les compteurs quotidiens à chaque nouveau jour serveur
void UpdateDayTracker()
{
   datetime now   = TimeCurrent();
   datetime today = (datetime)(((long)now / 86400) * 86400);
   if(today != g_TodayStart)
   {
      g_TodayStart        = today;
      g_BalanceTodayStart = AccountInfoDouble(ACCOUNT_BALANCE);
      g_TradesToday       = 0;
      g_DailyBlocked      = false;
   }
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > g_PeakEquity)
      g_PeakEquity = equity;
}

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
//! Coupe-circuits : ferme tout si le DD quotidien ou global est atteint
void CheckCapitalLimits()
{
   if(!InpEnableDDLimit)
      return;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);

   if(!g_DailyBlocked && g_BalanceTodayStart > 0.0)
   {
      double dd = (g_BalanceTodayStart - equity) / g_BalanceTodayStart * 100.0;
      if(dd >= InpMaxDailyDDPercent)
      {
         g_DailyBlocked = true;
         CloseAllPositions("DD_JOUR");
         PrintFormat("DD quotidien atteint (%.2f%%) : positions fermées, entrées suspendues jusqu'à demain", dd);
         if(InpEnablePushOnDD)
            SendNotification(StringFormat("[%s] %s : DD quotidien atteint %.2f%%", _Symbol, EA_NAME, dd));
      }
   }

   if(!g_GlobalBlocked && InpMaxGlobalDDPercent > 0.0 && g_PeakEquity > 0.0)
   {
      double gdd = (g_PeakEquity - equity) / g_PeakEquity * 100.0;
      if(gdd >= InpMaxGlobalDDPercent)
      {
         g_GlobalBlocked = true;
         CloseAllPositions("DD_GLOBAL");
         PrintFormat("DD global atteint (%.2f%%) : positions fermées, EA bloqué jusqu'au redémarrage", gdd);
         if(InpEnablePushOnDD)
            SendNotification(StringFormat("[%s] %s : DD global atteint %.2f%%, EA bloqué", _Symbol, EA_NAME, gdd));
      }
   }
}

//! Le capital autorise-t-il une nouvelle entrée ?
bool IsCapitalSafe()
{
   if(g_DailyBlocked || g_GlobalBlocked)
      return(false);
   if(InpEnableProfitTarget && g_BalanceTodayStart > 0.0)
   {
      double dayProfit = (AccountInfoDouble(ACCOUNT_EQUITY) - g_BalanceTodayStart) / g_BalanceTodayStart * 100.0;
      if(dayProfit >= InpDailyProfitPercent)
         return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| === JOURNAL CSV ===                                               |
//+------------------------------------------------------------------+

void InitCsvLog()
{
   if(!InpEnableCsvLog)
      return;
   if(MQLInfoInteger(MQL_TESTER))
      FileDelete(g_CsvName);   // un journal neuf par backtest

   bool exists = FileIsExist(g_CsvName);
   g_LogHandle = FileOpen(g_CsvName, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ',');
   if(g_LogHandle == INVALID_HANDLE)
   {
      Print("Impossible d'ouvrir le journal CSV : ", GetLastError());
      return;
   }
   if(!exists || FileSize(g_LogHandle) == 0)
      FileWrite(g_LogHandle, "datetime", "action", "ticket", "side", "price", "lot", "sl", "tp", "profit",
                "p_up", "p_flat", "p_down", "state", "obs", "drift", "target", "balance", "equity", "reason",
                "strategy", "score", "confluences", "entry_type", "detail", "mfe_r", "mae_r",
                "symbol", "risk_money");
   FileSeek(g_LogHandle, 0, SEEK_END);
}

//! Écrit une ligne du journal ; withMarkov = joindre l'état de la chaîne au moment de l'entrée.
//! mfeR / maeR : excursions maximales favorable / défavorable de la position (multiples du risque
//! initial), sur les lignes de sortie ; négatif = non renseigné.
void LogRow(const string action, const ulong ticket, const string side, const double price, const double lot,
            const double sl, const double tp, const double profit, const bool withMarkov,
            const string target, const string reason,
            const string strategy = "", const int score = -1, const string conf = "",
            const string entryType = "", const string detail = "",
            const double mfeR = -1.0, const double maeR = -1.0, const double riskMoney = -1.0)
{
   if(!MQLInfoInteger(MQL_TESTER) || action == "FAIL")
      PrintFormat("[TRADE] %s #%I64u %s %.2f @ %s | SL %s | TP %s | %s %s", action, ticket, side, lot,
                  DoubleToString(price, _Digits), DoubleToString(sl, _Digits), DoubleToString(tp, _Digits),
                  target, reason);

   if(!InpEnableCsvLog || g_LogHandle == INVALID_HANDLE)
      return;
   FileWrite(g_LogHandle,
             TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
             action, (long)ticket, side,
             DoubleToString(price, _Digits), DoubleToString(lot, 2),
             DoubleToString(sl, _Digits), DoubleToString(tp, _Digits),
             DoubleToString(profit, 2),
             withMarkov ? DoubleToString(g_MkL.pUp, 4)   : "",
             withMarkov ? DoubleToString(g_MkL.pFlat, 4) : "",
             withMarkov ? DoubleToString(g_MkL.pDown, 4) : "",
             withMarkov ? StateLabel(g_MkL.state)        : "",
             withMarkov ? IntegerToString(g_MkL.obs)     : "",
             withMarkov ? DoubleToString(g_MkL.drift * 100.0, 4) : "",
             target,
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2),
             reason,
             strategy,
             (score >= 0) ? IntegerToString(score) : "",
             conf, entryType, detail,
             (mfeR >= 0.0) ? DoubleToString(mfeR, 3) : "",
             (maeR >= 0.0) ? DoubleToString(maeR, 3) : "",
             _Symbol,
             (riskMoney >= 0.0) ? DoubleToString(riskMoney, 2) : "");
   FileFlush(g_LogHandle);
}

void CloseCsvLog()
{
   if(g_LogHandle != INVALID_HANDLE)
   {
      FileClose(g_LogHandle);
      g_LogHandle = INVALID_HANDLE;
   }
}

//+------------------------------------------------------------------+
//| === AFFICHAGE ===                                                 |
//+------------------------------------------------------------------+

#endif // MSX_INDICATOR

string TfName(const ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);
   if(StringFind(s, "PERIOD_") == 0)
      s = StringSubstr(s, 7);
   return(s);
}

//! Libellé de l'état composé, de la bougie la plus ancienne à la plus récente (ex. "N>H")
string StateLabel(const int state)
{
   if(state < 0)
      return("-");
   string letters[3] = {"B", "N", "H"};
   string out = "";
   int s = state;
   for(int j = 0; j < InpMarkovOrder; j++)
   {
      string l = letters[s % 3];
      out = (j == 0) ? l : l + ">" + out;
      s /= 3;
   }
   return(out);
}

string SignalText(const int signal)
{
   if(signal > 0) return("ACHAT");
   if(signal < 0) return("VENTE");
   return("neutre");
}

void CreateLabel(const string name, const string text, const int x, const int y,
                 const color clr, const int size, const bool bold)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE,  x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE,  y);
   ObjectSetString(0,  name, OBJPROP_TEXT,       text);
   ObjectSetString(0,  name, OBJPROP_FONT,       bold ? "Arial Bold" : "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,   size);
   ObjectSetInteger(0, name, OBJPROP_COLOR,      clr);
   ObjectSetInteger(0, name, OBJPROP_BACK,       false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);
}

#ifndef MSX_INDICATOR   // code de trading : absent de l'indicateur
void CreatePanel()
{
   const int width = 480, height = 370;
   string bg = g_Prefix + "P_Bg";
   if(ObjectFind(0, bg) < 0)
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER,      CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE,   InpPanelX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE,   InpPanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE,       width);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE,       height);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR,     C'30,30,40');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR,       clrDimGray);
   ObjectSetInteger(0, bg, OBJPROP_BACK,        false);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN,      true);

   CreateLabel(g_Prefix + "P_Title", EA_NAME + " v" + EA_VERSION, InpPanelX + 10, InpPanelY + 8, clrGold, 10, true);

   string rows[] = {"Session en cours", "État Markov", "P(H) / P(N) / P(B)", "Dérive Markov",
                    "Confluence", "Signal Markov", "Cible haute (BUY)", "Cible basse (SELL)",
                    "Positions / trades jour", "DD jour", "Spread", "Statut",
                    "Stratégie", "Structure", "Dernier setup", "Chaîne de sessions", "Gestion", "Régime HMM"};
   for(int k = 0; k < ArraySize(rows); k++)
   {
      int y = InpPanelY + 32 + k * 18;
      CreateLabel(g_Prefix + "P_L" + IntegerToString(k), rows[k], InpPanelX + 10,  y, clrWhiteSmoke, 8, false);
      CreateLabel(g_Prefix + "P_V" + IntegerToString(k), "-",     InpPanelX + 150, y, clrWhiteSmoke, 8, false);
   }
   ChartRedraw();
}

void SetPanelValue(const int row, const string text, const color clr)
{
   string name = g_Prefix + "P_V" + IntegerToString(row);
   ObjectSetString(0,  name, OBJPROP_TEXT,  text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void UpdatePanel(const bool canTrade)
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   MqlDateTime now;
   TimeToStruct(TimeCurrent(), now);
   bool holiday = HolidayEarlyClose(now);
   SetPanelValue(0, SessionName(g_CurSessionType) + (holiday ? "  | férié US : clôture anticipée" : ""),
                 holiday ? clrOrange : clrWhiteSmoke);

   if(g_MkL.valid)
   {
      SetPanelValue(1, StringFormat("%s  (%d obs, %s)", StateLabel(g_MkL.state), g_MkL.obs, TfName(InpTfLower)), clrWhiteSmoke);
      SetPanelValue(2, StringFormat("%.0f%% / %.0f%% / %.0f%%", g_MkL.pUp * 100.0, g_MkL.pFlat * 100.0, g_MkL.pDown * 100.0), clrWhiteSmoke);
      double driftPct = (MathExp(g_MkL.drift) - 1.0) * 100.0;
      SetPanelValue(3, StringFormat("%+.3f%% sur %d bougies", driftPct, InpDriftHorizon), (driftPct >= 0.0) ? clrLime : clrTomato);
   }
   else
   {
      SetPanelValue(1, "historique insuffisant", clrOrange);
      SetPanelValue(2, "-", clrSilver);
      SetPanelValue(3, "-", clrSilver);
   }

   if(InpConfluenceMode == CONFLUENCE_DISABLED)
      SetPanelValue(4, "désactivée", clrSilver);
   else
      SetPanelValue(4, StringFormat("%s %s | %s %s | %s %s",
                                    TfName(InpTfLower), SignalText(g_MkL.signal),
                                    TfName(InpTfMedium), SignalText(g_MkM.signal),
                                    TfName(InpTfHigher), SignalText(g_MkH.signal)), clrWhiteSmoke);

   string sig    = (g_LastSignal > 0) ? "● ACHAT" : ((g_LastSignal < 0) ? "● VENTE" : "● NEUTRE");
   color  sigClr = (g_LastSignal > 0) ? clrLime  : ((g_LastSignal < 0) ? clrTomato : clrSilver);
   SetPanelValue(5, sig, sigClr);

   SessionLevel lvl;
   if(FindTarget(1, ask, 0.0, 0.0, lvl))
      SetPanelValue(6, StringFormat("%s  (%s, +%.2f)", DoubleToString(lvl.price, _Digits), LevelLabel(lvl), lvl.price - ask), InpColorHigh);
   else
      SetPanelValue(6, "aucune", clrSilver);
   if(FindTarget(-1, bid, 0.0, 0.0, lvl))
      SetPanelValue(7, StringFormat("%s  (%s, -%.2f)", DoubleToString(lvl.price, _Digits), LevelLabel(lvl), bid - lvl.price), InpColorLow);
   else
      SetPanelValue(7, "aucune", clrSilver);

   int nPos = CountPositions(POSITION_TYPE_BUY) + CountPositions(POSITION_TYPE_SELL);
   SetPanelValue(8, StringFormat("%d / %d", nPos, g_TradesToday), clrWhiteSmoke);

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double dd     = (g_BalanceTodayStart > 0.0) ? (g_BalanceTodayStart - equity) / g_BalanceTodayStart * 100.0 : 0.0;
   color  ddClr  = (dd >= InpMaxDailyDDPercent * 0.8) ? clrRed : ((dd >= InpMaxDailyDDPercent * 0.5) ? clrOrange : clrLime);
   SetPanelValue(9, StringFormat("%.2f%%", dd), ddClr);

   SetPanelValue(10, IntegerToString(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)) + " pts", clrWhiteSmoke);

   if(g_GlobalBlocked)
      SetPanelValue(11, "BLOQUÉ (DD global)", clrRed);
   else if(g_DailyBlocked)
      SetPanelValue(11, "PAUSE (DD jour)", clrOrange);
   else if(canTrade)
      SetPanelValue(11, "ACTIF", clrLime);
   else
      SetPanelValue(11, "HORS PLAGE / FILTRE", clrOrange);

   SetPanelValue(12, StringFormat("%s | filtre Markov : %s", StrategyName(), MarkovFilterName()), clrGold);
   if(InpStrategy == STRAT_SMC)
   {
      int    bias     = HtfBias();
      string biasText = (bias > 0) ? "haussier" : ((bias < 0) ? "baissier" : "neutre");
      SetPanelValue(13, StringFormat("%s %s | H1 %s | H4 %s | biais HTF %s", TfName(InpTfLower), TrendText(g_Ltf.trend),
                                     TrendText(g_BiasH1), TrendText(g_BiasH4), biasText),
                    (bias > 0) ? clrLime : ((bias < 0) ? clrTomato : clrSilver));
      SetPanelValue(14, (g_PendingTicket != 0) ? g_LastSetupText + " (en attente)" : g_LastSetupText, clrWhiteSmoke);
      SetPanelValue(15, StringFormat("P(prendre le haut préc.) %.0f%% | P(prendre le bas préc.) %.0f%%",
                                     SessionDrawProbability(1) * 100.0, SessionDrawProbability(-1) * 100.0), clrWhiteSmoke);
   }
   else
   {
      SetPanelValue(13, "-", clrSilver);
      SetPanelValue(14, "-", clrSilver);
      SetPanelValue(15, "-", clrSilver);
   }
   SetPanelValue(16, ExitConfigText(), clrWhiteSmoke);
   int reg = HmmRegime();
   SetPanelValue(17, StringFormat("%s | calme %.0f%% | hausse %.0f%% | baisse %.0f%% | filtre : %s", HmmRegimeText(),
                                  HmmProb(0) * 100.0, HmmProb(1) * 100.0, HmmProb(2) * 100.0, HmmFilterName()),
                 (reg == 1) ? clrLime : ((reg == 2) ? clrTomato : clrWhiteSmoke));

   ChartRedraw();
}

#endif // MSX_INDICATOR

//! Trace les niveaux non liquidés (pointillés) et leur libellé
void DrawLevels()
{
   ObjectsDeleteAll(0, g_Prefix + "Lvl");
   datetime tRight = TimeCurrent() + PeriodSeconds(InpTfLower) * 8;
   for(int k = 0; k < g_LevelCount; k++)
   {
      string name = StringFormat("%sLvl%d", g_Prefix, k);
      color  clr  = g_Levels[k].isHigh ? InpColorHigh : InpColorLow;
      if(!ObjectCreate(0, name, OBJ_TREND, 0, g_Levels[k].end, g_Levels[k].price, tRight, g_Levels[k].price))
         continue;
      ObjectSetInteger(0, name, OBJPROP_COLOR,      clr);
      ObjectSetInteger(0, name, OBJPROP_STYLE,      STYLE_DASH);
      ObjectSetInteger(0, name, OBJPROP_WIDTH,      1);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT,  false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK,       true);
      ObjectSetString(0,  name, OBJPROP_TOOLTIP,    LevelLabel(g_Levels[k]) + " " + DoubleToString(g_Levels[k].price, _Digits));

      string txt = name + "_t";
      if(ObjectCreate(0, txt, OBJ_TEXT, 0, tRight, g_Levels[k].price))
      {
         ObjectSetString(0,  txt, OBJPROP_TEXT,       LevelLabel(g_Levels[k]));
         ObjectSetInteger(0, txt, OBJPROP_COLOR,      clr);
         ObjectSetInteger(0, txt, OBJPROP_FONTSIZE,   7);
         ObjectSetInteger(0, txt, OBJPROP_ANCHOR,     ANCHOR_LEFT);
         ObjectSetInteger(0, txt, OBJPROP_SELECTABLE, false);
      }
   }
   ChartRedraw();
}
//+------------------------------------------------------------------+
