//+------------------------------------------------------------------+
//|                                                 ExportOHLCV.mq5  |
//|  Script pour exporter les données OHLCV en fichier CSV           |
//|  Usage : Glisser ce script sur un graphique XAUUSDm              |
//+------------------------------------------------------------------+
#property copyright "Claude AI Tools"
#property version   "1.00"
#property script_show_inputs

//--- Paramètres
input string   InpSymbol     = "XAUUSDm";       // Symbole
input ENUM_TIMEFRAMES InpTF  = PERIOD_M5;        // Timeframe
input int      InpBars       = 200;              // Nombre de bougies
input string   InpFileName   = "XAUUSDm_M5.csv"; // Nom du fichier CSV

//+------------------------------------------------------------------+
//| Script program start function                                     |
//+------------------------------------------------------------------+
void OnStart()
{
   Print("=== Export OHLCV ===");
   Print("Symbole : ", InpSymbol, " | TF : ", EnumToString(InpTF), " | Bougies : ", InpBars);

   //--- Vérifier que le symbole existe
   if(!SymbolSelect(InpSymbol, true))
   {
      Alert("Symbole introuvable : ", InpSymbol,
            "\nVérifiez dans Market Watch (Ctrl+M)");
      return;
   }

   //--- Récupérer les données
   MqlRates rates[];
   ArraySetAsSeries(rates, true);

   int copied = CopyRates(InpSymbol, InpTF, 0, InpBars, rates);
   if(copied <= 0)
   {
      Alert("Impossible de récupérer les données. Erreur : ", GetLastError(),
            "\nOuvrez d'abord un graphique ", InpSymbol, " ", EnumToString(InpTF));
      return;
   }

   Print("Bougies récupérées : ", copied);

   //--- Infos symbole
   int digits = (int)SymbolInfoInteger(InpSymbol, SYMBOL_DIGITS);
   double bid  = SymbolInfoDouble(InpSymbol, SYMBOL_BID);
   double ask  = SymbolInfoDouble(InpSymbol, SYMBOL_ASK);
   double point = SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
   double spread = (ask - bid) / point;

   //--- Créer le fichier CSV
   int handle = FileOpen(InpFileName, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
   if(handle == INVALID_HANDLE)
   {
      Alert("Impossible de créer le fichier : ", InpFileName,
            "\nErreur : ", GetLastError());
      return;
   }

   //--- En-tête avec infos
   FileWrite(handle, "# Symbole:", InpSymbol, "Timeframe:", EnumToString(InpTF));
   FileWrite(handle, "# Bid:", DoubleToString(bid, digits), "Ask:", DoubleToString(ask, digits),
                     "Spread:", DoubleToString(spread, 1), "pts");
   FileWrite(handle, "# Point:", DoubleToString(point, digits), "Digits:", IntegerToString(digits));
   FileWrite(handle, "# Bougies:", IntegerToString(copied),
                     "Export:", TimeToString(TimeCurrent()));
   FileWrite(handle, "# ---");
   FileWrite(handle, "Date", "Open", "High", "Low", "Close", "TickVolume", "Spread");

   //--- Écrire les données (du plus ancien au plus récent)
   for(int i = copied - 1; i >= 0; i--)
   {
      FileWrite(handle,
         TimeToString(rates[i].time, TIME_DATE | TIME_MINUTES),
         DoubleToString(rates[i].open,  digits),
         DoubleToString(rates[i].high,  digits),
         DoubleToString(rates[i].low,   digits),
         DoubleToString(rates[i].close, digits),
         IntegerToString((long)rates[i].tick_volume),
         IntegerToString(rates[i].spread)
      );
   }

   FileClose(handle);

   //--- Résumé
   string filePath = TerminalInfoString(TERMINAL_DATA_PATH) + "\\MQL5\\Files\\" + InpFileName;

   Print("╔══════════════════════════════════════════╗");
   Print("║         EXPORT TERMINÉ AVEC SUCCÈS       ║");
   Print("╠══════════════════════════════════════════╣");
   Print("║ Fichier : ", InpFileName);
   Print("║ Chemin  : ", filePath);
   Print("║ Bougies : ", copied);
   Print("║ Période : ", TimeToString(rates[copied-1].time), " → ", TimeToString(rates[0].time));
   Print("║ Bid/Ask : ", DoubleToString(bid, digits), " / ", DoubleToString(ask, digits));
   Print("╚══════════════════════════════════════════╝");

   //--- Afficher les 5 dernières bougies dans le journal
   Print("");
   Print("--- 5 dernières bougies ---");
   Print("Date                | Open      | High      | Low       | Close     | Volume");
   for(int i = 4; i >= 0 && i < copied; i--)
   {
      Print(TimeToString(rates[i].time, TIME_DATE | TIME_MINUTES),
            " | ", DoubleToString(rates[i].open, digits),
            " | ", DoubleToString(rates[i].high, digits),
            " | ", DoubleToString(rates[i].low, digits),
            " | ", DoubleToString(rates[i].close, digits),
            " | ", rates[i].tick_volume);
   }

   Alert("Export terminé !\n",
         copied, " bougies → ", InpFileName, "\n",
         "Chemin : MQL5\\Files\\");
}
//+------------------------------------------------------------------+
