//+------------------------------------------------------------------+
//|                                    MarkovSessionXAU_Signal.mq5   |
//|                                   Copyright 2026, DylaneTrader   |
//|                   https://forge.mql5.io/41810428/claude_botMT5   |
//+------------------------------------------------------------------+
//| Indicateur de MarkovSessionXAU : mêmes setups que l'EA, sans     |
//| aucun ordre. Pour les comptes où les EA sont interdits (prop     |
//| firms) : le trader place lui-même les ordres affichés.           |
//|                                                                  |
//| La détection est celle de l'EA, à l'identique : ce fichier       |
//| inclut le source de l'EA avec MSX_INDICATOR, qui en retire tout   |
//| le code de trading (ordres, positions, journal, panneau de l'EA). |
//|                                                                  |
//| Tableau de bord : contexte (session, biais H4 / H1, structure,   |
//| fenêtre d'entrée), recommandation (ordre limite, SL, lot pour le |
//| risque choisi, validité, confluences), suivi du setup comme le   |
//| ferait l'EA (exécution, stop, fermeture de fin de journée) et    |
//| état du compte face aux limites de la prop firm. Alertes.        |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, DylaneTrader"
#property link        "https://forge.mql5.io/41810428/claude_botMT5"
#property version     "1.40"
#property description "Setups SMC/ICT de MarkovSessionXAU sur l'or, affichés sans passer d'ordre (tableau de bord et alertes)."
#property description "Pas de TP : sortie au SL ou à la fermeture de fin de journée, comme l'EA."
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0
#property tester_everytick_calculate   // testeur : calcul à chaque tick, comme sur un graphique (banc d'essai)

#define MSX_INDICATOR
#include "..\Experts\MarkovSessionXAU.mq5"

// États du setup suivi par l'indicateur (mêmes transitions que l'ordre limite de l'EA)
#define SIG_NONE     0   // aucun setup en cours
#define SIG_PENDING  1   // ordre limite à placer / en attente
#define SIG_OPEN     2   // prix d'entrée atteint : position en cours
#define SIG_DONE     3   // setup terminé (stop, fin de journée, expiré, annulé)

//+------------------------------------------------------------------+
//| 11. INDICATEUR                                                    |
//+------------------------------------------------------------------+
input group "=== 11. Indicateur : tableau de bord et alertes ==="
input double InpPropInitialBalance = 0.0;    // Solde initial du compte prop (0 = solde au lancement)
input double InpPropDailyLossPct   = 5.0;    // Perte max journalière de la prop firm (% du solde initial)
input double InpPropMaxLossPct     = 10.0;   // Perte max totale de la prop firm (% du solde initial)
input bool   InpAlertPopup         = true;   // Alerte (fenêtre MT5) à chaque étape du setup
input bool   InpAlertPush          = false;  // Notification sur le téléphone (MetaQuotes ID configuré dans MT5)
input bool   InpAlertSound         = true;   // Son à chaque étape
input int    InpDashX              = 20;     // Position X du tableau de bord
input int    InpDashY              = 30;     // Position Y du tableau de bord

int      g_SigState    = SIG_NONE;
SmcSetup g_Sig;                    // setup suivi
datetime g_SigTime     = 0;        // heure du setup
datetime g_SigExpiry   = 0;        // fin de validité de l'ordre limite
datetime g_SigOpened   = 0;        // heure où le prix d'entrée a été atteint
double   g_SigLot      = 0.0;      // lot suggéré
double   g_SigRiskCash = 0.0;      // perte au SL pour ce lot (devise du compte)
string   g_SigOutcome  = "";       // issue du dernier setup
double   g_PropBase    = 0.0;      // solde initial retenu pour les limites de la prop firm
string   g_DashPrefix  = "MkSig_D_";

