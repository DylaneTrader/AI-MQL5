//+------------------------------------------------------------------+
//|                                                  ClaudeAI_EA.mq5 |
//|                    Expert Advisor Hybride IA + Analyse Technique |
//|                                       https://api.anthropic.com |
//+------------------------------------------------------------------+
//|                                                                  |
//|  DESCRIPTION :                                                   |
//|  Expert Advisor combinant l'intelligence artificielle Claude     |
//|  (Anthropic) avec des techniques de Machine Learning (HMM) et    |
//|  d'analyse technique (Stochastique, ATR, Multi-Timeframe).       |
//|                                                                  |
//|  CARACTERISTIQUES PRINCIPALES :                                  |
//|  • Analyse IA via API Claude (Opus 4 / Sonnet 4)                 |
//|  • Modele de Markov Cache (HMM) Forward-Backward a 5 niveaux     |
//|  • Recalibration automatique Baum-Welch                          |
//|  • Filtre Stochastique surachat/survente                         |
//|  • Contexte Multi-Timeframe (D1/W1)                              |
//|  • Score composite pondere configurable                          |
//|  • Protection Break Even + Trailing Stop ATR                     |
//|  • Gestion sessions (Asia/London/New York)                       |
//|  • Mode backtest sans API (Claude_Enable=false)                  |
//|  • Journalisation complete des trades et statistiques            |
//|                                                                  |
//|  CONFIGURATION MT5 REQUISE :                                     |
//|  Outils -> Options -> Expert Advisors ->                         |
//|  [x] Autoriser les requetes Web pour les URL listees             |
//|  [+] Ajouter : https://api.anthropic.com                         |
//|                                                                  |
//|  FICHIERS GENERES :                                              |
//|  • MQL5/Files/ClaudeEA/trades_SYMBOL.csv   - Historique trades   |
//|  • MQL5/Files/ClaudeEA/stats_SYMBOL.csv    - Statistiques        |
//|  • MQL5/Files/ClaudeEA/prompts_SYMBOL.csv  - Log prompts Claude  |
//|                                                                  |
//|  AVERTISSEMENT :                                                 |
//|  Le trading comporte des risques importants de perte financiere. |
//|  Testez toujours sur compte demo avant utilisation en reel.      |
//|                                                                  |
//+------------------------------------------------------------------+

#property copyright   "Claude AI EA - Trading Hybride IA"
#property link        "https://api.anthropic.com"
#property version     "5.10"
#property description "Expert Advisor hybride combinant Claude AI (Anthropic),"
#property description "HMM Forward-Backward, Stochastique et analyse Multi-Timeframe."
#property description "Score composite pondere avec redistribution automatique des poids."
#property description "Mode backtest disponible (Claude_Enable=false)."
#property strict

//--- Enum pour le mode SL/TP
enum ENUM_SL_MODE
  {
   SL_MODE_FIXED = 0,   // Fixe (pips)
   SL_MODE_ATR   = 1,   // ATR dynamique
   SL_MODE_CLAUDE = 2   // Claude AI
  };

enum ENUM_LOT_MODE
  {
   LOT_MODE_FIXED   = 0,   // Fixe
   LOT_MODE_DYNAMIC = 1    // Dynamique (paliers)
  };

//--- Parametres d'entree
input group "=== API CLAUDE ==="
input string   ApiKey          = "";                     // Cle API Anthropic (sk-ant-...)
input string   ModelName       = "claude-sonnet-4-20250514"; // Modele Claude
input int      MaxTokens       = 1500;                   // Tokens max reponse

input group "=== SYMBOLE & TIMEFRAME ==="
input string   TradeSymbol     = "";                    // Symbole (vide = actuel)
input ENUM_TIMEFRAMES Timeframe = PERIOD_M5;            // Timeframe d'analyse
input int      BarsCount       = 30;                    // Nombre de bougies (doit correspondre a HMM_LookbackBars pour eviter divergence d'analyse)

input group "=== SESSIONS ==="
input bool     TradeAsia       = true;                  // Trader en session Asia (00h-09h UTC)
input bool     TradeLondon     = true;                   // Trader en session London (07h-16h UTC)
input bool     TradeNewYork    = true;                   // Trader en session New York (13h30-22h UTC)
input int      GMTOffset       = 0;                      // Decalage GMT du serveur (heures)

input group "=== STOP LOSS / TAKE PROFIT ==="
input ENUM_SL_MODE SL_Mode     = SL_MODE_ATR;           // Mode SL/TP
input int      StopLoss_Pips   = 250;                    // SL fixe (pips) — REDUIT de 500 a 250
input int      TakeProfit_Pips = 500;                    // TP fixe (pips) — Ratio 1:2 (SL x 2)
input int      ATR_Period      = 14;                     // Periode ATR
input double   ATR_SL_Multi    = 2.5;                    // Multiplicateur ATR pour SL (optimise XAUUSD M5)
input double   ATR_TP_Multi    = 3.0;                    // Multiplicateur ATR pour TP (optimise XAUUSD M5)

input group "=== GESTION DES TRADES ==="
input ENUM_LOT_MODE LotMode    = LOT_MODE_DYNAMIC;       // Mode de lot
input double   LotSize         = 0.01;                  // Taille du lot (si fixe)
input double   MaxLotSize      = 0.1;                  // Lot maximum autorise
input double   LotThreshold    = 200.0;                // Palier de balance ($) pour +1 lot
input double   LotIncrement    = 0.01;                 // Increment de lot par palier
input double   LotBase         = 0.01;                 // Lot de depart (si dynamique)
input int      MinConfidence   = 60;                    // Confiance minimum pour trader (%)
input int      MaxSlippage     = 10;                    // Slippage max (points)
input int      MaxSpread       = 500;                    // Spread max autorise (points)
input int      MagicNumber     = 20250101;              // Magic Number

input group "=== SECURITE ==="
input int      NoTradeFriday   = 20;                    // Stop vendredi apres Xh UTC (0=desactive)
input int      MaxTradesPerDay = 10;                     // Trades max par jour (optimise XAUUSD M5)
input double   MaxDailyLossPct = 10.0;                    // Perte max journaliere - REDUIT de 30% a 5%

input group "=== TIMING ==="
input int      AnalysisInterval = 2;                   // Intervalle analyse (minutes)
input bool     CloseOnOpposite  = true;                 // Fermer si signal oppose
input bool     OneTradeAtATime  = true;                  // ACTIVE - Protection capital

input group "=== AFFICHAGE ==="
input bool     ShowPanel        = true;                 // Afficher le panneau sur le graphique
input int      PanelX           = 10;                   // Position X du panneau (pixels)
input int      PanelY           = 30;                   // Position Y du panneau (pixels)
input int      PanelWidth       = 340;                  // Largeur du panneau
input color    PanelBgColor     = C'20,20,35';          // Couleur de fond
input color    PanelBorderColor = C'60,60,100';         // Couleur de bordure
input int      PanelFontSize    = 8;                    // Taille de police

input group "=== STOCHASTIQUE ==="
input int      Stoch_K_Period   = 5;                    // Periode %K
input int      Stoch_D_Period   = 3;                    // Periode %D (lissage)
input int      Stoch_Slowing    = 3;                    // Ralentissement
input int      Stoch_Overbought = 75;                   // Seuil surachat - RESSERRE de 80 a 75
input int      Stoch_Oversold   = 25;                   // Seuil survente - RESSERRE de 20 a 25
input bool     Stoch_Filter     = false;                // Filtre stoch desactive (optimise XAUUSD M5)

input group "=== HMM ==="
input int      HMM_LookbackBars    = 30;                // Bougies pour entrainement HMM
input double   HMM_MinProbTrend    = 0.60;              // Prob. min tendance (optimise XAUUSD M5)
input double   HMM_MinProbRange    = 0.60;              // Prob. min range (optimise XAUUSD M5)
input bool     HMM_BlockOnRange    = true;              // Bloquer trades en regime range
input bool     HMM_BlockOnVolatile = true;              // Bloquer trades en regime volatile
input int      HMM_RecalibEvery   = 10;                // Recalibrer matrices tous les X cycles (optimise XAUUSD M5)
input int      MinConfidenceTrend  = 60;                // Seuil confiance si tendance detectee
input int      MinConfidenceRange  = 70;                // Seuil confiance si range detecte

input group "=== BREAK EVEN ==="
input bool     BB_Protection       = true;               // Activer la protection Break Even
input int      BB_AfterPips        = 250;                // Activer BE apres 150 pips (60% du SL=250)
input int      BB_PlusPips         = 25;                 // Deplacer SL a entry + X pips

input group "=== TRAILING STOP ==="
input bool     TrailingStop_Enable  = true;              // Activer le trailing stop (apres BE)
input double   TrailingStop_ATRMult = 2.0;               // Multiplicateur ATR (optimise XAUUSD M5)
input int      TrailingStop_MinPips = 50;                // Distance min (optimise XAUUSD M5)
input int      TrailingStop_StepPips = 100;               // Palier (optimise XAUUSD M5)

input group "=== LATENCE API ==="
input bool     CacheSignal_Enable   = true;              // Activer le cache de signal
input double   PriceDeviation_ATRPct = 0.3;              // Tolerance deviation prix (% ATR, ex: 0.3 = 30%)
input int      CacheSignal_ConfTol   = 50;               // Tolerance confiance pour reutiliser cache (%)

input group "=== MODE CLAUDE ==="
input bool     Claude_Enable        = true;              // Activer Claude AI (false = mode technique pur, backtestable)
input double   Weight_Claude        = 0.4;               // Poids signal Claude (0.0-1.0)
input double   Weight_HMM           = 0.25;               // Poids regime HMM (optimise XAUUSD M5)
input double   Weight_Stoch         = 0.10;              // Poids stochastique (optimise XAUUSD M5)
input double   Weight_HTF           = 0.25;              // Poids tendance D1/W1 (optimise XAUUSD M5)
input int      MinCompositeScore    = 50;                // Score composite minimum (optimise XAUUSD M5)

//--- Variables globales
datetime g_LastAnalysisTime = 0;
string   g_LastSignal       = "";
string   g_Symbol           = "";
int      g_DigitsMult       = 1;
int      g_SymbolDigits     = 5;
int      g_LastConfidence    = 0;
double   g_LastSL            = 0;
double   g_LastTP            = 0;
string   g_LastReason        = "";
double   g_AnalysisAsk       = 0;    // Prix ask au moment de l'analyse
double   g_AnalysisBid       = 0;    // Prix bid au moment de l'analyse
bool     g_CachedSignalUsed  = false; // Indique si le signal cache a ete utilise
int      g_AnalysisCount     = 0;
string   g_CurrentSession    = "---";
int      g_ATRHandle         = INVALID_HANDLE;
double   g_LastATR           = 0;
int      g_DailyTradeCount   = 0;
double   g_DailyStartBalance = 0;
int      g_LastTradeDay      = -1;
int      g_StochHandle       = INVALID_HANDLE;
double   g_LastStochK        = 50.0;
double   g_LastStochD        = 50.0;
string   g_HMMRegime         = "UNKNOWN";
double   g_HMMProbability    = 0.0;
int      g_HMMCycleCount     = 0;
// Matrices HMM (3 etats : TREND=0, RANGE=1, VOLATILE=2)
// Observations : 5 niveaux (0=tres faible, 1=faible, 2=moyen, 3=fort, 4=tres fort)
double   g_HMM_Trans[3][3];
double   g_HMM_Emit[3][5];   // 3 etats x 5 niveaux d'observation
double   g_HMM_Pi[3];

//--- Structures memoire
struct TradeRecord
  {
   ulong             ticket;
   datetime          entryTime;
   string            signal;
   int               confidence;
   double            stochK;
   double            stochD;
   string            stochZone;
   string            hmmRegime;
   double            hmmProb;
   double            atr;
   string            session;
   int               dayOfWeek;
   double            entryPrice;
   double            sl;
   double            tp;
   double            spread;
   datetime          exitTime;
   double            exitPrice;
   double            pnl;
   double            pnlPips;
   string            outcome;
   int               durationMinutes;
  };

struct ConditionStats
  {
   string            key;
   int               totalTrades;
   int               wins;
   int               losses;
   double            winRate;
   double            avgPnlPips;
   double            avgConfidence;
  };

//--- Variables memoire
TradeRecord    g_OpenTrades[];
ConditionStats g_Stats[];
string         g_TradesFile  = "";
string         g_StatsFile   = "";
datetime       g_LastStatsUpdate = 0;

//--- Structure pour les news economiques
struct NewsEvent
  {
   datetime          eventTime;      // Heure de l'annonce
   string            currency;       // Devise concernee
   string            eventName;      // Nom de l'evenement
   double            previous;       // Valeur precedente
   double            forecast;       // Prevision
   double            actual;         // Valeur reelle (EMPTY_VALUE si pas encore)
   bool              hasActual;      // True si actual disponible
   int               multiplier;     // Diviseur pour affichage (ex: 1000 pour PIB)
  };

NewsEvent      g_NewsEvents[];

//--- Constantes du panneau
#define PANEL_PREFIX     "ClaudePanel_"
#define REASON_MAXCHARS  42
#define NEWS_LINES       6

//+------------------------------------------------------------------+
//| Expert initialization                                             |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_Symbol = (TradeSymbol == "") ? Symbol() : TradeSymbol;

// Verifier la cle API (uniquement si Claude est active)
   if(Claude_Enable && StringLen(ApiKey) < 10)
     {
      Alert("ERREUR: Veuillez entrer votre cle API Anthropic dans les parametres!");
      return(INIT_PARAMETERS_INCORRECT);
     }

// Calcul du multiplicateur pour SL/TP selon les digits
   int digits = (int)SymbolInfoInteger(g_Symbol, SYMBOL_DIGITS);
   g_SymbolDigits = digits;
   g_DigitsMult = (digits == 3 || digits == 5) ? 10 : 1;

// Initialiser ATR
   g_ATRHandle = iATR(g_Symbol, Timeframe, ATR_Period);
   if(g_ATRHandle == INVALID_HANDLE)
      Print("Warning: impossible de creer l'indicateur ATR");

// Initialiser Stochastique
   g_StochHandle = iStochastic(g_Symbol, Timeframe, Stoch_K_Period, Stoch_D_Period,
                               Stoch_Slowing, MODE_SMA, STO_LOWHIGH);
   if(g_StochHandle == INVALID_HANDLE)
      Print("Warning: impossible de creer l'indicateur Stochastique");

// Initialiser matrices HMM
   g_HMM_Trans[0][0] = 0.7;
   g_HMM_Trans[0][1] = 0.2;
   g_HMM_Trans[0][2] = 0.1;
   g_HMM_Trans[1][0] = 0.2;
   g_HMM_Trans[1][1] = 0.6;
   g_HMM_Trans[1][2] = 0.2;
   g_HMM_Trans[2][0] = 0.3;
   g_HMM_Trans[2][1] = 0.3;
   g_HMM_Trans[2][2] = 0.4;

// Emissions : 5 niveaux (0=tres faible, 1=faible, 2=moyen, 3=fort, 4=tres fort)
// TREND : privilegier mouvements forts directionnels (3, 4)
   g_HMM_Emit[0][0] = 0.05;   // tres faible
   g_HMM_Emit[0][1] = 0.10;   // faible
   g_HMM_Emit[0][2] = 0.25;   // moyen
   g_HMM_Emit[0][3] = 0.35;   // fort
   g_HMM_Emit[0][4] = 0.25;   // tres fort
// RANGE : privilegier mouvements faibles (0, 1)
   g_HMM_Emit[1][0] = 0.35;   // tres faible
   g_HMM_Emit[1][1] = 0.30;   // faible
   g_HMM_Emit[1][2] = 0.20;   // moyen
   g_HMM_Emit[1][3] = 0.10;   // fort
   g_HMM_Emit[1][4] = 0.05;   // tres fort
// VOLATILE : privilegier mouvements tres forts (3, 4) mais erratiques
   g_HMM_Emit[2][0] = 0.05;   // tres faible
   g_HMM_Emit[2][1] = 0.10;   // faible
   g_HMM_Emit[2][2] = 0.15;   // moyen
   g_HMM_Emit[2][3] = 0.30;   // fort
   g_HMM_Emit[2][4] = 0.40;   // tres fort

   g_HMM_Pi[0] = 0.4;
   g_HMM_Pi[1] = 0.4;
   g_HMM_Pi[2] = 0.2;

// Tracking journalier
   g_DailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   MqlDateTime dt;
   TimeCurrent(dt);
   g_LastTradeDay = dt.day_of_year;
   g_DailyTradeCount = 0;

