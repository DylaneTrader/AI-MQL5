//+------------------------------------------------------------------+
//|                                            ICT_Structures.mq5    |
//|                                      Copyright 2026, ICT Trader  |
//+------------------------------------------------------------------+
//| Version 2.10 — Indicateur ICT / SMC complet                      |
//|   - Swings + structure HH/HL/LH/LL                               |
//|   - CHoCH / MSS (Break of Structure)                             |
//|   - Order Blocks (bullish / bearish) avec extension dynamique    |
//|   - Breaker Blocks (OB cassés → zone inversée)                   |
//|   - Fair Value Gaps (avec statut mitigation)                     |
//|   - Inverse FVG (FVG comblés → zone inversée)                    |
//|   - Filtrage mitigations + seuil configurable (High/Mid/Low)     |
//|   - EQH / EQL (équal highs/lows)                                 |
//|   - BSL / SSL (swings hiérarchisés par TF)                       |
//|   - Premium / Discount / Equilibrium 50%                         |
//|   - Kill Zones (Asian / London / NY AM / London Close / NY PM)   |
//|   - Multi-timeframe : bias H4 / H1 projeté sur le chart courant  |
//|   - Plan de trade auto (Entry / SL / TP1-TP3) sur ≥ N confluences|
//|   - Panneau enrichi (bias, zone, KZ, score, POI proches)         |
//|   - Alertes popup / sound / email / push avec filtre KZ & score  |
//|   - Export JSON optionnel (compatible skill ict-xauusd-trader)   |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, ICT Trader"
#property link      ""
#property version   "2.10"
#property description "Indicateur ICT/SMC multi-TF : Structures, OB, BB, FVG, IFVG, EQH/EQL, Premium/Discount, Kill Zones, Plan de trade."
#property strict

#property indicator_chart_window
#property indicator_buffers 2
#property indicator_plots   2

#property indicator_label1  "Swing High"
#property indicator_type1   DRAW_ARROW
#property indicator_color1  clrOrangeRed
#property indicator_width1  1

#property indicator_label2  "Swing Low"
#property indicator_type2   DRAW_ARROW
#property indicator_color2  clrDodgerBlue
#property indicator_width2  1

//+------------------------------------------------------------------+
//| Énumérations                                                      |
//+------------------------------------------------------------------+
enum ENUM_DISPLAY_MODE
{
   DISPLAY_CHART_ONLY = 0,   // Chart seulement
   DISPLAY_PANEL_ONLY = 1,   // Panneau seulement
   DISPLAY_BOTH       = 2    // Les deux
};

enum ENUM_POI_ZONE_STYLE
{
   ZONE_SOLID       = 0,     // Rempli plein
   ZONE_TRANSPARENT = 1      // Bordure + remplissage léger
};

enum ENUM_SL_MODE
{
   SL_STRUCTURE  = 0,        // Structurel (swing range)
   SL_ATR        = 1,        // ATR pur
   SL_HYBRID     = 2         // Hybride (max structure & ATR)
};

enum ENUM_MITIGATION_TOUCH
{
   MITIG_TOUCH_HIGH   = 0,   // Touche le High de la zone
   MITIG_TOUCH_MIDDLE = 1,   // Touche le 50% de la zone
   MITIG_TOUCH_LOW    = 2    // Touche le Low de la zone
};

//+------------------------------------------------------------------+
//| Paramètres d'entrée                                               |
//+------------------------------------------------------------------+
input group          "=== Détection des structures ==="
input int            InpSwingLookback     = 2;          // Lookback swing (2=HTF, 3=LTF bruité)
input int            InpScanBars          = 600;        // Nombre de bougies à scanner
input int            InpMaxOB             = 6;          // Max Order Blocks affichés
input int            InpMaxFVG            = 8;          // Max FVG affichés
input int            InpMaxBB             = 4;          // Max Breaker Blocks affichés
input int            InpMaxIFVG           = 4;          // Max Inverse FVG affichés
input double         InpEQTolerancePips   = 3.0;        // Tolérance EQH/EQL (pips)
input int            InpMaxSwingsDrawn    = 6;          // Max flèches swing (0 = toutes)

input group          "=== Affichage zones ==="
input bool           InpShowOB            = true;       // Afficher Order Blocks
input bool           InpShowFVG           = true;       // Afficher Fair Value Gaps
input bool           InpShowBB            = true;       // Afficher Breaker Blocks
input bool           InpShowIFVG          = true;       // Afficher Inverse FVG
input bool           InpShowEQ            = true;       // Afficher EQH / EQL
input bool           InpShowSwings        = true;       // Afficher flèches swings
input bool           InpShowBOS           = true;       // Afficher BOS / CHoCH / MSS
input bool           InpShowPremDisc      = true;       // Afficher Premium/Discount + 50%
input bool           InpShowKillZones     = true;       // Ombrer les Kill Zones
input bool           InpShowPlan          = true;       // Tracer plan de trade auto
input bool           InpExtendZones       = true;       // Étendre les zones à droite
input ENUM_POI_ZONE_STYLE InpZoneStyle    = ZONE_TRANSPARENT; // Style des zones
input int            InpZoneBorderWidth   = 1;          // Épaisseur bordure zones

input group          "=== Affichage mitigations ==="
input bool           InpShowMitigatedOB   = true;       // Afficher OB mitigés
input bool           InpShowMitigatedFVG  = true;       // Afficher FVG mitigés (partiels)
input bool           InpShowMitigatedBB   = false;      // Afficher BB mitigés
input bool           InpShowMitigatedIFVG = false;      // Afficher IFVG mitigés

input group          "=== Seuil de mitigation ==="
input ENUM_MITIGATION_TOUCH InpMitigOB_Bull  = MITIG_TOUCH_HIGH;   // Mitigation OB Bullish
input ENUM_MITIGATION_TOUCH InpMitigOB_Bear  = MITIG_TOUCH_LOW;    // Mitigation OB Bearish
input ENUM_MITIGATION_TOUCH InpMitigFVG_Bull = MITIG_TOUCH_MIDDLE; // Mitigation FVG Bullish
input ENUM_MITIGATION_TOUCH InpMitigFVG_Bear = MITIG_TOUCH_MIDDLE; // Mitigation FVG Bearish
input ENUM_MITIGATION_TOUCH InpMitigBB_Bull  = MITIG_TOUCH_HIGH;   // Mitigation BB Bullish
input ENUM_MITIGATION_TOUCH InpMitigBB_Bear  = MITIG_TOUCH_LOW;    // Mitigation BB Bearish

input group          "=== Palette (fond blanc / pastel) ==="
input color          InpColorBullOB       = C'200,225,255';  // OB Bullish (bleu pastel)
input color          InpColorBearOB       = C'255,210,210';  // OB Bearish (rose pastel)
input color          InpColorBullFVG      = C'210,245,210';  // FVG Bullish (vert pastel)
input color          InpColorBearFVG      = C'255,235,200';  // FVG Bearish (pêche pastel)
input color          InpColorBullBB       = C'160,200,240';  // BB Bullish (bleu acier)
input color          InpColorBearBB       = C'240,180,180';  // BB Bearish (rose saumon)
input color          InpColorBullIFVG     = C'180,230,180';  // IFVG Bullish (vert doux)
input color          InpColorBearIFVG     = C'230,200,170';  // IFVG Bearish (beige doré)
input color          InpColorEQH          = C'220,190,120';  // EQH (or doux)
input color          InpColorEQL          = C'160,220,220';  // EQL (cyan doux)
input color          InpColorBOS          = C'240,220,140';  // BOS/CHoCH/MSS (jaune doux)
input color          InpColorPremium      = C'255,230,230';  // Zone premium (rose très clair)
input color          InpColorDiscount     = C'230,250,230';  // Zone discount (vert très clair)
input color          InpColorEquilibrium  = C'180,180,180';  // Ligne 50% (gris moyen)
input color          InpColorKZAsian      = C'235,235,245';  // KZ Asian (gris lavande)
input color          InpColorKZLondon     = C'220,235,250';  // KZ London (bleu très clair)
input color          InpColorKZNY         = C'250,240,225';  // KZ NY (beige clair)

input group          "=== Multi-timeframe ==="
input bool           InpUseMTF            = true;       // Activer analyse MTF
input ENUM_TIMEFRAMES InpTF_HTF1          = PERIOD_H1;  // TF intermédiaire
input ENUM_TIMEFRAMES InpTF_HTF2          = PERIOD_H4;  // TF élevé
input int            InpHTFLookback       = 2;          // Lookback swings HTF
input int            InpHTFScanBars       = 200;        // Bougies HTF à scanner

input group          "=== Plan de trade automatique ==="
input int            InpMinConfluences    = 3;          // Score min pour générer un plan
input double         InpRiskRewardTP1     = 1.0;        // RR TP1
input double         InpTPExtension       = 2.0;        // Extension TP3 (× SL distance)

input group          "=== Stop adaptatif ATR ==="
input ENUM_SL_MODE   InpSLMode            = SL_HYBRID;  // Mode de calcul du SL
input int            InpATRPeriod         = 14;         // Période ATR
input ENUM_TIMEFRAMES InpATRTimeframe     = PERIOD_CURRENT; // Timeframe ATR
input double         InpATRMultSL         = 1.5;        // Multiplicateur ATR pour SL

input group          "=== Fuseau horaire ==="
input int            InpGMTOffset         = 0;          // Décalage GMT du serveur (heures)

input group          "=== Mode d'affichage ==="
input ENUM_DISPLAY_MODE InpDisplayMode    = DISPLAY_BOTH;   // Mode d'affichage
input int            InpPanelX            = 20;         // Panneau : position X
input int            InpPanelY            = 30;         // Panneau : position Y
input int            InpPanelWidth        = 280;        // Panneau : largeur

input group          "=== Alertes ==="
input bool           InpAlertOnOB         = true;       // Alerte nouveau OB
input bool           InpAlertOnFVG        = false;      // Alerte nouveau FVG
input bool           InpAlertOnSweep      = true;       // Alerte sweep EQH/EQL
input bool           InpAlertOnCHoCH      = true;       // Alerte CHoCH / MSS
input bool           InpAlertOnPlan       = true;       // Alerte plan de trade ≥ seuil
input bool           InpAlertOnlyInKZ     = false;      // Alertes uniquement en Kill Zone
input bool           InpAlertPopup        = true;       // Popup terminal
input bool           InpAlertSound        = false;      // Jouer un son
input string         InpAlertSoundFile    = "alert.wav";// Fichier son
input bool           InpAlertEmail        = false;      // Email
input bool           InpAlertPush         = false;      // Notification mobile

input group          "=== Export ==="
input bool           InpExportJSON        = false;      // Exporter les structures en JSON
input string         InpJSONFilename      = "ict_structures.json"; // Fichier JSON (MQL5/Files/)

//+------------------------------------------------------------------+
//| Structures internes                                               |
//+------------------------------------------------------------------+
struct Swing
{
   int      idx;
   datetime time;
   double   price;
   bool     is_high;
   string   label;   // HH / HL / LH / LL
};

struct OrderBlock
{
   int      idx;
   datetime time;
   double   low;
   double   high;
   bool     is_bullish;
   bool     mitigated;
};

struct FVGZone
{
   int      idx;
   datetime time;
   double   bottom;
   double   top;
   bool     is_bullish;
   int      status;  // 0=intact, 1=partiel, 2=comblé
};

//+------------------------------------------------------------------+
//| Buffers & état global                                             |
//+------------------------------------------------------------------+
double   g_SwingHigh[];
double   g_SwingLow[];

string   g_ObjPrefix       = "ICT_";
string   g_PanelPrefix     = "ICTPanel_";
string   g_PlanPrefix      = "ICTPlan_";
string   g_KZPrefix        = "ICTKZ_";

datetime g_LastProcessedBar = 0;
double   g_PipValue        = 0.0;

// Swings courants
Swing        g_SwingsHigh[];
Swing        g_SwingsLow[];
OrderBlock   g_OBs[];
FVGZone      g_FVGs[];
OrderBlock   g_BBs[];     // Breaker Blocks
FVGZone      g_IFVGs[];   // Inverse FVGs

