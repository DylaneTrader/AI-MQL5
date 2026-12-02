//+------------------------------------------------------------------+
//|                                                RSI_MTF_Confluence.mq5 |
//|                       Copyright 2026, MT5 Indicator Builder Skill |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MT5 Indicator Builder Skill"
#property link      ""
#property version   "1.00"
#property description "RSI multi-timeframe (M15/H1/H4)."
#property description "Envoie une notification push quand les 3 TFs sont en survente OU surachat simultanément."
#property strict

#property indicator_separate_window
#property indicator_buffers 3
#property indicator_plots   3

#property indicator_minimum 0
#property indicator_maximum 100

#property indicator_level1  30
#property indicator_level2  70
#property indicator_levelcolor clrGray
#property indicator_levelstyle STYLE_DOT

#property indicator_label1  "RSI TF1"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrDodgerBlue
#property indicator_style1  STYLE_SOLID
#property indicator_width1  1

#property indicator_label2  "RSI TF2"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrOrange
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2

#property indicator_label3  "RSI TF3"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrCrimson
#property indicator_style3  STYLE_SOLID
#property indicator_width3  2

//+------------------------------------------------------------------+
//| Énumérations                                                      |
//+------------------------------------------------------------------+
enum ENUM_DISPLAY_MODE
{
   DISPLAY_CHART_ONLY = 0,   // Fenêtre RSI seulement
   DISPLAY_PANEL_ONLY = 1,   // Panneau seulement
   DISPLAY_BOTH       = 2    // Les deux
};

//+------------------------------------------------------------------+
//| Paramètres d'entrée                                               |
//+------------------------------------------------------------------+
input group          "=== Paramètres RSI ==="
input int            InpPeriod         = 14;                  // Période RSI
input ENUM_APPLIED_PRICE InpPrice      = PRICE_CLOSE;         // Prix appliqué

input group          "=== Timeframes ==="
input ENUM_TIMEFRAMES InpTF1           = PERIOD_M15;          // Timeframe 1
input ENUM_TIMEFRAMES InpTF2           = PERIOD_H1;           // Timeframe 2
input ENUM_TIMEFRAMES InpTF3           = PERIOD_H4;           // Timeframe 3

input group          "=== Seuils ==="
input double         InpSeuilSurvente  = 30.0;                // Seuil survente
input double         InpSeuilSurachat  = 70.0;                // Seuil surachat

input group          "=== Stop adaptatif ATR ==="
input int            InpATRPeriod      = 14;                  // Période ATR
input ENUM_TIMEFRAMES InpATRTimeframe  = PERIOD_CURRENT;      // Timeframe ATR
input double         InpATRMultSL      = 1.5;                 // Multiplicateur ATR pour SL
input double         InpRR_TP1         = 1.0;                 // Risk/Reward TP1
input double         InpRR_TP2         = 2.0;                 // Risk/Reward TP2
input double         InpRR_TP3         = 3.0;                 // Risk/Reward TP3

input group          "=== Fuseau horaire ==="
input int            InpGMTOffset      = 0;                   // Décalage GMT du serveur (heures)

input group          "=== Affichage ==="
input ENUM_DISPLAY_MODE InpDisplayMode = DISPLAY_BOTH;        // Mode d'affichage
input color          InpColorTF1       = clrDodgerBlue;       // Couleur RSI TF1
input color          InpColorTF2       = clrOrange;           // Couleur RSI TF2
input color          InpColorTF3       = clrCrimson;          // Couleur RSI TF3
input int            InpPanelX         = 20;                  // Panneau : position X
input int            InpPanelY         = 30;                  // Panneau : position Y

input group          "=== Alertes ==="
input bool           InpAlertPopup     = true;                // Popup terminal
input bool           InpAlertSound     = false;               // Jouer un son
input string         InpAlertSoundFile = "alert.wav";         // Fichier son
input bool           InpAlertPush      = true;                // Notification mobile

//+------------------------------------------------------------------+
//| Variables globales                                                |
//+------------------------------------------------------------------+
double   g_BufTF1[];                              // Buffer RSI TF1
double   g_BufTF2[];                              // Buffer RSI TF2
double   g_BufTF3[];                              // Buffer RSI TF3