// Restaurer le compteur si meme jour (persistance apres redemarrage)
   string gvName = "ClaudeEA_DailyCount_" + g_Symbol;
   string gvDay  = "ClaudeEA_DailyDay_" + g_Symbol;
   if(GlobalVariableCheck(gvDay) && GlobalVariableCheck(gvName))
     {
      int savedDay = (int)GlobalVariableGet(gvDay);
      if(savedDay == dt.day_of_year)
        {
         g_DailyTradeCount = (int)GlobalVariableGet(gvName);
         Print("Compteur journalier restaure: ", g_DailyTradeCount, " trades.");
        }
     }
   GlobalVariableSet(gvDay, (double)dt.day_of_year);

// SL mode texte
   string slModeStr = "Fixe";
   if(SL_Mode == SL_MODE_ATR)
      slModeStr = "ATR(" + IntegerToString(ATR_Period) + ") x" + DoubleToString(ATR_SL_Multi,1);
   else
      if(SL_Mode == SL_MODE_CLAUDE)
         slModeStr = "Claude AI";

// Validation croisee des parametres de confiance
   if(MinConfidenceTrend < MinConfidence)
      Print("Avertissement: MinConfidenceTrend (", MinConfidenceTrend, ") < MinConfidence (",
            MinConfidence, ") — modifier MinConfidence n'affecte pas le regime TREND, ajuster MinConfidenceTrend si necessaire");
   if(MinConfidenceRange < MinConfidence)
      Print("Avertissement: MinConfidenceRange (", MinConfidenceRange, ") < MinConfidence (",
            MinConfidence, ") — les signaux RANGE seront plus permissifs que le seuil global");

// Validation coherence lot fixe
   if(LotMode == LOT_MODE_FIXED && LotSize > MaxLotSize)
      Print("Avertissement: LotSize (", LotSize, ") > MaxLotSize (", MaxLotSize,
            ") en mode fixe — le lot sera ramene a MaxLotSize");

// Validation coherence BarsCount / HMM_LookbackBars
   if(BarsCount < HMM_LookbackBars)
      Print("Avertissement: BarsCount (", BarsCount, ") < HMM_LookbackBars (", HMM_LookbackBars,
            ") — Claude voit moins de bougies que le HMM, risque de divergence");

   Print("==================================================");
   Print("       CLAUDE AI EA v5.00 - Demarrage");
   Print("==================================================");
   Print("Mode     : ", Claude_Enable ? "Claude AI + Technique" : "TECHNIQUE PUR (Backtest)");
   Print("Symbole  : ", g_Symbol, " | TF : ", EnumToString(Timeframe));
   Print("Lot      : ", LotSize, " | SL mode : ", slModeStr);
   Print("Sessions : Asia=", TradeAsia, " London=", TradeLondon, " NY=", TradeNewYork);
   Print("Securite : MaxTrades/jour=", MaxTradesPerDay, " MaxLoss=", MaxDailyLossPct, "%");
   Print("Stoch    : K=", Stoch_K_Period, " D=", Stoch_D_Period,
         " | HMM lookback=", HMM_LookbackBars);
   if(!Claude_Enable)
      Print("Poids    : HMM=", DoubleToString(Weight_HMM/(Weight_HMM+Weight_Stoch+Weight_HTF)*100,0), 
            "% Stoch=", DoubleToString(Weight_Stoch/(Weight_HMM+Weight_Stoch+Weight_HTF)*100,0),
            "% HTF=", DoubleToString(Weight_HTF/(Weight_HMM+Weight_Stoch+Weight_HTF)*100,0), "%");
   Print("==================================================");

   EventSetTimer(60);

   if(ShowPanel)
      CreatePanel();

// Initialiser le systeme de memoire
   InitMemorySystem();

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization                                           |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   DeletePanel();
   if(g_StochHandle != INVALID_HANDLE)
      IndicatorRelease(g_StochHandle);
   if(g_ATRHandle != INVALID_HANDLE)
      IndicatorRelease(g_ATRHandle);
   Print("ClaudeAI EA arrete. Raison : ", reason);
  }

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick()
  {
// Vérification de l'intervalle d'analyse
   datetime currentTime = TimeCurrent();
   int elapsedMinutes   = (int)((currentTime - g_LastAnalysisTime) / 60);

   if(elapsedMinutes < AnalysisInterval && g_LastAnalysisTime != 0)
      return;

   RunAnalysis();
  }

//+------------------------------------------------------------------+
//| Timer function                                                    |
//+------------------------------------------------------------------+
void OnTimer()
  {
// Surveiller les trades ouverts
   MonitorOpenTrades();

// Protection Break Even
   if(BB_Protection)
      CheckBreakEven();

   // Trailing Stop (apres BE)
   if(TrailingStop_Enable)
      CheckTrailingStop();

   datetime currentTime  = TimeCurrent();
   int elapsedMinutes    = (int)((currentTime - g_LastAnalysisTime) / 60);

// Rafraichir le panneau chaque minute (session, countdown)
   if(ShowPanel)
     {
      g_CurrentSession = GetCurrentSession();
      SetLabelText(PANEL_PREFIX + "Session", "Session : " + g_CurrentSession);
      int remaining = AnalysisInterval - elapsedMinutes;
      if(remaining < 0)
         remaining = 0;
      SetLabelText(PANEL_PREFIX + "Time", "Prochaine dans " + IntegerToString(remaining) + " min");

      // Mise a jour Stoch et HMM
      SetLabelText(PANEL_PREFIX + "Stoch",
                   "Stoch %K: " + DoubleToString(g_LastStochK, 1) +
                   "  %D: " + DoubleToString(g_LastStochD, 1) +
                   "  [" + GetStochZone() + "]");
      SetLabelText(PANEL_PREFIX + "HMMRegime",
                   "Regime: " + g_HMMRegime +
                   "  (" + DoubleToString(g_HMMProbability * 100, 1) + "%)");

      ChartRedraw(0);
     }

   if(elapsedMinutes >= AnalysisInterval || g_LastAnalysisTime == 0)
      RunAnalysis();
  }

//+------------------------------------------------------------------+
//| Analyse principale                                                |
//+------------------------------------------------------------------+
void RunAnalysis()
  {
// Reset compteur journalier si nouveau jour
   MqlDateTime dtNow;
   TimeCurrent(dtNow);
   if(dtNow.day_of_year != g_LastTradeDay)
     {
      g_LastTradeDay      = dtNow.day_of_year;
      g_DailyTradeCount   = 0;
      g_DailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      GlobalVariableSet("ClaudeEA_DailyCount_" + g_Symbol, 0);
      GlobalVariableSet("ClaudeEA_DailyDay_" + g_Symbol, (double)dtNow.day_of_year);
      Print("Nouveau jour: compteurs reinitialises.");
     }

// Filtre session
   g_CurrentSession = GetCurrentSession();
   bool sessionAllowed = false;
   if(StringFind(g_CurrentSession, "Asia") >= 0 && TradeAsia)
      sessionAllowed = true;
   if(StringFind(g_CurrentSession, "London") >= 0 && TradeLondon)
      sessionAllowed = true;
   if(StringFind(g_CurrentSession, "New York") >= 0 && TradeNewYork)
      sessionAllowed = true;
   if(StringFind(g_CurrentSession, "overlap") >= 0 && (TradeLondon || TradeNewYork))
      sessionAllowed = true;

   if(!sessionAllowed)
     {
      Print("Session ", g_CurrentSession, " non autorisee - analyse reportee.");
      return;
     }

// Filtre vendredi
   if(NoTradeFriday > 0 && dtNow.day_of_week == 5)
     {
      datetime gmt = TimeGMT();
      if(gmt == 0)
         gmt = TimeCurrent();
      MqlDateTime dtGmt;
      TimeToStruct(gmt, dtGmt);
      int hUTC = dtGmt.hour; // TimeGMT() est deja en UTC — ne pas ajouter GMTOffset
      if(hUTC >= NoTradeFriday)
        {
         Print("Vendredi apres ", NoTradeFriday, "h UTC - trading stoppe.");
         return;
        }
     }

// Filtre trades max par jour
   if(MaxTradesPerDay > 0 && g_DailyTradeCount >= MaxTradesPerDay)
     {
      Print("Max trades/jour atteint (", g_DailyTradeCount, "/", MaxTradesPerDay, ").");
      return;
     }

// Filtre perte journaliere
   if(MaxDailyLossPct > 0 && g_DailyStartBalance > 0)
     {
      double currentBal = AccountInfoDouble(ACCOUNT_BALANCE);
      double lossPct = (g_DailyStartBalance - currentBal) / g_DailyStartBalance * 100.0;
      if(lossPct >= MaxDailyLossPct)
        {
         Print("Perte journaliere max atteinte (", DoubleToString(lossPct,1), "% >= ", DoubleToString(MaxDailyLossPct,1), "%).");
         return;
        }
     }

// Verifier le spread
   int spread = (int)SymbolInfoInteger(g_Symbol, SYMBOL_SPREAD);
   if(spread > MaxSpread)
     {
      Print("Spread trop eleve: ", spread, " > ", MaxSpread, " - analyse reportee.");
      return;
     }

// Lire ATR
   g_LastATR = GetATRValue();

// Lire stochastique
   g_LastStochK = GetStochK();
   g_LastStochD = GetStochD();

// Lancer analyse HMM
   RunHMMAnalysis();

   Print("Stoch: K=", DoubleToString(g_LastStochK,1),
         " D=", DoubleToString(g_LastStochD,1),
         " Zone=", GetStochZone(),
         " | HMM: ", g_HMMRegime,
         " P=", DoubleToString(g_HMMProbability*100,1), "%");

// Sauvegarder les prix au moment de l'analyse
   double ask = SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
   g_AnalysisAsk = ask;
   g_AnalysisBid = bid;
   g_CachedSignalUsed = false;

// Variables pour le signal
   string signal     = "";
   int    confidence = 0;
   double claudeSL   = 0;
   double claudeTP   = 0;
   string response   = "";
   double claudeScore = 0;  // Score Claude [-1, +1]

// === MODE TECHNIQUE PUR (backtestable) ou CLAUDE DESACTIVE ===
   if(!Claude_Enable)
     {
      Print("--- Mode technique pur (Claude desactive) ---");
      signal = GenerateTechnicalSignal();
      confidence = EstimateTechnicalConfidence();
      g_LastReason = "Mode technique: HMM=" + g_HMMRegime + " + Stoch=" + GetStochZone();
     }
   else
     {
      Print("--- Lancement de l'analyse Claude ---");
      Print("Session: ", g_CurrentSession, " | ATR: ", DoubleToString(g_LastATR, g_SymbolDigits), " | Trades aujourd'hui: ", g_DailyTradeCount, "/", MaxTradesPerDay);

      // 1. Construire les données OHLCV
      string ohlcv = BuildOHLCVData();
      if(ohlcv == "")
        {
         Print("ERREUR : Impossible de récupérer les données OHLCV.");
         return;
        }

      // 2. Construire le prompt
      string prompt = BuildPrompt(ohlcv);

      // 3. Appeler l'API Claude
      response = CallClaudeAPI(prompt);
      if(response == "")
        {
         Print("ERREUR : Pas de réponse de Claude — fallback technique actif.");
         signal = GenerateTechnicalSignal();
         confidence = EstimateTechnicalConfidence();
         claudeSL = 0;
         claudeTP = 0;
         g_LastReason = "Fallback technique (API indisponible)";
         if(signal == "WAIT")
           {
            g_LastAnalysisTime = TimeCurrent();
            return;
           }
        }
      else
        {
         Print("Réponse Claude : ", response);

         // 4. Parser le signal et la confiance
         signal     = ParseSignal(response);
         confidence = ParseConfidence(response);
         claudeSL   = ParsePriceTag(response, "SL:");
         claudeTP   = ParsePriceTag(response, "TP:");
         g_LastReason = ParseReason(response);
         
         // Logger le prompt et la reponse
         LogPromptResponse(prompt, response, signal, confidence);
         
         Print("Signal : ", signal, " | Confiance : ", confidence, "% | SL: ", claudeSL, " | TP: ", claudeTP);
        }
     }

// === SYSTEME DE SCORING PONDERE ===
// Calculer les scores individuels [-1, +1] où -1=SELL, 0=WAIT, +1=BUY
   
   // Score Claude
   if(signal == "BUY")
      claudeScore = (confidence / 100.0);
   else if(signal == "SELL")
      claudeScore = -(confidence / 100.0);
   else
      claudeScore = 0;

   // Score HMM
   double hmmScore = 0;
   if(g_HMMRegime == "TREND_UP")
      hmmScore = g_HMMProbability;
   else if(g_HMMRegime == "TREND_DOWN")
      hmmScore = -g_HMMProbability;
   else if(g_HMMRegime == "RANGE" || g_HMMRegime == "VOLATILE")
      hmmScore = 0;

   // Score Stochastique
   double stochScore = 0;
   if(g_LastStochK < Stoch_Oversold)
      stochScore = (Stoch_Oversold - g_LastStochK) / Stoch_Oversold;  // Survente -> BUY
   else if(g_LastStochK > Stoch_Overbought)
      stochScore = -(g_LastStochK - Stoch_Overbought) / (100 - Stoch_Overbought);  // Surachat -> SELL
   else
      stochScore = 0;

   // Score HTF (tendance D1)
   double htfScore = GetHTFScore();

   // Score composite pondere
   // Si Claude est desactive, son poids est redistribue aux autres composantes
   double effectiveWeightClaude = Claude_Enable ? Weight_Claude : 0.0;
   double totalWeight = effectiveWeightClaude + Weight_HMM + Weight_Stoch + Weight_HTF;
   if(totalWeight <= 0) totalWeight = 1.0;
   
   double compositeScore = (effectiveWeightClaude * claudeScore 
                          + Weight_HMM * hmmScore 
                          + Weight_Stoch * stochScore 
                          + Weight_HTF * htfScore) / totalWeight;
   
   // Convertir en pourcentage [0, 100]
   int compositeConfidence = (int)(MathAbs(compositeScore) * 100);
   string compositeSignal = (compositeScore > 0.05) ? "BUY" : (compositeScore < -0.05) ? "SELL" : "WAIT";

   Print("--- Scoring pondere ---");
   if(Claude_Enable)
      Print("Claude: ", DoubleToString(claudeScore, 2), " (w=", DoubleToString(effectiveWeightClaude, 2), ")");
   else
      Print("Claude: DESACTIVE (poids redistribue)");
   Print("HMM: ", DoubleToString(hmmScore, 2), " (w=", DoubleToString(Weight_HMM / totalWeight, 2), " effectif)");
   Print("Stoch: ", DoubleToString(stochScore, 2), " (w=", DoubleToString(Weight_Stoch / totalWeight, 2), " effectif)");
   Print("HTF: ", DoubleToString(htfScore, 2), " (w=", DoubleToString(Weight_HTF / totalWeight, 2), " effectif)");
   Print("=> Composite: ", DoubleToString(compositeScore, 3), " | Signal: ", compositeSignal, " | Conf: ", compositeConfidence, "%");

// 5. Sauvegarder et afficher
   g_LastConfidence = compositeConfidence;
   g_LastSL         = claudeSL;
   g_LastTP         = claudeTP;
   g_AnalysisCount++;

   if(ShowPanel)
      UpdatePanel(compositeSignal, compositeConfidence, claudeSL, claudeTP, g_LastReason);
   else
     {
      string info = "Claude AI EA\n"
                    + "Signal : " + compositeSignal + " (" + IntegerToString(compositeConfidence) + "%)\n"
                    + "Raison : " + g_LastReason;
      Comment(info);
     }

// 6. Validation pour execution
   bool scoreOk = (compositeSignal == "BUY" || compositeSignal == "SELL") 
                  && compositeConfidence >= MinCompositeScore;
   bool stochOk = StochConfirmsSignal(compositeSignal);
   bool hmmOk   = HMMAllowsTrade(compositeSignal);

   if(scoreOk && stochOk && hmmOk)
     {
      Print("Validation OK — Score:", compositeConfidence,
            "% | Stoch:", GetStochZone(),
            " | HMM:", g_HMMRegime);
      
      // Verifier la deviation de prix avant execution (seulement si Claude actif)
      if(Claude_Enable)
        {
         double currentAsk = SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
         double currentBid = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
         double maxDeviation = g_LastATR * PriceDeviation_ATRPct;
         double currentPrice = (compositeSignal == "BUY") ? currentAsk : currentBid;
         double analysisPrice = (compositeSignal == "BUY") ? g_AnalysisAsk : g_AnalysisBid;
         
         if(MathAbs(currentPrice - analysisPrice) > maxDeviation)
           {
            Print("Prix devie de ", DoubleToString(MathAbs(currentPrice - analysisPrice), g_SymbolDigits),
                  " > tolerance ", DoubleToString(maxDeviation, g_SymbolDigits), 
                  " (", DoubleToString(PriceDeviation_ATRPct * 100, 0), "% ATR) — trade annule.");
            g_LastSignal = compositeSignal;
            g_LastAnalysisTime = TimeCurrent();
            return;
           }
        }
      
      ExecuteTrade(compositeSignal, response, claudeSL, claudeTP);
     }
   else
     {
      string reason2 = "";
      if(!scoreOk)
        {
         if(compositeSignal == "WAIT")
            reason2 += "Signal=WAIT. ";
         else
            reason2 += "Score=" + IntegerToString(compositeConfidence) + "% < " + IntegerToString(MinCompositeScore) + "%. ";
        }
      if(!stochOk)
         reason2 += "Stoch=" + GetStochZone() + ". ";
      if(!hmmOk)
         reason2 += "HMM=" + g_HMMRegime + ". ";
      Print("Trade bloque — ", reason2);
     }

   g_LastSignal       = compositeSignal;
   g_LastAnalysisTime = TimeCurrent();
  }