// Bias & zones
int      g_BiasLTF   = 0;     // +1/-1/0
int      g_BiasHTF1  = 0;
int      g_BiasHTF2  = 0;
double   g_RangeHigh = 0.0;
double   g_RangeLow  = 0.0;
double   g_Equilibrium = 0.0;
string   g_Zone      = "---"; // Premium / Discount / Equilibrium

// Dernier event
string   g_LastEvent = "---";
datetime g_LastEventTime = 0;

// ATR
int      g_HandleATR = INVALID_HANDLE;
double   g_LastATR   = 0.0;    // Dernière valeur ATR lue

// Plan de trade
bool     g_PlanActive = false;
int      g_PlanDirection = 0;  // +1 BUY / -1 SELL
double   g_PlanEntry = 0.0;
double   g_PlanSL    = 0.0;
double   g_PlanSLStruct = 0.0;  // SL structurel (pour affichage)
double   g_PlanSLATR    = 0.0;  // SL ATR (pour affichage)
double   g_PlanTP1   = 0.0;
double   g_PlanTP2   = 0.0;
double   g_PlanTP3   = 0.0;
int      g_PlanScore = 0;
string   g_PlanReason = "";
string   g_PlanSLMode = "---";  // Mode SL utilisé pour le panneau

// Flags de confluence (pour affichage panneau)
bool     g_ConfBias    = false;
bool     g_ConfOB      = false;
bool     g_ConfFVG     = false;
bool     g_ConfBB      = false;
bool     g_ConfIFVG    = false;
bool     g_ConfKZ      = false;
bool     g_ConfZone    = false;
bool     g_ConfSweep   = false;
bool     g_ConfBOS     = false;

// Kill zone courante
string   g_CurrentKZ = "Hors KZ";

// Anti-spam alertes
datetime g_LastAlertOB     = 0;
datetime g_LastAlertFVG    = 0;
datetime g_LastAlertSweep  = 0;
datetime g_LastAlertCHoCH  = 0;
datetime g_LastAlertPlan   = 0;

