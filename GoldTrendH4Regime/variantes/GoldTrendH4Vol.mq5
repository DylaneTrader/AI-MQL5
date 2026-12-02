//+------------------------------------------------------------------+
//|                                              GoldTrendH4Vol.mq5  |
//|  COPIE D'EXPLORATION de GoldTrendH4 + filtre de volume.         |
//|  Suivi de tendance XAUUSD en H4 (achats seulement par défaut) :  |
//|  - entrée quand la clôture dépasse le plus haut des N bougies     |
//|    précédentes (canal de Donchian) ;                             |
//|  - stop initial et stop suiveur à k x ATR sous le plus haut       |
//|    atteint depuis l'entrée (Chandelier) ;                        |
//|  - sortie anticipée si la clôture casse le plus bas des N bougies.|
//|  Pas d'objectif fixe : on laisse courir les tendances.           |
//|                                                                  |
//|  Outil d'étude. Aucune garantie de performance. Les positions    |
//|  restent ouvertes plusieurs jours (swap, gaps du week-end).      |
//|  Par défaut l'EA refuse de trader sur un compte réel.            |
//+------------------------------------------------------------------+
#property copyright   "Généré avec Claude"
#property version     "1.00"
#property description "Suivi de tendance XAUUSD H4 : cassure Donchian, stop suiveur ATR."
#property description "Achats seulement par défaut. Bloqué sur compte réel sauf autorisation."

#include <Trade\Trade.mqh>

input group "=== Signal ==="
input ENUM_TIMEFRAMES InpTimeframe = PERIOD_H4; // Unité de temps
input int    InpChannel    = 55;    // Canal : nb de bougies (plus haut / plus bas)
input int    InpAtrPeriod  = 20;    // Période ATR
input double InpAtrMult    = 4.0;   // Stop initial et suiveur = ATR x
input bool   InpAllowShort = false; // Autoriser les ventes (déconseillé : perdantes en test)

enum ENUM_VOL_FILTER
  {
   VOL_OFF  = 0, // Aucun filtre (identique à GoldTrendH4)
   VOL_BAR  = 1, // Volume relatif de la bougie de signal >= seuil
   VOL_AVG5 = 2  // Volume relatif moyen des 5 dernières bougies >= seuil
  };

input group "=== Filtre de volume (EXPLORATION, avantage non démontré) ==="
input ENUM_VOL_FILTER InpVolFilter = VOL_BAR; // Mode du filtre de volume
input double InpVolMin      = 1.5;   // Seuil de volume relatif (1 = volume habituel de cette tranche horaire)
input int    InpVolLookback = 30;    // Nb de bougies de la même tranche horaire pour la moyenne

input group "=== Taille de position ==="
input double InpRiskPercent   = 1.0;  // Risque visé par trade (% du solde)
input double InpMaxRiskMinLot = 5.0;  // Si lot < minimum : prendre le lot minimum tant que le risque <= ce % (0 = ne pas trader)
input double InpMaxLots       = 5.0;  // Lot maximum

input group "=== Exécution ==="
input int    InpMaxSpreadPts     = 600;    // Spread max pour entrer (points)
input int    InpSlippagePts      = 50;     // Déviation max (points)
input ulong  InpMagic            = 440456; // Magic number
input bool   InpAllowRealAccount = false;  // Autoriser un compte RÉEL