//+------------------------------------------------------------------+
//| GetHTFScore — Score de tendance D1/W1 [-1, +1]                   |
//+------------------------------------------------------------------+
double GetHTFScore()
  {
   double score = 0;

// Donnees D1 (5 dernieres bougies)
   MqlRates d1[];
   ArraySetAsSeries(d1, true);
   int copiedD1 = CopyRates(g_Symbol, PERIOD_D1, 0, 6, d1);
   if(copiedD1 >= 6)
     {
      // EMA D1 (5 periodes)
      double ema = d1[5].close;
      double alpha = 2.0 / 6.0;
      for(int i = 4; i >= 0; i--)
         ema = alpha * d1[i].close + (1.0 - alpha) * ema;

      // Score base sur la position du prix vs EMA
      double deviation = (d1[0].close - ema) / ema;
      score = deviation * 10;  // Normaliser
      
      // Limiter entre -1 et +1
      if(score > 1.0) score = 1.0;
      if(score < -1.0) score = -1.0;
     }

   return score;
  }

//+------------------------------------------------------------------+
//| Construire les données OHLCV                                     |
//+------------------------------------------------------------------+
string BuildOHLCVData()
  {
   MqlRates rates[];
   ArraySetAsSeries(rates, true);

   int copied = CopyRates(g_Symbol, Timeframe, 0, BarsCount, rates);
   if(copied <= 0)
      return "";

   string csv = "Date,Open,High,Low,Close,Volume\n";
   for(int i = copied - 1; i >= 0; i--)
     {
      csv += TimeToString(rates[i].time, TIME_DATE | TIME_MINUTES) + ","
             + DoubleToString(rates[i].open,  g_SymbolDigits) + ","
             + DoubleToString(rates[i].high,  g_SymbolDigits) + ","
             + DoubleToString(rates[i].low,   g_SymbolDigits) + ","
             + DoubleToString(rates[i].close, g_SymbolDigits) + ","
             + IntegerToString((long)rates[i].tick_volume) + "\n";
     }
   return csv;
  }

//+------------------------------------------------------------------+
//| Construire le prompt pour Claude                                 |
//+------------------------------------------------------------------+
string BuildPrompt(string ohlcv)
  {
   double ask   = SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
   double spreadPts = (ask - bid) / SymbolInfoDouble(g_Symbol, SYMBOL_POINT);

   string prompt =
      "You are a Forex/CFD trading expert. Analyze the following data, including stochastic oscillator values and the HMM-detected market regime, and respond ONLY in this exact format:\n\n"
      "SIGNAL: [BUY or SELL or WAIT]\n"
      "CONFIANCE: [number between 0 and 100]\n"
      "RAISON: [2-3 sentences max explaining the signal, in French]\n"
      "SL: [stop loss price]\n"
      "TP: [take profit price]\n\n"
      "Context:\n"
      "- Symbol: " + g_Symbol + "\n"
      "- Timeframe: " + EnumToString(Timeframe) + "\n"
      "- Current Ask/Bid: " + DoubleToString(ask, g_SymbolDigits) + " / " + DoubleToString(bid, g_SymbolDigits) + "\n"
      "- Spread: " + DoubleToString(spreadPts, 1) + " points\n"
      "- ATR(" + IntegerToString(ATR_Period) + "): " + DoubleToString(g_LastATR, g_SymbolDigits) + "\n"
      "- Stochastic %K: " + DoubleToString(g_LastStochK, 1) +
      "  %D: " + DoubleToString(g_LastStochD, 1) +
      "  Zone: " + GetStochZone() + "\n"
      "- Market regime (HMM): " + g_HMMRegime +
      "  probability: " + DoubleToString(g_HMMProbability * 100, 1) + "%\n"
      "- Active session: " + g_CurrentSession + "\n"
      "- Day of week: " + IntegerToString(DayOfWeekGMT()) + " (1=Mon..5=Fri)\n"
      "- Trades today: " + IntegerToString(g_DailyTradeCount) + "/" + IntegerToString(MaxTradesPerDay) + "\n\n"
      "OHLCV data (" + IntegerToString(BarsCount) + " latest candles, most recent at bottom):\n"
      + ohlcv;

// Ajouter le contexte multi-timeframe (D1, W1)
   string htfCtx = BuildHTFContext();
   if(StringLen(htfCtx) > 0)
      prompt += "\n" + htfCtx;

// Ajouter le contexte de performance
   string statsCtx = BuildStatsContext();
   if(StringLen(statsCtx) > 0)
      prompt += "\n" + statsCtx;

   return prompt;
  }

//+------------------------------------------------------------------+
//| Appel à l'API Anthropic Claude                                   |
//+------------------------------------------------------------------+
string CallClaudeAPI(string userPrompt)
  {
   string url = "https://api.anthropic.com/v1/messages";

// Encoder le prompt pour JSON
   string escapedPrompt = EscapeJSON(userPrompt);

// System prompt : cadrage strict du comportement
   string systemPrompt = EscapeJSON(
                            "Tu es un analyste trading quantitatif integre dans un Expert Advisor MetaTrader 5. "
                            "Tu recois des donnees OHLCV, des indicateurs techniques (Stochastique, ATR) et un regime de marche HMM. "
                            "Tu peux aussi recevoir un historique de performance de tes signaux passes dans des conditions similaires. "
                            "Regles strictes :\n"
                            "1. Reponds UNIQUEMENT dans le format structure demande, sans texte supplementaire.\n"
                            "2. CONFIANCE reflète ta conviction reelle (0-100). En cas de doute, prefere WAIT.\n"
                            "3. SL et TP doivent etre des prix realistes bases sur l'ATR et la structure du marche.\n"
                            "4. Si l'historique montre un faible win rate dans les conditions actuelles, sois plus conservateur.\n"
                            "5. Ne recommande jamais un trade contre la tendance dominante sauf retournement clair.\n"
                            "6. Prends en compte le spread et la session active dans ta decision."
                         );

// Corps de la requete avec system prompt et temperature basse
   string body = "{"
                 + "\"model\":\"" + ModelName + "\","
                 + "\"max_tokens\":" + IntegerToString(MaxTokens) + ","
                 + "\"temperature\":0.2,"
                 + "\"system\":\"" + systemPrompt + "\","
                 + "\"messages\":["
                 + "{\"role\":\"user\",\"content\":\"" + escapedPrompt + "\"}"
                 + "]"
                 + "}";

// En-têtes
   string headers = "Content-Type: application/json\r\n"
                    + "x-api-key: " + ApiKey + "\r\n"
                    + "anthropic-version: 2023-06-01\r\n";

   char   req[], res[];
   string resHeaders;

   StringToCharArray(body, req, 0, WHOLE_ARRAY, CP_UTF8);

// Enlever le null terminal ajoute par StringToCharArray
   int reqSize = ArraySize(req);
   if(reqSize > 0 && req[reqSize - 1] == 0)
      ArrayResize(req, reqSize - 1);

   int timeout  = 30000; // 30 secondes
   int httpCode = WebRequest("POST", url, headers, timeout, req, res, resHeaders);

   if(httpCode == 200)
     {
      string jsonResponse = CharArrayToString(res, 0, WHOLE_ARRAY, CP_UTF8);
      return ExtractTextFromJSON(jsonResponse);
     }
   else
     {
      string errBody = CharArrayToString(res, 0, WHOLE_ARRAY, CP_UTF8);
      Print("ERREUR API Claude. Code HTTP : ", httpCode);
      Print("Détail : ", errBody);
      return "";
     }
  }

//+------------------------------------------------------------------+
//| Extraire le texte de la réponse JSON de Claude                  |
//+------------------------------------------------------------------+
string ExtractTextFromJSON(string json)
  {
// Chercher "text":"..."
   string searchKey = "\"text\":\"";
   int start = StringFind(json, searchKey);
   if(start < 0)
     {
      Print("Impossible de trouver 'text' dans la réponse JSON : ", json);
      return "";
     }
   start += StringLen(searchKey);

// Trouver la fin du texte (prochain " non échappé)
   string result = "";
   bool escaped  = false;
   for(int i = start; i < StringLen(json); i++)
     {
      ushort c = StringGetCharacter(json, i);
      if(escaped)
        {
         if(c == 'n')
            result += "\n";
         else
            if(c == 't')
               result += "\t";
            else
               if(c == '"')
                  result += "\"";
               else
                  if(c == '\\')
                     result += "\\";
                  else
                     result += CharToString((uchar)c);
         escaped = false;
        }
      else
         if(c == '\\')
           {
            escaped = true;
           }
         else
            if(c == '"')
              {
               break; // Fin du texte
              }
            else
              {
               result += CharToString((uchar)c);
              }
     }
   return result;
  }

//+------------------------------------------------------------------+
//| Parser le signal BUY / SELL / WAIT depuis la réponse            |
//+------------------------------------------------------------------+
string ParseSignal(string response)
  {
   string upper = response;
   StringToUpper(upper);

// Chercher le pattern "SIGNAL: BUY" etc.
   if(StringFind(upper, "SIGNAL: BUY") >= 0  || StringFind(upper, "SIGNAL:BUY") >= 0)
      return "BUY";
   if(StringFind(upper, "SIGNAL: SELL") >= 0 || StringFind(upper, "SIGNAL:SELL") >= 0)
      return "SELL";
   if(StringFind(upper, "SIGNAL: WAIT") >= 0 || StringFind(upper, "SIGNAL:WAIT") >= 0)
      return "WAIT";

// Fallback : WAIT si ambigu (les deux presents ou aucun)
   return "WAIT";
  }

//+------------------------------------------------------------------+
//| Parser la confiance depuis la réponse (0-100)                    |
//+------------------------------------------------------------------+
int ParseConfidence(string response)
  {
   string upper = response;
   StringToUpper(upper);

// Chercher "CONFIANCE: XX" (nombre)
   int pos = StringFind(upper, "CONFIANCE:");
   if(pos < 0)
      pos = StringFind(upper, "CONFIANCE :");
   if(pos < 0)
      return 50; // défaut si non trouvé

// Avancer après le tag
   int start = pos + 10; // longueur de "CONFIANCE:"
   int len = StringLen(response);
   while(start < len && StringGetCharacter(response, start) == ' ')
      start++;

// Lire les chiffres
   string numStr = "";
   for(int i = start; i < len; i++)
     {
      ushort ch = StringGetCharacter(response, i);
      if(ch >= '0' && ch <= '9')
         numStr += ShortToString(ch);
      else
         if(StringLen(numStr) > 0)
            break;
     }

   if(StringLen(numStr) > 0)
      return (int)StringToInteger(numStr);

// Fallback texte
   if(StringFind(upper, "ELEVEE") >= 0 || StringFind(upper, "ÉLEVÉE") >= 0 ||
      StringFind(upper, "HAUTE") >= 0)
      return 85;
   if(StringFind(upper, "MOYENNE") >= 0)
      return 55;
   if(StringFind(upper, "FAIBLE") >= 0)
      return 25;

   return 50;
  }

//+------------------------------------------------------------------+
//| Parser un prix depuis un tag (ex: "SL: 1.08500")                 |
//+------------------------------------------------------------------+
double ParsePriceTag(string response, string tag)
  {
   string upper = response;
   StringToUpper(upper);
   string upperTag = tag;
   StringToUpper(upperTag);

   int pos = StringFind(upper, upperTag);
   if(pos < 0)
      return 0;

   int start = pos + StringLen(tag);
   int len = StringLen(response);
   while(start < len && StringGetCharacter(response, start) == ' ')
      start++;

   string numStr = "";
   for(int i = start; i < len; i++)
     {
      ushort ch = StringGetCharacter(response, i);
      if((ch >= '0' && ch <= '9') || ch == '.')
         numStr += ShortToString(ch);
      else
         if(StringLen(numStr) > 0)
            break;
     }

   if(StringLen(numStr) > 0)
      return StringToDouble(numStr);

   return 0;
  }