//+------------------------------------------------------------------+
//| OnInit                                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   if(InpSwingLookback < 1 || InpSwingLookback > 10)
   {
      Print("Erreur : InpSwingLookback doit être entre 1 et 10.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpScanBars < 50)
   {
      Print("Erreur : InpScanBars >= 50 requis.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMinConfluences < 1 || InpMinConfluences > 7)
   {
      Print("Erreur : InpMinConfluences entre 1 et 7.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   SetIndexBuffer(0, g_SwingHigh, INDICATOR_DATA);
   SetIndexBuffer(1, g_SwingLow,  INDICATOR_DATA);
   PlotIndexSetInteger(0, PLOT_ARROW, 234);
   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetDouble(0,  PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(1,  PLOT_EMPTY_VALUE, EMPTY_VALUE);

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_PipValue = (digits == 3 || digits == 5) ? point * 10.0 : point;

   if(InpDisplayMode == DISPLAY_PANEL_ONLY || !InpShowSwings)
   {
      PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE);
      PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_NONE);
   }

   // Handle ATR pour stop adaptatif
   g_HandleATR = iATR(_Symbol, InpATRTimeframe, InpATRPeriod);
   if(g_HandleATR == INVALID_HANDLE)
   {
      Print("Erreur création handle ATR : ", GetLastError());
      return(INIT_FAILED);
   }

   if(InpDisplayMode == DISPLAY_PANEL_ONLY || InpDisplayMode == DISPLAY_BOTH)
      CreatePanel();

   IndicatorSetString(INDICATOR_SHORTNAME,
                      StringFormat("ICT Struct v2 (sw=%d)", InpSwingLookback));
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| OnDeinit                                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_HandleATR != INVALID_HANDLE) IndicatorRelease(g_HandleATR);
   ObjectsDeleteAll(0, g_ObjPrefix);
   ObjectsDeleteAll(0, g_PanelPrefix);
   ObjectsDeleteAll(0, g_PlanPrefix);
   ObjectsDeleteAll(0, g_KZPrefix);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| OnCalculate                                                       |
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
   if(rates_total < InpSwingLookback * 2 + 5) return(0);

   if(prev_calculated == 0)
   {
      ArrayInitialize(g_SwingHigh, EMPTY_VALUE);
      ArrayInitialize(g_SwingLow,  EMPTY_VALUE);
   }

   int last_closed = rates_total - 2;
   if(last_closed < 0) return(rates_total);

   bool new_bar = (time[last_closed] != g_LastProcessedBar);

   if(new_bar || prev_calculated == 0)
   {
      ScanAll(rates_total, time, open, high, low, close);

      if(new_bar && g_LastProcessedBar != 0)
         DetectSignals(time, open, high, low, close, last_closed);

      BuildTradePlan(close[rates_total - 1]);

      if(InpShowPlan && g_PlanActive)
         DrawTradePlan(time[rates_total - 1]);
      else
         ObjectsDeleteAll(0, g_PlanPrefix);

      if(InpShowKillZones)
         DrawKillZones(time, high, low, rates_total);

      UpdateCurrentKillZone();

      if(InpExportJSON)
         ExportJSON();

      g_LastProcessedBar = time[last_closed];
   }

   if(InpDisplayMode == DISPLAY_PANEL_ONLY || InpDisplayMode == DISPLAY_BOTH)
      UpdatePanel(close[rates_total - 1]);

   return(rates_total);
}

//+------------------------------------------------------------------+
//| Scan global                                                       |
//+------------------------------------------------------------------+
void ScanAll(const int rates_total,
             const datetime &time[],
             const double &open[], const double &high[],
             const double &low[],  const double &close[])
{
   // Reset
   ArrayInitialize(g_SwingHigh, EMPTY_VALUE);
   ArrayInitialize(g_SwingLow,  EMPTY_VALUE);
   ArrayResize(g_SwingsHigh, 0);
   ArrayResize(g_SwingsLow,  0);
   ArrayResize(g_OBs, 0);
   ArrayResize(g_FVGs, 0);
   ArrayResize(g_BBs, 0);
   ArrayResize(g_IFVGs, 0);
   ObjectsDeleteAll(0, g_ObjPrefix);

   int window = MathMin(InpScanBars, rates_total - InpSwingLookback - 2);
   int start  = rates_total - window;
   if(start < InpSwingLookback) start = InpSwingLookback;

   // 1) Swings LTF
   DetectSwings(rates_total, start, time, high, low);

   // 2) Bias LTF + range + premium/discount
   ComputeBiasAndRange(high, low);

   // 3) Bias HTF (multi-TF)
   if(InpUseMTF)
   {
      g_BiasHTF1 = ComputeHTFBias(InpTF_HTF1);
      g_BiasHTF2 = ComputeHTFBias(InpTF_HTF2);
   }
   else
   {
      g_BiasHTF1 = 0;
      g_BiasHTF2 = 0;
   }

   // 4) Structure labels HH/HL/LH/LL + BOS/CHoCH/MSS
   LabelSwingsAndBOS(time);

   // 5) Order Blocks
   if(InpShowOB)
      DetectOrderBlocks(rates_total, start, time, open, high, low, close);

   // 6) FVG
   if(InpShowFVG)
      DetectFVG(rates_total, start, time, high, low);

   // 6b) Breaker Blocks
   if(InpShowBB)
      DetectBreakerBlocks(rates_total, start, time, open, high, low, close);

   // 6c) Inverse FVG
   if(InpShowIFVG)
      DetectIFVG(rates_total, start, time, high, low);

   // 7) EQH/EQL
   if(InpShowEQ)
      DetectEqualHL(time);

   // 8) Premium/Discount
   if(InpShowPremDisc)
      DrawPremiumDiscount(time, rates_total);

   // 9) Rendu flèches swings (limité à InpMaxSwingsDrawn)
   RenderSwingArrows(rates_total);
}

//+------------------------------------------------------------------+
//| Détection des swings (LTF courant)                                |
//+------------------------------------------------------------------+
void DetectSwings(const int rates_total, const int start,
                  const datetime &time[],
                  const double &high[], const double &low[])
{
   for(int i = start; i <= rates_total - 1 - InpSwingLookback; i++)
   {
      if(IsSwingHigh(i, high, InpSwingLookback))
      {
         Swing s;
         s.idx = i; s.time = time[i]; s.price = high[i];
         s.is_high = true; s.label = "";
         int n = ArraySize(g_SwingsHigh);
         ArrayResize(g_SwingsHigh, n + 1);
         g_SwingsHigh[n] = s;
      }
      if(IsSwingLow(i, low, InpSwingLookback))
      {
         Swing s;
         s.idx = i; s.time = time[i]; s.price = low[i];
         s.is_high = false; s.label = "";
         int n = ArraySize(g_SwingsLow);
         ArrayResize(g_SwingsLow, n + 1);
         g_SwingsLow[n] = s;
      }
   }
}

bool IsSwingHigh(const int i, const double &high[], const int lb)
{
   for(int k = 1; k <= lb; k++)
   {
      if(high[i] <= high[i - k]) return(false);
      if(high[i] <= high[i + k]) return(false);
   }
   return(true);
}

bool IsSwingLow(const int i, const double &low[], const int lb)
{
   for(int k = 1; k <= lb; k++)
   {
      if(low[i] >= low[i - k]) return(false);
      if(low[i] >= low[i + k]) return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| Bias LTF + range Premium/Discount                                 |
//+------------------------------------------------------------------+
void ComputeBiasAndRange(const double &high[], const double &low[])
{
   int nh = ArraySize(g_SwingsHigh);
   int nl = ArraySize(g_SwingsLow);

   // Range = dernier swing high / swing low récents
   g_RangeHigh = (nh > 0) ? g_SwingsHigh[nh - 1].price : 0.0;
   g_RangeLow  = (nl > 0) ? g_SwingsLow[nl - 1].price  : 0.0;
   if(g_RangeHigh > 0.0 && g_RangeLow > 0.0)
      g_Equilibrium = (g_RangeHigh + g_RangeLow) / 2.0;
   else
      g_Equilibrium = 0.0;

   if(nh >= 2 && nl >= 2)
   {
      bool HH = g_SwingsHigh[nh - 1].price > g_SwingsHigh[nh - 2].price;
      bool HL = g_SwingsLow [nl - 1].price > g_SwingsLow [nl - 2].price;
      bool LH = g_SwingsHigh[nh - 1].price < g_SwingsHigh[nh - 2].price;
      bool LL = g_SwingsLow [nl - 1].price < g_SwingsLow [nl - 2].price;
      if(HH && HL)      g_BiasLTF = +1;
      else if(LL && LH) g_BiasLTF = -1;
      else              g_BiasLTF = 0;
   }
   else g_BiasLTF = 0;
}

//+------------------------------------------------------------------+
//| Bias HTF via CopyRates (timeframe supérieur)                      |
//+------------------------------------------------------------------+
int ComputeHTFBias(const ENUM_TIMEFRAMES tf)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, false);
   int copied = CopyRates(_Symbol, tf, 0, InpHTFScanBars, rates);
   if(copied < InpHTFLookback * 2 + 5) return(0);

   int nh = 0, nl = 0;
   double last_sh_0 = 0.0, last_sh_1 = 0.0;
   double last_sl_0 = 0.0, last_sl_1 = 0.0;

   for(int i = InpHTFLookback; i <= copied - 1 - InpHTFLookback; i++)
   {
      bool is_sh = true, is_sl = true;
      for(int k = 1; k <= InpHTFLookback; k++)
      {
         if(rates[i].high <= rates[i - k].high || rates[i].high <= rates[i + k].high) is_sh = false;
         if(rates[i].low  >= rates[i - k].low  || rates[i].low  >= rates[i + k].low)  is_sl = false;
      }
      if(is_sh)
      {
         last_sh_1 = last_sh_0;
         last_sh_0 = rates[i].high;
         nh++;
      }
      if(is_sl)
      {
         last_sl_1 = last_sl_0;
         last_sl_0 = rates[i].low;
         nl++;
      }
   }

   if(nh < 2 || nl < 2) return(0);
   bool HH = last_sh_0 > last_sh_1;
   bool HL = last_sl_0 > last_sl_1;
   bool LH = last_sh_0 < last_sh_1;
   bool LL = last_sl_0 < last_sl_1;
   if(HH && HL) return(+1);
   if(LL && LH) return(-1);
   return(0);
}

//+------------------------------------------------------------------+
//| Labellisation HH/HL/LH/LL + détection BOS / CHoCH / MSS           |
//+------------------------------------------------------------------+
void LabelSwingsAndBOS(const datetime &time[])
{
   int nh = ArraySize(g_SwingsHigh);
   int nl = ArraySize(g_SwingsLow);

   for(int i = 0; i < nh; i++)
   {
      if(i == 0) { g_SwingsHigh[i].label = "H"; continue; }
      g_SwingsHigh[i].label = (g_SwingsHigh[i].price > g_SwingsHigh[i - 1].price) ? "HH" : "LH";
   }
   for(int i = 0; i < nl; i++)
   {
      if(i == 0) { g_SwingsLow[i].label = "L"; continue; }
      g_SwingsLow[i].label = (g_SwingsLow[i].price > g_SwingsLow[i - 1].price) ? "HL" : "LL";
   }

   if(!InpShowBOS) return;

   // Détection BOS/CHoCH/MSS par analyse de la séquence
   // - BOS : cassure d'un HH précédent dans la même direction
   // - CHoCH : première cassure contre la tendance
   // - MSS : seconde cassure qui confirme le renversement
   // Implémentation simplifiée : on marque la dernière cassure significative
   int idx_last = nh + nl;
   if(idx_last < 2) return;

   // Rassembler par ordre chronologique
   int all_size = nh + nl;
   int    all_idx[];  double all_price[];  bool all_is_high[];
   ArrayResize(all_idx, all_size); ArrayResize(all_price, all_size); ArrayResize(all_is_high, all_size);
   int a = 0, b = 0, k = 0;
   while(a < nh && b < nl)
   {
      if(g_SwingsHigh[a].idx < g_SwingsLow[b].idx)
      {
         all_idx[k] = g_SwingsHigh[a].idx;
         all_price[k] = g_SwingsHigh[a].price;
         all_is_high[k] = true;
         a++;
      }
      else
      {
         all_idx[k] = g_SwingsLow[b].idx;
         all_price[k] = g_SwingsLow[b].price;
         all_is_high[k] = false;
         b++;
      }
      k++;
   }
   while(a < nh) { all_idx[k] = g_SwingsHigh[a].idx; all_price[k] = g_SwingsHigh[a].price; all_is_high[k] = true;  a++; k++; }
   while(b < nl) { all_idx[k] = g_SwingsLow[b].idx;  all_price[k] = g_SwingsLow[b].price;  all_is_high[k] = false; b++; k++; }

   // Marquer les 3 derniers events significatifs max
   int drawn = 0;
   int trend = 0;   // suit la tendance locale
   for(int i = 2; i < all_size && drawn < 3; i++)
   {
      if(all_is_high[i])
      {
         // chercher le HH précédent
         for(int j = i - 1; j >= 0; j--)
         {
            if(all_is_high[j])
            {
               if(all_price[i] > all_price[j])
               {
                  string tag = (trend >= 0) ? "BOS" : "CHoCH";
                  if(trend < 0) trend = +1;
                  DrawBOS(time, all_idx[j], all_price[j], all_idx[i], tag + "↑");
                  drawn++;
               }
               break;
            }
         }
      }
      else
      {
         for(int j = i - 1; j >= 0; j--)
         {
            if(!all_is_high[j])
            {
               if(all_price[i] < all_price[j])
               {
                  string tag = (trend <= 0) ? "BOS" : "CHoCH";
                  if(trend > 0) trend = -1;
                  DrawBOS(time, all_idx[j], all_price[j], all_idx[i], tag + "↓");
                  drawn++;
               }
               break;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Order Blocks (avec statut mitigé / non mitigé)                    |
//+------------------------------------------------------------------+
void DetectOrderBlocks(const int rates_total, const int start,
                       const datetime &time[],
                       const double &open[], const double &high[],
                       const double &low[],  const double &close[])
{
   int drawn = 0;
   for(int i = rates_total - 3; i >= start && drawn < InpMaxOB; i--)
   {
      bool is_red   = close[i] < open[i];
      bool is_green = close[i] > open[i];

      // Bullish OB
      if(is_red)
      {
         double imp_high = high[i + 1];
         if(i + 2 < rates_total) imp_high = MathMax(imp_high, high[i + 2]);
         if(BreaksAboveRecentSwing(i, imp_high))
         {
            bool mitig = IsMitigated(i + 2, rates_total - 2, low[i], high[i], low, high, false, InpMitigOB_Bull);
            if(!mitig || InpShowMitigatedOB)
            {
               OrderBlock ob;
               ob.idx = i; ob.time = time[i]; ob.low = low[i]; ob.high = high[i];
               ob.is_bullish = true; ob.mitigated = mitig;
               int n = ArraySize(g_OBs); ArrayResize(g_OBs, n + 1); g_OBs[n] = ob;
               DrawOB(ob, time, rates_total);
               drawn++;
            }
         }
      }
      // Bearish OB
      if(is_green && drawn < InpMaxOB)
      {
         double imp_low = low[i + 1];
         if(i + 2 < rates_total) imp_low = MathMin(imp_low, low[i + 2]);
         if(BreaksBelowRecentSwing(i, imp_low))
         {
            bool mitig = IsMitigated(i + 2, rates_total - 2, low[i], high[i], low, high, true, InpMitigOB_Bear);
            if(!mitig || InpShowMitigatedOB)
            {
               OrderBlock ob;
               ob.idx = i; ob.time = time[i]; ob.low = low[i]; ob.high = high[i];
               ob.is_bullish = false; ob.mitigated = mitig;
               int n = ArraySize(g_OBs); ArrayResize(g_OBs, n + 1); g_OBs[n] = ob;
               DrawOB(ob, time, rates_total);
               drawn++;
            }
         }
      }
   }
}

bool BreaksAboveRecentSwing(const int ob_idx, const double imp_high)
{
   for(int k = ArraySize(g_SwingsHigh) - 1; k >= 0; k--)
   {
      int s = g_SwingsHigh[k].idx;
      if(s >= ob_idx) continue;
      return(imp_high > g_SwingsHigh[k].price);
   }
   return(false);
}

bool BreaksBelowRecentSwing(const int ob_idx, const double imp_low)
{
   for(int k = ArraySize(g_SwingsLow) - 1; k >= 0; k--)
   {
      int s = g_SwingsLow[k].idx;
      if(s >= ob_idx) continue;
      return(imp_low < g_SwingsLow[k].price);
   }
   return(false);
}

double GetMitigThreshold(const double zone_low, const double zone_high,
                         const ENUM_MITIGATION_TOUCH touch)
{
   if(touch == MITIG_TOUCH_HIGH) return(zone_high);
   if(touch == MITIG_TOUCH_LOW)  return(zone_low);
   return((zone_high + zone_low) / 2.0);
}

bool IsMitigated(const int from, const int to,
                 const double zone_low, const double zone_high,
                 const double &low[], const double &high[],
                 const bool is_bearish,
                 const ENUM_MITIGATION_TOUCH touch = MITIG_TOUCH_HIGH)
{
   double threshold = GetMitigThreshold(zone_low, zone_high, touch);
   for(int i = from; i <= to; i++)
   {
      if(is_bearish)
      {
         if(high[i] >= threshold) return(true);
      }
      else
      {
         if(low[i] <= threshold) return(true);
      }
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Fair Value Gaps                                                   |
//+------------------------------------------------------------------+
void DetectFVG(const int rates_total, const int start,
               const datetime &time[],
               const double &high[], const double &low[])
{
   int drawn = 0;
   for(int i = rates_total - 2; i >= start + 2 && drawn < InpMaxFVG; i--)
   {
      int b1 = i - 2, b3 = i;
      if(b1 < 0) break;

      // FVG bullish
      if(low[b3] > high[b1])
      {
         double bottom = high[b1], top = low[b3];
         int status = FVGStatus(i + 1, rates_total - 2, bottom, top, high, low, true);
         if(status == 0 || (status == 1 && InpShowMitigatedFVG))
         {
            FVGZone f;
            f.idx = b1; f.time = time[b1]; f.bottom = bottom; f.top = top;
            f.is_bullish = true; f.status = status;
            int n = ArraySize(g_FVGs); ArrayResize(g_FVGs, n + 1); g_FVGs[n] = f;
            DrawFVG(f, time, rates_total);
            drawn++;
         }
      }
      // FVG bearish
      if(high[b3] < low[b1])
      {
         double bottom = high[b3], top = low[b1];
         int status = FVGStatus(i + 1, rates_total - 2, bottom, top, high, low, false);
         if(status == 0 || (status == 1 && InpShowMitigatedFVG))
         {
            FVGZone f;
            f.idx = b1; f.time = time[b1]; f.bottom = bottom; f.top = top;
            f.is_bullish = false; f.status = status;
            int n = ArraySize(g_FVGs); ArrayResize(g_FVGs, n + 1); g_FVGs[n] = f;
            DrawFVG(f, time, rates_total);
            drawn++;
         }
      }
   }
}

//! @return 0 = intact, 1 = partiellement comblé, 2 = totalement comblé
int FVGStatus(const int from, const int to, const double bottom, const double top,
              const double &high[], const double &low[],
              const bool is_bullish)
{
   ENUM_MITIGATION_TOUCH touch = is_bullish ? InpMitigFVG_Bull : InpMitigFVG_Bear;
   double threshold = GetMitigThreshold(bottom, top, touch);
   bool touched = false;
   for(int i = from; i <= to; i++)
   {
      if(low[i] <= bottom && high[i] >= top) return(2);
      if(is_bullish)
      {
         if(low[i] <= threshold) touched = true;
      }
      else
      {
         if(high[i] >= threshold) touched = true;
      }
   }
   return(touched ? 1 : 0);
}

//+------------------------------------------------------------------+
//| EQH / EQL                                                         |
//+------------------------------------------------------------------+
void DetectEqualHL(const datetime &time[])
{
   double tol = InpEQTolerancePips * g_PipValue;

   int nh = ArraySize(g_SwingsHigh);
   for(int i = 1; i < nh; i++)
   {
      if(MathAbs(g_SwingsHigh[i].price - g_SwingsHigh[i - 1].price) <= tol)
      {
         double lvl = (g_SwingsHigh[i].price + g_SwingsHigh[i - 1].price) / 2.0;
         DrawHLine(StringFormat("%sEQH_%d", g_ObjPrefix, g_SwingsHigh[i].idx),
                   g_SwingsHigh[i - 1].time, g_SwingsHigh[i].time,
                   lvl, InpColorEQH, "EQH", STYLE_DASHDOT);
      }
   }
   int nl = ArraySize(g_SwingsLow);
   for(int i = 1; i < nl; i++)
   {
      if(MathAbs(g_SwingsLow[i].price - g_SwingsLow[i - 1].price) <= tol)
      {
         double lvl = (g_SwingsLow[i].price + g_SwingsLow[i - 1].price) / 2.0;
         DrawHLine(StringFormat("%sEQL_%d", g_ObjPrefix, g_SwingsLow[i].idx),
                   g_SwingsLow[i - 1].time, g_SwingsLow[i].time,
                   lvl, InpColorEQL, "EQL", STYLE_DASHDOT);
      }
   }
}

//+------------------------------------------------------------------+
//| Premium / Discount / Equilibrium                                  |
//+------------------------------------------------------------------+
void DrawPremiumDiscount(const datetime &time[], const int rates_total)
{
   if(g_RangeHigh <= 0.0 || g_RangeLow <= 0.0) return;

   datetime t_start = time[MathMax(0, rates_total - InpScanBars)];
   datetime t_end   = time[rates_total - 1];

   // Rectangle Premium (haut)
   string bg_prem = g_ObjPrefix + "Premium";
   if(ObjectFind(0, bg_prem) < 0)
      ObjectCreate(0, bg_prem, OBJ_RECTANGLE, 0, t_start, g_Equilibrium, t_end, g_RangeHigh);
   else
   {
      ObjectSetInteger(0, bg_prem, OBJPROP_TIME, 0, t_start);
      ObjectSetDouble(0,  bg_prem, OBJPROP_PRICE,0, g_Equilibrium);
      ObjectSetInteger(0, bg_prem, OBJPROP_TIME, 1, t_end);
      ObjectSetDouble(0,  bg_prem, OBJPROP_PRICE,1, g_RangeHigh);
   }
   ObjectSetInteger(0, bg_prem, OBJPROP_COLOR,     InpColorPremium);
   ObjectSetInteger(0, bg_prem, OBJPROP_FILL,      true);
   ObjectSetInteger(0, bg_prem, OBJPROP_BACK,      true);
   ObjectSetInteger(0, bg_prem, OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0, bg_prem, OBJPROP_HIDDEN,    true);
   ObjectSetInteger(0, bg_prem, OBJPROP_WIDTH,     1);

   // Rectangle Discount (bas)
   string bg_disc = g_ObjPrefix + "Discount";
   if(ObjectFind(0, bg_disc) < 0)
      ObjectCreate(0, bg_disc, OBJ_RECTANGLE, 0, t_start, g_RangeLow, t_end, g_Equilibrium);
   else
   {
      ObjectSetInteger(0, bg_disc, OBJPROP_TIME, 0, t_start);
      ObjectSetDouble(0,  bg_disc, OBJPROP_PRICE,0, g_RangeLow);
      ObjectSetInteger(0, bg_disc, OBJPROP_TIME, 1, t_end);
      ObjectSetDouble(0,  bg_disc, OBJPROP_PRICE,1, g_Equilibrium);
   }
   ObjectSetInteger(0, bg_disc, OBJPROP_COLOR,     InpColorDiscount);
   ObjectSetInteger(0, bg_disc, OBJPROP_FILL,      true);
   ObjectSetInteger(0, bg_disc, OBJPROP_BACK,      true);
   ObjectSetInteger(0, bg_disc, OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0, bg_disc, OBJPROP_HIDDEN,    true);
   ObjectSetInteger(0, bg_disc, OBJPROP_WIDTH,     1);

   // Ligne Equilibrium 50%
   DrawHLine(g_ObjPrefix + "Eq50", t_start, t_end, g_Equilibrium,
             InpColorEquilibrium, "EQ 50%", STYLE_DOT);
}

//+------------------------------------------------------------------+
//| Détermine la zone du prix courant                                 |
//+------------------------------------------------------------------+
void UpdateZone(const double price)
{
   if(g_Equilibrium <= 0.0) { g_Zone = "---"; return; }
   double tol = 0.1 * (g_RangeHigh - g_RangeLow);
   if(price > g_Equilibrium + tol) g_Zone = "Premium";
   else if(price < g_Equilibrium - tol) g_Zone = "Discount";
   else g_Zone = "Equilibrium";
}

//+------------------------------------------------------------------+
//| Rendu des flèches swing (limité aux N plus récents)               |
//+------------------------------------------------------------------+
void RenderSwingArrows(const int rates_total)
{
   if(!InpShowSwings) return;
   int nh = ArraySize(g_SwingsHigh);
   int nl = ArraySize(g_SwingsLow);

   int keep_h = (InpMaxSwingsDrawn > 0) ? MathMin(InpMaxSwingsDrawn, nh) : nh;
   int keep_l = (InpMaxSwingsDrawn > 0) ? MathMin(InpMaxSwingsDrawn, nl) : nl;

   for(int i = nh - keep_h; i < nh; i++)
   {
      int idx = g_SwingsHigh[i].idx;
      if(idx >= 0 && idx < rates_total)
         g_SwingHigh[idx] = g_SwingsHigh[i].price;

      // Label texte à côté
      string name = StringFormat("%sSHlbl_%d", g_ObjPrefix, idx);
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_TEXT, 0, g_SwingsHigh[i].time, g_SwingsHigh[i].price);
      ObjectSetInteger(0, name, OBJPROP_TIME, 0, g_SwingsHigh[i].time);
      ObjectSetDouble(0,  name, OBJPROP_PRICE,0, g_SwingsHigh[i].price);
      ObjectSetString(0,  name, OBJPROP_TEXT,     g_SwingsHigh[i].label);
      ObjectSetString(0,  name, OBJPROP_FONT,     "Arial Bold");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, name, OBJPROP_COLOR,    InpColorBearOB);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR,   ANCHOR_LEFT_LOWER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN,   true);
   }
   for(int i = nl - keep_l; i < nl; i++)
   {
      int idx = g_SwingsLow[i].idx;
      if(idx >= 0 && idx < rates_total)
         g_SwingLow[idx] = g_SwingsLow[i].price;

      string name = StringFormat("%sSLlbl_%d", g_ObjPrefix, idx);
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_TEXT, 0, g_SwingsLow[i].time, g_SwingsLow[i].price);
      ObjectSetInteger(0, name, OBJPROP_TIME, 0, g_SwingsLow[i].time);
      ObjectSetDouble(0,  name, OBJPROP_PRICE,0, g_SwingsLow[i].price);
      ObjectSetString(0,  name, OBJPROP_TEXT,     g_SwingsLow[i].label);
      ObjectSetString(0,  name, OBJPROP_FONT,     "Arial Bold");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, name, OBJPROP_COLOR,    InpColorBullOB);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR,   ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN,   true);
   }
}

//+------------------------------------------------------------------+
//| Rendu : Order Block                                               |
//+------------------------------------------------------------------+
void DrawOB(const OrderBlock &ob, const datetime &time[], const int rates_total)
{
   string name = StringFormat("%sOB_%s_%d", g_ObjPrefix,
                              ob.is_bullish ? "Bull" : "Bear", ob.idx);
   datetime t2 = InpExtendZones
                 ? time[rates_total - 1]
                 : time[MathMin(ob.idx + 30, rates_total - 1)];

   color clr = ob.is_bullish ? InpColorBullOB : InpColorBearOB;
   string tag = StringFormat("OB%s%s",
                             ob.is_bullish ? "+" : "-",
                             ob.mitigated ? " (mit)" : "");

   DrawZoneRect(name, ob.time, ob.low, t2, ob.high, clr, tag, ob.mitigated);
}

//+------------------------------------------------------------------+
//| Rendu : FVG                                                       |
//+------------------------------------------------------------------+
void DrawFVG(const FVGZone &f, const datetime &time[], const int rates_total)
{
   string name = StringFormat("%sFVG_%s_%d", g_ObjPrefix,
                              f.is_bullish ? "Bull" : "Bear", f.idx);
   datetime t2 = InpExtendZones
                 ? time[rates_total - 1]
                 : time[MathMin(f.idx + 25, rates_total - 1)];

   color clr = f.is_bullish ? InpColorBullFVG : InpColorBearFVG;
   string tag = StringFormat("FVG%s%s",
                             f.is_bullish ? "+" : "-",
                             f.status == 1 ? " (part)" : "");

   DrawZoneRect(name, f.time, f.bottom, t2, f.top, clr, tag, f.status == 1);
}

//+------------------------------------------------------------------+
//| Rendu : Breaker Block                                             |
//+------------------------------------------------------------------+
void DrawBB(const OrderBlock &bb, const datetime &time[], const int rates_total)
{
   string name = StringFormat("%sBB_%s_%d", g_ObjPrefix,
                              bb.is_bullish ? "Bull" : "Bear", bb.idx);
   datetime t2 = InpExtendZones ? time[rates_total - 1]
                                : time[MathMin(bb.idx + 30, rates_total - 1)];
   color clr = bb.is_bullish ? InpColorBullBB : InpColorBearBB;
   string tag = StringFormat("BB%s%s",
                             bb.is_bullish ? "+" : "-",
                             bb.mitigated ? " (mit)" : "");
   DrawZoneRect(name, bb.time, bb.low, t2, bb.high, clr, tag, bb.mitigated);
}

//+------------------------------------------------------------------+
//| Rendu : Inverse FVG                                               |
//+------------------------------------------------------------------+
void DrawIFVG(const FVGZone &f, const datetime &time[], const int rates_total)
{
   string name = StringFormat("%sIFVG_%s_%d", g_ObjPrefix,
                              f.is_bullish ? "Bull" : "Bear", f.idx);
   datetime t2 = InpExtendZones ? time[rates_total - 1]
                                : time[MathMin(f.idx + 25, rates_total - 1)];
   color clr = f.is_bullish ? InpColorBullIFVG : InpColorBearIFVG;
   string tag = StringFormat("IFVG%s%s",
                             f.is_bullish ? "+" : "-",
                             f.status == 1 ? " (mit)" : "");
   DrawZoneRect(name, f.time, f.bottom, t2, f.top, clr, tag, f.status == 1);
}

//+------------------------------------------------------------------+
//| Détection : Breaker Blocks (OB cassés → zone inversée)            |
//+------------------------------------------------------------------+
void DetectBreakerBlocks(const int rates_total, const int start,
                         const datetime &time[],
                         const double &open[], const double &high[],
                         const double &low[],  const double &close[])
{
   int drawn = 0;
   for(int i = rates_total - 3; i >= start && drawn < InpMaxBB; i--)
   {
      bool is_red   = close[i] < open[i];
      bool is_green = close[i] > open[i];

      // Bullish BB : ancien OB Bearish (green candle) cassé vers le haut
      if(is_green)
      {
         double imp_low = low[i + 1];
         if(i + 2 < rates_total) imp_low = MathMin(imp_low, low[i + 2]);
         if(!BreaksBelowRecentSwing(i, imp_low)) continue;

         // Chercher si le prix a cassé au-dessus du high de cet OB
         int break_bar = -1;
         for(int j = i + 3; j < rates_total; j++)
         {
            if(close[j] > high[i]) { break_bar = j; break; }
         }
         if(break_bar < 0) continue;

         bool mitig = false;
         if(break_bar + 1 <= rates_total - 2)
            mitig = IsMitigated(break_bar + 1, rates_total - 2,
                                low[i], high[i], low, high, false, InpMitigBB_Bull);
         if(!InpShowMitigatedBB && mitig) continue;

         OrderBlock bb;
         bb.idx = i; bb.time = time[i]; bb.low = low[i]; bb.high = high[i];
         bb.is_bullish = true; bb.mitigated = mitig;
         int n = ArraySize(g_BBs); ArrayResize(g_BBs, n + 1); g_BBs[n] = bb;
         DrawBB(bb, time, rates_total);
         drawn++;
      }

      // Bearish BB : ancien OB Bullish (red candle) cassé vers le bas
      if(is_red && drawn < InpMaxBB)
      {
         double imp_high = high[i + 1];
         if(i + 2 < rates_total) imp_high = MathMax(imp_high, high[i + 2]);
         if(!BreaksAboveRecentSwing(i, imp_high)) continue;

         int break_bar = -1;
         for(int j = i + 3; j < rates_total; j++)
         {
            if(close[j] < low[i]) { break_bar = j; break; }
         }
         if(break_bar < 0) continue;

         bool mitig = false;
         if(break_bar + 1 <= rates_total - 2)
            mitig = IsMitigated(break_bar + 1, rates_total - 2,
                                low[i], high[i], low, high, true, InpMitigBB_Bear);
         if(!InpShowMitigatedBB && mitig) continue;

         OrderBlock bb;
         bb.idx = i; bb.time = time[i]; bb.low = low[i]; bb.high = high[i];
         bb.is_bullish = false; bb.mitigated = mitig;
         int n = ArraySize(g_BBs); ArrayResize(g_BBs, n + 1); g_BBs[n] = bb;
         DrawBB(bb, time, rates_total);
         drawn++;
      }
   }
}

//+------------------------------------------------------------------+
//| Détection : Inverse FVG (FVG comblés → zone inversée)             |
//+------------------------------------------------------------------+
void DetectIFVG(const int rates_total, const int start,
                const datetime &time[],
                const double &high[], const double &low[])
{
   int drawn = 0;
   for(int i = rates_total - 2; i >= start + 2 && drawn < InpMaxIFVG; i--)
   {
      int b1 = i - 2, b3 = i;
      if(b1 < 0) break;

      double bottom = 0.0, top = 0.0;
      bool orig_bullish = false;

      if(low[b3] > high[b1])       { bottom = high[b1]; top = low[b3]; orig_bullish = true;  }
      else if(high[b3] < low[b1])  { bottom = high[b3]; top = low[b1]; orig_bullish = false; }
      else continue;

      // Vérifier si entièrement comblé
      int fill_bar = -1;
      for(int j = i + 1; j < rates_total; j++)
      {
         if(low[j] <= bottom && high[j] >= top) { fill_bar = j; break; }
      }
      if(fill_bar < 0) continue;

      // IFVG : direction inversée
      bool ifvg_bullish = !orig_bullish;

      // Vérifier mitigation de l'IFVG après son activation
      ENUM_MITIGATION_TOUCH touch = ifvg_bullish ? InpMitigFVG_Bull : InpMitigFVG_Bear;
      bool mitig = false;
      if(fill_bar + 1 <= rates_total - 2)
         mitig = IsMitigated(fill_bar + 1, rates_total - 2,
                             bottom, top, low, high, !ifvg_bullish, touch);

      if(!InpShowMitigatedIFVG && mitig) continue;

      FVGZone ifvg;
      ifvg.idx = b1; ifvg.time = time[b1];
      ifvg.bottom = bottom; ifvg.top = top;
      ifvg.is_bullish = ifvg_bullish;
      ifvg.status = mitig ? 1 : 0;
      int n = ArraySize(g_IFVGs); ArrayResize(g_IFVGs, n + 1); g_IFVGs[n] = ifvg;
      DrawIFVG(ifvg, time, rates_total);
      drawn++;
   }
}

//+------------------------------------------------------------------+
//| Primitive : rectangle de zone (OB/FVG/BB/IFVG)                   |
//+------------------------------------------------------------------+
void DrawZoneRect(const string name,
                  const datetime t1, const double p1,
                  const datetime t2, const double p2,
                  const color clr,   const string tag,
                  const bool mitigated)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   else
   {
      ObjectSetInteger(0, name, OBJPROP_TIME,  0, t1);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 0, p1);
      ObjectSetInteger(0, name, OBJPROP_TIME,  1, t2);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 1, p2);
   }

   bool fill = (InpZoneStyle == ZONE_SOLID) && !mitigated;
   int style = mitigated ? STYLE_DOT : STYLE_SOLID;

   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_FILL,      fill);
   ObjectSetInteger(0, name, OBJPROP_BACK,      true);
   ObjectSetInteger(0, name, OBJPROP_STYLE,     style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,     InpZoneBorderWidth);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,    true);

   // Tag à droite de la zone
   string lbl = name + "_lbl";
   if(ObjectFind(0, lbl) < 0)
      ObjectCreate(0, lbl, OBJ_TEXT, 0, t2, (p1 + p2) / 2.0);
   ObjectSetInteger(0, lbl, OBJPROP_TIME,     0, t2);
   ObjectSetDouble(0,  lbl, OBJPROP_PRICE,    0, (p1 + p2) / 2.0);
   ObjectSetString(0,  lbl, OBJPROP_TEXT,        tag);
   ObjectSetString(0,  lbl, OBJPROP_FONT,        "Arial Bold");
   ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE,    8);
   ObjectSetInteger(0, lbl, OBJPROP_COLOR,       clr);
   ObjectSetInteger(0, lbl, OBJPROP_ANCHOR,      ANCHOR_RIGHT);
   ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, lbl, OBJPROP_HIDDEN,      true);
}