//+------------------------------------------------------------------+
//| Initialisation                                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   if(!IsSupportedSymbol(_Symbol))
   {
      Print("Erreur : l'indicateur suit XAUUSD (GOLD), EURUSD et GBPUSD uniquement. Symbole du graphique : ", _Symbol);
      return(INIT_FAILED);
   }
   if(!ValidateInputs())
      return(INIT_PARAMETERS_INCORRECT);
   if(InpStrategy != STRAT_SMC)
   {
      Print("Erreur : l'indicateur affiche les setups SMC uniquement (InpStrategy = SMC)");
      return(INIT_PARAMETERS_INCORRECT);
   }
   g_Prefix    = "MkSig_";            // objets distincts de ceux de l'EA s'ils partagent un graphique
   g_IsGold    = IsGoldSymbol(_Symbol);
   g_MaxSpread = (InpMaxSpreadPoints > 0) ? InpMaxSpreadPoints : (g_IsGold ? 500 : 30);
   g_HandleATR = iATR(_Symbol, InpTfLower, InpATRPeriod);
   if(g_HandleATR == INVALID_HANDLE)
   {
      Print("Erreur création handle ATR : ", GetLastError());
      return(INIT_FAILED);
   }
   ResetMarkov(g_MkL);
   ResetMarkov(g_MkM);
   ResetMarkov(g_MkH);
   ResetSmcState();
   HmmPrepare();
   g_TodayStart = 0;
   UpdateDayTracker();
   g_PeakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_PropBase   = (InpPropInitialBalance > 0.0) ? InpPropInitialBalance : AccountInfoDouble(ACCOUNT_BALANCE);
   LoadDirectives();
   CreateDashboard();
   PrintFormat("%s Signal v%s sur %s : aucun ordre n'est passé, les setups sont seulement affichés", EA_NAME, EA_VERSION, _Symbol);
   if(ServerOffsetHours() != InpServerGMTOffset)
      PrintFormat("Attention : serveur en UTC%+d, réglages horaires pour UTC%+d. Charger le preset MarkovSessionXAU_Signal_UTC%+d",
                  ServerOffsetHours(), InpServerGMTOffset, ServerOffsetHours());
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   if(g_HandleATR != INVALID_HANDLE)
   {
      IndicatorRelease(g_HandleATR);
      g_HandleATR = INVALID_HANDLE;
   }
   ObjectsDeleteAll(0, g_Prefix);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Calcul : à chaque tick, suivi du setup ; à chaque bougie du TF    |
//| signal, même pipeline que l'EA (OnNewBarSmc)                      |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[], const double &open[],
                const double &high[], const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
{
   UpdateDayTracker();
   CheckAccountLimits();
   TrackSignal();

   if(IsNewBar(InpTfLower, g_LastBarTime))
   {
      LoadDirectives();
      // Heures des inputs faites pour un autre décalage serveur : aucun setup plutôt que des setups faux
      bool canTrade = ServerOffsetHours() == InpServerGMTOffset
                      && IsTradingAllowed() && IsSpreadAcceptable() && AccountAllowsEntry() && DailyLimitOk();
      UpdateLtfStructure();
      HmmUpdate();
      UpdateHtfContext();
      UpdateSessionLevels();
      UpdateSessionModel();
      ComputeMarkov(InpTfLower, g_MkL);
      // Comme l'EA : un seul setup à la fois (ordre limite en attente ou position en cours)
      if(canTrade && g_SigState != SIG_PENDING && g_SigState != SIG_OPEN)
         EvaluateSmcSetup();   // appelle PublishSmcSignal si un setup passe tous les filtres
      if(InpDisplayMode != DISPLAY_PANEL_ONLY)
         DrawLevels();
   }
   UpdateDashboard();
   return(rates_total);
}