CTrade   trade;
int      hAtr = INVALID_HANDLE;
datetime lastBarTime = 0;
double   lastAtr = 0.0;   // ATR de la dernière bougie clôturée (stop suiveur réessayé à chaque tick)
int      pendingSignal = 0;   // signal d'entrée en attente d'un spread acceptable (même bougie)

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpChannel < 2 || InpAtrPeriod < 1 || InpAtrMult <= 0 || InpRiskPercent <= 0 ||
      InpVolLookback < 10 || InpVolMin < 0)
     {
      Print("Paramètres invalides.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(!(bool)MQLInfoInteger(MQL_TESTER) &&
      AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL && !InpAllowRealAccount)
     {
      Alert("GoldTrendH4Vol : compte RÉEL détecté, EA désactivé (InpAllowRealAccount = false).");
      return INIT_FAILED;
     }
   if(StringFind(_Symbol, "XAU") < 0)
      Print("Attention : EA conçu et testé pour XAUUSD, symbole actuel = ", _Symbol);

   hAtr = iATR(_Symbol, InpTimeframe, InpAtrPeriod);
   if(hAtr == INVALID_HANDLE)
     {
      Print("Impossible de créer l'ATR, erreur ", GetLastError());
      return INIT_FAILED;
     }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippagePts);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetMarginMode();
   trade.LogLevel(LOG_LEVEL_ERRORS);

   long mode = AccountInfoInteger(ACCOUNT_TRADE_MODE);
   PrintFormat("GoldTrendH4Vol v1.00 démarré sur %s | compte %s (%s), solde %.2f %s", _Symbol,
               AccountInfoString(ACCOUNT_SERVER), mode == ACCOUNT_TRADE_MODE_DEMO ? "démo" : (mode == ACCOUNT_TRADE_MODE_REAL ? "RÉEL" : "concours"),
               AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoString(ACCOUNT_CURRENCY));
   PrintFormat("Trading algo : %s pour cet EA | %s dans le terminal",
               MQLInfoInteger(MQL_TRADE_ALLOWED) ? "autorisé" : "NON autorisé (cocher « Autoriser le trading algorithmique »)",
               TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "activé" : "DÉSACTIVÉ (bouton Trading Algo)");
   PrintFormat("Réglages : %s | canal %d bougies | stop initial et suiveur %.1f x ATR(%d) | risque %.2f %% (lot minimum accepté jusqu'à %.1f %%) | %s",
               StringSubstr(EnumToString(InpTimeframe), 7), InpChannel, InpAtrMult, InpAtrPeriod, InpRiskPercent,
               InpMaxRiskMinLot, InpAllowShort ? "achats et ventes" : "achats seulement");
   PrintFormat("L'EA analyse le marché à chaque clôture de bougie %s (toutes les 4 h) et l'écrit ici.",
               StringSubstr(EnumToString(InpTimeframe), 7));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(hAtr != INVALID_HANDLE)
      IndicatorRelease(hAtr);
  }

//--- journalise les ouvertures et fermetures de positions de cet EA (y compris stop serveur)
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(trans.deal))
      return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic ||
      HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;
   long   entry  = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   double price  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double vol    = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   if(entry == DEAL_ENTRY_IN)
      PrintFormat("Position ouverte : %s %.2f lot à %.2f",
                  HistoryDealGetInteger(trans.deal, DEAL_TYPE) == DEAL_TYPE_BUY ? "achat" : "vente", vol, price);
   else
     {
      double pnl = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                   HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
      string why = HistoryDealGetInteger(trans.deal, DEAL_REASON) == DEAL_REASON_SL ? "stop suiveur touché" : "sortie de l'EA";
      PrintFormat("Position fermée (%s) à %.2f : %+.2f %s, swaps compris | solde %.2f", why, price, pnl,
                  AccountInfoString(ACCOUNT_CURRENCY), AccountInfoDouble(ACCOUNT_BALANCE));
     }
  }

//--- bilan de la bougie clôturée
void LogBar(const double c, const double hh, const double ll, const double atr, const int sig)
  {
   string pos = "aucune position";
   if(SelectMyPosition())
      pos = StringFormat("position %s %.2f lot depuis %.2f, stop %.2f, résultat latent %+.2f",
                         PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? "achat" : "vente",
                         PositionGetDouble(POSITION_VOLUME), PositionGetDouble(POSITION_PRICE_OPEN),
                         PositionGetDouble(POSITION_SL),
                         PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP));
   string verdict = sig > 0 ? "SIGNAL D'ACHAT" :
                    (sig < 0 ? "cassure du plus bas (sortie si achat)" :
                     StringFormat("pas de signal : il faut une clôture au-dessus de %.2f (%+.2f)", hh, hh - c));
   PrintFormat("Bougie %s clôturée : %.2f | plus haut %d bougies %.2f | plus bas %.2f | ATR %.2f | %s | %s",
               TimeToString(iTime(_Symbol, InpTimeframe, 1), TIME_DATE | TIME_MINUTES), c, InpChannel, hh, ll,
               atr, verdict, pos);
  }

