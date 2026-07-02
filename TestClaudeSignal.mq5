//+------------------------------------------------------------------+
//|                                             TestClaudeSignal.mq5 |
//|  Script de test : envoie les données OHLCV à Claude              |
//|  et affiche l'analyse SANS passer d'ordre                        |
//|                                                                  |
//|  PRÉREQUIS : Outils → Options → Expert Advisors →               |
//|  ✅ Autoriser WebRequest → https://api.anthropic.com             |
//+------------------------------------------------------------------+
#property copyright "Claude AI Test"
#property version   "1.00"
#property script_show_inputs

//--- Paramètres
input string   InpApiKey      = "";                     // Clé API Anthropic (sk-ant-...)
input string   InpModel       = "claude-opus-4-6"; // Modèle Claude
input string   InpSymbol      = "XAUUSDm";              // Symbole
input ENUM_TIMEFRAMES InpTF   = PERIOD_M5;              // Timeframe
input int      InpBars        = 50;                     // Nombre de bougies à envoyer
input int      InpMaxTokens   = 1000;                   // Tokens max réponse
input string   InpCSVFile     = "XAUUSDm_M5.csv";       // Fichier CSV (vide = données live)

//+------------------------------------------------------------------+
//| Script program start function                                     |
//+------------------------------------------------------------------+
void OnStart()
{
   Print("╔══════════════════════════════════════════╗");
   Print("║     TEST CLAUDE AI — Mode Lecture Seule   ║");
   Print("║     Aucun ordre ne sera passé             ║");
   Print("╚══════════════════════════════════════════╝");

   //--- Vérifier la clé API
   if(StringLen(InpApiKey) < 10)
   {
      Alert("ERREUR: Entrez votre clé API Anthropic dans les paramètres !");
      return;
   }

   //--- Récupérer les données OHLCV
   string ohlcv = "";
   double currentBid = 0, currentAsk = 0;
   int digits = 3;

   if(InpCSVFile != "" && FileIsExist(InpCSVFile))
   {
      Print("Source : fichier CSV ", InpCSVFile);
      ohlcv = LoadFromCSV(InpCSVFile, digits, currentBid, currentAsk);
   }
   else
   {
      Print("Source : données live ", InpSymbol, " ", EnumToString(InpTF));
      ohlcv = LoadFromLive(digits, currentBid, currentAsk);
   }

   if(ohlcv == "")
   {
      Alert("Impossible de charger les données OHLCV !");
      return;
   }

   Print("Données OHLCV chargées. Envoi à Claude...");

   //--- Construire le prompt
   double point = SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
   if(point == 0) point = 0.001;
   double spread = (currentAsk > 0 && currentBid > 0) ? (currentAsk - currentBid) / point : 0;

   string prompt =
      "You are a Forex/CFD trading expert. Analyze the following data and respond ONLY in this exact format:\n\n"
      "SIGNAL: [BUY or SELL or WAIT]\n"
      "CONFIANCE: [number between 0 and 100]\n"
      "RAISON: [2-3 sentences max explaining the signal, in French]\n"
      "SL: [stop loss price]\n"
      "TP: [take profit price]\n\n"
      "Context:\n"
      "- Symbol: " + InpSymbol + " (Gold)\n"
      "- Timeframe: " + EnumToString(InpTF) + "\n"
      "- Current Bid/Ask: " + DoubleToString(currentBid, digits) + " / " + DoubleToString(currentAsk, digits) + "\n"
      "- Spread: " + DoubleToString(spread, 1) + " points\n\n"
      "OHLCV data (" + IntegerToString(InpBars) + " latest candles, most recent at bottom):\n"
      + ohlcv;

   //--- Appeler l'API
   string response = CallClaude(prompt);

   if(response == "")
   {
      Alert("Pas de réponse de Claude. Vérifiez les logs (onglet Experts).");
      return;
   }

   //--- Afficher les résultats
   Print("");
   Print("╔══════════════════════════════════════════╗");
   Print("║          ANALYSE CLAUDE AI               ║");
   Print("╠══════════════════════════════════════════╣");

   // Parser les éléments
   string signal     = ParseTag(response, "SIGNAL:");
   string confidence = ParseTag(response, "CONFIANCE:");
   string raison     = ParseTag(response, "RAISON:");
   string slStr      = ParseTag(response, "SL:");
   string tpStr      = ParseTag(response, "TP:");

   Print("║ Signal     : ", signal);
   Print("║ Confiance  : ", confidence);
   Print("║ Stop Loss  : ", slStr);
   Print("║ Take Profit: ", tpStr);
   Print("║ Raison     : ", raison);
   Print("╚══════════════════════════════════════════╝");
   Print("");
   Print("--- Réponse complète ---");
   Print(response);
   Print("--- Fin ---");

   //--- Afficher sur le graphique
   string display = "=== TEST CLAUDE AI (pas d'ordre) ===\n"
                  + "Symbole : " + InpSymbol + "  |  TF : " + EnumToString(InpTF) + "\n"
                  + "Heure : " + TimeToString(TimeCurrent()) + "\n"
                  + "────────────────────────────────\n"
                  + "Signal     : " + signal + "\n"
                  + "Confiance  : " + confidence + "\n"
                  + "Stop Loss  : " + slStr + "\n"
                  + "Take Profit: " + tpStr + "\n"
                  + "────────────────────────────────\n"
                  + "Raison : " + raison + "\n"
                  + "────────────────────────────────\n"
                  + "MODE TEST — Aucun ordre passé";
   Comment(display);

   //--- Sauvegarder le résultat
   string outFile = "ClaudeTest_" + InpSymbol + "_" + TimeToString(TimeCurrent(), TIME_DATE) + ".txt";
   StringReplace(outFile, ".", "_");
   StringReplace(outFile, ":", "_");
   outFile += ".txt";
   int handle = FileOpen(outFile, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(handle != INVALID_HANDLE)
   {
      FileWriteString(handle, "Test Claude AI - " + TimeToString(TimeCurrent()) + "\r\n");
      FileWriteString(handle, "Symbole: " + InpSymbol + " | TF: " + EnumToString(InpTF) + "\r\n");
      FileWriteString(handle, "Bid: " + DoubleToString(currentBid, digits) + " | Ask: " + DoubleToString(currentAsk, digits) + "\r\n");
      FileWriteString(handle, "────────────────────────────────\r\n");
      FileWriteString(handle, response + "\r\n");
      FileClose(handle);
      Print("Résultat sauvegardé : MQL5\\Files\\", outFile);
   }

   Alert("Analyse terminée ! Consultez l'onglet Experts pour les détails.");
}

//+------------------------------------------------------------------+
//| Charger depuis le fichier CSV                                    |
//+------------------------------------------------------------------+
string LoadFromCSV(string filename, int &digits, double &bid, double &ask)
{
   // Lire en mode TEXTE ligne par ligne (plus fiable que FILE_CSV)
   int handle = FileOpen(filename, FILE_READ | FILE_TXT | FILE_ANSI);
   if(handle == INVALID_HANDLE)
   {
      Print("Erreur ouverture fichier : ", filename);
      return "";
   }

   // Passe 1 : tout lire dans un tableau de lignes de données
   string allDataLines[];
   int dataCount = 0;

   while(!FileIsEnding(handle))
   {
      string line = FileReadString(handle);
      if(StringLen(line) == 0) continue;

      // Lignes de métadonnées (#)
      if(StringGetCharacter(line, 0) == '#')
      {
         // Parser Bid/Ask
         if(StringFind(line, "Bid:") >= 0)
         {
            string parts[];
            int n = StringSplit(line, ',', parts);
            for(int p = 0; p < n - 1; p++)
            {
               StringTrimLeft(parts[p]);
               StringTrimRight(parts[p]);
               if(StringFind(parts[p], "Bid:") >= 0 && p + 1 < n)
                  bid = StringToDouble(parts[p+1]);
               if(StringFind(parts[p], "Ask:") >= 0 && p + 1 < n)
                  ask = StringToDouble(parts[p+1]);
               if(StringFind(parts[p], "Digits:") >= 0 && p + 1 < n)
                  digits = (int)StringToInteger(parts[p+1]);
            }
         }
         if(StringFind(line, "Digits:") >= 0)
         {
            string parts2[];
            int n2 = StringSplit(line, ',', parts2);
            for(int p2 = 0; p2 < n2 - 1; p2++)
            {
               StringTrimLeft(parts2[p2]);
               StringTrimRight(parts2[p2]);
               if(StringFind(parts2[p2], "Digits:") >= 0 && p2 + 1 < n2)
                  digits = (int)StringToInteger(parts2[p2+1]);
            }
         }
         continue;
      }

      // Sauter l'en-tête
      if(StringFind(line, "Date") == 0) continue;

      // C'est une ligne de données
      ArrayResize(allDataLines, dataCount + 1);
      allDataLines[dataCount] = line;
      dataCount++;
   }
   FileClose(handle);

   Print("CSV : ", dataCount, " lignes lues");

   // Ne garder que les InpBars dernières
   int startIdx = dataCount - InpBars;
   if(startIdx < 0) startIdx = 0;
   int sent = dataCount - startIdx;

   string ohlcv = "Date,Open,High,Low,Close,Volume\n";
   for(int i = startIdx; i < dataCount; i++)
   {
      // Extraire les 6 premiers champs (ignorer Spread)
      string fields[];
      int nf = StringSplit(allDataLines[i], ',', fields);
      if(nf >= 6)
      {
         ohlcv += fields[0] + "," + fields[1] + "," + fields[2] + ","
                + fields[3] + "," + fields[4] + "," + fields[5] + "\n";
      }
   }

   // Si pas de bid/ask depuis le CSV, utiliser les données live
   if(bid == 0)
   {
      bid = SymbolInfoDouble(InpSymbol, SYMBOL_BID);
      ask = SymbolInfoDouble(InpSymbol, SYMBOL_ASK);
   }

   Print("CSV charge : ", dataCount, " lignes totales, ", sent, " envoyees a Claude");
   return ohlcv;
}

//+------------------------------------------------------------------+
//| Charger depuis les données live                                  |
//+------------------------------------------------------------------+
string LoadFromLive(int &digits, double &bid, double &ask)
{
   if(!SymbolSelect(InpSymbol, true))
   {
      Print("Symbole introuvable : ", InpSymbol);
      return "";
   }

   MqlRates rates[];
   ArraySetAsSeries(rates, true);

   int copied = CopyRates(InpSymbol, InpTF, 0, InpBars, rates);
   if(copied <= 0)
   {
      Print("CopyRates a échoué. Erreur : ", GetLastError());
      return "";
   }

   digits = (int)SymbolInfoInteger(InpSymbol, SYMBOL_DIGITS);
   bid    = SymbolInfoDouble(InpSymbol, SYMBOL_BID);
   ask    = SymbolInfoDouble(InpSymbol, SYMBOL_ASK);

   string ohlcv = "Date,Open,High,Low,Close,Volume\n";
   for(int i = copied - 1; i >= 0; i--)
   {
      ohlcv += TimeToString(rates[i].time, TIME_DATE | TIME_MINUTES) + ","
             + DoubleToString(rates[i].open, digits) + ","
             + DoubleToString(rates[i].high, digits) + ","
             + DoubleToString(rates[i].low, digits) + ","
             + DoubleToString(rates[i].close, digits) + ","
             + IntegerToString((long)rates[i].tick_volume) + "\n";
   }

   Print("Données live chargées : ", copied, " bougies");
   return ohlcv;
}

//+------------------------------------------------------------------+
//| Appeler l'API Claude                                             |
//+------------------------------------------------------------------+
string CallClaude(string userPrompt)
{
   string url = "https://api.anthropic.com/v1/messages";

   string escapedPrompt = EscapeJSON(userPrompt);

   string body = "{"
               + "\"model\":\"" + InpModel + "\","
               + "\"max_tokens\":" + IntegerToString(InpMaxTokens) + ","
               + "\"messages\":["
               + "{\"role\":\"user\",\"content\":\"" + escapedPrompt + "\"}"
               + "]"
               + "}";

   string headers = "Content-Type: application/json\r\n"
                  + "x-api-key: " + InpApiKey + "\r\n"
                  + "anthropic-version: 2023-06-01\r\n";

   char req[], res[];
   string resHeaders;

   StringToCharArray(body, req, 0, WHOLE_ARRAY, CP_UTF8);
   // Enlever le null terminal ajoute par StringToCharArray
   int reqSize = ArraySize(req);
   if(reqSize > 0 && req[reqSize - 1] == 0)
      ArrayResize(req, reqSize - 1);

   Print("Envoi requête API... (", StringLen(body), " octets)");

   int httpCode = WebRequest("POST", url, headers, 30000, req, res, resHeaders);

   if(httpCode == -1)
   {
      int err = GetLastError();
      Print("ERREUR WebRequest : ", err);
      if(err == 4014)
         Print("SOLUTION : Ajoutez https://api.anthropic.com dans Outils → Options → Expert Advisors → WebRequest");
      return "";
   }

   string jsonResponse = CharArrayToString(res, 0, WHOLE_ARRAY, CP_UTF8);

   if(httpCode != 200)
   {
      Print("ERREUR API - Code HTTP : ", httpCode);
      Print("Détail : ", StringSubstr(jsonResponse, 0, 500));
      return "";
   }

   Print("Réponse reçue (", StringLen(jsonResponse), " octets)");
   return ExtractText(jsonResponse);
}

//+------------------------------------------------------------------+
//| Extraire le texte de la réponse JSON Claude                     |
//+------------------------------------------------------------------+
string ExtractText(string json)
{
   string searchKey = "\"text\":\"";
   int start = StringFind(json, searchKey);
   if(start < 0)
   {
      searchKey = "\"text\": \"";
      start = StringFind(json, searchKey);
      if(start < 0)
      {
         Print("Clé 'text' introuvable dans le JSON");
         return "";
      }
   }
   start += StringLen(searchKey);

   string result = "";
   bool escaped = false;
   for(int i = start; i < StringLen(json); i++)
   {
      ushort c = StringGetCharacter(json, i);
      if(escaped)
      {
         if(c == 'n')       result += "\n";
         else if(c == 't')  result += "\t";
         else if(c == '"')  result += "\"";
         else if(c == '\\') result += "\\";
         else               result += ShortToString(c);
         escaped = false;
      }
      else if(c == '\\') escaped = true;
      else if(c == '"')  break;
      else               result += ShortToString(c);
   }
   return result;
}

//+------------------------------------------------------------------+
//| Parser une valeur après un tag                                   |
//+------------------------------------------------------------------+
string ParseTag(string text, string tag)
{
   string upper = text;
   StringToUpper(upper);
   string upperTag = tag;
   StringToUpper(upperTag);

   int pos = StringFind(upper, upperTag);
   if(pos < 0) return "---";

   int start = pos + StringLen(tag);
   int len = StringLen(text);
   while(start < len && StringGetCharacter(text, start) == ' ')
      start++;

   string value = "";
   for(int i = start; i < len; i++)
   {
      ushort ch = StringGetCharacter(text, i);
      if(ch == '\n' || ch == '\r') break;
      value += ShortToString(ch);
   }

   StringTrimLeft(value);
   StringTrimRight(value);
   return value;
}

//+------------------------------------------------------------------+
//| Échapper JSON                                                    |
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