//+------------------------------------------------------------------+
//| Exécuter un trade selon le signal                                |
//+------------------------------------------------------------------+
void ExecuteTrade(string signal, string reason, double claudeSL = 0, double claudeTP = 0)
  {
// Verifier si on peut ouvrir un trade
   if(OneTradeAtATime && HasOpenPosition())
     {
      if(CloseOnOpposite)
        {
         if(signal == "BUY"  && HasOpenPosition("SELL"))
            CloseAllPositions("SELL");
         if(signal == "SELL" && HasOpenPosition("BUY"))
            CloseAllPositions("BUY");
        }

      if(HasOpenPosition())
        {
         Print("Trade existant detecte. Pas de nouvel ordre.");
         return;
        }
     }

// Recuperer les prix
   double ask   = SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
   double point = SymbolInfoDouble(g_Symbol, SYMBOL_POINT);

   double price, sl, tp;
   ENUM_ORDER_TYPE orderType;

// Calculer SL/TP selon le mode
   double sl_dist = 0, tp_dist = 0;

   if(SL_Mode == SL_MODE_ATR && g_LastATR > 0)
     {
      sl_dist = g_LastATR * ATR_SL_Multi;
      tp_dist = g_LastATR * ATR_TP_Multi;
      Print("SL/TP mode ATR: ATR=", DoubleToString(g_LastATR, g_SymbolDigits),
            " SL_dist=", DoubleToString(sl_dist, g_SymbolDigits),
            " TP_dist=", DoubleToString(tp_dist, g_SymbolDigits));
     }
   else
      if(SL_Mode != SL_MODE_CLAUDE)
        {
         // Mode Fixe (ou ATR indisponible -> fallback fixe)
         sl_dist = StopLoss_Pips   * g_DigitsMult * point;
         tp_dist = TakeProfit_Pips * g_DigitsMult * point;
        }

   if(signal == "BUY")
     {
      price = ask;
      orderType = ORDER_TYPE_BUY;

      if(SL_Mode == SL_MODE_CLAUDE && claudeSL > 0 && claudeSL < price)
         sl = NormalizeDouble(claudeSL, g_SymbolDigits);
      else
         if(sl_dist > 0)
            sl = NormalizeDouble(price - sl_dist, g_SymbolDigits);
         else
            sl = NormalizeDouble(price - StopLoss_Pips * g_DigitsMult * point, g_SymbolDigits);

      if(SL_Mode == SL_MODE_CLAUDE && claudeTP > 0 && claudeTP > price)
         tp = NormalizeDouble(claudeTP, g_SymbolDigits);
      else
         if(tp_dist > 0)
            tp = NormalizeDouble(price + tp_dist, g_SymbolDigits);
         else
            tp = NormalizeDouble(price + TakeProfit_Pips * g_DigitsMult * point, g_SymbolDigits);
     }
   else // SELL
     {
      price = bid;
      orderType = ORDER_TYPE_SELL;

      if(SL_Mode == SL_MODE_CLAUDE && claudeSL > 0 && claudeSL > price)
         sl = NormalizeDouble(claudeSL, g_SymbolDigits);
      else
         if(sl_dist > 0)
            sl = NormalizeDouble(price + sl_dist, g_SymbolDigits);
         else
            sl = NormalizeDouble(price + StopLoss_Pips * g_DigitsMult * point, g_SymbolDigits);

      if(SL_Mode == SL_MODE_CLAUDE && claudeTP > 0 && claudeTP < price)
         tp = NormalizeDouble(claudeTP, g_SymbolDigits);
      else
         if(tp_dist > 0)
            tp = NormalizeDouble(price - tp_dist, g_SymbolDigits);
         else
            tp = NormalizeDouble(price - TakeProfit_Pips * g_DigitsMult * point, g_SymbolDigits);
     }

// Valider distance minimum SL/TP imposee par le broker
   long stopsLevelPts = SymbolInfoInteger(g_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(stopsLevelPts > 0)
     {
      double minDist = stopsLevelPts * SymbolInfoDouble(g_Symbol, SYMBOL_POINT);
      if(signal == "BUY")
        {
         if(sl > 0 && (price - sl) < minDist)
           {
            Print("Warning: SL trop proche (", DoubleToString(price - sl, g_SymbolDigits),
                  " < min ", DoubleToString(minDist, g_SymbolDigits), ") — ajuste.");
            sl = NormalizeDouble(price - minDist * 1.1, g_SymbolDigits);
           }
         if(tp > 0 && (tp - price) < minDist)
           {
            Print("Warning: TP trop proche (", DoubleToString(tp - price, g_SymbolDigits),
                  " < min ", DoubleToString(minDist, g_SymbolDigits), ") — ajuste.");
            tp = NormalizeDouble(price + minDist * 1.1, g_SymbolDigits);
           }
        }
      else // SELL
        {
         if(sl > 0 && (sl - price) < minDist)
           {
            Print("Warning: SL trop proche (", DoubleToString(sl - price, g_SymbolDigits),
                  " < min ", DoubleToString(minDist, g_SymbolDigits), ") — ajuste.");
            sl = NormalizeDouble(price + minDist * 1.1, g_SymbolDigits);
           }
         if(tp > 0 && (price - tp) < minDist)
           {
            Print("Warning: TP trop proche (", DoubleToString(price - tp, g_SymbolDigits),
                  " < min ", DoubleToString(minDist, g_SymbolDigits), ") — ajuste.");
            tp = NormalizeDouble(price - minDist * 1.1, g_SymbolDigits);
           }
        }
     }

// Envoyer l'ordre
   MqlTradeRequest  request = {};
   MqlTradeResult   result  = {};

   double rawLot = (LotMode == LOT_MODE_DYNAMIC) ? GetDynamicLot() : LotSize;
   double lot = ValidateLotSize(rawLot);

   request.action   = TRADE_ACTION_DEAL;
   request.symbol   = g_Symbol;
   request.volume   = lot;
   request.type     = orderType;
   request.price    = price;
   request.sl       = sl;
   request.tp       = tp;
   request.deviation= MaxSlippage;
   request.magic    = MagicNumber;
   request.comment  = "ClaudeAI " + signal;
   request.type_filling = GetFillingMode();

   Print("--- Envoi ordre ", signal, " ---");
   Print("Prix : ", price, " | SL : ", sl, " | TP : ", tp);

   if(!OrderSend(request, result))
     {
      Print("ERREUR OrderSend. Code : ", result.retcode, " -- ", result.comment);
     }
   else
      if(result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_PLACED)
        {
         Print("Ordre ", signal, " execute. Ticket : ", result.order);
         g_DailyTradeCount++;
         GlobalVariableSet("ClaudeEA_DailyCount_" + g_Symbol, (double)g_DailyTradeCount);
         LogTradeEntry(result.order, signal, price, sl, tp);
        }
      else
        {
         Print("Retcode inattendu : ", result.retcode, " -- ", result.comment);
        }
  }

//+------------------------------------------------------------------+
//| Vérifier si une position est ouverte (optionnel: par direction)  |
//+------------------------------------------------------------------+
bool HasOpenPosition(string direction = "")
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
        {
         if(PositionGetString(POSITION_SYMBOL) != g_Symbol)
            continue;
         if(PositionGetInteger(POSITION_MAGIC)  != MagicNumber)
            continue;

         if(direction == "")
            return true;

         ENUM_POSITION_TYPE posType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         if(direction == "BUY"  && posType == POSITION_TYPE_BUY)
            return true;
         if(direction == "SELL" && posType == POSITION_TYPE_SELL)
            return true;
        }
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Fermer toutes les positions dans une direction donnée            |
//+------------------------------------------------------------------+
void CloseAllPositions(string direction)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL)    != g_Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC)     != MagicNumber)
         continue;

      ENUM_POSITION_TYPE posType = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      bool shouldClose = (direction == "BUY"  && posType == POSITION_TYPE_BUY)
                         || (direction == "SELL" && posType == POSITION_TYPE_SELL);

      if(!shouldClose)
         continue;

      MqlTradeRequest  request = {};
      MqlTradeResult   result  = {};

      request.action   = TRADE_ACTION_DEAL;
      request.symbol   = g_Symbol;
      request.position = ticket;
      request.volume   = PositionGetDouble(POSITION_VOLUME);
      request.type     = (posType == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      request.price    = (posType == POSITION_TYPE_BUY)
                         ? SymbolInfoDouble(g_Symbol, SYMBOL_BID)
                         : SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
      request.deviation= MaxSlippage;
      request.magic    = MagicNumber;
      request.comment  = "ClaudeAI Close";
      request.type_filling = GetFillingMode();

      if(OrderSend(request, result))
         Print("Position #", ticket, " fermée. Raison : signal opposé de Claude.");
      else
         Print("Erreur fermeture #", ticket, " : ", result.retcode);
     }
  }

//+------------------------------------------------------------------+
//| Échapper les caractères spéciaux pour JSON                      |
//+------------------------------------------------------------------+
string EscapeJSON(string s)
  {
   string result = s;
   StringReplace(result, "\\", "\\\\");
   StringReplace(result, "\"", "\\\"");
   StringReplace(result, "\n", "\\n");
   StringReplace(result, "\r", "\\r");
   StringReplace(result, "\t", "\\t");
   return result;
  }

//+------------------------------------------------------------------+
//| Valider et ajuster la taille du lot                              |
//+------------------------------------------------------------------+
double ValidateLotSize(double requestedLot)
  {
   double minLot  = SymbolInfoDouble(g_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(g_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(g_Symbol, SYMBOL_VOLUME_STEP);

   double lot = requestedLot;
   if(lot > MaxLotSize)
      lot = MaxLotSize;
   if(lot < minLot)
      lot = minLot;
   if(lot > maxLot)
      lot = maxLot;

   if(lotStep > 0)
      lot = MathFloor(lot / lotStep) * lotStep;

   return NormalizeDouble(lot, 2);
  }

//+------------------------------------------------------------------+
//| Obtenir le mode de remplissage supporté par le broker            |
//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING GetFillingMode()
  {
   long fillMode = SymbolInfoInteger(g_Symbol, SYMBOL_FILLING_MODE);

   if((fillMode & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      return ORDER_FILLING_FOK;
   if((fillMode & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      return ORDER_FILLING_IOC;

   return ORDER_FILLING_RETURN;
  }

//+------------------------------------------------------------------+
//| Extraire la raison depuis la réponse Claude                      |
//+------------------------------------------------------------------+
string ParseReason(string response)
  {
   string upper = response;
   StringToUpper(upper);

   int pos = StringFind(upper, "RAISON:");
   if(pos < 0)
      pos = StringFind(upper, "REASON:");
   if(pos < 0)
      return "";

   int start = pos;
// Avancer jusqu'après le tag
   while(start < StringLen(response) && StringGetCharacter(response, start) != ':')
      start++;
   start++; // passer le ':'

// Lire jusqu'à fin de ligne ou prochain tag
   string result = "";
   for(int i = start; i < StringLen(response); i++)
     {
      ushort ch = StringGetCharacter(response, i);
      if(ch == '\n' || ch == '\r')
         break;
      result += ShortToString(ch);
     }
   StringTrimLeft(result);
   StringTrimRight(result);

   return result;
  }

//+------------------------------------------------------------------+
//| GetStochK — Lire la valeur courante de %K                       |
//+------------------------------------------------------------------+
double GetStochK()
  {
   if(g_StochHandle == INVALID_HANDLE)
      return 50.0;

   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_StochHandle, 0, 0, 1, buf) <= 0)
      return 50.0;
   return buf[0];
  }

//+------------------------------------------------------------------+
//| GetStochD — Lire la valeur courante de %D                       |
//+------------------------------------------------------------------+
double GetStochD()
  {
   if(g_StochHandle == INVALID_HANDLE)
      return 50.0;

   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_StochHandle, 1, 0, 1, buf) <= 0)
      return 50.0;
   return buf[0];
  }

//+------------------------------------------------------------------+
//| StochConfirmsSignal — Le stochastique confirme-t-il le signal?  |
//+------------------------------------------------------------------+
bool StochConfirmsSignal(string signal)
  {
   if(!Stoch_Filter)
      return true;

// Lire 2 barres pour detecter les croisements
   double bufK[], bufD[];
   ArraySetAsSeries(bufK, true);
   ArraySetAsSeries(bufD, true);

   if(g_StochHandle == INVALID_HANDLE)
      return true;
   if(CopyBuffer(g_StochHandle, 0, 0, 2, bufK) < 2)
      return true;
   if(CopyBuffer(g_StochHandle, 1, 0, 2, bufD) < 2)
      return true;

   double curK  = bufK[0];
   double prevK = bufK[1];
   double curD  = bufD[0];
   double prevD = bufD[1];

   if(signal == "BUY")
     {
      // Bloquer si en surachat SANS croisement haussier de sortie
      bool crossingUp = (curK > curD && prevK <= prevD);
      if(curK >= Stoch_Overbought && !crossingUp)
         return false;
      return true;
     }
   else
      if(signal == "SELL")
        {
         // Bloquer si en survente SANS croisement baissier de sortie
         bool crossingDown = (curK < curD && prevK >= prevD);
         if(curK <= Stoch_Oversold && !crossingDown)
            return false;
         return true;
        }

   return true;
  }

//+------------------------------------------------------------------+
//| RecalibrateHMM — Recalibrer les matrices via Baum-Welch complet |
//| Utilise les probabilites xi et gamma pour mise a jour           |
//+------------------------------------------------------------------+
void RecalibrateHMM(int &obs[], double &alpha[][3], double &beta[][3], int N)
  {
// Calculer gamma[t][s] = alpha[t][s] * beta[t][s] (normalise)
   double gamma[][3];
   ArrayResize(gamma, N);

   for(int t = 0; t < N; t++)
     {
      double sumGamma = 0;
      for(int s = 0; s < 3; s++)
        {
         gamma[t][s] = alpha[t][s] * beta[t][s];
         sumGamma += gamma[t][s];
        }
      if(sumGamma > 0)
         for(int s = 0; s < 3; s++)
            gamma[t][s] /= sumGamma;
     }

// Calculer xi[t][i][j] et accumuler pour mise a jour
   double newTrans[3][3], newEmit[3][5];
   double gammaSum[3], gammaSumNoLast[3];
   double emitCount[3][5];

// Initialiser a zero
   for(int i = 0; i < 3; i++)
     {
      gammaSum[i] = 0;
      gammaSumNoLast[i] = 0;
      for(int j = 0; j < 3; j++)
         newTrans[i][j] = 0;
      for(int j = 0; j < 5; j++)
        {
         newEmit[i][j] = 0;
         emitCount[i][j] = 0;
        }
     }

// Accumuler xi pour transitions
   for(int t = 0; t < N - 1; t++)
     {
      double denom = 0;
      double xi[3][3];

      for(int i = 0; i < 3; i++)
         for(int j = 0; j < 3; j++)
           {
            xi[i][j] = alpha[t][i] * g_HMM_Trans[i][j] * g_HMM_Emit[j][obs[t + 1]] * beta[t + 1][j];
            denom += xi[i][j];
           }

      if(denom > 0)
         for(int i = 0; i < 3; i++)
            for(int j = 0; j < 3; j++)
              {
               xi[i][j] /= denom;
               newTrans[i][j] += xi[i][j];
               gammaSumNoLast[i] += xi[i][j];
              }
     }

// Accumuler gamma pour emissions
   for(int t = 0; t < N; t++)
     {
      for(int s = 0; s < 3; s++)
        {
         gammaSum[s] += gamma[t][s];
         emitCount[s][obs[t]] += gamma[t][s];
        }
     }

// Mettre a jour les matrices avec lissage (exponential moving average)
   double learningRate = 0.3;
   double smooth = 0.01; // Lissage Laplace

   for(int i = 0; i < 3; i++)
     {
      // Mise a jour transitions
      if(gammaSumNoLast[i] > smooth)
        {
         for(int j = 0; j < 3; j++)
           {
            double newVal = (newTrans[i][j] + smooth) / (gammaSumNoLast[i] + 3 * smooth);
            g_HMM_Trans[i][j] = (1.0 - learningRate) * g_HMM_Trans[i][j] + learningRate * newVal;
           }
        }

      // Mise a jour emissions (5 niveaux)
      if(gammaSum[i] > smooth)
        {
         for(int j = 0; j < 5; j++)
           {
            double newVal = (emitCount[i][j] + smooth) / (gammaSum[i] + 5 * smooth);
            g_HMM_Emit[i][j] = (1.0 - learningRate) * g_HMM_Emit[i][j] + learningRate * newVal;
           }
        }

      // Mise a jour Pi
      g_HMM_Pi[i] = (1.0 - learningRate) * g_HMM_Pi[i] + learningRate * gamma[0][i];
     }

   Print("HMM Baum-Welch — Trans[0]: [",
         DoubleToString(g_HMM_Trans[0][0], 2), ",",
         DoubleToString(g_HMM_Trans[0][1], 2), ",",
         DoubleToString(g_HMM_Trans[0][2], 2), "]",
         " | Emit[0]: [",
         DoubleToString(g_HMM_Emit[0][0], 2), ",",
         DoubleToString(g_HMM_Emit[0][1], 2), ",",
         DoubleToString(g_HMM_Emit[0][2], 2), ",",
         DoubleToString(g_HMM_Emit[0][3], 2), ",",
         DoubleToString(g_HMM_Emit[0][4], 2), "]");
  }

//+------------------------------------------------------------------+
//| RunHMMAnalysis — Algorithme Forward-Backward complet (HMM)      |
//+------------------------------------------------------------------+
void RunHMMAnalysis()
  {
// 1) Collecter les donnees
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(g_Symbol, Timeframe, 0, HMM_LookbackBars + 1, rates);
   if(copied < HMM_LookbackBars + 1)
     {
      g_HMMRegime = "UNKNOWN";
      g_HMMProbability = 0.0;
      return;
     }

   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(g_ATRHandle == INVALID_HANDLE ||
      CopyBuffer(g_ATRHandle, 0, 0, HMM_LookbackBars, atrBuf) < HMM_LookbackBars)
     {
      g_HMMRegime = "UNKNOWN";
      g_HMMProbability = 0.0;
      return;
     }

// Calculer les rendements et ATR normalise
   int N = HMM_LookbackBars;
   double returns[];
   double atrNorm[];
   ArrayResize(returns, N);
   ArrayResize(atrNorm, N);

   double sumAbsReturn = 0.0;
   double sumAtrNorm   = 0.0;
   for(int i = 0; i < N; i++)
     {
      int rIdx = N - 1 - i;          // rates[N-1] = plus ancienne, rates[0] = plus recente
      double prevClose = rates[rIdx + 1].close;
      if(prevClose == 0)
         prevClose = 1e-10;
      returns[i] = (rates[rIdx].close - prevClose) / prevClose;
      atrNorm[i] = (rates[rIdx].close > 0) ? atrBuf[rIdx] / rates[rIdx].close : 0;
      sumAbsReturn += MathAbs(returns[i]);
      sumAtrNorm   += atrNorm[i];
     }
   double avgAbsReturn = sumAbsReturn / N;
   double avgAtrNorm   = sumAtrNorm / N;

// 2) Observations 5 niveaux (0=tres faible, 1=faible, 2=moyen, 3=fort, 4=tres fort)
   int obs[];
   ArrayResize(obs, N);
   for(int i = 0; i < N; i++)
     {
      // Score composite : amplitude du rendement relatif + ATR relatif
      double retScore = (avgAbsReturn > 0) ? MathAbs(returns[i]) / avgAbsReturn : 0;
      double atrScore = (avgAtrNorm > 0)   ? atrNorm[i] / avgAtrNorm : 0;
      double composite = 0.6 * retScore + 0.4 * atrScore;

      // 5 niveaux de discretisation
      if(composite < 0.4)
         obs[i] = 0;      // tres faible
      else if(composite < 0.75)
         obs[i] = 1;      // faible
      else if(composite < 1.2)
         obs[i] = 2;      // moyen
      else if(composite < 1.8)
         obs[i] = 3;      // fort
      else
         obs[i] = 4;      // tres fort
     }

// 3) Algorithme Forward
   double alpha[][3];
   ArrayResize(alpha, N);

// Initialisation
   double sumAlpha0 = 0.0;
   for(int s = 0; s < 3; s++)
     {
      alpha[0][s] = g_HMM_Pi[s] * g_HMM_Emit[s][obs[0]];
      sumAlpha0 += alpha[0][s];
     }
// Normaliser
   if(sumAlpha0 > 0)
      for(int s = 0; s < 3; s++)
         alpha[0][s] /= sumAlpha0;

// Recursion Forward
   for(int t = 1; t < N; t++)
     {
      double sumAlphaT = 0.0;
      for(int s = 0; s < 3; s++)
        {
         double sumTrans = 0.0;
         for(int j = 0; j < 3; j++)
            sumTrans += alpha[t - 1][j] * g_HMM_Trans[j][s];
         alpha[t][s] = g_HMM_Emit[s][obs[t]] * sumTrans;
         sumAlphaT += alpha[t][s];
        }
      // Normaliser pour eviter underflow
      if(sumAlphaT > 0)
         for(int s = 0; s < 3; s++)
            alpha[t][s] /= sumAlphaT;
     }

// 4) Algorithme Backward
   double beta[][3];
   ArrayResize(beta, N);

// Initialisation : beta[N-1][s] = 1
   for(int s = 0; s < 3; s++)
      beta[N - 1][s] = 1.0;

// Recursion Backward
   for(int t = N - 2; t >= 0; t--)
     {
      double sumBeta = 0.0;
      for(int s = 0; s < 3; s++)
        {
         double sumTrans = 0.0;
         for(int j = 0; j < 3; j++)
            sumTrans += g_HMM_Trans[s][j] * g_HMM_Emit[j][obs[t + 1]] * beta[t + 1][j];
         beta[t][s] = sumTrans;
         sumBeta += beta[t][s];
        }
      // Normaliser
      if(sumBeta > 0)
         for(int s = 0; s < 3; s++)
            beta[t][s] /= sumBeta;
     }

// 5) Recalibration periodique via Baum-Welch
   g_HMMCycleCount++;
   if(HMM_RecalibEvery > 0 && g_HMMCycleCount >= HMM_RecalibEvery)
     {
      RecalibrateHMM(obs, alpha, beta, N);
      g_HMMCycleCount = 0;
     }

// 6) Calculer gamma[N-1] = alpha * beta (normalise) pour l'etat courant
   double gamma[3];
   double sumGamma = 0.0;
   int lastIdx = N - 1;
   for(int s = 0; s < 3; s++)
     {
      gamma[s] = alpha[lastIdx][s] * beta[lastIdx][s];
      sumGamma += gamma[s];
     }
   if(sumGamma > 0)
      for(int s = 0; s < 3; s++)
         gamma[s] /= sumGamma;

// 7) Determiner l'etat dominant avec gamma (plus stable que alpha seul)
   int bestState = 0;
   double bestProb = gamma[0];
   for(int s = 1; s < 3; s++)
     {
      if(gamma[s] > bestProb)
        {
         bestProb = gamma[s];
         bestState = s;
        }
     }
   g_HMMProbability = bestProb;

// Verifier les seuils de probabilite minimaux avant d'assigner le regime
   if(bestState == 0 && g_HMMProbability < HMM_MinProbTrend)
     {
      g_HMMRegime = "UNKNOWN";
      Print("HMM: etat TREND rejete (prob=", DoubleToString(g_HMMProbability * 100, 1),
            "% < seuil ", DoubleToString(HMM_MinProbTrend * 100, 1), "%) — regime defini comme UNKNOWN");
      return;
     }
   if(bestState == 1 && g_HMMProbability < HMM_MinProbRange)
     {
      g_HMMRegime = "UNKNOWN";
      Print("HMM: etat RANGE rejete (prob=", DoubleToString(g_HMMProbability * 100, 1),
            "% < seuil ", DoubleToString(HMM_MinProbRange * 100, 1), "%) — regime defini comme UNKNOWN");
      return;
     }

// 5) Affiner le regime
   if(bestState == 0) // TREND
     {
      // EMA ponderee sur tout le lookback pour determiner la direction
      // Les bougies recentes pesent plus (facteur exponentiel)
      double emaAlpha = 2.0 / (N + 1);
      double ema = returns[0];
      for(int i = 1; i < N; i++)
         ema = emaAlpha * returns[i] + (1.0 - emaAlpha) * ema;

      // Confirmer avec la pente des closes (regression lineaire simplifiee)
      double sumX = 0, sumY = 0, sumXY = 0, sumX2 = 0;
      int slopeLen = MathMin(20, N);
      for(int i = N - slopeLen; i < N; i++)
        {
         double x = (double)(i - (N - slopeLen));
         double y = returns[i];
         sumX += x;
         sumY += y;
         sumXY += x * y;
         sumX2 += x * x;
        }
      double denom = slopeLen * sumX2 - sumX * sumX;
      double slope = (denom != 0) ? (slopeLen * sumXY - sumX * sumY) / denom : 0;

      // Direction = accord EMA + pente (les deux doivent converger)
      if(ema > 0 && slope >= 0)
         g_HMMRegime = "TREND_UP";
      else
         if(ema < 0 && slope <= 0)
            g_HMMRegime = "TREND_DOWN";
         else
            if(ema > 0)
               g_HMMRegime = "TREND_UP";   // EMA domine en cas de desaccord
            else
               g_HMMRegime = "TREND_DOWN";
     }
   else
      if(bestState == 1)
         g_HMMRegime = "RANGE";
      else
         g_HMMRegime = "VOLATILE";
  }

//+------------------------------------------------------------------+
//| HMMAllowsTrade — Le regime HMM autorise-t-il le trade?         |
//+------------------------------------------------------------------+
bool HMMAllowsTrade(string signal)
  {
   if(g_HMMRegime == "RANGE" && HMM_BlockOnRange)
      return false;
   if(g_HMMRegime == "VOLATILE" && HMM_BlockOnVolatile)
      return false;
   if(g_HMMRegime == "TREND_UP" && signal == "SELL")
      return false;
   if(g_HMMRegime == "TREND_DOWN" && signal == "BUY")
      return false;
   return true;
  }

//+------------------------------------------------------------------+
//| GetEffectiveMinConfidence — Seuil confiance adapte au regime    |
//+------------------------------------------------------------------+
int GetEffectiveMinConfidence()
  {
   if(g_HMMRegime == "TREND_UP" || g_HMMRegime == "TREND_DOWN")
      return MinConfidenceTrend;
   if(g_HMMRegime == "RANGE")
      return MinConfidenceRange;
   if(g_HMMRegime == "VOLATILE")
      return MinConfidence + 15;
   return MinConfidence;
  }

//+------------------------------------------------------------------+
//| GetStochZone — Zone stochastique courante                       |
//+------------------------------------------------------------------+
string GetStochZone()
  {
   if(g_LastStochK > Stoch_Overbought)
      return "Surachat";
   if(g_LastStochK < Stoch_Oversold)
      return "Survente";
   return "Neutre";
  }

//+------------------------------------------------------------------+
//| ConfBucket — Bucket de confiance pour les statistiques           |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| CheckBreakEven — Deplacer le SL au break even si profit atteint |
//+------------------------------------------------------------------+
void CheckBreakEven()
  {
   double point = SymbolInfoDouble(g_Symbol, SYMBOL_POINT);
   if(point == 0)
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != g_Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber)
         continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL = PositionGetDouble(POSITION_SL);
      double currentTP = PositionGetDouble(POSITION_TP);
      long   posType   = PositionGetInteger(POSITION_TYPE);

      double triggerDist = BB_AfterPips * g_DigitsMult * point;
      double newSL       = 0;

      if(posType == POSITION_TYPE_BUY)
        {
         double bid = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
         if(bid - openPrice >= triggerDist)
           {
            newSL = openPrice + BB_PlusPips * g_DigitsMult * point;
            newSL = NormalizeDouble(newSL, g_SymbolDigits);
            if(currentSL >= newSL)
               continue; // deja protege
           }
         else
            continue;
        }
      else
         if(posType == POSITION_TYPE_SELL)
           {
            double ask = SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
            if(openPrice - ask >= triggerDist)
              {
               newSL = openPrice - BB_PlusPips * g_DigitsMult * point;
               newSL = NormalizeDouble(newSL, g_SymbolDigits);
               if(currentSL != 0 && currentSL <= newSL)
                  continue; // deja protege
              }
            else
               continue;
           }
         else
            continue;

      // Modifier le SL
      MqlTradeRequest request = {};
      MqlTradeResult  result  = {};
      request.action   = TRADE_ACTION_SLTP;
      request.position = ticket;
      request.symbol   = g_Symbol;
      request.sl       = newSL;
      request.tp       = currentTP;

      if(OrderSend(request, result))
        {
         if(result.retcode == TRADE_RETCODE_DONE)
            Print("BreakEven: ticket ", ticket, " SL deplace a ",
                  DoubleToString(newSL, g_SymbolDigits));
         else
            Print("BreakEven: retcode ", result.retcode, " — ", result.comment);
        }
      else
         Print("BreakEven: echec OrderSend — ", result.comment);
     }
  }