//+------------------------------------------------------------------+
//| Utilitaires                                                      |
//+------------------------------------------------------------------+
double NormalizePrice(const double price)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0)
      return NormalizeDouble(price, _Digits);
   return NormalizeDouble(MathRound(price / ts) * ts, _Digits);
  }

int VolumeDigits()
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   int d = 0;
   while(d < 8 && MathAbs(step * MathPow(10, d) - MathRound(step * MathPow(10, d))) > 1e-8)
      d++;
   return d;
  }

bool SelectMyPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return true;
     }
   return false;
  }

bool GetAtr(const int shift, double &value)
  {
   double buf[1];
   if(CopyBuffer(hAtr, 0, shift, 1, buf) != 1 || buf[0] == EMPTY_VALUE || buf[0] <= 0)
      return false;
   value = buf[0];
   return true;
  }

//--- +1 : clôture au-dessus du plus haut des N bougies précédentes ; -1 : sous le plus bas ; 0 sinon
int ChannelSignal(double &c, double &hh, double &ll)
  {
   c = 0.0;
   hh = 0.0;
   ll = 0.0;
   int iHi = iHighest(_Symbol, InpTimeframe, MODE_HIGH, InpChannel, 2);
   int iLo = iLowest(_Symbol, InpTimeframe, MODE_LOW, InpChannel, 2);
   if(iHi < 0 || iLo < 0)
      return 0;
   c  = iClose(_Symbol, InpTimeframe, 1);
   hh = iHigh(_Symbol, InpTimeframe, iHi);
   ll = iLow(_Symbol, InpTimeframe, iLo);
   if(c <= 0 || hh <= 0 || ll <= 0)
      return 0;
   if(c > hh)
      return 1;
   if(c < ll)
      return -1;
   return 0;
  }

//--- volume relatif d'une bougie clôturée : tick volume / moyenne des InpVolLookback bougies
//--- précédentes ouvertes à la même heure (le tick volume dépend fortement de l'heure). -1 si indisponible.
double RelVolume(const int shift)
  {
   datetime t0 = iTime(_Symbol, InpTimeframe, shift);
   long     v0 = iVolume(_Symbol, InpTimeframe, shift);
   if(t0 == 0 || v0 <= 0)
      return -1.0;
   MqlDateTime s0;
   TimeToStruct(t0, s0);
   double sum = 0.0;
   int    n = 0;
   int    maxScan = InpVolLookback * 12;
   for(int k = shift + 1; k <= shift + maxScan && n < InpVolLookback; k++)
     {
      datetime tk = iTime(_Symbol, InpTimeframe, k);
      if(tk == 0)
         break;
      MqlDateTime sk;
      TimeToStruct(tk, sk);
      if(sk.hour != s0.hour)
         continue;
      long vk = iVolume(_Symbol, InpTimeframe, k);
      if(vk <= 0)
         continue;
      sum += (double)vk;
      n++;
     }
   if(n < 10 || sum <= 0)
      return -1.0;
   return (double)v0 / (sum / n);
  }

//--- true si le filtre de volume autorise l'entrée ; écrit la valeur mesurée dans le journal
bool VolumeAllows(double &measured)
  {
   measured = -1.0;
   if(InpVolFilter == VOL_OFF)
      return true;
   if(InpVolFilter == VOL_BAR)
      measured = RelVolume(1);
   else
     {
      double s = 0.0;
      for(int k = 1; k <= 5; k++)
        {
         double r = RelVolume(k);
         if(r < 0)
            return false;
         s += r;
        }
      measured = s / 5.0;
     }
   return measured >= InpVolMin;
  }