//+------------------------------------------------------------------+
//| Primitive : ligne horizontale étendue à droite                    |
//+------------------------------------------------------------------+
void DrawHLine(const string name,
               const datetime t1, const datetime t2, const double price,
               const color clr,   const string tag,
               const int style)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price);
   else
   {
      ObjectSetInteger(0, name, OBJPROP_TIME,  0, t1);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 0, price);
      ObjectSetInteger(0, name, OBJPROP_TIME,  1, t2);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 1, price);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR,        clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE,        style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,        1);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT,    true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,   false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,       true);

   string lbl = name + "_lbl";
   if(ObjectFind(0, lbl) < 0)
      ObjectCreate(0, lbl, OBJ_TEXT, 0, t2, price);
   ObjectSetInteger(0, lbl, OBJPROP_TIME,     0, t2);
   ObjectSetDouble(0,  lbl, OBJPROP_PRICE,    0, price);
   ObjectSetString(0,  lbl, OBJPROP_TEXT,        tag);
   ObjectSetString(0,  lbl, OBJPROP_FONT,        "Arial Bold");
   ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE,    8);
   ObjectSetInteger(0, lbl, OBJPROP_COLOR,       clr);
   ObjectSetInteger(0, lbl, OBJPROP_ANCHOR,      ANCHOR_LEFT);
   ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, lbl, OBJPROP_HIDDEN,      true);
}