int      g_HandleRsiTF1 = INVALID_HANDLE;         // Handle RSI TF1
int      g_HandleRsiTF2 = INVALID_HANDLE;         // Handle RSI TF2
int      g_HandleRsiTF3 = INVALID_HANDLE;         // Handle RSI TF3
int      g_HandleATR    = INVALID_HANDLE;         // Handle ATR

datetime g_LastOversoldAlert  = 0;                // Anti-spam survente
datetime g_LastOverboughtAlert = 0;               // Anti-spam surachat
string   g_PanelPrefix = "RsiMtf_";               // Préfixe panneau

// Niveaux SL / TP calculés
int      g_SignalDir = 0;                          // +1 BUY / -1 SELL / 0 aucun
double   g_Entry     = 0.0;
double   g_SL        = 0.0;
double   g_TP1       = 0.0;
double   g_TP2       = 0.0;
double   g_TP3       = 0.0;

//+------------------------------------------------------------------+
//| Initialisation                                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   // --- Validation ---
   if(InpPeriod <= 1)
   {
      Print("Erreur : InpPeriod doit être > 1");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSeuilSurvente >= InpSeuilSurachat)
   {
      Print("Erreur : seuil survente (", InpSeuilSurvente,
            ") doit être < seuil surachat (", InpSeuilSurachat, ")");
      return(INIT_PARAMETERS_INCORRECT);
   }

   // --- Buffers ---
   SetIndexBuffer(0, g_BufTF1, INDICATOR_DATA);
   SetIndexBuffer(1, g_BufTF2, INDICATOR_DATA);
   SetIndexBuffer(2, g_BufTF3, INDICATOR_DATA);

   // Indexer les buffers comme des séries (index 0 = bougie la plus récente)
   ArraySetAsSeries(g_BufTF1, true);
   ArraySetAsSeries(g_BufTF2, true);
   ArraySetAsSeries(g_BufTF3, true);

   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, InpPeriod);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, InpPeriod);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, InpPeriod);
   
   // S'assurer que les 3 plots sont bien des lignes
   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_LINE);
   
   // Appliquer les couleurs choisies par l'utilisateur
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, InpColorTF1);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, InpColorTF2);
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpColorTF3);

   // --- Handles RSI sur chaque TF ---
   g_HandleRsiTF1 = iRSI(_Symbol, InpTF1, InpPeriod, InpPrice);
   g_HandleRsiTF2 = iRSI(_Symbol, InpTF2, InpPeriod, InpPrice);
   g_HandleRsiTF3 = iRSI(_Symbol, InpTF3, InpPeriod, InpPrice);
   g_HandleATR    = iATR(_Symbol, InpATRTimeframe, InpATRPeriod);

   if(g_HandleRsiTF1 == INVALID_HANDLE ||
      g_HandleRsiTF2 == INVALID_HANDLE ||
      g_HandleRsiTF3 == INVALID_HANDLE ||
      g_HandleATR    == INVALID_HANDLE)
   {
      Print("Erreur création handles RSI MTF / ATR : ", GetLastError());
      return(INIT_FAILED);
   }

   // --- Mode d'affichage ---
   if(InpDisplayMode == DISPLAY_PANEL_ONLY)
   {
      // Masquer les plots
      PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE);
      PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_NONE);
      PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_NONE);
      // Désactiver les niveaux horizontaux pour fenêtre vide
      IndicatorSetInteger(INDICATOR_LEVELS, 0);
      // Réduire min/max pour minimiser visuellement la fenêtre
      IndicatorSetDouble(INDICATOR_MINIMUM, 0);
      IndicatorSetDouble(INDICATOR_MAXIMUM, 1);
   }

   if(InpDisplayMode == DISPLAY_PANEL_ONLY || InpDisplayMode == DISPLAY_BOTH)
   {
      CreatePanel();
   }

   IndicatorSetString(INDICATOR_SHORTNAME,
                      StringFormat("RSI MTF (%s/%s/%s)",
                                   EnumToString(InpTF1),
                                   EnumToString(InpTF2),
                                   EnumToString(InpTF3)));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Libération                                                        |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_HandleRsiTF1 != INVALID_HANDLE) IndicatorRelease(g_HandleRsiTF1);
   if(g_HandleRsiTF2 != INVALID_HANDLE) IndicatorRelease(g_HandleRsiTF2);
   if(g_HandleRsiTF3 != INVALID_HANDLE) IndicatorRelease(g_HandleRsiTF3);
   if(g_HandleATR    != INVALID_HANDLE) IndicatorRelease(g_HandleATR);

   ObjectsDeleteAll(0, g_PanelPrefix);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Vérifie que les 3 handles ont des données suffisantes             |