//--- lot pour risquer InpRiskPercent sur une distance de stop donnée (repli sur le lot minimum)
double LotsForRisk(const double slDist)
  {
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickValue <= 0)
      tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0 || tickValue <= 0 || slDist <= 0)
      return 0.0;

   double balance    = AccountInfoDouble(ACCOUNT_BALANCE);
   double lossPerLot = slDist / tickSize * tickValue;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);

   double lots = MathFloor(balance * InpRiskPercent / 100.0 / lossPerLot / step + 1e-9) * step;
   if(lots < vmin)
     {
      if(InpMaxRiskMinLot > 0 && lossPerLot * vmin <= balance * InpMaxRiskMinLot / 100.0)
         lots = vmin;
      else
        {
         PrintFormat("Trade ignoré : le lot minimum risquerait %.2f %% du solde (limite %.2f %%)",
                     lossPerLot * vmin / balance * 100.0, InpMaxRiskMinLot);
         return 0.0;
        }
     }
   lots = MathMin(lots, MathMin(vmax, InpMaxLots));

   double margin = 0.0, freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, SymbolInfoDouble(_Symbol, SYMBOL_ASK), margin) &&
      margin > freeMargin * 0.9 && margin > 0)
      lots = MathFloor(lots * freeMargin * 0.9 / margin / step) * step;
   if(lots < vmin)
      return 0.0;
   return NormalizeDouble(lots, VolumeDigits());
  }

//--- stop suiveur : plus haut (plus bas) depuis l'entrée -/+ k x ATR, uniquement dans le bon sens
void UpdateTrailingStop(const double atr)
  {
   if(!SelectMyPosition())
      return;
   ulong    ticket = (ulong)PositionGetInteger(POSITION_TICKET);
   long     type   = PositionGetInteger(POSITION_TYPE);
   double   sl     = PositionGetDouble(POSITION_SL);
   double   tp     = PositionGetDouble(POSITION_TP);
   datetime opened = (datetime)PositionGetInteger(POSITION_TIME);

   int entryShift = iBarShift(_Symbol, InpTimeframe, opened, false);
   if(entryShift < 1)
      return;                                   // position ouverte sur la bougie en cours
   int count = entryShift;                      // bougies clôturées depuis l'entrée (shift 1..entryShift)
   double minGap = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;

   if(type == POSITION_TYPE_BUY)
     {
      int iHi = iHighest(_Symbol, InpTimeframe, MODE_HIGH, count, 1);
      if(iHi < 0)
         return;
      double newSl = NormalizePrice(iHigh(_Symbol, InpTimeframe, iHi) - InpAtrMult * atr);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(newSl <= sl + _Point)
         return;
      if(newSl < bid - minGap)
        {
         if(trade.PositionModify(ticket, newSl, tp))
            PrintFormat("Stop suiveur remonté : %.2f -> %.2f (plus haut depuis l'entrée %.2f - %.1f ATR)",
                        sl, newSl, iHigh(_Symbol, InpTimeframe, iHi), InpAtrMult);
         else if(trade.ResultRetcode() != TRADE_RETCODE_MARKET_CLOSED)
            Print("Échec stop suiveur : ", trade.ResultRetcodeDescription());
        }
      else
        {
         PrintFormat("Prix %.2f déjà sous le nouveau stop %.2f : sortie au marché", bid, newSl);
         if(!trade.PositionClose(ticket))     // prix déjà sous le nouveau stop : sortie au marché
            Print("Échec sortie (stop dépassé) : ", trade.ResultRetcodeDescription());
        }
     }
   else
     {
      int iLo = iLowest(_Symbol, InpTimeframe, MODE_LOW, count, 1);
      if(iLo < 0)
         return;
      double newSl = NormalizePrice(iLow(_Symbol, InpTimeframe, iLo) + InpAtrMult * atr);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(sl != 0 && newSl >= sl - _Point)
         return;
      if(newSl > ask + minGap)
        {
         if(trade.PositionModify(ticket, newSl, tp))
            PrintFormat("Stop suiveur abaissé : %.2f -> %.2f", sl, newSl);
         else if(trade.ResultRetcode() != TRADE_RETCODE_MARKET_CLOSED)
            Print("Échec stop suiveur : ", trade.ResultRetcodeDescription());
        }
      else
        {
         PrintFormat("Prix %.2f déjà au-dessus du nouveau stop %.2f : sortie au marché", ask, newSl);
         if(!trade.PositionClose(ticket))     // prix déjà au-dessus du nouveau stop : sortie au marché
            Print("Échec sortie (stop dépassé) : ", trade.ResultRetcodeDescription());
        }
     }
  }