//+------------------------------------------------------------------+
//| CheckTrailingStop — Trailing stop ATR apres activation du BE    |
//+------------------------------------------------------------------+
void CheckTrailingStop()
  {
   double point = SymbolInfoDouble(g_Symbol, SYMBOL_POINT);
   if(point == 0)
      return;

   double atr = GetATRValue();
   if(atr <= 0)
      return;

   double trailDist = MathMax(atr * TrailingStop_ATRMult,
                              TrailingStop_MinPips * g_DigitsMult * point);
   double stepDist  = TrailingStop_StepPips * g_DigitsMult * point;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != g_Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber)
         continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL = PositionGetDouble(POSITION_SL);
      double currentTP = PositionGetDouble(POSITION_TP);
      long   posType   = PositionGetInteger(POSITION_TYPE);

      // Ne trailer que si le BE a ete active (SL >= entry pour BUY, SL <= entry pour SELL)
      if(posType == POSITION_TYPE_BUY)
        {
         if(currentSL < openPrice)
            continue; // BE pas encore active

         double bid = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
         double newSL = NormalizeDouble(bid - trailDist, g_SymbolDigits);

         // Ne modifier que si newSL > currentSL ET si le deplacement >= stepDist
         if(newSL > currentSL && (newSL - currentSL) >= stepDist)
           {
            MqlTradeRequest request = {};
            MqlTradeResult  result  = {};
            request.action   = TRADE_ACTION_SLTP;
            request.position = ticket;
            request.symbol   = g_Symbol;
            request.sl       = newSL;
            request.tp       = currentTP;

            if(OrderSend(request, result))
              {
               if(result.retcode == TRADE_RETCODE_DONE)
                  Print("TrailingStop: ticket ", ticket, " SL trail a ",
                        DoubleToString(newSL, g_SymbolDigits),
                        " (ATR=", DoubleToString(atr, g_SymbolDigits), ")");
               else
                  Print("TrailingStop: retcode ", result.retcode, " — ", result.comment);
              }
           }
        }
      else
         if(posType == POSITION_TYPE_SELL)
           {
            if(currentSL == 0 || currentSL > openPrice)
               continue; // BE pas encore active

            double ask = SymbolInfoDouble(g_Symbol, SYMBOL_ASK);
            double newSL = NormalizeDouble(ask + trailDist, g_SymbolDigits);

            // Ne modifier que si newSL < currentSL ET si le deplacement >= stepDist
            if(newSL < currentSL && (currentSL - newSL) >= stepDist)
              {
               MqlTradeRequest request = {};
               MqlTradeResult  result  = {};
               request.action   = TRADE_ACTION_SLTP;
               request.position = ticket;
               request.symbol   = g_Symbol;
               request.sl       = newSL;
               request.tp       = currentTP;

               if(OrderSend(request, result))
                 {
                  if(result.retcode == TRADE_RETCODE_DONE)
                     Print("TrailingStop: ticket ", ticket, " SL trail a ",
                           DoubleToString(newSL, g_SymbolDigits),
                           " (ATR=", DoubleToString(atr, g_SymbolDigits), ")");
                  else
                     Print("TrailingStop: retcode ", result.retcode, " — ", result.comment);
                 }
              }
           }
     }
  }

//+------------------------------------------------------------------+
//| GetDynamicLot — Calculer le lot selon le palier de balance       |
//+------------------------------------------------------------------+
double GetDynamicLot()
  {
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(LotThreshold <= 0)
      return LotBase;

   int paliers = (int)MathFloor(balance / LotThreshold);
   if(paliers < 1)
      paliers = 0;

   double lot = LotBase + paliers * LotIncrement;
   Print("Lot dynamique: balance=", DoubleToString(balance, 2),
         " palier=", paliers, " lot=", DoubleToString(lot, 2));
   return lot;
  }

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
string ConfBucket(int confidence)
  {
   if(confidence < 50)
      return "<50";
   if(confidence < 60)
      return "50-60";
   if(confidence < 70)
      return "60-70";
   if(confidence < 80)
      return "70-80";
   return ">80";
  }

//+------------------------------------------------------------------+
//| InitMemorySystem — Initialiser le sous-systeme memoire          |
//+------------------------------------------------------------------+
void InitMemorySystem()
  {
   g_TradesFile = "ClaudeEA_Trades_" + g_Symbol + ".csv";
   g_StatsFile  = "ClaudeEA_Stats_"  + g_Symbol + ".csv";

// Creer le fichier trades s'il n'existe pas
   if(!FileIsExist(g_TradesFile))
     {
      int h = FileOpen(g_TradesFile, FILE_WRITE | FILE_ANSI);
      if(h != INVALID_HANDLE)
        {
         FileWriteString(h, "Ticket,EntryTime,Signal,Confidence,StochK,StochD,StochZone,"
                         "HMMRegime,HMMProb,ATR,Session,DayOfWeek,EntryPrice,SL,TP,Spread,"
                         "ExitTime,ExitPrice,PnL,PnLPips,Outcome,DurationMin\n");
         FileClose(h);
        }
     }

// Charger stats existantes
   LoadStatsFromFile();

// Charger trades ouverts non clotures
   LoadOpenTradesFromFile();

   Print("MemorySystem: fichiers initialises — ", g_TradesFile, " | ", g_StatsFile);
  }

//+------------------------------------------------------------------+
//| LoadStatsFromFile — Charger les statistiques depuis CSV         |
//+------------------------------------------------------------------+
void LoadStatsFromFile()
  {
   ArrayResize(g_Stats, 0);

   if(!FileIsExist(g_StatsFile))
      return;

   int h = FileOpen(g_StatsFile, FILE_READ | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;

// Ignorer l'en-tete
   if(!FileIsEnding(h))
      FileReadString(h);

   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      if(StringLen(line) == 0)
         continue;

      // Parser: Key,TotalTrades,Wins,Losses,WinRate,AvgPnLPips,AvgConfidence
      string parts[];
      int cnt = StringSplit(line, ',', parts);
      if(cnt < 7)
         continue;

      int idx = ArraySize(g_Stats);
      ArrayResize(g_Stats, idx + 1);
      g_Stats[idx].key           = parts[0];
      g_Stats[idx].totalTrades   = (int)StringToInteger(parts[1]);
      g_Stats[idx].wins          = (int)StringToInteger(parts[2]);
      g_Stats[idx].losses        = (int)StringToInteger(parts[3]);
      g_Stats[idx].winRate       = StringToDouble(parts[4]);
      g_Stats[idx].avgPnlPips    = StringToDouble(parts[5]);
      g_Stats[idx].avgConfidence = StringToDouble(parts[6]);
     }
   FileClose(h);
  }