//+------------------------------------------------------------------+
//| Setup validé par EvaluateSmcSetup (à la place de l'ordre de l'EA) |
//+------------------------------------------------------------------+
void PublishSmcSignal(const SmcSetup &st)
{
   g_Sig        = st;
   g_SigTime    = TimeCurrent();
   g_SigExpiry  = TimeCurrent() + InpPendingBars * PeriodSeconds(InpTfLower);
   g_SigOpened  = 0;
   g_SigOutcome = "";
   const double dist = MathAbs(st.entry - st.sl);
   g_SigLot      = CalculateLotSize(dist);
   g_SigRiskCash = LossAtStop(dist, g_SigLot);
   g_SigState    = (st.entryType == "MARCHE") ? SIG_OPEN : SIG_PENDING;
   if(g_SigState == SIG_OPEN)
   {
      g_SigOpened = TimeCurrent();
      g_TradesToday++;
   }
   DrawSignalLines();

   string side = (st.dir > 0) ? "BUY" : "SELL";
   string what = (g_SigState == SIG_OPEN) ? side + " au marché" : side + " LIMIT " + DoubleToString(st.entry, _Digits);
   Notify(StringFormat("%s %s, SL %s, lot %.2f (%s), valable jusqu'à %s, %d/7 confluences",
                       _Symbol, what, DoubleToString(st.sl, _Digits), g_SigLot,
                       g_SigLot > 0.0 ? StringFormat("risque %.0f", g_SigRiskCash) : "lot minimum trop risqué",
                       TimeToString(g_SigExpiry, TIME_MINUTES), st.score));
}

//! Suit le setup comme l'EA suit son ordre limite puis sa position : prix d'entrée atteint, expiration,
//! sortie de la plage horaire, stop, fermeture de fin de journée
void TrackSignal()
{
   if(g_SigState != SIG_PENDING && g_SigState != SIG_OPEN)
      return;
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const datetime now = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   const int  nowMin  = dt.hour * 60 + dt.min;
   const bool dayOver = InpEnableForceClose && nowMin >= DayCloseMinutes(dt);

   if(g_SigState == SIG_PENDING)
   {
      string why = "";
      if((g_Sig.dir > 0 && ask <= g_Sig.entry) || (g_Sig.dir < 0 && bid >= g_Sig.entry))
      {
         g_SigState  = SIG_OPEN;
         g_SigOpened = now;
         g_TradesToday++;
         Notify(StringFormat("%s : prix d'entrée %s atteint, position %s en cours. SL %s, pas de TP, fermeture avant %s",
                             _Symbol, DoubleToString(g_Sig.entry, _Digits), (g_Sig.dir > 0) ? "BUY" : "SELL",
                             DoubleToString(g_Sig.sl, _Digits), CloseTimeText(dt)));
         return;
      }
      if(dayOver)
         why = "fin de journée";
      else if(now >= g_SigExpiry)
         why = "expiré (non exécuté)";
      else if(!IsTradingAllowed())
         why = "hors plage d'entrée";
      if(why != "")
         EndSignal("Annuler l'ordre limite : " + why);
      return;
   }

   // Position en cours
   if((g_Sig.dir > 0 && bid <= g_Sig.sl) || (g_Sig.dir < 0 && ask >= g_Sig.sl))
      EndSignal("Stop loss atteint (−1 R)");
   else if(InpEnableForceClose && (dayOver || g_SigOpened < g_TodayStart))
      EndSignal("Fermer la position maintenant (fin de journée)");
}

void EndSignal(const string outcome)
{
   g_SigState   = SIG_DONE;
   g_SigOutcome = TimeToString(TimeCurrent(), TIME_MINUTES) + " " + outcome;
   ObjectsDeleteAll(0, g_Prefix + "Sig");
   Notify(_Symbol + " : " + outcome);
}

//+------------------------------------------------------------------+
//| Compte : limites de l'EA et de la prop firm                       |
//+------------------------------------------------------------------+

//! Coupe-circuits de l'EA (DD du jour et DD global), mesurés sur le compte réel
void CheckAccountLimits()
{
   if(!InpEnableDDLimit)
      return;
   const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(!g_DailyBlocked && g_BalanceTodayStart > 0.0
      && (g_BalanceTodayStart - equity) / g_BalanceTodayStart * 100.0 >= InpMaxDailyDDPercent)
   {
      g_DailyBlocked = true;
      Notify(StringFormat("%s : DD du jour >= %.1f %%, plus de setup aujourd'hui", _Symbol, InpMaxDailyDDPercent));
   }
   if(!g_GlobalBlocked && InpMaxGlobalDDPercent > 0.0 && g_PeakEquity > 0.0
      && (g_PeakEquity - equity) / g_PeakEquity * 100.0 >= InpMaxGlobalDDPercent)
   {
      g_GlobalBlocked = true;
      Notify(StringFormat("%s : DD global >= %.1f %%, plus de setup jusqu'au redémarrage", _Symbol, InpMaxGlobalDDPercent));
   }
}