//+------------------------------------------------------------------+
bool IsMtfDataReady()
{
   int c1 = BarsCalculated(g_HandleRsiTF1);
   int c2 = BarsCalculated(g_HandleRsiTF2);
   int c3 = BarsCalculated(g_HandleRsiTF3);
   return(c1 > InpPeriod && c2 > InpPeriod && c3 > InpPeriod);
}

//+------------------------------------------------------------------+
//| Calcul                                                            |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   if(rates_total < InpPeriod) return(0);
   if(!IsMtfDataReady()) return(prev_calculated);

   // Remplir les 3 buffers RSI pour chaque timeframe
   FillTimeframeBuffer(g_HandleRsiTF1, InpTF1, time, g_BufTF1, rates_total, prev_calculated);
   FillTimeframeBuffer(g_HandleRsiTF2, InpTF2, time, g_BufTF2, rates_total, prev_calculated);
   FillTimeframeBuffer(g_HandleRsiTF3, InpTF3, time, g_BufTF3, rates_total, prev_calculated);

   // --- Check confluence sur bougie fermée du chart ---
   if(rates_total >= 2)
   {
      // Avec ArraySetAsSeries, index 1 = dernière bougie fermée
      datetime last_closed_time = time[rates_total - 2];
      CheckConfluence(last_closed_time);
   }

   // --- Panneau ---
   if(InpDisplayMode == DISPLAY_PANEL_ONLY || InpDisplayMode == DISPLAY_BOTH)
   {
      UpdatePanel();
   }

   return(rates_total);
}

//+------------------------------------------------------------------+
//| Remplit un buffer avec les valeurs RSI d'un TF supérieur          |
//+------------------------------------------------------------------+
//! Pour chaque bougie du chart, cherche la valeur RSI du TF concerné
//! à la bougie qui contient ce timestamp.
//! @param handle       Handle iRSI du TF
//! @param tf           Timeframe du handle
//! @param chart_time   Série des timestamps du chart
//! @param buffer       Buffer de sortie (taille = rates_total)
//! @param rates_total  Nombre total de bougies du chart
//! @param prev_calc    prev_calculated
void FillTimeframeBuffer(const int handle,
                         const ENUM_TIMEFRAMES tf,
                         const datetime &chart_time[],
                         double &buffer[],
                         const int rates_total,
                         const int prev_calc)
{
   // Calculer le nombre de barres à traiter
   int limit;
   if(prev_calc == 0)
      limit = rates_total - 1;
   else
      limit = rates_total - prev_calc + 1;
   
   if(limit < 0) limit = 0;
   if(limit >= rates_total) limit = rates_total - 1;

   // Boucle sur les barres (buffer indexé en série : 0 = plus récent)
   for(int i = 0; i <= limit; i++)
   {
      // Obtenir le shift correspondant sur le TF supérieur
      // iBarShift retourne le shift où 0 = bougie la plus récente du TF cible
      int shift = iBarShift(_Symbol, tf, chart_time[rates_total - 1 - i], false);
      if(shift < 0)
      {
         buffer[i] = EMPTY_VALUE;
         continue;
      }

      double val[1];
      if(CopyBuffer(handle, 0, shift, 1, val) == 1)
         buffer[i] = val[0];
      else
         buffer[i] = EMPTY_VALUE;
   }
}