//+------------------------------------------------------------------+
//| LoadOpenTradesFromFile — Recharger les trades ouverts           |
//+------------------------------------------------------------------+
void LoadOpenTradesFromFile()
  {
   ArrayResize(g_OpenTrades, 0);

   if(!FileIsExist(g_TradesFile))
      return;

   int h = FileOpen(g_TradesFile, FILE_READ | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;

// Ignorer l'en-tete
   if(!FileIsEnding(h))
      FileReadString(h);

   string allLines[];
   int lineCount = 0;
   bool needsRewrite = false;

   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      if(StringLen(line) == 0)
         continue;
      ArrayResize(allLines, lineCount + 1);
      allLines[lineCount] = line;
      lineCount++;
     }
   FileClose(h);

   for(int i = 0; i < lineCount; i++)
     {
      string parts[];
      int cnt = StringSplit(allLines[i], ',', parts);
      if(cnt < 22)
         continue;

      // Colonne 20 = Outcome (index 20)
      string outcome = parts[20];
      if(StringLen(outcome) > 0)
         continue; // deja cloture

      ulong ticket = (ulong)StringToInteger(parts[0]);

      // Verifier si la position existe encore
      if(!PositionSelectByTicket(ticket))
        {
         // Position disparue — marquer MANUAL
         parts[20] = "MANUAL";
         parts[16] = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES);
         parts[17] = "0";
         parts[18] = "0";
         parts[19] = "0";
         parts[21] = "0";

         // Reconstruire la ligne
         string newLine = "";
         for(int p = 0; p < cnt; p++)
           {
            if(p > 0)
               newLine += ",";
            newLine += parts[p];
           }
         allLines[i] = newLine;
         needsRewrite = true;
         continue;
        }

      // Reconstruire le TradeRecord
      int idx = ArraySize(g_OpenTrades);
      ArrayResize(g_OpenTrades, idx + 1);
      g_OpenTrades[idx].ticket      = ticket;
      g_OpenTrades[idx].entryTime   = StringToTime(parts[1]);
      g_OpenTrades[idx].signal      = parts[2];
      g_OpenTrades[idx].confidence  = (int)StringToInteger(parts[3]);
      g_OpenTrades[idx].stochK      = StringToDouble(parts[4]);
      g_OpenTrades[idx].stochD      = StringToDouble(parts[5]);
      g_OpenTrades[idx].stochZone   = parts[6];
      g_OpenTrades[idx].hmmRegime   = parts[7];
      g_OpenTrades[idx].hmmProb     = StringToDouble(parts[8]);
      g_OpenTrades[idx].atr         = StringToDouble(parts[9]);
      g_OpenTrades[idx].session     = parts[10];
      g_OpenTrades[idx].dayOfWeek   = (int)StringToInteger(parts[11]);
      g_OpenTrades[idx].entryPrice  = StringToDouble(parts[12]);
      g_OpenTrades[idx].sl          = StringToDouble(parts[13]);
      g_OpenTrades[idx].tp          = StringToDouble(parts[14]);
      g_OpenTrades[idx].spread      = StringToDouble(parts[15]);
      g_OpenTrades[idx].exitTime    = 0;
      g_OpenTrades[idx].exitPrice   = 0;
      g_OpenTrades[idx].pnl         = 0;
      g_OpenTrades[idx].pnlPips     = 0;
      g_OpenTrades[idx].outcome     = "";
      g_OpenTrades[idx].durationMinutes = 0;
     }

// Reecrire si des trades MANUAL ont ete marques
   if(needsRewrite)
     {
      int hw = FileOpen(g_TradesFile, FILE_WRITE | FILE_ANSI);
      if(hw != INVALID_HANDLE)
        {
         FileWriteString(hw, "Ticket,EntryTime,Signal,Confidence,StochK,StochD,StochZone,"
                         "HMMRegime,HMMProb,ATR,Session,DayOfWeek,EntryPrice,SL,TP,Spread,"
                         "ExitTime,ExitPrice,PnL,PnLPips,Outcome,DurationMin\n");
         for(int i = 0; i < lineCount; i++)
            FileWriteString(hw, allLines[i] + "\n");
         FileClose(hw);
        }
     }

   if(ArraySize(g_OpenTrades) > 0)
      Print("MemorySystem: ", ArraySize(g_OpenTrades), " trade(s) ouvert(s) restaure(s).");
  }

//+------------------------------------------------------------------+
//| LogTradeEntry — Enregistrer un nouveau trade dans le journal    |
//+------------------------------------------------------------------+
void LogTradeEntry(ulong ticket, string signal, double entryPrice,
                   double slPrice, double tpPrice)
  {
   int idx = ArraySize(g_OpenTrades);
   ArrayResize(g_OpenTrades, idx + 1);

   g_OpenTrades[idx].ticket      = ticket;
   g_OpenTrades[idx].entryTime   = TimeCurrent();
   g_OpenTrades[idx].signal      = signal;
   g_OpenTrades[idx].confidence  = g_LastConfidence;
   g_OpenTrades[idx].stochK      = g_LastStochK;
   g_OpenTrades[idx].stochD      = g_LastStochD;
   g_OpenTrades[idx].stochZone   = GetStochZone();
   g_OpenTrades[idx].hmmRegime   = g_HMMRegime;
   g_OpenTrades[idx].hmmProb     = g_HMMProbability;
   g_OpenTrades[idx].atr         = g_LastATR;
   g_OpenTrades[idx].session     = g_CurrentSession;
   g_OpenTrades[idx].dayOfWeek   = DayOfWeekGMT();
   g_OpenTrades[idx].entryPrice  = entryPrice;
   g_OpenTrades[idx].sl          = slPrice;
   g_OpenTrades[idx].tp          = tpPrice;
   g_OpenTrades[idx].spread      = (SymbolInfoDouble(g_Symbol, SYMBOL_ASK)
                                    - SymbolInfoDouble(g_Symbol, SYMBOL_BID))
                                   / SymbolInfoDouble(g_Symbol, SYMBOL_POINT);
   g_OpenTrades[idx].exitTime    = 0;
   g_OpenTrades[idx].exitPrice   = 0;
   g_OpenTrades[idx].pnl         = 0;
   g_OpenTrades[idx].pnlPips     = 0;
   g_OpenTrades[idx].outcome     = "";
   g_OpenTrades[idx].durationMinutes = 0;

// Ecrire dans le fichier CSV (append)
   int h = FileOpen(g_TradesFile, FILE_READ | FILE_WRITE | FILE_ANSI);
   if(h != INVALID_HANDLE)
     {
      FileSeek(h, 0, SEEK_END);
      string line = IntegerToString((long)ticket) + ","
                    + TimeToString(g_OpenTrades[idx].entryTime, TIME_DATE | TIME_MINUTES) + ","
                    + signal + ","
                    + IntegerToString(g_OpenTrades[idx].confidence) + ","
                    + DoubleToString(g_OpenTrades[idx].stochK, 1) + ","
                    + DoubleToString(g_OpenTrades[idx].stochD, 1) + ","
                    + g_OpenTrades[idx].stochZone + ","
                    + g_OpenTrades[idx].hmmRegime + ","
                    + DoubleToString(g_OpenTrades[idx].hmmProb, 3) + ","
                    + DoubleToString(g_OpenTrades[idx].atr, g_SymbolDigits) + ","
                    + g_OpenTrades[idx].session + ","
                    + IntegerToString(g_OpenTrades[idx].dayOfWeek) + ","
                    + DoubleToString(entryPrice, g_SymbolDigits) + ","
                    + DoubleToString(slPrice, g_SymbolDigits) + ","
                    + DoubleToString(tpPrice, g_SymbolDigits) + ","
                    + DoubleToString(g_OpenTrades[idx].spread, 1) + ","
                    + ",,,,,"
                    + "\n";
      FileWriteString(h, line);
      FileClose(h);
     }

   Print("MemorySystem: trade ", ticket, " enregistre (", signal, ")");
  }

//+------------------------------------------------------------------+
//| MonitorOpenTrades — Surveiller les trades ouverts               |
//+------------------------------------------------------------------+
void MonitorOpenTrades()
  {
   int total = ArraySize(g_OpenTrades);
   if(total == 0)
      return;

   for(int i = total - 1; i >= 0; i--)
     {
      if(StringLen(g_OpenTrades[i].outcome) > 0)
         continue;

      ulong ticket = g_OpenTrades[i].ticket;

      // Position encore ouverte ?
      if(PositionSelectByTicket(ticket))
         continue;

      // Position fermee — chercher le deal de sortie
      datetime fromTime = g_OpenTrades[i].entryTime - 3600;
      datetime toTime   = TimeCurrent() + 3600;
      HistorySelect(fromTime, toTime);

      double exitPrice = 0;
      double profit    = 0;
      datetime exitTime = TimeCurrent();
      string outcome   = "MANUAL";

      int deals = HistoryDealsTotal();
      for(int d = deals - 1; d >= 0; d--)
        {
         ulong dealTicket = HistoryDealGetTicket(d);
         if(dealTicket == 0)
            continue;

         long dealPos = (long)HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
         if(dealPos != (long)ticket)
            continue;

         long dealEntry = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
         if(dealEntry != DEAL_ENTRY_OUT && dealEntry != DEAL_ENTRY_INOUT)
            continue;

         exitPrice = HistoryDealGetDouble(dealTicket, DEAL_PRICE);
         profit    = HistoryDealGetDouble(dealTicket, DEAL_PROFIT)
                     + HistoryDealGetDouble(dealTicket, DEAL_SWAP)
                     + HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
         exitTime  = (datetime)HistoryDealGetInteger(dealTicket, DEAL_TIME);

         long reason = HistoryDealGetInteger(dealTicket, DEAL_REASON);
         if(reason == DEAL_REASON_SL)
            outcome = "LOSS";
         else
            if(reason == DEAL_REASON_TP)
               outcome = "WIN";
            else
               outcome = "MANUAL";
         break;
        }

      // Affiner l'outcome
      if(MathAbs(profit) < 0.01)
         outcome = "BREAKEVEN";
      else
         if(outcome == "MANUAL")
           {
            if(profit > 0)
               outcome = "WIN";
            else
               outcome = "LOSS";
           }

      // Calculer PnL en pips
      double point = SymbolInfoDouble(g_Symbol, SYMBOL_POINT);
      if(point == 0)
         point = 1e-10;
      double pnlPips = 0;
      if(g_OpenTrades[i].signal == "BUY")
         pnlPips = (exitPrice - g_OpenTrades[i].entryPrice) / point / g_DigitsMult;
      else
         pnlPips = (g_OpenTrades[i].entryPrice - exitPrice) / point / g_DigitsMult;

      int duration = (int)((exitTime - g_OpenTrades[i].entryTime) / 60);

      // Mettre a jour le record
      g_OpenTrades[i].exitTime        = exitTime;
      g_OpenTrades[i].exitPrice       = exitPrice;
      g_OpenTrades[i].pnl             = profit;
      g_OpenTrades[i].pnlPips         = pnlPips;
      g_OpenTrades[i].outcome         = outcome;
      g_OpenTrades[i].durationMinutes = duration;

      // Reecrire le fichier CSV avec la mise a jour
      UpdateTradeInFile(g_OpenTrades[i]);

      Print("MemorySystem: trade ", ticket, " cloture — ",
            outcome, " | P&L: ", DoubleToString(profit, 2),
            " | ", DoubleToString(pnlPips, 1), " pips");

      // Retirer du tableau
      for(int j = i; j < ArraySize(g_OpenTrades) - 1; j++)
         g_OpenTrades[j] = g_OpenTrades[j + 1];
      ArrayResize(g_OpenTrades, ArraySize(g_OpenTrades) - 1);

      // Recalculer les stats
      ComputeAndSaveStats();
     }
  }

//+------------------------------------------------------------------+
//| UpdateTradeInFile — Mettre a jour un trade cloture dans le CSV  |
//+------------------------------------------------------------------+
void UpdateTradeInFile(TradeRecord &rec)
  {
   if(!FileIsExist(g_TradesFile))
      return;

   int h = FileOpen(g_TradesFile, FILE_READ | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;

   string allLines[];
   int lineCount = 0;
   string header = "";

// Lire l'en-tete
   if(!FileIsEnding(h))
      header = FileReadString(h);

   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      if(StringLen(line) == 0)
         continue;
      ArrayResize(allLines, lineCount + 1);
      allLines[lineCount] = line;
      lineCount++;
     }
   FileClose(h);

// Trouver et mettre a jour la ligne
   string ticketStr = IntegerToString((long)rec.ticket);
   for(int i = 0; i < lineCount; i++)
     {
      if(StringFind(allLines[i], ticketStr) == 0)
        {
         string parts[];
         int cnt = StringSplit(allLines[i], ',', parts);
         if(cnt >= 22)
           {
            parts[16] = TimeToString(rec.exitTime, TIME_DATE | TIME_MINUTES);
            parts[17] = DoubleToString(rec.exitPrice, g_SymbolDigits);
            parts[18] = DoubleToString(rec.pnl, 2);
            parts[19] = DoubleToString(rec.pnlPips, 1);
            parts[20] = rec.outcome;
            parts[21] = IntegerToString(rec.durationMinutes);

            string newLine = "";
            for(int p = 0; p < cnt; p++)
              {
               if(p > 0)
                  newLine += ",";
               newLine += parts[p];
              }
            allLines[i] = newLine;
           }
         break;
        }
     }

// Reecrire le fichier
   int hw = FileOpen(g_TradesFile, FILE_WRITE | FILE_ANSI);
   if(hw != INVALID_HANDLE)
     {
      FileWriteString(hw, header + "\n");
      for(int i = 0; i < lineCount; i++)
         FileWriteString(hw, allLines[i] + "\n");
      FileClose(hw);
     }
  }

//+------------------------------------------------------------------+
//| ComputeAndSaveStats — Calculer et sauvegarder les statistiques  |
//+------------------------------------------------------------------+
void ComputeAndSaveStats()
  {
   ArrayResize(g_Stats, 0);

   if(!FileIsExist(g_TradesFile))
      return;

   int h = FileOpen(g_TradesFile, FILE_READ | FILE_ANSI);
   if(h == INVALID_HANDLE)
      return;

// Ignorer l'en-tete
   if(!FileIsEnding(h))
      FileReadString(h);

// Tableaux temporaires pour accumulation
   string keys[];
   int    tTotal[];
   int    tWins[];
   int    tLosses[];
   double tPnlSum[];
   double tConfSum[];

   while(!FileIsEnding(h))
     {
      string line = FileReadString(h);
      if(StringLen(line) == 0)
         continue;

      string parts[];
      int cnt = StringSplit(line, ',', parts);
      if(cnt < 22)
         continue;

      string tOutcome = parts[20];
      if(StringLen(tOutcome) == 0)
         continue; // trade encore ouvert

      // Lire les champs
      string tSignal    = parts[2];
      int    tConf      = (int)StringToInteger(parts[3]);
      string tStochZone = parts[6];
      string tRegime    = parts[7];
      string tSession   = parts[10];
      int    tDow       = (int)StringToInteger(parts[11]);
      double tPnlPips   = StringToDouble(parts[19]);
      bool   isWin      = (tOutcome == "WIN");
      bool   isLoss     = (tOutcome == "LOSS");

      // Generer les cles
      string tradeKeys[];
      ArrayResize(tradeKeys, 8);
      tradeKeys[0] = "REGIME:"   + tRegime;
      tradeKeys[1] = "SESSION:"  + tSession;
      tradeKeys[2] = "STOCH:"    + tStochZone;
      tradeKeys[3] = "DOW:"      + IntegerToString(tDow);
      tradeKeys[4] = "SIGNAL:"   + tSignal;
      tradeKeys[5] = "REGIME+STOCH:" + tRegime + "+" + tStochZone;
      tradeKeys[6] = "REGIME+SESSION:" + tRegime + "+" + tSession;
      tradeKeys[7] = "CONF:" + ConfBucket(tConf);

      for(int k = 0; k < 8; k++)
        {
         // Trouver ou creer la cle
         int found = -1;
         for(int s = 0; s < ArraySize(keys); s++)
           {
            if(keys[s] == tradeKeys[k])
              {
               found = s;
               break;
              }
           }
         if(found < 0)
           {
            found = ArraySize(keys);
            ArrayResize(keys,    found + 1);
            ArrayResize(tTotal,  found + 1);
            ArrayResize(tWins,   found + 1);
            ArrayResize(tLosses, found + 1);
            ArrayResize(tPnlSum, found + 1);
            ArrayResize(tConfSum,found + 1);
            keys[found]    = tradeKeys[k];
            tTotal[found]  = 0;
            tWins[found]   = 0;
            tLosses[found] = 0;
            tPnlSum[found] = 0;
            tConfSum[found]= 0;
           }
         tTotal[found]++;
         if(isWin)
            tWins[found]++;
         if(isLoss)
            tLosses[found]++;
         tPnlSum[found] += tPnlPips;
         tConfSum[found]+= tConf;
        }
     }
   FileClose(h);

// Construire g_Stats[]
   int statsCount = ArraySize(keys);
   ArrayResize(g_Stats, statsCount);
   for(int i = 0; i < statsCount; i++)
     {
      g_Stats[i].key           = keys[i];
      g_Stats[i].totalTrades   = tTotal[i];
      g_Stats[i].wins          = tWins[i];
      g_Stats[i].losses        = tLosses[i];
      g_Stats[i].winRate       = (tTotal[i] > 0) ? tWins[i] * 100.0 / tTotal[i] : 0;
      g_Stats[i].avgPnlPips    = (tTotal[i] > 0) ? tPnlSum[i] / tTotal[i] : 0;
      g_Stats[i].avgConfidence = (tTotal[i] > 0) ? tConfSum[i] / tTotal[i] : 0;
     }

// Ecrire g_StatsFile
   int hw = FileOpen(g_StatsFile, FILE_WRITE | FILE_ANSI);
   if(hw != INVALID_HANDLE)
     {
      FileWriteString(hw, "Key,TotalTrades,Wins,Losses,WinRate,AvgPnLPips,AvgConfidence\n");
      for(int i = 0; i < statsCount; i++)
        {
         FileWriteString(hw,
                         g_Stats[i].key + ","
                         + IntegerToString(g_Stats[i].totalTrades) + ","
                         + IntegerToString(g_Stats[i].wins) + ","
                         + IntegerToString(g_Stats[i].losses) + ","
                         + DoubleToString(g_Stats[i].winRate, 1) + ","
                         + DoubleToString(g_Stats[i].avgPnlPips, 1) + ","
                         + DoubleToString(g_Stats[i].avgConfidence, 1) + "\n");
        }
      FileClose(hw);
     }

   g_LastStatsUpdate = TimeCurrent();
  }