//+------------------------------------------------------------------+
//| BOS / CHoCH / MSS — ligne entre le swing cassé et le point de break
//+------------------------------------------------------------------+
void DrawBOS(const datetime &time[],
             const int idx_swing, const double price_swing,
             const int idx_break, const string tag)
{
   datetime t1 = time[idx_swing];
   datetime t2 = time[idx_break];

   string name = StringFormat("%sBOS_%d_%d", g_ObjPrefix, idx_swing, idx_break);
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, price_swing, t2, price_swing);
   else
   {
      ObjectSetInteger(0, name, OBJPROP_TIME,  0, t1);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 0, price_swing);
      ObjectSetInteger(0, name, OBJPROP_TIME,  1, t2);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 1, price_swing);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR,      InpColorBOS);
   ObjectSetInteger(0, name, OBJPROP_STYLE,      STYLE_DASH);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,      1);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT,  false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);

   string lbl = name + "_lbl";
   if(ObjectFind(0, lbl) < 0)
      ObjectCreate(0, lbl, OBJ_TEXT, 0, t2, price_swing);
   ObjectSetInteger(0, lbl, OBJPROP_TIME, 0, t2);
   ObjectSetDouble(0,  lbl, OBJPROP_PRICE,0, price_swing);
   ObjectSetString(0,  lbl, OBJPROP_TEXT,     tag);
   ObjectSetString(0,  lbl, OBJPROP_FONT,     "Arial Bold");
   ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, lbl, OBJPROP_COLOR,    InpColorBOS);
   ObjectSetInteger(0, lbl, OBJPROP_ANCHOR,   ANCHOR_LEFT);
   ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0, lbl, OBJPROP_HIDDEN,   true);
}

//+------------------------------------------------------------------+
//| Kill Zones — ombrage vertical des sessions                        |
//+------------------------------------------------------------------+
void DrawKillZones(const datetime &time[],
                   const double &high[], const double &low[],
                   const int rates_total)
{
   ObjectsDeleteAll(0, g_KZPrefix);
   int window = MathMin(InpScanBars, rates_total);
   int start  = rates_total - window;

   // Récupérer price range global pour dimensionner les rectangles verticalement
   double hi = 0.0, lo = DBL_MAX;
   for(int i = start; i < rates_total; i++)
   {
      if(high[i] > hi) hi = high[i];
      if(low[i]  < lo) lo = low[i];
   }
   double margin = (hi - lo) * 0.02;
   hi += margin; lo -= margin;

   // Parcourir les jours dans la fenêtre, tracer chaque KZ
   datetime t0 = time[start];
   datetime t1 = time[rates_total - 1];
   datetime day_start = t0 - (t0 % 86400);

   for(datetime day = day_start; day <= t1; day += 86400)
   {
      DrawKZRect(day, 0  + InpGMTOffset, 3  + InpGMTOffset, hi, lo, InpColorKZAsian,  "Asian");
      DrawKZRect(day, 7  + InpGMTOffset, 10 + InpGMTOffset, hi, lo, InpColorKZLondon, "London");
      DrawKZRect(day, 12 + InpGMTOffset, 15 + InpGMTOffset, hi, lo, InpColorKZNY,   "NY AM");
   }
}

void DrawKZRect(const datetime day, const int h_start, const int h_end,
                const double hi, const double lo,
                const color clr, const string tag)
{
   datetime t1 = day + h_start * 3600;
   datetime t2 = day + h_end   * 3600;
   string name = StringFormat("%s%s_%d", g_KZPrefix, tag, (int)day);

   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, lo, t2, hi);
   else
   {
      ObjectSetInteger(0, name, OBJPROP_TIME,  0, t1);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 0, lo);
      ObjectSetInteger(0, name, OBJPROP_TIME,  1, t2);
      ObjectSetDouble(0,  name, OBJPROP_PRICE, 1, hi);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR,      clr);
   ObjectSetInteger(0, name, OBJPROP_FILL,       true);
   ObjectSetInteger(0, name, OBJPROP_BACK,       true);
   ObjectSetInteger(0, name, OBJPROP_STYLE,      STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,      1);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);
}

//+------------------------------------------------------------------+
//| Détermine la Kill Zone courante (UTC)                             |
//+------------------------------------------------------------------+
void UpdateCurrentKillZone()
{
   datetime now = TimeCurrent();
   MqlDateTime dt; TimeToStruct(now, dt);
   int h = dt.hour, m = dt.min;
   int tot = h * 60 + m;
   int gmt = InpGMTOffset * 60;  // décalage en minutes

   if(tot >= ( 0 * 60 + gmt) && tot < ( 3 * 60 + gmt)) g_CurrentKZ = "Asian Range";
   else if(tot >= ( 7 * 60 + gmt) && tot < (10 * 60 + gmt)) g_CurrentKZ = "London KZ";
   else if(tot >= (12 * 60 + gmt) && tot < (15 * 60 + gmt)) g_CurrentKZ = "NY AM KZ";
   else if(tot >= (15 * 60 + gmt) && tot < (16 * 60 + gmt)) g_CurrentKZ = "London Close";
   else if(tot >= (17 * 60 + gmt) && tot < (20 * 60 + gmt)) g_CurrentKZ = "NY PM";
   else g_CurrentKZ = "Hors KZ";
}

bool IsInKillZone()
{
   return(g_CurrentKZ != "Hors KZ");
}