bool AccountAllowsEntry()
{
   if(g_DailyBlocked || g_GlobalBlocked)
      return(false);
   if(InpEnableProfitTarget && g_BalanceTodayStart > 0.0
      && (AccountInfoDouble(ACCOUNT_EQUITY) - g_BalanceTodayStart) / g_BalanceTodayStart * 100.0 >= InpDailyProfitPercent)
      return(false);
   return(true);
}

//! Plafond de trades du jour (inputs et directives), comme IsDailyTradeLimitOk de l'EA
bool DailyLimitOk()
{
   int limit = InpMaxTradesPerDay;
   if(g_DirMaxTrades > 0 && (limit <= 0 || g_DirMaxTrades < limit))
      limit = g_DirMaxTrades;
   return(limit <= 0 || g_TradesToday < limit);
}

//! Perte au stop pour un lot donné (devise du compte)
double LossAtStop(const double dist, const double lot)
{
   const double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   const double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickValue <= 0.0 || tickSize <= 0.0)
      return(0.0);
   return(dist * tickValue / tickSize * lot);
}

//+------------------------------------------------------------------+
//| Textes                                                            |
//+------------------------------------------------------------------+
//! Décalage de l'heure serveur par rapport à UTC (heures entières), d'après l'horloge du serveur et du PC
int ServerOffsetHours()
{
   if(MQLInfoInteger(MQL_TESTER))
      return(InpServerGMTOffset);   // testeur : l'heure GMT y est simulée, le décalage ne peut pas être mesuré
   return((int)MathRound((double)(TimeTradeServer() - TimeGMT()) / 3600.0));
}

string CloseTimeText(const MqlDateTime &dt)
{
   const int m = DayCloseMinutes(dt);
   return(StringFormat("%02d:%02d", m / 60, m % 60));
}

//! Pourquoi aucune entrée n'est possible maintenant (vide si la fenêtre est ouverte)
string EntryBlockReason()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(dt.day_of_week == 0 || dt.day_of_week == 6)
      return("week-end");
   if(!g_DirTrading)
      return("directive de l'analyste : pas d'entrée");
   if(dt.hour < InpEntryStartHour)
      return(StringFormat("avant %02dh", InpEntryStartHour));
   if(dt.hour >= EntryEndHour(dt))
      return(StringFormat("après %02dh%s", EntryEndHour(dt), HolidayEarlyClose(dt) ? " (férié US)" : ""));
   const int nowMin = dt.hour * 60 + dt.min;
   if(InpEnableForceClose && nowMin >= DayCloseMinutes(dt))
      return("fin de journée");
   if(IsInExcludedWindow(nowMin) || IsInWindowList(g_DirWindows, nowMin))
      return("fenêtre sans entrée");
   if(NearUSDataRelease(TimeCurrent()))
      return("annonce de 8h30 New York");
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > g_MaxSpread)
      return("spread trop élevé");
   if(!AccountAllowsEntry())
      return(g_GlobalBlocked ? "DD global atteint" : (g_DailyBlocked ? "DD du jour atteint" : "objectif du jour atteint"));
   if(!DailyLimitOk())
      return("plafond de trades du jour");
   const int h = UtcHour(TimeCurrent());
   if(h < 3 || h == 15)
      return("hors fenêtre ICT (setups ignorés)");
   return("");
}

//+------------------------------------------------------------------+
//| Tableau de bord                                                   |
//+------------------------------------------------------------------+
#define DASH_ROWS 17
string g_DashLabels[DASH_ROWS] = {"Heure serveur", "Fenêtre d'entrée", "Biais H4 / H1", "Structure M15",
                                  "Dernière cassure", "RECOMMANDATION", "Stop loss", "Lot suggéré",
                                  "Valable jusqu'à", "Confluences", "Sortie", "Suivi", "Dernière issue",
                                  "Compte (perte jour)", "Compte (perte totale)", "Régime HMM", "Analyste"};