//+------------------------------------------------------------------+
//| BuildHTFContext — Contexte multi-timeframe (D1 + W1)             |
//+------------------------------------------------------------------+
string BuildHTFContext()
  {
   string result = "--- Higher timeframe context ---\n";
   bool hasData = false;

// Donnees D1 (5 dernieres bougies)
   MqlRates d1[];
   ArraySetAsSeries(d1, true);
   int copiedD1 = CopyRates(g_Symbol, PERIOD_D1, 0, 6, d1);
   if(copiedD1 >= 6)
     {
      hasData = true;
      // Tendance D1 : EMA sur 5 closes
      double ema = d1[5].close;
      double alpha = 2.0 / 6.0;
      for(int i = 4; i >= 0; i--)
         ema = alpha * d1[i].close + (1.0 - alpha) * ema;
      string d1Trend = (d1[0].close > ema) ? "HAUSSIER" : "BAISSIER";

      // Range D1 : High-Low moyen
      double avgRange = 0;
      for(int i = 0; i < 5; i++)
         avgRange += d1[i].high - d1[i].low;
      avgRange /= 5.0;

      // Support/Resistance : plus bas et plus haut des 5 derniers D1
      double d1Low = d1[0].low, d1High = d1[0].high;
      for(int i = 1; i < 5; i++)
        {
         if(d1[i].low  < d1Low)
            d1Low  = d1[i].low;
         if(d1[i].high > d1High)
            d1High = d1[i].high;
        }

      result += "D1 (daily): Trend=" + d1Trend
                + " | Last close=" + DoubleToString(d1[0].close, g_SymbolDigits)
                + " | EMA(5)=" + DoubleToString(ema, g_SymbolDigits)
                + " | AvgRange=" + DoubleToString(avgRange, g_SymbolDigits)
                + " | Support=" + DoubleToString(d1Low, g_SymbolDigits)
                + " | Resistance=" + DoubleToString(d1High, g_SymbolDigits) + "\n";
     }

// Donnees W1 (3 dernieres bougies)
   MqlRates w1[];
   ArraySetAsSeries(w1, true);
   int copiedW1 = CopyRates(g_Symbol, PERIOD_W1, 0, 4, w1);
   if(copiedW1 >= 4)
     {
      hasData = true;
      // Tendance W1 : direction des 3 dernieres closes
      string w1Trend = "NEUTRE";
      if(w1[0].close > w1[1].close && w1[1].close > w1[2].close)
         w1Trend = "HAUSSIER";
      else
         if(w1[0].close < w1[1].close && w1[1].close < w1[2].close)
            w1Trend = "BAISSIER";
         else
            if(w1[0].close > w1[2].close)
               w1Trend = "HAUSSIER_HESITANT";
            else
               w1Trend = "BAISSIER_HESITANT";

      // Support/Resistance W1
      double w1Low = w1[0].low, w1High = w1[0].high;
      for(int i = 1; i < 3; i++)
        {
         if(w1[i].low  < w1Low)
            w1Low  = w1[i].low;
         if(w1[i].high > w1High)
            w1High = w1[i].high;
        }

      result += "W1 (weekly): Trend=" + w1Trend
                + " | Last close=" + DoubleToString(w1[0].close, g_SymbolDigits)
                + " | Support=" + DoubleToString(w1Low, g_SymbolDigits)
                + " | Resistance=" + DoubleToString(w1High, g_SymbolDigits) + "\n";
     }

   if(!hasData)
      return "";

   result += "---\n";
   return result;
  }

//+------------------------------------------------------------------+
//| BuildStatsContext — Construire le contexte stats pour le prompt  |
//+------------------------------------------------------------------+
string BuildStatsContext()
  {
   int statsCount = ArraySize(g_Stats);
   if(statsCount == 0)
      return "";

// Cles pertinentes au contexte actuel
   string relevantKeys[];
   ArrayResize(relevantKeys, 7);
   relevantKeys[0] = "REGIME:"   + g_HMMRegime;
   relevantKeys[1] = "SESSION:"  + g_CurrentSession;
   relevantKeys[2] = "STOCH:"    + GetStochZone();
   relevantKeys[3] = "SIGNAL:BUY";
   relevantKeys[4] = "SIGNAL:SELL";
   relevantKeys[5] = "REGIME+STOCH:" + g_HMMRegime + "+" + GetStochZone();
   relevantKeys[6] = "REGIME+SESSION:" + g_HMMRegime + "+" + g_CurrentSession;

   string context = "";
   int totalAll = 0;
   int winsAll  = 0;
   double pnlAll = 0;
   bool hasRelevant = false;

   for(int r = 0; r < ArraySize(relevantKeys); r++)
     {
      for(int s = 0; s < statsCount; s++)
        {
         if(g_Stats[s].key == relevantKeys[r] && g_Stats[s].totalTrades >= 10)
           {
            context += "[" + g_Stats[s].key + "] WinRate: "
                       + DoubleToString(g_Stats[s].winRate, 1) + "% | AvgPnL: "
                       + DoubleToString(g_Stats[s].avgPnlPips, 1) + " pips | N="
                       + IntegerToString(g_Stats[s].totalTrades) + " trades\n";
            hasRelevant = true;
            break;
           }
        }
     }

// Calculer le resume global
   for(int s = 0; s < statsCount; s++)
     {
      if(StringFind(g_Stats[s].key, "SIGNAL:") == 0)
        {
         totalAll += g_Stats[s].totalTrades;
         winsAll  += g_Stats[s].wins;
         pnlAll   += g_Stats[s].avgPnlPips * g_Stats[s].totalTrades;
        }
     }

   if(!hasRelevant && totalAll < 10)
      return "";

   string result = "--- Performance history ---\n"
                   "Current conditions: REGIME:" + g_HMMRegime
                   + " | STOCH:" + GetStochZone()
                   + " | SESSION:" + g_CurrentSession + "\n"
                   + context;

   if(totalAll >= 10)
     {
      double overallWR  = winsAll * 100.0 / totalAll;
      double overallPnl = pnlAll / totalAll;
      result += "Overall: WinRate: " + DoubleToString(overallWR, 1)
                + "% | AvgPnL: " + DoubleToString(overallPnl, 1)
                + " pips | N=" + IntegerToString(totalAll) + " trades\n";
     }

   result += "---\n";
   return result;
  }

//+------------------------------------------------------------------+
//| Lire la valeur ATR courante                                      |
//+------------------------------------------------------------------+
double GetATRValue()
  {
   if(g_ATRHandle == INVALID_HANDLE)
      return 0;

   double atr[];
   if(CopyBuffer(g_ATRHandle, 0, 0, 1, atr) <= 0)
      return 0;
   return atr[0];
  }

//+------------------------------------------------------------------+
//| GenerateTechnicalSignal — Fallback si API indisponible          |
//| Base sur HMM + Stochastique + tendance D1                        |
//+------------------------------------------------------------------+
string GenerateTechnicalSignal()
  {
// Verifier le regime HMM
   if(g_HMMRegime == "RANGE" || g_HMMRegime == "VOLATILE" || g_HMMRegime == "UNKNOWN")
      return "WAIT";

// Lire la tendance D1
   MqlRates d1[];
   ArraySetAsSeries(d1, true);
   int copiedD1 = CopyRates(g_Symbol, PERIOD_D1, 0, 6, d1);
   if(copiedD1 < 6)
      return "WAIT";

// EMA D1 (5 periodes)
   double ema = d1[5].close;
   double alpha = 2.0 / 6.0;
   for(int i = 4; i >= 0; i--)
      ema = alpha * d1[i].close + (1.0 - alpha) * ema;

   bool d1Bullish = (d1[0].close > ema);
   bool d1Bearish = (d1[0].close < ema);

// Signal base sur la convergence HMM + D1 + Stoch
   string stochZone = GetStochZone();

   if(g_HMMRegime == "TREND_UP" && d1Bullish)
     {
      // Attendre que le stoch ne soit pas en surachat extreme
      if(stochZone != "Surachat" || g_LastStochK < 85)
         return "BUY";
     }
   else if(g_HMMRegime == "TREND_DOWN" && d1Bearish)
     {
      // Attendre que le stoch ne soit pas en survente extreme
      if(stochZone != "Survente" || g_LastStochK > 15)
         return "SELL";
     }

   return "WAIT";
  }

//+------------------------------------------------------------------+
//| EstimateTechnicalConfidence — Estimer la confiance du fallback  |
//+------------------------------------------------------------------+
int EstimateTechnicalConfidence()
  {
   int conf = 50; // Base

// Bonus si HMM est confiant
   if(g_HMMProbability > 0.7)
      conf += 15;
   else if(g_HMMProbability > 0.6)
      conf += 10;

// Bonus si stoch en zone favorable
   string stochZone = GetStochZone();
   if(g_HMMRegime == "TREND_UP" && stochZone == "Survente")
      conf += 10;
   else if(g_HMMRegime == "TREND_DOWN" && stochZone == "Surachat")
      conf += 10;

// Malus si stoch contre-tendance
   if(g_HMMRegime == "TREND_UP" && stochZone == "Surachat")
      conf -= 10;
   else if(g_HMMRegime == "TREND_DOWN" && stochZone == "Survente")
      conf -= 10;

   return MathMax(30, MathMin(conf, 75)); // Limiter entre 30-75 (prudent sans Claude)
  }

//+------------------------------------------------------------------+
//| LogPromptResponse — Logger les prompts et reponses Claude       |
//+------------------------------------------------------------------+
void LogPromptResponse(string prompt, string response, string signal, int confidence)
  {
   string file = "ClaudeEA_PromptLog_" + g_Symbol + ".csv";
   int h = FileOpen(file, FILE_READ | FILE_WRITE | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      // Creer le fichier avec en-tete
      h = FileOpen(file, FILE_WRITE | FILE_ANSI);
      if(h != INVALID_HANDLE)
        {
         FileWriteString(h, "Timestamp,Regime,Session,Signal,Confidence,PromptLen,Response\n");
        }
      else
         return;
     }

   FileSeek(h, 0, SEEK_END);
   
   // Echapper les guillemets dans la reponse
   string escapedResponse = response;
   StringReplace(escapedResponse, "\"", "\"\"");
   StringReplace(escapedResponse, "\n", " ");
   StringReplace(escapedResponse, "\r", "");
   
   string line = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES) + ","
               + g_HMMRegime + ","
               + g_CurrentSession + ","
               + signal + ","
               + IntegerToString(confidence) + ","
               + IntegerToString(StringLen(prompt)) + ","
               + "\"" + escapedResponse + "\"\n";
   FileWriteString(h, line);
   FileClose(h);
  }

//+------------------------------------------------------------------+
//| Jour de la semaine en GMT (1=Lun..7=Dim)                         |
//+------------------------------------------------------------------+
int DayOfWeekGMT()
  {
   datetime gmt = TimeGMT();
   if(gmt == 0)
      gmt = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(gmt, dt);
   return dt.day_of_week; // 0=Dim, 1=Lun..6=Sam
  }

//+------------------------------------------------------------------+
//| Detection de la session de trading active (heures UTC)           |
//+------------------------------------------------------------------+
string GetCurrentSession()
  {
   datetime gmt = TimeGMT();
   if(gmt == 0)
      gmt = TimeCurrent();

   MqlDateTime dt;
   TimeToStruct(gmt, dt);
   double h = dt.hour + dt.min / 60.0 + GMTOffset;
// Normaliser h dans [0, 24) pour eviter les valeurs negatives ou > 24
   h = h - MathFloor(h / 24.0) * 24.0;

   bool asia   = (h >= 0.0  && h < 9.0);
   bool london = (h >= 7.0  && h < 16.0);
   bool ny     = (h >= 13.5 && h < 22.5);

   if(london && ny)
      return "London + NY (overlap)";
   if(london)
      return "London";
   if(ny)
      return "New York";
   if(asia)
      return "Asia";

   return "Ferme";
  }

//+------------------------------------------------------------------+
//| News a haut impact depuis le calendrier economique MT5           |
//| Journee en cours uniquement, avec Previous/Forecast/Actual       |
//+------------------------------------------------------------------+
void RefreshHighImpactNews()
  {
   ArrayResize(g_NewsEvents, 0);

   datetime now = TimeGMT();
   if(now == 0)
      now = TimeCurrent();

// Calculer debut et fin de la journee en cours (00:00 - 23:59)
   MqlDateTime dtNow;
   TimeToStruct(now, dtNow);
   dtNow.hour = 0;
   dtNow.min  = 0;
   dtNow.sec  = 0;
   datetime dayStart = StructToTime(dtNow);
   datetime dayEnd   = dayStart + 24 * 3600 - 1;

   MqlCalendarValue values[];
   int count = CalendarValueHistory(values, dayStart, dayEnd);

   if(count < 0)
      return;  // Calendrier indisponible

   int found = 0;
   for(int i = 0; i < count && found < NEWS_LINES; i++)
     {
      MqlCalendarEvent event;
      if(!CalendarEventById(values[i].event_id, event))
         continue;
      if(event.importance != CALENDAR_IMPORTANCE_HIGH)
         continue;

      MqlCalendarCountry country;
      CalendarCountryById(event.country_id, country);

      // Ajouter l'evenement
      ArrayResize(g_NewsEvents, found + 1);
      g_NewsEvents[found].eventTime  = values[i].time;
      g_NewsEvents[found].currency   = country.currency;
      g_NewsEvents[found].multiplier = (int)event.multiplier;

      // Nom tronque si trop long
      string name = event.name;
      if(StringLen(name) > 20)
         name = StringSubstr(name, 0, 17) + "...";
      g_NewsEvents[found].eventName = name;

      // Valeurs Previous / Forecast / Actual
      // Les valeurs sont stockees * event.multiplier dans l'API
      double divisor = (event.multiplier != 0) ? (double)event.multiplier : 1.0;

      if(values[i].prev_value != LONG_MIN)
         g_NewsEvents[found].previous = values[i].prev_value / divisor;
      else
         g_NewsEvents[found].previous = EMPTY_VALUE;

      if(values[i].forecast_value != LONG_MIN)
         g_NewsEvents[found].forecast = values[i].forecast_value / divisor;
      else
         g_NewsEvents[found].forecast = EMPTY_VALUE;

      if(values[i].actual_value != LONG_MIN)
        {
         g_NewsEvents[found].actual = values[i].actual_value / divisor;
         g_NewsEvents[found].hasActual = true;
        }
      else
        {
         g_NewsEvents[found].actual = EMPTY_VALUE;
         g_NewsEvents[found].hasActual = false;
        }

      found++;
     }
  }

//+------------------------------------------------------------------+
//| Formater une valeur economique pour affichage                    |
//+------------------------------------------------------------------+
string FormatEcoValue(double value, int precision = 1)
  {
   if(value == EMPTY_VALUE)
      return "-";
   return DoubleToString(value, precision);
  }

//+------------------------------------------------------------------+
//| Decouper un texte long en plusieurs lignes                       |
//+------------------------------------------------------------------+
void WrapText(string text, string &lines[], int maxChars, int maxLines)
  {
   ArrayResize(lines, 0);
   if(StringLen(text) == 0)
      return;

   int start = 0;
   int len   = StringLen(text);
   int cnt   = 0;

   while(start < len && cnt < maxLines)
     {
      int remaining = len - start;
      if(remaining <= maxChars)
        {
         ArrayResize(lines, cnt + 1);
         lines[cnt] = StringSubstr(text, start);
         return;
        }

      int end = start + maxChars;
      int lastSpace = -1;
      for(int i = end; i > start; i--)
        {
         if(StringGetCharacter(text, i) == ' ')
           {
            lastSpace = i;
            break;
           }
        }
      if(lastSpace <= start)
         lastSpace = end;

      string segment = StringSubstr(text, start, lastSpace - start);

      if(cnt == maxLines - 1 && lastSpace < len)
        {
         if(StringLen(segment) > maxChars - 3)
            segment = StringSubstr(segment, 0, maxChars - 3);
         segment += "...";
        }

      ArrayResize(lines, cnt + 1);
      lines[cnt] = segment;
      cnt++;

      start = lastSpace;
      if(start < len && StringGetCharacter(text, start) == ' ')
         start++;
     }
  }