//+------------------------------------------------------------------+
//| Calcul du plan de trade automatique                               |
//+------------------------------------------------------------------+
void BuildTradePlan(const double current_price)
{
   UpdateZone(current_price);

   g_PlanActive = false;
   g_PlanScore = 0;
   g_PlanReason = "";

   // Bias HTF effectif : combine LTF/H1/H4 (majorité)
   int sum_bias = g_BiasLTF + g_BiasHTF1 + g_BiasHTF2;
   int dir = 0;
   if(sum_bias >  1) dir = +1;
   else if(sum_bias < -1) dir = -1;
   else dir = (g_BiasHTF2 != 0) ? g_BiasHTF2 : g_BiasLTF;
   if(dir == 0) return;

   int score = 0;
   string reasons = "";

   // Reset flags
   g_ConfBias = false; g_ConfOB = false; g_ConfFVG = false;
   g_ConfBB = false; g_ConfIFVG = false;
   g_ConfKZ = false; g_ConfZone = false;
   g_ConfSweep = false; g_ConfBOS = false;

   // 1) Bias HTF clair
   if(g_BiasHTF2 == dir || g_BiasHTF1 == dir)
   { score++; reasons += "Bias HTF aligné. "; g_ConfBias = true; }

   // 2) POI HTF : OB non mitigé dans la bonne direction
   int n_ob_valid = 0;
   for(int i = 0; i < ArraySize(g_OBs); i++)
   {
      if(g_OBs[i].mitigated) continue;
      if(dir > 0 && g_OBs[i].is_bullish && current_price > g_OBs[i].low) n_ob_valid++;
      if(dir < 0 && !g_OBs[i].is_bullish && current_price < g_OBs[i].high) n_ob_valid++;
   }
   if(n_ob_valid > 0)
   { score++; reasons += StringFormat("%d OB HTF non mitigé. ", n_ob_valid); g_ConfOB = true; }

   // 3) FVG aligné
   int n_fvg_valid = 0;
   for(int i = 0; i < ArraySize(g_FVGs); i++)
   {
      if(g_FVGs[i].status >= 2) continue;
      if(dir > 0 && g_FVGs[i].is_bullish) n_fvg_valid++;
      if(dir < 0 && !g_FVGs[i].is_bullish) n_fvg_valid++;
   }
   if(n_fvg_valid > 0)
   { score++; reasons += StringFormat("%d FVG aligné. ", n_fvg_valid); g_ConfFVG = true; }

   // 4) Breaker Block aligné
   int n_bb_valid = 0;
   for(int i = 0; i < ArraySize(g_BBs); i++)
   {
      if(g_BBs[i].mitigated) continue;
      if(dir > 0 && g_BBs[i].is_bullish && current_price > g_BBs[i].low) n_bb_valid++;
      if(dir < 0 && !g_BBs[i].is_bullish && current_price < g_BBs[i].high) n_bb_valid++;
   }
   if(n_bb_valid > 0)
   { score++; reasons += StringFormat("%d BB aligné. ", n_bb_valid); g_ConfBB = true; }

   // 5) IFVG aligné
   int n_ifvg_valid = 0;
   for(int i = 0; i < ArraySize(g_IFVGs); i++)
   {
      if(g_IFVGs[i].status >= 2) continue;
      if(dir > 0 && g_IFVGs[i].is_bullish) n_ifvg_valid++;
      if(dir < 0 && !g_IFVGs[i].is_bullish) n_ifvg_valid++;
   }
   if(n_ifvg_valid > 0)
   { score++; reasons += StringFormat("%d IFVG aligné. ", n_ifvg_valid); g_ConfIFVG = true; }

   // 6) Kill Zone active
   if(IsInKillZone())
   { score++; reasons += "Kill Zone active. "; g_ConfKZ = true; }

   // 7) Zone correcte (discount pour buy / premium pour sell)
   if((dir > 0 && g_Zone == "Discount") || (dir < 0 && g_Zone == "Premium"))
   { score++; reasons += "Zone " + g_Zone + " favorable. "; g_ConfZone = true; }

   // 8) EQH/EQL swept récemment
   if(StringFind(g_LastEvent, "Sweep") >= 0)
   { score++; reasons += "Sweep liquidité. "; g_ConfSweep = true; }

   // 9) BOS/CHoCH dans la direction
   if(StringFind(g_LastEvent, "CHoCH") >= 0 || StringFind(g_LastEvent, "BOS") >= 0)
   { score++; reasons += "BOS/CHoCH récent. "; g_ConfBOS = true; }

   g_PlanScore = score;
   g_PlanReason = reasons;

   if(score < InpMinConfluences) return;

   // --- Lire ATR courant ---
   double atr_val[1];
   g_LastATR = 0.0;
   if(g_HandleATR != INVALID_HANDLE && CopyBuffer(g_HandleATR, 0, 1, 1, atr_val) == 1)
      g_LastATR = atr_val[0];

   // --- Construire Entry / SL / TP ---
   double entry = current_price;
   double sl_struct = 0.0;
   double sl_atr    = 0.0;
   double sl        = 0.0;

   // SL structurel (basé sur le range swing)
   if(dir > 0)
   {
      sl_struct = (g_RangeLow > 0) ? g_RangeLow - InpEQTolerancePips * g_PipValue : entry - 30 * g_PipValue;
      if(sl_struct >= entry) sl_struct = entry - 30 * g_PipValue;
   }
   else
   {
      sl_struct = (g_RangeHigh > 0) ? g_RangeHigh + InpEQTolerancePips * g_PipValue : entry + 30 * g_PipValue;
      if(sl_struct <= entry) sl_struct = entry + 30 * g_PipValue;
   }

   // SL ATR
   if(g_LastATR > 0.0)
   {
      sl_atr = (dir > 0) ? entry - g_LastATR * InpATRMultSL
                         : entry + g_LastATR * InpATRMultSL;
   }
   else
      sl_atr = sl_struct;  // fallback si ATR indisponible

   // Sélection du mode
   if(InpSLMode == SL_STRUCTURE)
   {
      sl = sl_struct;
      g_PlanSLMode = "Struct";
   }
   else if(InpSLMode == SL_ATR)
   {
      sl = sl_atr;
      g_PlanSLMode = "ATR";
   }
   else // SL_HYBRID
   {
      // Prendre le SL le plus éloigné (le plus protecteur)
      if(dir > 0)
         sl = MathMin(sl_struct, sl_atr);
      else
         sl = MathMax(sl_struct, sl_atr);
      g_PlanSLMode = "Hybride";
   }

   double risk = MathAbs(entry - sl);
   double tp1 = (dir > 0) ? entry + risk * InpRiskRewardTP1 : entry - risk * InpRiskRewardTP1;
   double tp2 = (dir > 0) ? entry + risk * (InpRiskRewardTP1 + (InpTPExtension - InpRiskRewardTP1) / 2.0)
                          : entry - risk * (InpRiskRewardTP1 + (InpTPExtension - InpRiskRewardTP1) / 2.0);
   double tp3 = (dir > 0) ? entry + risk * InpTPExtension : entry - risk * InpTPExtension;

   g_PlanActive = true;
   g_PlanDirection = dir;
   g_PlanEntry = entry;
   g_PlanSL = sl;
   g_PlanSLStruct = sl_struct;
   g_PlanSLATR    = sl_atr;
   g_PlanTP1 = tp1;
   g_PlanTP2 = tp2;
   g_PlanTP3 = tp3;
}

//+------------------------------------------------------------------+
//| Rendu du plan de trade sur le chart                               |
//+------------------------------------------------------------------+
void DrawTradePlan(const datetime t_now)
{
   ObjectsDeleteAll(0, g_PlanPrefix);

   color dir_clr = (g_PlanDirection > 0) ? C'76,175,80' : C'239,83,80';

   DrawPlanLine("Entry", t_now, g_PlanEntry, C'255,235,59', STYLE_SOLID, 2, "ENTRY");
   DrawPlanLine("SL",    t_now, g_PlanSL,    C'239,83,80', STYLE_DASH,  1, "SL");
   DrawPlanLine("TP1",   t_now, g_PlanTP1,   C'76,175,80', STYLE_DOT,   1, "TP1 (1R)");
   DrawPlanLine("TP2",   t_now, g_PlanTP2,   C'76,175,80', STYLE_DOT,   1, "TP2");
   DrawPlanLine("TP3",   t_now, g_PlanTP3,   C'76,175,80', STYLE_DOT,   1, "TP3");
}

void DrawPlanLine(const string suffix, const datetime t_now, const double price,
                  const color clr, const int style, const int width, const string tag)
{
   string name = g_PlanPrefix + suffix;
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble(0,  name, OBJPROP_PRICE,       price);
   ObjectSetInteger(0, name, OBJPROP_COLOR,       clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE,       style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,       width);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,      true);

   string lbl = name + "_lbl";
   if(ObjectFind(0, lbl) < 0)
      ObjectCreate(0, lbl, OBJ_TEXT, 0, t_now, price);
   ObjectSetInteger(0, lbl, OBJPROP_TIME,     0, t_now);
   ObjectSetDouble(0,  lbl, OBJPROP_PRICE,    0, price);
   ObjectSetString(0,  lbl, OBJPROP_TEXT,        tag);
   ObjectSetString(0,  lbl, OBJPROP_FONT,        "Arial Bold");
   ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE,    9);
   ObjectSetInteger(0, lbl, OBJPROP_COLOR,       clr);
   ObjectSetInteger(0, lbl, OBJPROP_ANCHOR,      ANCHOR_RIGHT);
   ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, lbl, OBJPROP_HIDDEN,      true);
}

//+------------------------------------------------------------------+
//| Détection des signaux (sweep, CHoCH, nouveau OB/FVG)              |
//+------------------------------------------------------------------+
void DetectSignals(const datetime &time[],
                   const double &open[], const double &high[],
                   const double &low[],  const double &close[],
                   const int last_closed)
{
   // Sweep BSL/SSL
   if(InpAlertOnSweep)
   {
      int nh = ArraySize(g_SwingsHigh);
      int nl = ArraySize(g_SwingsLow);
      if(nh > 0)
      {
         double lvl = g_SwingsHigh[nh - 1].price;
         if(high[last_closed] > lvl && close[last_closed] < lvl)
         {
            g_LastEvent = StringFormat("Sweep BSL %s", DoubleToString(lvl, _Digits));
            g_LastEventTime = time[last_closed];
            if(time[last_closed] != g_LastAlertSweep)
            {
               SendAlert(g_LastEvent);
               g_LastAlertSweep = time[last_closed];
            }
         }
      }
      if(nl > 0)
      {
         double lvl = g_SwingsLow[nl - 1].price;
         if(low[last_closed] < lvl && close[last_closed] > lvl)
         {
            g_LastEvent = StringFormat("Sweep SSL %s", DoubleToString(lvl, _Digits));
            g_LastEventTime = time[last_closed];
            if(time[last_closed] != g_LastAlertSweep)
            {
               SendAlert(g_LastEvent);
               g_LastAlertSweep = time[last_closed];
            }
         }
      }
   }

   // CHoCH / MSS approximé : cassure du dernier HL/LH
   if(InpAlertOnCHoCH)
   {
      int nh = ArraySize(g_SwingsHigh);
      int nl = ArraySize(g_SwingsLow);
      if(nl >= 2)
      {
         double last_hl = g_SwingsLow[nl - 1].price;
         double prev_hl = g_SwingsLow[nl - 2].price;
         if(close[last_closed] < last_hl && last_hl > prev_hl) // cassure d'un HL → CHoCH bearish
         {
            g_LastEvent = "CHoCH↓";
            g_LastEventTime = time[last_closed];
            if(time[last_closed] != g_LastAlertCHoCH)
            {
               SendAlert(StringFormat("CHoCH Bearish break %s", DoubleToString(last_hl, _Digits)));
               g_LastAlertCHoCH = time[last_closed];
            }
         }
      }
      if(nh >= 2)
      {
         double last_lh = g_SwingsHigh[nh - 1].price;
         double prev_lh = g_SwingsHigh[nh - 2].price;
         if(close[last_closed] > last_lh && last_lh < prev_lh)
         {
            g_LastEvent = "CHoCH↑";
            g_LastEventTime = time[last_closed];
            if(time[last_closed] != g_LastAlertCHoCH)
            {
               SendAlert(StringFormat("CHoCH Bullish break %s", DoubleToString(last_lh, _Digits)));
               g_LastAlertCHoCH = time[last_closed];
            }
         }
      }
   }

   // Nouvel OB validé
   if(InpAlertOnOB)
   {
      int ob = last_closed - 1;
      if(ob >= 2)
      {
         if(close[ob] < open[ob] && close[last_closed] > open[last_closed]
            && high[last_closed] > high[ob])
         {
            g_LastEvent = "OB+ détecté";
            g_LastEventTime = time[last_closed];
            if(time[last_closed] != g_LastAlertOB)
            {
               SendAlert(StringFormat("Order Block Bullish @ %s", DoubleToString(low[ob], _Digits)));
               g_LastAlertOB = time[last_closed];
            }
         }
         if(close[ob] > open[ob] && close[last_closed] < open[last_closed]
            && low[last_closed] < low[ob])
         {
            g_LastEvent = "OB- détecté";
            g_LastEventTime = time[last_closed];
            if(time[last_closed] != g_LastAlertOB)
            {
               SendAlert(StringFormat("Order Block Bearish @ %s", DoubleToString(high[ob], _Digits)));
               g_LastAlertOB = time[last_closed];
            }
         }
      }
   }

   // Nouveau FVG
   if(InpAlertOnFVG && last_closed >= 2)
   {
      int b1 = last_closed - 2, b3 = last_closed;
      if(low[b3] > high[b1])
      {
         g_LastEvent = "FVG+ créé";
         g_LastEventTime = time[last_closed];
         if(time[last_closed] != g_LastAlertFVG)
         {
            SendAlert(StringFormat("FVG Bullish [%s-%s]",
                                   DoubleToString(high[b1], _Digits),
                                   DoubleToString(low[b3], _Digits)));
            g_LastAlertFVG = time[last_closed];
         }
      }
      else if(high[b3] < low[b1])
      {
         g_LastEvent = "FVG- créé";
         g_LastEventTime = time[last_closed];
         if(time[last_closed] != g_LastAlertFVG)
         {
            SendAlert(StringFormat("FVG Bearish [%s-%s]",
                                   DoubleToString(high[b3], _Digits),
                                   DoubleToString(low[b1], _Digits)));
            g_LastAlertFVG = time[last_closed];
         }
      }
   }

   // Plan de trade ≥ seuil
   if(InpAlertOnPlan && g_PlanActive)
   {
      if(time[last_closed] != g_LastAlertPlan)
      {
         string msg = StringFormat("PLAN %s score=%d/9 entry=%s SL=%s TP1=%s",
                                   g_PlanDirection > 0 ? "BUY" : "SELL",
                                   g_PlanScore,
                                   DoubleToString(g_PlanEntry, _Digits),
                                   DoubleToString(g_PlanSL,    _Digits),
                                   DoubleToString(g_PlanTP1,   _Digits));
         SendAlert(msg);
         g_LastAlertPlan = time[last_closed];
      }
   }
}