void TryEnter(const int sig)
  {
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPts)
      return;                                   // on réessaiera au tick suivant (même bougie)
   pendingSignal = 0;

   double atr;
   if(!GetAtr(1, atr))
      return;
   double slDist = InpAtrMult * atr;
   double lots = LotsForRisk(slDist);
   if(lots <= 0)
      return;

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   double riskMoney = (tickSize > 0 ? slDist / tickSize * tickValue * lots : 0.0);
   PrintFormat("Entrée %s : %.2f lot à %.2f | stop initial %.2f (%.1f x ATR %.2f) | risque %.2f %s (%.2f %% du solde)",
               sig > 0 ? "achat" : "vente", lots, sig > 0 ? tick.ask : tick.bid,
               sig > 0 ? tick.ask - slDist : tick.bid + slDist, InpAtrMult, atr,
               riskMoney, AccountInfoString(ACCOUNT_CURRENCY), riskMoney / AccountInfoDouble(ACCOUNT_BALANCE) * 100.0);
   if(sig > 0)
     {
      if(!trade.Buy(lots, _Symbol, tick.ask, NormalizePrice(tick.ask - slDist), 0.0, "GT4V long"))
         Print("Échec achat : ", trade.ResultRetcodeDescription());
     }
   else
     {
      if(!trade.Sell(lots, _Symbol, tick.bid, NormalizePrice(tick.bid + slDist), 0.0, "GT4V short"))
         Print("Échec vente : ", trade.ResultRetcodeDescription());
     }
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   datetime barTime = iTime(_Symbol, InpTimeframe, 0);
   if(barTime == 0)
      return;

   if(barTime != lastBarTime)
     {
      lastBarTime   = barTime;
      pendingSignal = 0;

      double atr;
      if(!GetAtr(1, atr))
         return;
      lastAtr = atr;

      //--- 1) stop suiveur avec les données jusqu'à la bougie clôturée
      UpdateTrailingStop(atr);

      //--- 2) signal de la bougie clôturée : sortie sur signal inverse, puis entrée
      double c1, hh, ll;
      int sig = ChannelSignal(c1, hh, ll);
      LogBar(c1, hh, ll, atr, sig);
      if(sig != 0 && SelectMyPosition())
        {
         long type = PositionGetInteger(POSITION_TYPE);
         if((type == POSITION_TYPE_BUY && sig < 0) || (type == POSITION_TYPE_SELL && sig > 0))
           {
            Print("Sortie : la clôture a cassé l'autre côté du canal (fin de tendance)");
            if(!trade.PositionClose((ulong)PositionGetInteger(POSITION_TICKET)))
               Print("Échec sortie sur signal inverse : ", trade.ResultRetcodeDescription());
           }
        }
      if(sig < 0 && !InpAllowShort)
         sig = 0;
      if(sig != 0 && !SelectMyPosition())
        {
         double rv;
         if(!VolumeAllows(rv))
           {
            PrintFormat("Signal ignoré par le filtre de volume : volume relatif %.2f < seuil %.2f", rv, InpVolMin);
            sig = 0;
           }
         else if(InpVolFilter != VOL_OFF)
            PrintFormat("Filtre de volume validé : volume relatif %.2f >= %.2f", rv, InpVolMin);
        }
      if(sig != 0 && !SelectMyPosition())
         pendingSignal = sig;
     }
   else if(lastAtr > 0)
      UpdateTrailingStop(lastAtr);              // nouvel essai si la mise à jour a échoué (marché fermé...)

   if(pendingSignal != 0 && !SelectMyPosition())
      TryEnter(pendingSignal);
  }
//+------------------------------------------------------------------+