//+------------------------------------------------------------------+
//| Vérification de confluence MTF                                    |
//+------------------------------------------------------------------+
//! Alerte si les 3 TFs sont simultanément en survente ou surachat
//! @param bar_time Timestamp de la bougie fermée analysée (pour anti-spam)
void CheckConfluence(const datetime bar_time)
{
   // Lire la dernière valeur RSI fermée sur chaque TF (shift = 1)
   double v1[1], v2[1], v3[1];
   if(CopyBuffer(g_HandleRsiTF1, 0, 1, 1, v1) != 1) return;
   if(CopyBuffer(g_HandleRsiTF2, 0, 1, 1, v2) != 1) return;
   if(CopyBuffer(g_HandleRsiTF3, 0, 1, 1, v3) != 1) return;

   // Survente sur les 3 TFs
   if(v1[0] < InpSeuilSurvente &&
      v2[0] < InpSeuilSurvente &&
      v3[0] < InpSeuilSurvente)
   {
      if(bar_time != g_LastOversoldAlert)
      {
         ComputeSLTP(+1);  // Signal BUY
         SendAlert(StringFormat("CONFLUENCE SURVENTE — RSI %s=%.1f / %s=%.1f / %s=%.1f",
                                EnumToString(InpTF1), v1[0],
                                EnumToString(InpTF2), v2[0],
                                EnumToString(InpTF3), v3[0]));
         g_LastOversoldAlert = bar_time;
      }
   }
   // Surachat sur les 3 TFs
   else if(v1[0] > InpSeuilSurachat &&
      v2[0] > InpSeuilSurachat &&
      v3[0] > InpSeuilSurachat)
   {
      if(bar_time != g_LastOverboughtAlert)
      {
         ComputeSLTP(-1);  // Signal SELL
         SendAlert(StringFormat("CONFLUENCE SURACHAT — RSI %s=%.1f / %s=%.1f / %s=%.1f",
                                EnumToString(InpTF1), v1[0],
                                EnumToString(InpTF2), v2[0],
                                EnumToString(InpTF3), v3[0]));
         g_LastOverboughtAlert = bar_time;
      }
   }
   else
   {
      // Pas de confluence → reset
      g_SignalDir = 0;
      g_Entry = 0.0; g_SL = 0.0;
      g_TP1 = 0.0; g_TP2 = 0.0; g_TP3 = 0.0;
   }
}

//+------------------------------------------------------------------+
//| Calcul SL / TP basé sur ATR                                       |
//+------------------------------------------------------------------+
void ComputeSLTP(const int direction)
{
   double atr[1];
   if(CopyBuffer(g_HandleATR, 0, 1, 1, atr) != 1) return;

   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl_dist = atr[0] * InpATRMultSL;

   g_SignalDir = direction;
   g_Entry = price;

   if(direction > 0)  // BUY
   {
      g_SL  = price - sl_dist;
      g_TP1 = price + sl_dist * InpRR_TP1;
      g_TP2 = price + sl_dist * InpRR_TP2;
      g_TP3 = price + sl_dist * InpRR_TP3;
   }
   else               // SELL
   {
      g_SL  = price + sl_dist;
      g_TP1 = price - sl_dist * InpRR_TP1;
      g_TP2 = price - sl_dist * InpRR_TP2;
      g_TP3 = price - sl_dist * InpRR_TP3;
   }
}

//+------------------------------------------------------------------+
//| Envoi alerte                                                      |
//+------------------------------------------------------------------+
void SendAlert(const string message)
{
   string full = StringFormat("[%s] %s", _Symbol, message);

   bool is_tester = (bool)MQLInfoInteger(MQL_TESTER);
   bool is_visual = (bool)MQLInfoInteger(MQL_VISUAL_MODE);

   if(is_tester && !is_visual)
   {
      Print("[ALERT-TEST] ", full);
      return;
   }

   if(InpAlertPopup) Alert(full);
   if(InpAlertSound) PlaySound(InpAlertSoundFile);
   if(InpAlertPush)
   {
      if(!SendNotification(full))
         Print("Erreur SendNotification : ", GetLastError(),
               " — vérifier MetaQuotes ID");
   }

   Print("[ALERT] ", full);
}