//+------------------------------------------------------------------+
//| Envoi d'alerte multi-canal                                        |
//+------------------------------------------------------------------+
void SendAlert(const string message)
{
   if(InpAlertOnlyInKZ && !IsInKillZone())
   {
      Print("[ICT-skipKZ] ", message);
      return;
   }

   string full = StringFormat("[%s %s] %s",
                              _Symbol, EnumToString(_Period), message);

   bool is_tester = (bool)MQLInfoInteger(MQL_TESTER);
   bool is_visual = (bool)MQLInfoInteger(MQL_VISUAL_MODE);
   if(is_tester && !is_visual)
   {
      Print("[ALERT-TEST] ", full);
      return;
   }

   if(InpAlertPopup) Alert(full);
   if(InpAlertSound) PlaySound(InpAlertSoundFile);
   if(InpAlertEmail)
   {
      if(!SendMail(_Symbol + " ICT Alert", full))
         Print("SendMail erreur ", GetLastError());
   }
   if(InpAlertPush)
   {
      if(!SendNotification(full))
         Print("SendNotification erreur ", GetLastError());
   }
   Print("[ICT] ", full);
}

//+------------------------------------------------------------------+
//| Export JSON des structures (compatible build_trade_plan.py)       |
//+------------------------------------------------------------------+
void ExportJSON()
{
   int fh = FileOpen(InpJSONFilename, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(fh == INVALID_HANDLE)
   {
      Print("Export JSON : FileOpen erreur ", GetLastError());
      return;
   }

   string s = "{\n";
   s += StringFormat("  \"symbol\": \"%s\",\n", _Symbol);
   s += StringFormat("  \"timeframe\": \"%s\",\n", EnumToString(_Period));
   s += StringFormat("  \"generated_utc\": \"%s\",\n", TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS));
   s += StringFormat("  \"bias\": {\"ltf\": %d, \"htf1\": %d, \"htf2\": %d},\n",
                     g_BiasLTF, g_BiasHTF1, g_BiasHTF2);
   s += StringFormat("  \"range\": {\"high\": %s, \"low\": %s, \"equilibrium\": %s, \"zone\": \"%s\"},\n",
                     DoubleToString(g_RangeHigh, _Digits),
                     DoubleToString(g_RangeLow, _Digits),
                     DoubleToString(g_Equilibrium, _Digits),
                     g_Zone);
   s += StringFormat("  \"kill_zone\": \"%s\",\n", g_CurrentKZ);
   s += StringFormat("  \"atr\": {\"period\": %d, \"timeframe\": \"%s\", \"multiplier\": %s, \"value\": %s, \"sl_mode\": \"%s\"},\n",
                     InpATRPeriod,
                     EnumToString(InpATRTimeframe),
                     DoubleToString(InpATRMultSL, 2),
                     DoubleToString(g_LastATR, _Digits),
                     g_PlanSLMode);

   // OBs
   s += "  \"order_blocks\": [";
   for(int i = 0; i < ArraySize(g_OBs); i++)
   {
      if(i > 0) s += ", ";
      s += StringFormat("{\"type\": \"%s\", \"low\": %s, \"high\": %s, \"mitigated\": %s}",
                        g_OBs[i].is_bullish ? "bull" : "bear",
                        DoubleToString(g_OBs[i].low, _Digits),
                        DoubleToString(g_OBs[i].high, _Digits),
                        g_OBs[i].mitigated ? "true" : "false");
   }
   s += "],\n";

   // FVGs
   s += "  \"fvg\": [";
   for(int i = 0; i < ArraySize(g_FVGs); i++)
   {
      if(i > 0) s += ", ";
      s += StringFormat("{\"type\": \"%s\", \"bottom\": %s, \"top\": %s, \"status\": %d}",
                        g_FVGs[i].is_bullish ? "bull" : "bear",
                        DoubleToString(g_FVGs[i].bottom, _Digits),
                        DoubleToString(g_FVGs[i].top, _Digits),
                        g_FVGs[i].status);
   }
   s += "],\n";

   // Breaker Blocks
   s += "  \"breaker_blocks\": [";
   for(int i = 0; i < ArraySize(g_BBs); i++)
   {
      if(i > 0) s += ", ";
      s += StringFormat("{\"type\": \"%s\", \"low\": %s, \"high\": %s, \"mitigated\": %s}",
                        g_BBs[i].is_bullish ? "bull" : "bear",
                        DoubleToString(g_BBs[i].low, _Digits),
                        DoubleToString(g_BBs[i].high, _Digits),
                        g_BBs[i].mitigated ? "true" : "false");
   }
   s += "],\n";

   // Inverse FVGs
   s += "  \"ifvg\": [";
   for(int i = 0; i < ArraySize(g_IFVGs); i++)
   {
      if(i > 0) s += ", ";
      s += StringFormat("{\"type\": \"%s\", \"bottom\": %s, \"top\": %s, \"status\": %d}",
                        g_IFVGs[i].is_bullish ? "bull" : "bear",
                        DoubleToString(g_IFVGs[i].bottom, _Digits),
                        DoubleToString(g_IFVGs[i].top, _Digits),
                        g_IFVGs[i].status);
   }
   s += "],\n";

   // Plan
   if(g_PlanActive)
   {
      s += StringFormat("  \"plan\": {\"direction\": \"%s\", \"score\": %d, \"entry\": %s, \"sl\": %s, \"tp1\": %s, \"tp2\": %s, \"tp3\": %s}\n",
                        g_PlanDirection > 0 ? "BUY" : "SELL",
                        g_PlanScore,
                        DoubleToString(g_PlanEntry, _Digits),
                        DoubleToString(g_PlanSL,    _Digits),
                        DoubleToString(g_PlanTP1,   _Digits),
                        DoubleToString(g_PlanTP2,   _Digits),
                        DoubleToString(g_PlanTP3,   _Digits));
   }
   else
   {
      s += "  \"plan\": null\n";
   }

   s += "}\n";

   FileWriteString(fh, s);
   FileClose(fh);
}