//+------------------------------------------------------------------+
//| Mettre a jour les labels de news sur le panneau                  |
//| Format: HH:MM CCY Event [countdown] P:x F:y A:z                  |
//+------------------------------------------------------------------+
void UpdateNewsLabels()
  {
   datetime now = TimeGMT();
   if(now == 0)
      now = TimeCurrent();

   int newsCount = ArraySize(g_NewsEvents);

   for(int i = 0; i < NEWS_LINES; i++)
     {
      string lblTime   = PANEL_PREFIX + "NewsTime" + IntegerToString(i);
      string lblName   = PANEL_PREFIX + "NewsName" + IntegerToString(i);
      string lblValues = PANEL_PREFIX + "NewsVals" + IntegerToString(i);
      string lblOld    = PANEL_PREFIX + "News" + IntegerToString(i);

      // Effacer ancien label s'il existe
      ObjectDelete(0, lblOld);

      if(i >= newsCount)
        {
         // Pas de news, effacer les labels
         SetLabelText(lblTime, "");
         SetLabelText(lblName, "");
         SetLabelText(lblValues, "");
         continue;
        }

      // Construire la ligne de news
      NewsEvent nw = g_NewsEvents[i];

      // Heure + devise
      string timeStr = TimeToString(nw.eventTime, TIME_MINUTES);
      string timeLine = timeStr + " " + nw.currency;

      // Decompte si < 15 min avant l'annonce et pas encore passee
      int secRemaining = (int)(nw.eventTime - now);
      if(secRemaining > 0 && secRemaining <= 15 * 60)
        {
         int minLeft = secRemaining / 60;
         int secLeft = secRemaining % 60;
         timeLine += " [" + IntegerToString(minLeft) + ":" +
                     (secLeft < 10 ? "0" : "") + IntegerToString(secLeft) + "]";
        }
      else if(secRemaining <= 0 && secRemaining > -60)
        {
         timeLine += " [NOW!]";
        }
      else if(secRemaining <= -60 && nw.hasActual)
        {
         timeLine += " [OK]";
        }

      SetLabelText(lblTime, timeLine);

      // Nom de l'evenement
      SetLabelText(lblName, nw.eventName);

      // Valeurs: P:prev F:fore A:actual
      string valLine = "P:" + FormatEcoValue(nw.previous) +
                       " F:" + FormatEcoValue(nw.forecast);

      if(nw.hasActual)
        {
         valLine += " A:" + FormatEcoValue(nw.actual);
         // Colorer selon resultat vs forecast
         if(nw.forecast != EMPTY_VALUE)
           {
            if(nw.actual > nw.forecast)
               SetLabelColor(lblValues, clrLime);
            else if(nw.actual < nw.forecast)
               SetLabelColor(lblValues, clrOrangeRed);
            else
               SetLabelColor(lblValues, clrGold);
           }
        }
      else
        {
         valLine += " A:--";
         SetLabelColor(lblValues, C'160,160,180');
        }

      SetLabelText(lblValues, valLine);

      // Couleur du temps selon imminence
      if(secRemaining > 0 && secRemaining <= 5 * 60)
         SetLabelColor(lblTime, clrOrangeRed);       // < 5 min = rouge
      else if(secRemaining > 0 && secRemaining <= 15 * 60)
         SetLabelColor(lblTime, clrGold);            // < 15 min = jaune
      else if(secRemaining <= 0 && secRemaining > -300)
         SetLabelColor(lblTime, clrRed);             // En cours = rouge vif
      else
         SetLabelColor(lblTime, C'225,225,235');     // Normal = blanc
     }

   // Si aucune news aujourd'hui
   if(newsCount == 0)
     {
      SetLabelText(PANEL_PREFIX + "NewsTime0", "Aucune news haut impact auj.");
      SetLabelColor(PANEL_PREFIX + "NewsTime0", C'120,120,140');
     }
  }

//+------------------------------------------------------------------+
//|  PANNEAU GRAPHIQUE — Création                                    |
//+------------------------------------------------------------------+
void CreatePanel()
  {
// Palette
   color bgMain      = C'12,12,24';
   color bgTitle     = C'35,25,65';
   color border      = C'50,50,80';
   color textWhite   = C'225,225,235';
   color textSilver  = C'160,160,180';
   color textDim     = C'95,95,115';
   color sepColor    = C'40,40,65';
   color accentBlue  = C'100,160,255';
   color newsHdr     = C'255,120,120';
   color reasonClr   = C'175,170,200';

   int W  = PanelWidth;
   int x  = PanelX + 12;
   int y  = PanelY;
   int lh = 18;

// Hauteur totale (+40 pour Stoch et HMM)
   int totalH = 28 + lh*3 + 12 + 26 + lh + 16 + lh + 12
                + lh + lh*3 + 12 + lh + lh*NEWS_LINES + 12 + lh*3 + 10
                + 40;

// Fond principal
   CreateRectLabel(PANEL_PREFIX + "Bg", PanelX, PanelY, W, totalH,
                   bgMain, border);

// Barre de titre
   CreateRectLabel(PANEL_PREFIX + "TitleBg", PanelX, PanelY, W, 28,
                   bgTitle, bgTitle);

   y += 6;
   CreateLabel(PANEL_PREFIX + "Title", x, y, "CLAUDE AI EA v5.00", 11, textWhite, true);
   y += 28;

// Symbole + TF
   CreateLabel(PANEL_PREFIX + "Symbol", x, y, "---", PanelFontSize, textSilver);
   y += lh;

// Session
   CreateLabel(PANEL_PREFIX + "Session", x, y, "Session : ---", PanelFontSize, accentBlue);
   y += lh;

// ATR + SL mode
   CreateLabel(PANEL_PREFIX + "ATRInfo", x, y, "ATR : --- | SL : ---", PanelFontSize, textDim);
   y += lh;

// Sep 1
   CreateLabel(PANEL_PREFIX + "Sep1", x, y,
               "────────────────────────────────────────", PanelFontSize - 2, sepColor);
   y += 12;

// Signal
   CreateLabel(PANEL_PREFIX + "Signal", x, y, "EN ATTENTE", PanelFontSize + 3, textDim, true);
   y += 26;

// Confiance texte
   CreateLabel(PANEL_PREFIX + "Conf", x, y, "Confiance : ---", PanelFontSize, textSilver);
   y += lh;

// Barre de confiance (fond + remplissage)
   int barW = W - 28;
   CreateRectLabel(PANEL_PREFIX + "ConfBarBg", x, y + 2, barW, 8,
                   C'30,30,48', C'40,40,60');
   CreateRectLabel(PANEL_PREFIX + "ConfBarFill", x, y + 2, 1, 8,
                   textDim, textDim);
   y += 16;

// SL / TP
   CreateLabel(PANEL_PREFIX + "SLTP", x, y, "SL : ---   TP : ---", PanelFontSize, textSilver);
   y += lh;

// Stochastique
   CreateLabel(PANEL_PREFIX + "Stoch", x, y, "Stoch %K: ---  %D: ---  [---]", PanelFontSize, textDim);
   y += lh;

// Regime HMM
   CreateLabel(PANEL_PREFIX + "HMMRegime", x, y, "Regime: ---  (---)", PanelFontSize, textDim);
   y += lh;

// Sep 2
   CreateLabel(PANEL_PREFIX + "Sep2", x, y,
               "────────────────────────────────────────", PanelFontSize - 2, sepColor);
   y += 12;

// Raison (header + 3 lignes)
   CreateLabel(PANEL_PREFIX + "ReasonHdr", x, y, "ANALYSE", PanelFontSize, C'150,140,200', true);
   y += lh;
   for(int i = 1; i <= 3; i++)
     {
      CreateLabel(PANEL_PREFIX + "Reason" + IntegerToString(i), x, y, "",
                  PanelFontSize - 1, reasonClr);
      y += lh;
     }

// Sep 3
   CreateLabel(PANEL_PREFIX + "Sep3", x, y,
               "────────────────────────────────────────", PanelFontSize - 2, sepColor);
   y += 12;

// News (header + lignes avec 3 colonnes par news)
   CreateLabel(PANEL_PREFIX + "NewsHdr", x, y, "NEWS HAUT IMPACT (aujourd'hui)",
               PanelFontSize, newsHdr, true);
   y += lh;
   for(int j = 0; j < NEWS_LINES; j++)
     {
      // Colonne 1: Heure + devise + countdown (largeur ~100)
      CreateLabel(PANEL_PREFIX + "NewsTime" + IntegerToString(j), x, y, "",
                  PanelFontSize - 1, textWhite);
      // Colonne 2: Nom de l'evenement (largeur ~110)
      CreateLabel(PANEL_PREFIX + "NewsName" + IntegerToString(j), x + 95, y, "",
                  PanelFontSize - 1, textSilver);
      // Colonne 3: P/F/A valeurs (largeur ~130)
      CreateLabel(PANEL_PREFIX + "NewsVals" + IntegerToString(j), x + 200, y, "",
                  PanelFontSize - 1, textDim);
      y += lh;
     }

// Sep 4
   CreateLabel(PANEL_PREFIX + "Sep4", x, y,
               "────────────────────────────────────────", PanelFontSize - 2, sepColor);
   y += 12;

// Stats
   CreateLabel(PANEL_PREFIX + "Time", x, y, "Prochaine dans --- min",
               PanelFontSize - 1, textDim);
   y += lh;
   CreateLabel(PANEL_PREFIX + "Count", x, y, "Analyses : 0",
               PanelFontSize - 1, textDim);
   y += lh;
   CreateLabel(PANEL_PREFIX + "Trades", x, y, "Trades : 0/" + IntegerToString(MaxTradesPerDay),
               PanelFontSize - 1, textDim);

// Infos statiques
   SetLabelText(PANEL_PREFIX + "Symbol", g_Symbol + "  |  " + EnumToString(Timeframe));
   g_CurrentSession = GetCurrentSession();
   SetLabelText(PANEL_PREFIX + "Session", "Session : " + g_CurrentSession);

// ATR initial
   string slM = "Fixe";
   if(SL_Mode == SL_MODE_ATR)
      slM = "ATR x" + DoubleToString(ATR_SL_Multi,1);
   else
      if(SL_Mode == SL_MODE_CLAUDE)
         slM = "Claude";
   double initATR = GetATRValue();
   SetLabelText(PANEL_PREFIX + "ATRInfo",
                "ATR: " + DoubleToString(initATR, g_SymbolDigits) + "  |  SL: " + slM);

// Charger les news
   RefreshHighImpactNews();
   UpdateNewsLabels();

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//|  PANNEAU GRAPHIQUE — Mise à jour                                 |
//+------------------------------------------------------------------+
void UpdatePanel(string signal, int confidence, double sl, double tp, string reason)
  {
// Signal avec couleur
   color sigColor = C'95,95,115';
   string sigText = "";

   if(signal == "BUY")
     {
      sigColor = C'0,220,110';
      sigText = "▲  BUY";
     }
   else
      if(signal == "SELL")
        {
         sigColor = C'255,75,75';
         sigText = "▼  SELL";
        }
      else
        {
         sigColor = C'255,193,70';
         sigText = "◆  WAIT";
        }

   SetLabelText(PANEL_PREFIX + "Signal", sigText);
   SetLabelColor(PANEL_PREFIX + "Signal", sigColor);

// Confiance : texte + barre visuelle
   color confColor = C'255,75,75';
   if(confidence >= 70)
      confColor = C'0,220,110';
   else
      if(confidence >= 50)
         confColor = C'255,193,70';

   SetLabelText(PANEL_PREFIX + "Conf", "Confiance : " + IntegerToString(confidence) + "%");
   SetLabelColor(PANEL_PREFIX + "Conf", confColor);

// Barre visuelle de confiance
   int barMaxW = PanelWidth - 28;
   int fillW = (int)(barMaxW * confidence / 100.0);
   if(fillW < 1)
      fillW = 1;
   ObjectSetInteger(0, PANEL_PREFIX + "ConfBarFill", OBJPROP_XSIZE, fillW);
   ObjectSetInteger(0, PANEL_PREFIX + "ConfBarFill", OBJPROP_BGCOLOR, confColor);
   ObjectSetInteger(0, PANEL_PREFIX + "ConfBarFill", OBJPROP_BORDER_COLOR, confColor);

// SL / TP
   string slStr = (sl > 0) ? DoubleToString(sl, g_SymbolDigits) : "defaut";
   string tpStr = (tp > 0) ? DoubleToString(tp, g_SymbolDigits) : "defaut";
   SetLabelText(PANEL_PREFIX + "SLTP", "SL : " + slStr + "   TP : " + tpStr);

// Stochastique
   color stochClr = C'95,95,115';
   string stZone = GetStochZone();
   if(stZone == "Survente")
      stochClr = C'0,220,110';
   if(stZone == "Surachat")
      stochClr = C'255,75,75';
   SetLabelText(PANEL_PREFIX + "Stoch",
                "Stoch %K: " + DoubleToString(g_LastStochK, 1) +
                "  %D: " + DoubleToString(g_LastStochD, 1) +
                "  [" + stZone + "]");
   SetLabelColor(PANEL_PREFIX + "Stoch", stochClr);

// Regime HMM
   color hmmClr = C'95,95,115';
   if(g_HMMRegime == "TREND_UP")
      hmmClr = C'0,200,100';
   else
      if(g_HMMRegime == "TREND_DOWN")
         hmmClr = C'255,80,80';
      else
         if(g_HMMRegime == "RANGE")
            hmmClr = C'255,200,50';
         else
            if(g_HMMRegime == "VOLATILE")
               hmmClr = C'255,140,0';
   SetLabelText(PANEL_PREFIX + "HMMRegime",
                "Regime: " + g_HMMRegime +
                "  (" + DoubleToString(g_HMMProbability * 100, 1) + "%)");
   SetLabelColor(PANEL_PREFIX + "HMMRegime", hmmClr);

// Raison : word-wrap sur 3 lignes
   string reasonLines[];
   WrapText(reason, reasonLines, REASON_MAXCHARS, 3);
   for(int i = 1; i <= 3; i++)
     {
      string lbl = PANEL_PREFIX + "Reason" + IntegerToString(i);
      if(i - 1 < ArraySize(reasonLines))
         SetLabelText(lbl, reasonLines[i - 1]);
      else
         SetLabelText(lbl, "");
     }

// Session
   g_CurrentSession = GetCurrentSession();
   SetLabelText(PANEL_PREFIX + "Session", "Session : " + g_CurrentSession);

// ATR + SL mode
   string slModeStr = "Fixe";
   if(SL_Mode == SL_MODE_ATR)
      slModeStr = "ATR x" + DoubleToString(ATR_SL_Multi,1);
   else
      if(SL_Mode == SL_MODE_CLAUDE)
         slModeStr = "Claude";
   SetLabelText(PANEL_PREFIX + "ATRInfo",
                "ATR: " + DoubleToString(g_LastATR, g_SymbolDigits) + "  |  SL: " + slModeStr);

// News
   RefreshHighImpactNews();
   UpdateNewsLabels();

// Stats
   SetLabelText(PANEL_PREFIX + "Time",  "Derniere : " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES));
   SetLabelText(PANEL_PREFIX + "Count", "Analyses : " + IntegerToString(g_AnalysisCount));
   SetLabelText(PANEL_PREFIX + "Trades", "Trades : " + IntegerToString(g_DailyTradeCount) + "/" + IntegerToString(MaxTradesPerDay));

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//|  PANNEAU GRAPHIQUE — Suppression                                 |
//+------------------------------------------------------------------+
void DeletePanel()
  {
   int total = ObjectsTotal(0);
   for(int i = total - 1; i >= 0; i--)
     {
      string name = ObjectName(0, i);
      if(StringFind(name, PANEL_PREFIX) == 0)
         ObjectDelete(0, name);
     }
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//|  Helpers — Créer un rectangle label (fond/bordure)               |
//+------------------------------------------------------------------+
void CreateRectLabel(string name, int x, int y, int w, int h,
                     color bgClr, color borderClr)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgClr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, borderClr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

//+------------------------------------------------------------------+
//|  Helpers — Créer un label texte                                  |
//+------------------------------------------------------------------+
void CreateLabel(string name, int x, int y, string text,
                 int fontSize, color clr, bool bold = false)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, bold ? "Arial Bold" : "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

//+------------------------------------------------------------------+
//|  Helpers — Modifier le texte d'un label                          |
//+------------------------------------------------------------------+
void SetLabelText(string name, string text)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectSetString(0, name, OBJPROP_TEXT, text);
  }

//+------------------------------------------------------------------+
//|  Helpers — Modifier la couleur d'un label                        |
//+------------------------------------------------------------------+
void SetLabelColor(string name, color clr)
  {
   if(ObjectFind(0, name) >= 0)
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }
//+------------------------------------------------------------------+