void CreateDashboard()
{
   const int width = 520, height = 46 + DASH_ROWS * 19;
   string bg = g_DashPrefix + "Bg";
   ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER,      CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE,   InpDashX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE,   InpDashY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE,       width);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE,       height);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR,     C'24,26,36');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR,       clrDimGray);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN,      true);
   CreateLabel(g_DashPrefix + "Title", EA_NAME + " Signal v" + EA_VERSION + "  ·  aucun ordre automatique",
               InpDashX + 10, InpDashY + 8, clrGold, 10, true);
   for(int k = 0; k < DASH_ROWS; k++)
   {
      int y = InpDashY + 34 + k * 19;
      bool big = (k == 5);
      CreateLabel(g_DashPrefix + "L" + IntegerToString(k), g_DashLabels[k], InpDashX + 10, y,
                  big ? clrGold : clrSilver, 8, big);
      CreateLabel(g_DashPrefix + "V" + IntegerToString(k), "-", InpDashX + 165, y, clrWhiteSmoke, big ? 10 : 8, big);
   }
   ChartRedraw();
}

void SetDash(const int row, const string text, const color clr = clrWhiteSmoke)
{
   string name = g_DashPrefix + "V" + IntegerToString(row);
   ObjectSetString(0,  name, OBJPROP_TEXT,  text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void UpdateDashboard()
{
   static datetime lastSec = 0;
   const datetime now = TimeCurrent();
   if(now == lastSec)
      return;   // une mise à jour par seconde suffit
   lastSec = now;
   MqlDateTime dt;
   TimeToStruct(now, dt);

   // Les heures des inputs sont en heure serveur : elles doivent correspondre au décalage réel du serveur
   const int offset = ServerOffsetHours();
   const bool offsetOk = (offset == InpServerGMTOffset);
   SetDash(0, StringFormat("%s (UTC%+d)  ·  session %s  ·  fermeture %s", TimeToString(now, TIME_MINUTES), offset,
                           SessionName(g_CurSessionType), CloseTimeText(dt)), offsetOk ? clrWhiteSmoke : clrRed);
   string block = offsetOk ? EntryBlockReason()
                           : StringFormat("serveur en UTC%+d, réglages pour UTC%+d : charger le preset UTC%+d",
                                          offset, InpServerGMTOffset, offset);
   SetDash(1, block == "" ? StringFormat("ouverte%s", InKillZone(UtcHour(now)) ? " (Kill Zone)" : "") : "fermée : " + block,
           block == "" ? clrLimeGreen : clrOrange);
   SetDash(2, TrendText(g_BiasH4) + " / " + TrendText(g_BiasH1),
           g_BiasH4 > 0 ? clrLimeGreen : (g_BiasH4 < 0 ? clrTomato : clrWhiteSmoke));
   SetDash(3, TrendText(g_Ltf.trend) + (g_Ltf.awaitConfirm ? "  (CHoCH vu, MSS attendu)" : ""));
   SetDash(4, g_LastSetupText);

   if(g_SigState == SIG_PENDING || g_SigState == SIG_OPEN)
   {
      const bool buy = (g_Sig.dir > 0);
      const color c  = buy ? clrDeepSkyBlue : clrTomato;
      string rec = (g_SigState == SIG_PENDING)
                   ? StringFormat("%s LIMIT  %s", buy ? "BUY" : "SELL", DoubleToString(g_Sig.entry, _Digits))
                   : StringFormat("%s EN COURS depuis %s", buy ? "BUY" : "SELL", DoubleToString(g_Sig.entry, _Digits));
      SetDash(5, rec, c);
      const double dist = MathAbs(g_Sig.entry - g_Sig.sl);
      SetDash(6, StringFormat("%s  (%.0f points)", DoubleToString(g_Sig.sl, _Digits), dist / _Point), c);
      SetDash(7, g_SigLot > 0.0
                 ? StringFormat("%.2f lot  ·  risque %.2f %s (%.2f %% du solde)", g_SigLot, g_SigRiskCash,
                                AccountInfoString(ACCOUNT_CURRENCY),
                                100.0 * g_SigRiskCash / MathMax(AccountInfoDouble(ACCOUNT_BALANCE), 1.0))
                 : "lot minimum au-delà du risque visé : ne pas prendre", g_SigLot > 0.0 ? clrWhiteSmoke : clrOrange);
      SetDash(8, g_SigState == SIG_PENDING ? TimeToString(g_SigExpiry, TIME_MINUTES) + " (sinon annuler l'ordre)" : "-");
      SetDash(9, StringFormat("%d/7  %s", g_Sig.score, g_Sig.conf));
      SetDash(10, "pas de TP : SL ou fermeture à " + CloseTimeText(dt));
      SetDash(11, g_SigState == SIG_PENDING ? "ordre limite à placer (setup de " + TimeToString(g_SigTime, TIME_MINUTES) + ")"
                                            : "position ouverte à " + TimeToString(g_SigOpened, TIME_MINUTES), c);
   }
   else
   {
      SetDash(5, "aucun setup : attendre", clrSilver);
      for(int k = 6; k <= 9; k++)
         SetDash(k, "-");
      SetDash(10, "pas de TP : SL ou fermeture à " + CloseTimeText(dt));
      SetDash(11, "en veille, prochain contrôle à la clôture de la bougie M15");
   }
   SetDash(12, g_SigOutcome == "" ? "-" : g_SigOutcome);

   // Limites de la prop firm : perte du jour et perte totale, sur le solde initial du compte
   const double equity  = AccountInfoDouble(ACCOUNT_EQUITY);
   const double dayLoss = MathMax(0.0, g_BalanceTodayStart - equity);
   const double dayLim  = g_PropBase * InpPropDailyLossPct / 100.0;
   const double totLoss = MathMax(0.0, g_PropBase - equity);
   const double totLim  = g_PropBase * InpPropMaxLossPct / 100.0;
   SetDash(13, StringFormat("%.0f / %.0f %s  (marge %.0f)", dayLoss, dayLim, AccountInfoString(ACCOUNT_CURRENCY),
                            dayLim - dayLoss), dayLoss >= 0.6 * dayLim ? clrOrange : clrWhiteSmoke);
   SetDash(14, StringFormat("%.0f / %.0f %s  (equity %.0f)", totLoss, totLim, AccountInfoString(ACCOUNT_CURRENCY), equity),
           totLoss >= 0.6 * totLim ? clrOrange : clrWhiteSmoke);
   SetDash(15, HmmRegimeText());
   SetDash(16, InpUseDirectives ? g_DirSummary : "directives non utilisées");
   ChartRedraw();
}

//! Lignes d'entrée et de stop du setup sur le graphique
void DrawSignalLines()
{
   ObjectsDeleteAll(0, g_Prefix + "Sig");
   const color c = (g_Sig.dir > 0) ? clrDeepSkyBlue : clrTomato;
   string names[2] = {"SigEntry", "SigSL"};
   double prices[2];
   prices[0] = g_Sig.entry;
   prices[1] = g_Sig.sl;
   string texts[2] = {"Entrée", "SL"};
   for(int k = 0; k < 2; k++)
   {
      string name = g_Prefix + names[k];
      if(!ObjectCreate(0, name, OBJ_HLINE, 0, 0, prices[k]))
         continue;
      ObjectSetInteger(0, name, OBJPROP_COLOR, k == 0 ? c : clrOrangeRed);
      ObjectSetInteger(0, name, OBJPROP_STYLE, k == 0 ? STYLE_SOLID : STYLE_DOT);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, k == 0 ? 2 : 1);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetString(0,  name, OBJPROP_TEXT, texts[k]);
      ObjectSetString(0,  name, OBJPROP_TOOLTIP, texts[k] + " " + DoubleToString(prices[k], _Digits));
   }
   ChartRedraw();
}

//! Alerte, son et notification push selon les inputs ; toujours journalisé
void Notify(const string msg)
{
   Print(msg);
   if(InpAlertPopup)
      Alert(msg);
   else if(InpAlertSound)
      PlaySound("alert.wav");
   if(InpAlertPush)
      SendNotification(msg);
}
//+------------------------------------------------------------------+