//+------------------------------------------------------------------+
//| Panneau : création                                                |
//+------------------------------------------------------------------+
void CreatePanel()
{
   const int w  = InpPanelWidth;
   const int px = InpPanelX;
   const int col2 = px + 90;            // colonne des valeurs
   const color clrLbl = C'130,130,160'; // labels
   const color clrSec = C'100,100,145'; // titres de section
   int y = InpPanelY;

   // --- Fond ---
   string bg = g_PanelPrefix + "Bg";
   if(ObjectFind(0, bg) < 0)
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER,    CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, px);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE,     w);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE,     10);   // ajusté à la fin
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR,   C'20,20,38');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR,     C'55,55,85');
   ObjectSetInteger(0, bg, OBJPROP_BACK,      false);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN,    true);
   ObjectSetInteger(0, bg, OBJPROP_ZORDER,    1000);

   // --- Titre ---
   y += 8;
   CreateLabel(g_PanelPrefix + "Title", "ICT Structures v2.10",
               px + 10, y, clrGold, 10, true);
   y += 22;
   CreateSeparator(g_PanelPrefix + "Sep1", px + 6, y, w - 12);
   y += 7;

   // ═══════════════════ MARCHÉ ═══════════════════
   CreateLabel(g_PanelPrefix + "LblPrice", "Prix",      px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValPrice", "---",       col2,    y, clrWhite, 9, true);
   y += 17;
   CreateLabel(g_PanelPrefix + "LblZone",  "Zone",      px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValZone",  "---",       col2,    y, clrSilver, 9, false);
   y += 17;
   CreateLabel(g_PanelPrefix + "LblKZ",    "Kill Zone", px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValKZ",    "---",       col2,    y, clrSilver, 9, false);
   y += 19;
   CreateSeparator(g_PanelPrefix + "Sep2", px + 6, y, w - 12);
   y += 7;

   // ═══════════════════ BIAS ═══════════════════
   CreateLabel(g_PanelPrefix + "SecBias", "BIAS", px + 10, y, clrSec, 8, true);
   y += 16;
   int bx1 = px + 10, bx2 = px + 100, bx3 = px + 190;
   CreateLabel(g_PanelPrefix + "LblBLTF", "LTF", bx1, y, clrLbl, 8, false);
   CreateLabel(g_PanelPrefix + "ValBLTF", "---", bx1 + 28, y, clrSilver, 8, false);
   CreateLabel(g_PanelPrefix + "LblBH1",  "H1",  bx2, y, clrLbl, 8, false);
   CreateLabel(g_PanelPrefix + "ValBH1",  "---", bx2 + 22, y, clrSilver, 8, false);
   CreateLabel(g_PanelPrefix + "LblBH4",  "H4",  bx3, y, clrLbl, 8, false);
   CreateLabel(g_PanelPrefix + "ValBH4",  "---", bx3 + 22, y, clrSilver, 8, false);
   y += 19;
   CreateSeparator(g_PanelPrefix + "Sep3", px + 6, y, w - 12);
   y += 7;

   // ═══════════════════ STRUCTURES ═══════════════════
   CreateLabel(g_PanelPrefix + "SecStruct", "STRUCTURES", px + 10, y, clrSec, 8, true);
   y += 16;
   CreateLabel(g_PanelPrefix + "ValCounts", "---", px + 10, y, clrWhiteSmoke, 8, false);
   y += 16;
   CreateLabel(g_PanelPrefix + "LblEvent", "Event", px + 10, y, clrLbl, 8, false);
   CreateLabel(g_PanelPrefix + "ValEvent", "---",   col2,    y, clrSilver, 8, false);
   y += 19;
   CreateSeparator(g_PanelPrefix + "Sep4", px + 6, y, w - 12);
   y += 7;

   // ═══════════════════ PLAN DE TRADE ═══════════════════
   CreateLabel(g_PanelPrefix + "SecPlan", "PLAN DE TRADE", px + 10, y, clrSec, 8, true);
   y += 16;
   CreateLabel(g_PanelPrefix + "ValPlanDir",   "NO TRADE", px + 10,     y, clrSilver, 9, true);
   CreateLabel(g_PanelPrefix + "LblScore",     "Score",    px + w - 95, y, clrLbl, 8, false);
   CreateLabel(g_PanelPrefix + "ValPlanScore", "0 / 9",    px + w - 50, y, clrSilver, 9, false);
   y += 18;

   // Confluences — ligne 1 : Bias OB FVG BB IFVG
   int cs = (w - 20) / 5;
   CreateLabel(g_PanelPrefix + "ConfBias", StringFormat("%c Bi", 0x25CB), px + 10,          y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfOB",   StringFormat("%c OB", 0x25CB), px + 10 + cs,     y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfFVG",  StringFormat("%c FV", 0x25CB), px + 10 + cs * 2, y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfBB",   StringFormat("%c BB", 0x25CB), px + 10 + cs * 3, y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfIFVG", StringFormat("%c IF", 0x25CB), px + 10 + cs * 4, y, C'70,70,90', 8, false);
   y += 15;

   // Confluences — ligne 2 : KZ Zone Sweep BOS
   CreateLabel(g_PanelPrefix + "ConfKZ",    StringFormat("%c KZ", 0x25CB), px + 10,          y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfZone",  StringFormat("%c Zn", 0x25CB), px + 10 + cs,     y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfSweep", StringFormat("%c Sw", 0x25CB), px + 10 + cs * 2, y, C'70,70,90', 8, false);
   CreateLabel(g_PanelPrefix + "ConfBOS",   StringFormat("%c BO", 0x25CB), px + 10 + cs * 3, y, C'70,70,90', 8, false);
   y += 19;
   CreateSeparator(g_PanelPrefix + "Sep5", px + 6, y, w - 12);
   y += 7;

   // ═══════════════════ NIVEAUX ═══════════════════
   CreateLabel(g_PanelPrefix + "SecLevels", "NIVEAUX", px + 10, y, clrSec, 8, true);
   y += 16;
   CreateLabel(g_PanelPrefix + "LblATR", "ATR",  px + 10, y, clrLbl, 8, false);
   CreateLabel(g_PanelPrefix + "ValATR", "---",  col2,    y, clrGold, 9, false);
   y += 16;
   CreateLabel(g_PanelPrefix + "LblSL",  "SL",   px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValSL",  "---",  col2,    y, clrSilver, 9, false);
   y += 14;
   CreateLabel(g_PanelPrefix + "ValSLAlt", "",   col2,    y, C'100,100,120', 7, false);
   y += 15;
   CreateLabel(g_PanelPrefix + "LblTP1", "TP1",  px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValTP1", "---",  col2,    y, clrSilver, 9, false);
   y += 16;
   CreateLabel(g_PanelPrefix + "LblTP2", "TP2",  px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValTP2", "---",  col2,    y, clrSilver, 9, false);
   y += 16;
   CreateLabel(g_PanelPrefix + "LblTP3", "TP3",  px + 10, y, clrLbl, 9, false);
   CreateLabel(g_PanelPrefix + "ValTP3", "---",  col2,    y, clrSilver, 9, false);
   y += 12;

   // Ajuster la hauteur du fond au contenu réel
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, y - InpPanelY);
}

//+------------------------------------------------------------------+
//| Panneau : mise à jour                                             |
//+------------------------------------------------------------------+
void UpdatePanel(const double price)
{
   // Prix
   ObjectSetString(0, g_PanelPrefix + "ValPrice", OBJPROP_TEXT,
                   DoubleToString(price, _Digits));

   // Zone
   color zc = (g_Zone == "Premium") ? C'255,120,120'
            : (g_Zone == "Discount") ? C'120,255,120' : clrSilver;
   ObjectSetString(0,  g_PanelPrefix + "ValZone", OBJPROP_TEXT,  g_Zone);
   ObjectSetInteger(0, g_PanelPrefix + "ValZone", OBJPROP_COLOR, zc);

   // Kill Zone
   color kzc = IsInKillZone() ? clrGold : clrSilver;
   ObjectSetString(0,  g_PanelPrefix + "ValKZ", OBJPROP_TEXT,  g_CurrentKZ);
   ObjectSetInteger(0, g_PanelPrefix + "ValKZ", OBJPROP_COLOR, kzc);

   // Bias (compact sans bullet)
   SetBiasLabel(g_PanelPrefix + "ValBLTF", g_BiasLTF);
   SetBiasLabel(g_PanelPrefix + "ValBH1",  g_BiasHTF1);
   SetBiasLabel(g_PanelPrefix + "ValBH4",  g_BiasHTF2);

   // Compteurs structures — ligne unique formatée
   ObjectSetString(0, g_PanelPrefix + "ValCounts", OBJPROP_TEXT,
                   StringFormat("OB %d   FVG %d   BB %d   IFVG %d",
                                ArraySize(g_OBs), ArraySize(g_FVGs),
                                ArraySize(g_BBs), ArraySize(g_IFVGs)));

   // Événement
   ObjectSetString(0, g_PanelPrefix + "ValEvent", OBJPROP_TEXT, g_LastEvent);

   // Direction du plan + score
   if(g_PlanActive)
   {
      string txt = (g_PlanDirection > 0) ? "● BUY" : "● SELL";
      color  c   = (g_PlanDirection > 0) ? clrLime : clrRed;
      ObjectSetString(0,  g_PanelPrefix + "ValPlanDir",   OBJPROP_TEXT, txt);
      ObjectSetInteger(0, g_PanelPrefix + "ValPlanDir",   OBJPROP_COLOR, c);
      ObjectSetString(0,  g_PanelPrefix + "ValPlanScore", OBJPROP_TEXT,
                      StringFormat("%d / 9", g_PlanScore));
   }
   else
   {
      ObjectSetString(0,  g_PanelPrefix + "ValPlanDir",   OBJPROP_TEXT, "NO TRADE");
      ObjectSetInteger(0, g_PanelPrefix + "ValPlanDir",   OBJPROP_COLOR, clrSilver);
      ObjectSetString(0,  g_PanelPrefix + "ValPlanScore", OBJPROP_TEXT,
                      StringFormat("%d / %d", g_PlanScore, InpMinConfluences));
   }

   // Confluence dots (couleur individuelle par critère)
   SetConfDot(g_PanelPrefix + "ConfBias",  "Bi", g_ConfBias);
   SetConfDot(g_PanelPrefix + "ConfOB",    "OB", g_ConfOB);
   SetConfDot(g_PanelPrefix + "ConfFVG",   "FV", g_ConfFVG);
   SetConfDot(g_PanelPrefix + "ConfBB",    "BB", g_ConfBB);
   SetConfDot(g_PanelPrefix + "ConfIFVG",  "IF", g_ConfIFVG);
   SetConfDot(g_PanelPrefix + "ConfKZ",    "KZ", g_ConfKZ);
   SetConfDot(g_PanelPrefix + "ConfZone",  "Zn", g_ConfZone);
   SetConfDot(g_PanelPrefix + "ConfSweep", "Sw", g_ConfSweep);
   SetConfDot(g_PanelPrefix + "ConfBOS",   "BO", g_ConfBOS);

   // ATR
   ObjectSetString(0, g_PanelPrefix + "ValATR", OBJPROP_TEXT,
                   (g_LastATR > 0.0) ? DoubleToString(g_LastATR, _Digits) : "---");

   // SL / TP
   if(g_PlanActive)
   {
      // SL principal + mode
      ObjectSetString(0,  g_PanelPrefix + "ValSL", OBJPROP_TEXT,
                      StringFormat("%s  [%s]", DoubleToString(g_PlanSL, _Digits), g_PlanSLMode));
      ObjectSetInteger(0, g_PanelPrefix + "ValSL", OBJPROP_COLOR, clrRed);

      // SL alternatif (ligne séparée, police réduite)
      string alt = "";
      if(InpSLMode == SL_STRUCTURE)
         alt = StringFormat("ATR: %s", DoubleToString(g_PlanSLATR, _Digits));
      else if(InpSLMode == SL_ATR)
         alt = StringFormat("Str: %s", DoubleToString(g_PlanSLStruct, _Digits));
      else
         alt = StringFormat("Str: %s / ATR: %s",
                            DoubleToString(g_PlanSLStruct, _Digits),
                            DoubleToString(g_PlanSLATR, _Digits));
      ObjectSetString(0, g_PanelPrefix + "ValSLAlt", OBJPROP_TEXT, alt);

      ObjectSetString(0,  g_PanelPrefix + "ValTP1", OBJPROP_TEXT, DoubleToString(g_PlanTP1, _Digits));
      ObjectSetString(0,  g_PanelPrefix + "ValTP2", OBJPROP_TEXT, DoubleToString(g_PlanTP2, _Digits));
      ObjectSetString(0,  g_PanelPrefix + "ValTP3", OBJPROP_TEXT, DoubleToString(g_PlanTP3, _Digits));
      ObjectSetInteger(0, g_PanelPrefix + "ValTP1", OBJPROP_COLOR, clrLime);
      ObjectSetInteger(0, g_PanelPrefix + "ValTP2", OBJPROP_COLOR, clrLime);
      ObjectSetInteger(0, g_PanelPrefix + "ValTP3", OBJPROP_COLOR, clrLime);
   }
   else
   {
      ObjectSetString(0,  g_PanelPrefix + "ValSL",    OBJPROP_TEXT, "---");
      ObjectSetString(0,  g_PanelPrefix + "ValSLAlt", OBJPROP_TEXT, "");
      ObjectSetString(0,  g_PanelPrefix + "ValTP1",   OBJPROP_TEXT, "---");
      ObjectSetString(0,  g_PanelPrefix + "ValTP2",   OBJPROP_TEXT, "---");
      ObjectSetString(0,  g_PanelPrefix + "ValTP3",   OBJPROP_TEXT, "---");
      ObjectSetInteger(0, g_PanelPrefix + "ValSL",  OBJPROP_COLOR, clrSilver);
      ObjectSetInteger(0, g_PanelPrefix + "ValTP1", OBJPROP_COLOR, clrSilver);
      ObjectSetInteger(0, g_PanelPrefix + "ValTP2", OBJPROP_COLOR, clrSilver);
      ObjectSetInteger(0, g_PanelPrefix + "ValTP3", OBJPROP_COLOR, clrSilver);
   }

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Helper : point coloré confluence (vert = validé, gris = non)      |
//+------------------------------------------------------------------+
void SetConfDot(const string name, const string abbr, const bool active)
{
   if(active)
   {
      ObjectSetString(0,  name, OBJPROP_TEXT, StringFormat("%c %s", 0x25CF, abbr));
      ObjectSetInteger(0, name, OBJPROP_COLOR, C'80,220,80');
   }
   else
   {
      ObjectSetString(0,  name, OBJPROP_TEXT, StringFormat("%c %s", 0x25CB, abbr));
      ObjectSetInteger(0, name, OBJPROP_COLOR, C'70,70,90');
   }
}

//+------------------------------------------------------------------+
//| Helper : label de biais (BULL / BEAR / ---)                       |
//+------------------------------------------------------------------+
void SetBiasLabel(const string name, const int bias)
{
   string txt; color c;
   if(bias > 0)      { txt = "BULL";  c = clrLime;   }
   else if(bias < 0) { txt = "BEAR";  c = clrRed;    }
   else              { txt = "---";   c = clrSilver;  }
   ObjectSetString(0,  name, OBJPROP_TEXT,  txt);
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
}

//+------------------------------------------------------------------+
//| Helper : séparateur horizontal (barre fine)                       |
//+------------------------------------------------------------------+
void CreateSeparator(const string name, const int x, const int y, const int w)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE,  x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE,  y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE,      w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE,      1);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR,    C'55,55,85');
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_COLOR,      C'55,55,85');
   ObjectSetInteger(0, name, OBJPROP_BACK,       false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,  false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,     true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER,     1000);
}

//+------------------------------------------------------------------+
//| Helper : création/maj label                                       |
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
   ObjectSetString(0,  name, OBJPROP_TEXT,      text);
   ObjectSetString(0,  name, OBJPROP_FONT,      bold ? "Arial Bold" : "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE,  size);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_BACK,      false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN,    true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER,    1000);
}
//+------------------------------------------------------------------+