//+------------------------------------------------------------------+
//| Création du panneau                                               |
//+------------------------------------------------------------------+
void CreatePanel()
{
   const int width  = 260;
   const int height = 240;

   string bg = g_PanelPrefix + "Bg";
   if(ObjectFind(0, bg) < 0)
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER,    CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE,     width);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE,     height);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR,   C'30,30,40');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR,     clrDimGray);
   ObjectSetInteger(0, bg, OBJPROP_BACK,      false);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN,    true);

   CreateLabel(g_PanelPrefix + "Title", "RSI MTF Confluence",
               InpPanelX + 10, InpPanelY + 8, clrGold, 10, true);

   CreateLabel(g_PanelPrefix + "Tf1Lbl",
               StringFormat("RSI %s :", EnumToString(InpTF1)),
               InpPanelX + 10, InpPanelY + 32, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "Tf1Val", "---",
               InpPanelX + width - 80, InpPanelY + 32, InpColorTF1, 9, true);

   CreateLabel(g_PanelPrefix + "Tf2Lbl",
               StringFormat("RSI %s :", EnumToString(InpTF2)),
               InpPanelX + 10, InpPanelY + 50, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "Tf2Val", "---",
               InpPanelX + width - 80, InpPanelY + 50, InpColorTF2, 9, true);

   CreateLabel(g_PanelPrefix + "Tf3Lbl",
               StringFormat("RSI %s :", EnumToString(InpTF3)),
               InpPanelX + 10, InpPanelY + 68, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "Tf3Val", "---",
               InpPanelX + width - 80, InpPanelY + 68, InpColorTF3, 9, true);

   CreateLabel(g_PanelPrefix + "SigLbl", "Confluence :",
               InpPanelX + 10, InpPanelY + 95, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "Sig", "● AUCUNE",
               InpPanelX + width - 100, InpPanelY + 95, clrSilver, 10, true);

   // --- Ligne de séparation visuelle ---
   int yLvl = InpPanelY + 118;
   CreateLabel(g_PanelPrefix + "Sep", "─────────────────────────",
               InpPanelX + 10, yLvl, clrDimGray, 8, false);
   yLvl += 16;

   CreateLabel(g_PanelPrefix + "EntryLbl", "Entry :",
               InpPanelX + 10, yLvl, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "EntryVal", "---",
               InpPanelX + width - 100, yLvl, clrSilver, 9, true);
   yLvl += 18;

   CreateLabel(g_PanelPrefix + "SLLbl", "SL :",
               InpPanelX + 10, yLvl, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "SLVal", "---",
               InpPanelX + width - 100, yLvl, clrSilver, 9, true);
   yLvl += 18;

   CreateLabel(g_PanelPrefix + "TP1Lbl", "TP1 :",
               InpPanelX + 10, yLvl, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "TP1Val", "---",
               InpPanelX + width - 100, yLvl, clrSilver, 9, true);
   yLvl += 18;

   CreateLabel(g_PanelPrefix + "TP2Lbl", "TP2 :",
               InpPanelX + 10, yLvl, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "TP2Val", "---",
               InpPanelX + width - 100, yLvl, clrSilver, 9, true);
   yLvl += 18;

   CreateLabel(g_PanelPrefix + "TP3Lbl", "TP3 :",
               InpPanelX + 10, yLvl, clrWhiteSmoke, 9, false);
   CreateLabel(g_PanelPrefix + "TP3Val", "---",
               InpPanelX + width - 100, yLvl, clrSilver, 9, true);

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Mise à jour du panneau                                            |
//+------------------------------------------------------------------+
void UpdatePanel()
{
   // Lire les dernières valeurs fermées
   double v1[1], v2[1], v3[1];
   if(CopyBuffer(g_HandleRsiTF1, 0, 1, 1, v1) != 1) return;
   if(CopyBuffer(g_HandleRsiTF2, 0, 1, 1, v2) != 1) return;
   if(CopyBuffer(g_HandleRsiTF3, 0, 1, 1, v3) != 1) return;

   ObjectSetString(0, g_PanelPrefix + "Tf1Val", OBJPROP_TEXT, DoubleToString(v1[0], 1));
   ObjectSetString(0, g_PanelPrefix + "Tf2Val", OBJPROP_TEXT, DoubleToString(v2[0], 1));
   ObjectSetString(0, g_PanelPrefix + "Tf3Val", OBJPROP_TEXT, DoubleToString(v3[0], 1));

   // Déterminer la confluence
   string sig;
   color  sig_color;
   if(v1[0] < InpSeuilSurvente && v2[0] < InpSeuilSurvente && v3[0] < InpSeuilSurvente)
   {
      sig = "● SURVENTE (3TF)";
      sig_color = clrLime;
   }
   else if(v1[0] > InpSeuilSurachat && v2[0] > InpSeuilSurachat && v3[0] > InpSeuilSurachat)
   {
      sig = "● SURACHAT (3TF)";
      sig_color = clrRed;
   }
   else
   {
      sig = "● AUCUNE";
      sig_color = clrSilver;
   }
   ObjectSetString(0,  g_PanelPrefix + "Sig",OBJPROP_TEXT,  sig);
   ObjectSetInteger(0, g_PanelPrefix + "Sig", OBJPROP_COLOR, sig_color);

   // --- SL / TP ---
   if(g_SignalDir != 0)
   {
      ObjectSetString(0,  g_PanelPrefix + "EntryVal", OBJPROP_TEXT, DoubleToString(g_Entry, _Digits));
      ObjectSetInteger(0, g_PanelPrefix + "EntryVal", OBJPROP_COLOR, clrWhite);

      ObjectSetString(0,  g_PanelPrefix + "SLVal",  OBJPROP_TEXT, DoubleToString(g_SL,  _Digits));
      ObjectSetInteger(0, g_PanelPrefix + "SLVal",  OBJPROP_COLOR, clrRed);

      ObjectSetString(0,  g_PanelPrefix + "TP1Val", OBJPROP_TEXT, DoubleToString(g_TP1, _Digits));
      ObjectSetInteger(0, g_PanelPrefix + "TP1Val", OBJPROP_COLOR, clrLime);

      ObjectSetString(0,  g_PanelPrefix + "TP2Val", OBJPROP_TEXT, DoubleToString(g_TP2, _Digits));
      ObjectSetInteger(0, g_PanelPrefix + "TP2Val", OBJPROP_COLOR, clrLime);

      ObjectSetString(0,  g_PanelPrefix + "TP3Val", OBJPROP_TEXT, DoubleToString(g_TP3, _Digits));
      ObjectSetInteger(0, g_PanelPrefix + "TP3Val", OBJPROP_COLOR, clrLime);
   }
   else
   {
      ObjectSetString(0,  g_PanelPrefix + "EntryVal", OBJPROP_TEXT, "---");
      ObjectSetInteger(0, g_PanelPrefix + "EntryVal", OBJPROP_COLOR, clrSilver);
      ObjectSetString(0,  g_PanelPrefix + "SLVal",  OBJPROP_TEXT, "---");
      ObjectSetInteger(0, g_PanelPrefix + "SLVal",  OBJPROP_COLOR, clrSilver);
      ObjectSetString(0,  g_PanelPrefix + "TP1Val", OBJPROP_TEXT, "---");
      ObjectSetInteger(0, g_PanelPrefix + "TP1Val", OBJPROP_COLOR, clrSilver);
      ObjectSetString(0,  g_PanelPrefix + "TP2Val", OBJPROP_TEXT, "---");
      ObjectSetInteger(0, g_PanelPrefix + "TP2Val", OBJPROP_COLOR, clrSilver);
      ObjectSetString(0,  g_PanelPrefix + "TP3Val", OBJPROP_TEXT, "---");
      ObjectSetInteger(0, g_PanelPrefix + "TP3Val", OBJPROP_COLOR, clrSilver);
   }
}

//+------------------------------------------------------------------+
//| Helper : création d'un label                                      |
//+------------------------------------------------------------------+
void CreateLabel(const string name, const string text,
                 const int x, const int y,
                 const color clr, const int size, const bool bold)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER,    CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0,  name,OBJPROP_TEXT,      text);
   ObjectSetString(0,  name,OBJPROP_FONT,      bold ? "Arial Bold" : "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  size);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_BACK,      false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,    true);
}
//+------------------------------------------------------------------+
