//+------------------------------------------------------------------+
//|                                                      SRZones.mq5 |
//|                                   Copyright 2026, DylaneTrader   |
//+------------------------------------------------------------------+
//| Zones de supports et résistances multi-unités de temps.          |
//|                                                                  |
//| 1. Pivots : sommets et creux (fractales de N barres) sur jusqu'à |
//|    4 unités de temps, filtrés par leur amplitude (x ATR).        |
//| 2. Zones : les pivots proches (x ATR de référence) sont          |
//|    regroupés, la zone la plus dense d'abord.                     |
//| 3. Force : poids de l'unité de temps x fraîcheur x amplitude,    |
//|    bonus de confluence entre unités et de chiffre rond.          |
//|    100 = zone la plus forte à portée du prix. Elle mesure        |
//|    l'importance passée du niveau, pas une probabilité de rebond  |
//|    (voir README : étude de tenue des zones).                     |
//| 4. Une zone au-dessus du prix est une résistance, en dessous un  |
//|    support : une zone cassée change de rôle d'elle-même.         |
//|                                                                  |
//| Indicateur en lecture seule : aucun ordre n'est passé.           |
//| Buffers (iCustom) : 0 R1 bas, 1 R1 haut, 2 S1 haut, 3 S1 bas,    |
//| 4 force R1, 5 force S1, calculés à l'ouverture de chaque barre   |
//| sur les barres fermées (pas de valeur pour l'historique chargé). |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, DylaneTrader"
#property version     "1.00"
#property description "Zones de supports et résistances multi-unités de temps : pivots regroupés (ATR), force, niveaux de la veille et de la semaine, chiffres ronds, alertes et tableau de bord. Aucun ordre."
#property indicator_chart_window
#property indicator_buffers 6
#property indicator_plots   6

#property indicator_label1  "R1 bas"
#property indicator_type1   DRAW_NONE
#property indicator_label2  "R1 haut"
#property indicator_type2   DRAW_NONE
#property indicator_label3  "S1 haut"
#property indicator_type3   DRAW_NONE
#property indicator_label4  "S1 bas"
#property indicator_type4   DRAW_NONE
#property indicator_label5  "Force R1"
#property indicator_type5   DRAW_NONE
#property indicator_label6  "Force S1"
#property indicator_type6   DRAW_NONE

#define SRZ_VERSION   "1.00"
#define OBJ_PREFIX    "SRZ_"          // préfixe de tous les objets de l'indicateur
#define ZONE_PREFIX   "SRZ_Z_"        // zones et leurs étiquettes
#define LEVEL_PREFIX  "SRZ_L_"        // niveaux de la veille, de la semaine, chiffres ronds
#define PANEL_PREFIX  "SRZ_P_"        // tableau de bord
#define MAX_TF        4
#define PANEL_ROWS    16
#define ALERT_MEMORY  32

//+------------------------------------------------------------------+
//| Énumérations                                                      |
//+------------------------------------------------------------------+
enum ENUM_DISPLAY_MODE
{
   DISPLAY_CHART_ONLY = 0,   // Zones seulement
   DISPLAY_PANEL_ONLY = 1,   // Tableau de bord seulement
   DISPLAY_BOTH       = 2    // Les deux
};

//+------------------------------------------------------------------+
//| Paramètres                                                        |
//+------------------------------------------------------------------+
input group "=== UNITÉS DE TEMPS ==="
input bool            InpUseChartTF     = true;        // Pivots de l'unité du graphique
input ENUM_TIMEFRAMES InpTF2            = PERIOD_H1;   // Unité 2 (Actuelle = désactivée)
input ENUM_TIMEFRAMES InpTF3            = PERIOD_H4;   // Unité 3 (Actuelle = désactivée)
input ENUM_TIMEFRAMES InpTF4            = PERIOD_D1;   // Unité 4 (Actuelle = désactivée)
input ENUM_TIMEFRAMES InpATRTimeframe   = PERIOD_H1;   // Unité de l'ATR de référence (au moins celle du graphique)

input group "=== PIVOTS ==="
input int             InpLookbackBars   = 400;         // Barres analysées par unité de temps
input int             InpPivotBars      = 3;           // Barres de part et d'autre d'un pivot
input double          InpMinSwingATR    = 0.8;         // Amplitude minimale d'un pivot (x ATR de son unité)
input int             InpHalfLifeBars   = 150;         // Demi-vie d'un pivot (barres de son unité)

input group "=== ZONES ==="
input int             InpATRPeriod      = 14;          // Période de l'ATR
input double          InpMergeATR       = 0.35;        // Écart maximal entre pivots d'une zone (x ATR réf.)
input double          InpMinWidthATR    = 0.15;        // Largeur minimale d'une zone (x ATR réf.)
input int             InpZonesPerSide   = 4;           // Zones affichées de chaque côté du prix (1-8)
input int             InpMinStrength    = 15;          // Force minimale affichée (0-100)
input double          InpMaxDistanceATR = 12.0;        // Distance maximale au prix (x ATR réf.)
input double          InpRoundStep      = 0;           // Pas des chiffres ronds (0 = automatique)

input group "=== AFFICHAGE ==="
input ENUM_DISPLAY_MODE InpDisplayMode  = DISPLAY_BOTH; // Mode d'affichage
input color           InpResistanceColor = clrCrimson;   // Couleur des résistances
input color           InpSupportColor   = clrSeaGreen;  // Couleur des supports
input color           InpActiveColor    = clrGoldenrod; // Couleur de la zone où se trouve le prix
input int             InpExtendBars     = 20;          // Prolongement des zones à droite (barres)
input bool            InpShowLabels     = true;        // Étiquettes des zones
input bool            InpShowPeriodLevels = true;      // Plus haut / bas de la veille et de la semaine passée
input bool            InpShowRoundLevels = true;       // Chiffres ronds autour du prix
input int             InpRoundLevelsCount = 3;         // Chiffres ronds de chaque côté du prix
input color           InpLevelColor     = clrSlateGray; // Couleur des niveaux
input int             InpPanelX         = 10;          // Tableau de bord : position X
input int             InpPanelY         = 25;          // Tableau de bord : position Y
input int             InpFontSize       = 9;           // Tableau de bord : taille du texte

input group "=== ALERTES ==="
input bool            InpAlertApproach  = true;        // Approche d'une zone (une fois par visite)
input double          InpApproachATR    = 0.25;        // Seuil d'approche (x ATR réf.)
input bool            InpAlertRejection = true;        // Rejet : la barre touche la zone et clôture du côté d'entrée
input bool            InpAlertBreakout  = true;        // Cassure : clôture de l'autre côté de la zone
input int             InpAlertMinStrength = 60;        // Force minimale des zones alertées (zones affichées seulement)
input int             InpAlertCooldownMin = 60;        // Délai avant de répéter une alerte sur une zone (minutes)
input bool            InpAlertPopup     = true;        // Fenêtre d'alerte
input bool            InpAlertSound     = false;       // Son
input string          InpAlertSoundFile = "alert.wav"; // Fichier son
input bool            InpAlertPush      = false;       // Notification mobile
input bool            InpAlertEmail     = false;       // E-mail

//+------------------------------------------------------------------+
//| Structures                                                        |
//+------------------------------------------------------------------+
struct Pivot
{
   double   price;      // prix du sommet ou du creux
   datetime time;       // ouverture de la barre du pivot
   int      dir;        // +1 sommet, -1 creux
   double   weight;     // poids : unité x fraîcheur x amplitude
   int      tf;         // index de l'unité de temps
};

struct Zone
{
   double   lo;         // bas de la zone
   double   hi;         // haut de la zone
   double   base;       // somme des poids des pivots
   double   raw;        // score brut
   int      force;      // force 0-100
   int      pivots;     // nombre de pivots
   int      highs;      // dont sommets
   int      lows;       // dont creux
   int      tfMask;     // unités de temps présentes (bits)
   datetime first;      // premier pivot
   datetime last;       // dernier pivot
   int      tests;      // passages du prix dans la zone
   int      rejects;    // dont rejets (sortie du côté d'entrée)
   datetime lastTest;   // dernier passage
   bool     round;      // contient un chiffre rond
};

//+------------------------------------------------------------------+
//| Variables globales                                                |
//+------------------------------------------------------------------+
double          g_BufR1Lo[];
double          g_BufR1Hi[];
double          g_BufS1Hi[];
double          g_BufS1Lo[];
double          g_BufR1Force[];
double          g_BufS1Force[];

string          g_Symbol;
int             g_Digits;
ENUM_TIMEFRAMES g_TFs[];               // unités de temps analysées, croissantes
double          g_TFWeight[];          // poids de chaque unité
ENUM_TIMEFRAMES g_RefTF;               // unité de l'ATR de référence et des passages
MqlRates        g_RefRates[];          // barres de l'unité de référence
double          g_RefATR    = 0;
double          g_RoundStep = 0;

Zone            g_Zones[];             // toutes les zones, triées par prix
int             g_Res[];               // résistances affichées, la plus proche d'abord
int             g_Sup[];               // supports affichés, le plus proche d'abord
int             g_Active   = -1;       // zone qui contient le prix (-1 : aucune)
string          g_DrawSignature = "";

double          g_PDH = 0, g_PDL = 0, g_PWH = 0, g_PWL = 0;
datetime        g_DayStart = 0, g_WeekStart = 0;

datetime        g_LastCalcBar = 0;
bool            g_NeedCalc    = true;
uint            g_LastPanelMs = 0;

int             g_ApproachState[];     // 0 loin, 1 proche ou dans la zone (par zone)
string          g_AlertEvent[ALERT_MEMORY];
double          g_AlertPrice[ALERT_MEMORY];
datetime        g_AlertTime[ALERT_MEMORY];
int             g_AlertNext  = 0;
string          g_LastEventText = "-";

//+------------------------------------------------------------------+
//| Initialisation                                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   g_Symbol = _Symbol;
   g_Digits = (int)SymbolInfoInteger(g_Symbol, SYMBOL_DIGITS);

   // --- Validation des paramètres ---
   if(InpLookbackBars < 50 || InpPivotBars < 1 || InpATRPeriod < 2 || InpHalfLifeBars < 1)
   {
      Print("SRZones : paramètres invalides (barres analysées >= 50, pivot >= 1, ATR >= 2, demi-vie >= 1)");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMergeATR <= 0 || InpMinWidthATR < 0 || InpMaxDistanceATR <= 0 || InpZonesPerSide < 1 || InpZonesPerSide > 8)
   {
      Print("SRZones : paramètres de zones invalides (écart > 0, distance > 0, zones par côté entre 1 et 8)");
      return(INIT_PARAMETERS_INCORRECT);
   }

   BuildTimeframes();

   // --- Buffers lisibles par iCustom et dans la fenêtre des données ---
   SetIndexBuffer(0, g_BufR1Lo,    INDICATOR_DATA);
   SetIndexBuffer(1, g_BufR1Hi,    INDICATOR_DATA);
   SetIndexBuffer(2, g_BufS1Hi,    INDICATOR_DATA);
   SetIndexBuffer(3, g_BufS1Lo,    INDICATOR_DATA);
   SetIndexBuffer(4, g_BufR1Force, INDICATOR_DATA);
   SetIndexBuffer(5, g_BufS1Force, INDICATOR_DATA);
   for(int p = 0; p < 6; p++)
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   IndicatorSetInteger(INDICATOR_DIGITS, g_Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "SRZones");

   ArrayResize(g_Res, 0);
   ArrayResize(g_Sup, 0);
   for(int k = 0; k < ALERT_MEMORY; k++)
   {
      g_AlertEvent[k] = "";
      g_AlertPrice[k] = 0;
      g_AlertTime[k]  = 0;
   }

   if(ShowPanel())
      CreatePanel();

   // Le minuteur relance le calcul tant que l'historique des autres unités n'est pas chargé
   // (week-end, symbole qui vient d'être ouvert) et rafraîchit le tableau de bord sans tick
   EventSetTimer(2);

   string tfs = "";
   for(int i = 0; i < ArraySize(g_TFs); i++)
      tfs += (i > 0 ? " " : "") + TFName(g_TFs[i]);
   PrintFormat("SRZones %s : %s %s, pivots %s, ATR de référence %s", SRZ_VERSION, g_Symbol,
               TFName((ENUM_TIMEFRAMES)_Period), tfs, TFName(g_RefTF));
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Libération des ressources                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   ObjectsDeleteAll(0, OBJ_PREFIX);
   ChartRedraw();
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
   if(rates_total < 3)
      return(0);

   int  last   = rates_total - 1;
   bool newBar = (time[last] != g_LastCalcBar);

   // --- Zones recalculées à chaque nouvelle barre, sur les barres fermées ---
   if(newBar || g_NeedCalc)
   {
      if(ComputeZones(close[last]))
      {
         g_LastCalcBar = time[last];
         g_NeedCalc    = false;
         SelectZones(close[last]);
         if(ShowChart())
            DrawAll();
         // Alertes de clôture sur la barre qui vient de se fermer
         if(newBar && prev_calculated > 0)
            CheckCloseAlerts(high, low, close, last - 1);
      }
      else
         g_NeedCalc = true;   // historique incomplet : nouvel essai au prochain tick ou par le minuteur
   }

   // --- Buffers : rien sur l'historique chargé, valeurs courantes ensuite ---
   int start = (prev_calculated == 0) ? 0 : prev_calculated - 1;
   for(int i = start; i < rates_total; i++)
   {
      if(prev_calculated == 0 && i < last)
      {
         g_BufR1Lo[i] = EMPTY_VALUE; g_BufR1Hi[i] = EMPTY_VALUE; g_BufR1Force[i] = EMPTY_VALUE;
         g_BufS1Hi[i] = EMPTY_VALUE; g_BufS1Lo[i] = EMPTY_VALUE; g_BufS1Force[i] = EMPTY_VALUE;
         continue;
      }
      FillBuffers(i);
   }

   // --- Tick : zones affichées (le prix a pu entrer dans une zone), alertes, tableau de bord ---
   if(!g_NeedCalc)
   {
      double price = close[last];
      SelectZones(price);
      if(ShowChart())
      {
         string sig = SelectionSignature();
         if(sig != g_DrawSignature)
            DrawAll();
      }
      CheckTickAlerts(price);
      if(ShowPanel() && (GetTickCount() - g_LastPanelMs > 250 || newBar))
      {
         UpdatePanel(price);
         g_LastPanelMs = GetTickCount();
      }
   }
   return(rates_total);
}

//+------------------------------------------------------------------+
//| Minuteur : calcul en attente de l'historique, tableau de bord     |
//+------------------------------------------------------------------+
void OnTimer()
{
   double price = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
   if(price <= 0)
      return;
   if(g_NeedCalc)
   {
      if(!ComputeZones(price))
         return;
      g_NeedCalc = false;
      SelectZones(price);
      if(ShowChart())
         DrawAll();
   }
   if(ShowPanel())
      UpdatePanel(price);
}

//+------------------------------------------------------------------+
//| Unités de temps                                                   |
//+------------------------------------------------------------------+
//! Construit la liste des unités analysées : celle du graphique et les unités
//! supérieures ou égales choisies, sans doublon, de la plus petite à la plus grande
void BuildTimeframes()
{
   ArrayResize(g_TFs, 0);
   ENUM_TIMEFRAMES chartTF = (ENUM_TIMEFRAMES)_Period;
   ENUM_TIMEFRAMES cand[MAX_TF];
   cand[0] = InpUseChartTF ? chartTF : PERIOD_CURRENT;
   cand[1] = InpTF2;
   cand[2] = InpTF3;
   cand[3] = InpTF4;
   for(int k = 0; k < MAX_TF; k++)
   {
      if(cand[k] == PERIOD_CURRENT)
         continue;
      if(PeriodSeconds(cand[k]) < PeriodSeconds(chartTF))
         continue;   // une unité plus fine que le graphique ajouterait du bruit
      bool dup = false;
      for(int j = 0; j < ArraySize(g_TFs); j++)
         if(g_TFs[j] == cand[k])
            dup = true;
      if(dup)
         continue;
      int n = ArraySize(g_TFs);
      ArrayResize(g_TFs, n + 1);
      g_TFs[n] = cand[k];
   }
   if(ArraySize(g_TFs) == 0)
   {
      ArrayResize(g_TFs, 1);
      g_TFs[0] = chartTF;
   }
   // Tri croissant (au plus 4 éléments)
   for(int a = 1; a < ArraySize(g_TFs); a++)
   {
      ENUM_TIMEFRAMES v = g_TFs[a];
      int b = a - 1;
      while(b >= 0 && PeriodSeconds(g_TFs[b]) > PeriodSeconds(v))
      {
         g_TFs[b + 1] = g_TFs[b];
         b--;
      }
      g_TFs[b + 1] = v;
   }
   // Poids : racine du rapport à l'heure, borné (M15 0,5 ; H1 1 ; H4 2 ; D1 4)
   ArrayResize(g_TFWeight, ArraySize(g_TFs));
   for(int i = 0; i < ArraySize(g_TFs); i++)
      g_TFWeight[i] = MathMax(0.5, MathMin(4.0, MathSqrt(PeriodSeconds(g_TFs[i]) / 3600.0)));

   g_RefTF = (PeriodSeconds(InpATRTimeframe) >= PeriodSeconds(chartTF)) ? InpATRTimeframe : chartTF;
   if(g_RefTF == PERIOD_CURRENT)
      g_RefTF = chartTF;
}

//! Nom court d'une unité de temps (H1, M15...)
string TFName(const ENUM_TIMEFRAMES tf)
{
   ENUM_TIMEFRAMES t = (tf == PERIOD_CURRENT) ? (ENUM_TIMEFRAMES)_Period : tf;
   return(StringSubstr(EnumToString(t), 7));
}

//+------------------------------------------------------------------+
//| Calcul des zones                                                  |
//+------------------------------------------------------------------+
//! ATR (moyenne simple du true range) de chaque barre d'un tableau de cours
//! @param r   barres, de la plus ancienne à la plus récente
//! @param atr résultat (0 tant que la période n'est pas remplie)
void ComputeATR(const MqlRates &r[], double &atr[])
{
   int n = ArraySize(r);
   ArrayResize(atr, n);
   ArrayInitialize(atr, 0);
   double sum = 0;
   for(int i = 1; i < n; i++)
   {
      double tr = MathMax(r[i].high - r[i].low,
                          MathMax(MathAbs(r[i].high - r[i - 1].close), MathAbs(r[i].low - r[i - 1].close)));
      sum += tr;
      if(i > InpATRPeriod)
      {
         double old = MathMax(r[i - InpATRPeriod].high - r[i - InpATRPeriod].low,
                              MathMax(MathAbs(r[i - InpATRPeriod].high - r[i - InpATRPeriod - 1].close),
                                      MathAbs(r[i - InpATRPeriod].low - r[i - InpATRPeriod - 1].close)));
         sum -= old;
      }
      if(i >= InpATRPeriod)
         atr[i] = sum / InpATRPeriod;
   }
}

//! Ajoute les pivots d'une unité de temps
//! @return false si l'historique de cette unité n'est pas encore disponible
bool CollectPivots(const int tfIndex, Pivot &piv[])
{
   ENUM_TIMEFRAMES tf = g_TFs[tfIndex];
   int want = InpLookbackBars + 2 * InpPivotBars + InpATRPeriod + 2;
   MqlRates r[];
   int n = CopyRates(g_Symbol, tf, 0, want, r);
   if(n < 2 * InpPivotBars + InpATRPeriod + 10)
      return(false);

   double atr[];
   ComputeATR(r, atr);
   int N         = InpPivotBars;
   int lastClose = n - 2;                       // la barre n-1 est en formation
   int from      = MathMax(N, InpATRPeriod + 1);
   for(int i = from; i <= lastClose - N; i++)
   {
      if(atr[i] <= 0)
         continue;
      bool isHigh = true, isLow = true;
      double lowest = r[i].low, highest = r[i].high;
      for(int k = 1; k <= N; k++)
      {
         // Égalités : le premier extrême l'emporte
         if(r[i - k].high >= r[i].high || r[i + k].high > r[i].high) isHigh = false;
         if(r[i - k].low  <= r[i].low  || r[i + k].low  < r[i].low)  isLow  = false;
         lowest  = MathMin(lowest,  MathMin(r[i - k].low,  r[i + k].low));
         highest = MathMax(highest, MathMax(r[i - k].high, r[i + k].high));
      }
      double age   = (double)(lastClose - i);
      double decay = MathPow(0.5, age / InpHalfLifeBars);
      if(isHigh)
      {
         double swing = (r[i].high - lowest) / atr[i];
         if(swing >= InpMinSwingATR)
            AddPivot(piv, r[i].high, r[i].time, +1, g_TFWeight[tfIndex] * decay * (1.0 + MathMin(swing, 3.0) / 3.0), tfIndex);
      }
      if(isLow)
      {
         double swing = (highest - r[i].low) / atr[i];
         if(swing >= InpMinSwingATR)
            AddPivot(piv, r[i].low, r[i].time, -1, g_TFWeight[tfIndex] * decay * (1.0 + MathMin(swing, 3.0) / 3.0), tfIndex);
      }
   }
   return(true);
}

//! Ajoute un pivot au tableau
void AddPivot(Pivot &piv[], const double price, const datetime t, const int dir, const double w, const int tf)
{
   int n = ArraySize(piv);
   ArrayResize(piv, n + 1, 256);
   piv[n].price  = price;
   piv[n].time   = t;
   piv[n].dir    = dir;
   piv[n].weight = w;
   piv[n].tf     = tf;
}

//! Un même extrême vu sur plusieurs unités (le sommet H1 est aussi un sommet M15) ne compte
//! qu'une fois : on garde le pivot de l'unité la plus haute, celui qui pèse le plus
void DedupePivots(Pivot &piv[])
{
   int    n   = ArraySize(piv);
   double eps = SymbolInfoDouble(g_Symbol, SYMBOL_POINT) / 2.0;
   bool   drop[];
   ArrayResize(drop, n);
   ArrayInitialize(drop, false);
   for(int i = 0; i < n; i++)
      for(int j = 0; j < n && !drop[i]; j++)
      {
         if(piv[j].tf <= piv[i].tf || piv[j].dir != piv[i].dir || MathAbs(piv[j].price - piv[i].price) > eps)
            continue;
         // Le pivot inférieur est dans la barre du pivot supérieur
         if(piv[i].time >= piv[j].time && piv[i].time < piv[j].time + PeriodSeconds(g_TFs[piv[j].tf]))
            drop[i] = true;
      }
   int m = 0;
   for(int i = 0; i < n; i++)
      if(!drop[i])
         piv[m++] = piv[i];
   ArrayResize(piv, m);
}

//! Tri des pivots par prix croissant (tri par insertion, quelques centaines d'éléments)
void SortPivots(Pivot &piv[])
{
   int n = ArraySize(piv);
   for(int a = 1; a < n; a++)
   {
      Pivot v = piv[a];
      int b = a - 1;
      while(b >= 0 && piv[b].price > v.price)
      {
         piv[b + 1] = piv[b];
         b--;
      }
      piv[b + 1] = v;
   }
}

//! Tri des zones par bas croissant
void SortZones(Zone &z[])
{
   int n = ArraySize(z);
   for(int a = 1; a < n; a++)
   {
      Zone v = z[a];
      int b = a - 1;
      while(b >= 0 && z[b].lo > v.lo)
      {
         z[b + 1] = z[b];
         b--;
      }
      z[b + 1] = v;
   }
}

//! Ajoute un pivot à une zone
void ZoneAddPivot(Zone &z, const Pivot &p)
{
   z.lo     = MathMin(z.lo, p.price);
   z.hi     = MathMax(z.hi, p.price);
   z.base  += p.weight;
   z.pivots++;
   if(p.dir > 0) z.highs++;
   else          z.lows++;
   z.tfMask |= (1 << p.tf);
   if(z.first == 0 || p.time < z.first) z.first = p.time;
   if(p.time > z.last)                  z.last  = p.time;
}

//! Zone vide
void ZoneReset(Zone &z)
{
   z.lo = DBL_MAX; z.hi = -DBL_MAX; z.base = 0; z.raw = 0; z.force = 0;
   z.pivots = 0; z.highs = 0; z.lows = 0; z.tfMask = 0;
   z.first = 0; z.last = 0; z.tests = 0; z.rejects = 0; z.lastTest = 0; z.round = false;
}

//! Nombre d'unités de temps présentes dans une zone
int TFCount(const int mask)
{
   int c = 0;
   for(int k = 0; k < MAX_TF; k++)
      if((mask & (1 << k)) != 0)
         c++;
   return(c);
}

//! Calcule toutes les zones à partir des barres fermées
//! @param price prix courant (normalisation de la force)
//! @return false si l'historique n'est pas encore disponible
bool ComputeZones(const double price)
{
   // --- ATR de référence et barres pour compter les passages ---
   int want = InpLookbackBars + InpATRPeriod + 2;
   int nRef = CopyRates(g_Symbol, g_RefTF, 0, want, g_RefRates);
   if(nRef < InpATRPeriod + 10)
      return(false);
   double refAtr[];
   ComputeATR(g_RefRates, refAtr);
   g_RefATR = refAtr[nRef - 2];
   if(g_RefATR <= 0)
      return(false);

   // --- Pivots de toutes les unités ---
   Pivot piv[];
   for(int t = 0; t < ArraySize(g_TFs); t++)
      if(!CollectPivots(t, piv))
         return(false);
   DedupePivots(piv);
   SortPivots(piv);
   int n = ArraySize(piv);

   // --- Regroupement : la fenêtre de pivots la plus dense d'abord ---
   double tol = InpMergeATR * g_RefATR;
   bool used[];
   ArrayResize(used, n);
   ArrayInitialize(used, false);
   Zone zones[];
   int remaining = n;
   while(remaining > 0)
   {
      double best = -1;
      int    bestI = -1;
      int    lo = 0, hi = 0;
      double sum = 0;
      for(int i = 0; i < n; i++)
      {
         while(hi < n && piv[hi].price <= piv[i].price + tol)
         {
            if(!used[hi]) sum += piv[hi].weight;
            hi++;
         }
         while(piv[lo].price < piv[i].price - tol)
         {
            if(!used[lo]) sum -= piv[lo].weight;
            lo++;
         }
         if(!used[i] && sum > best)
         {
            best  = sum;
            bestI = i;
         }
      }
      if(bestI < 0)
         break;
      Zone z;
      ZoneReset(z);
      for(int j = 0; j < n; j++)
      {
         if(used[j] || MathAbs(piv[j].price - piv[bestI].price) > tol)
            continue;
         ZoneAddPivot(z, piv[j]);
         used[j] = true;
         remaining--;
      }
      int nz = ArraySize(zones);
      ArrayResize(zones, nz + 1, 64);
      zones[nz] = z;
   }

   // --- Fusion des zones qui se chevauchent, largeur minimale ---
   SortZones(zones);
   ArrayResize(g_Zones, 0);
   double minWidth = InpMinWidthATR * g_RefATR;
   for(int k = 0; k < ArraySize(zones); k++)
   {
      Zone z = zones[k];
      if(z.hi - z.lo < minWidth)
      {
         double mid = (z.lo + z.hi) / 2.0;
         z.lo = mid - minWidth / 2.0;
         z.hi = mid + minWidth / 2.0;
      }
      int m = ArraySize(g_Zones);
      if(m > 0 && z.lo <= g_Zones[m - 1].hi)
      {
         Zone prev = g_Zones[m - 1];
         prev.lo      = MathMin(prev.lo, z.lo);
         prev.hi      = MathMax(prev.hi, z.hi);
         prev.base   += z.base;
         prev.pivots += z.pivots;
         prev.highs  += z.highs;
         prev.lows   += z.lows;
         prev.tfMask |= z.tfMask;
         prev.first   = MathMin(prev.first, z.first);
         prev.last    = MathMax(prev.last, z.last);
         g_Zones[m - 1] = prev;
         continue;
      }
      ArrayResize(g_Zones, m + 1, 64);
      g_Zones[m] = z;
   }

   // --- Chiffres ronds ---
   g_RoundStep = (InpRoundStep > 0) ? InpRoundStep : AutoRoundStep();

   // --- Passages du prix, score brut ---
   double maxRaw = 0;
   for(int k = 0; k < ArraySize(g_Zones); k++)
   {
      CountTests(g_Zones[k]);
      if(g_RoundStep > 0)
         g_Zones[k].round = (MathFloor(g_Zones[k].hi / g_RoundStep) * g_RoundStep >= g_Zones[k].lo);
      // Le taux de rejet des passages n'entre pas dans la force : il ne prédit pas le rebond
      // (étude de tenue, README) et il est gonflé par construction (chaque pivot est un rejet)
      double confluence = 1.0 + 0.25 * (TFCount(g_Zones[k].tfMask) - 1);
      g_Zones[k].raw    = g_Zones[k].base * confluence * (g_Zones[k].round ? 1.1 : 1.0);
      if(ZoneDistance(g_Zones[k], price) <= InpMaxDistanceATR * g_RefATR)
         maxRaw = MathMax(maxRaw, g_Zones[k].raw);
   }
   // --- Force 0-100 : 100 = zone la plus forte à portée du prix ---
   for(int k = 0; k < ArraySize(g_Zones); k++)
      g_Zones[k].force = (maxRaw > 0) ? (int)MathMin(100, MathRound(100.0 * g_Zones[k].raw / maxRaw)) : 0;

   ResetApproachState(price);
   ComputePeriodLevels();
   return(true);
}

//! Compte les passages du prix dans une zone sur l'unité de référence (barres fermées).
//! Un passage commence quand une barre touche la zone en venant de l'extérieur et se termine
//! à la première clôture hors de la zone : rejet si elle est du côté d'entrée, traversée sinon.
void CountTests(Zone &z)
{
   int  n = ArraySize(g_RefRates);
   bool inside = false;
   int  side   = 0;
   z.tests = 0; z.rejects = 0; z.lastTest = 0;
   for(int i = 1; i <= n - 2; i++)
   {
      bool touch = (g_RefRates[i].high >= z.lo && g_RefRates[i].low <= z.hi);
      if(!inside)
      {
         if(!touch)
            continue;
         double pc = g_RefRates[i - 1].close;
         side = (pc > z.hi) ? +1 : (pc < z.lo ? -1 : 0);
         if(side == 0)
            continue;   // départ dans la zone : pas de côté d'entrée
         inside = true;
         z.lastTest = g_RefRates[i].time;
      }
      double c = g_RefRates[i].close;
      if(c > z.hi || c < z.lo)
      {
         int exitSide = (c > z.hi) ? +1 : -1;
         z.tests++;
         if(exitSide == side)
            z.rejects++;
         inside = false;
      }
   }
}

//! Distance du prix à une zone (0 si le prix est dedans)
double ZoneDistance(const Zone &z, const double price)
{
   if(price > z.hi) return(price - z.hi);
   if(price < z.lo) return(z.lo - price);
   return(0);
}

//! Pas des chiffres ronds : le plus grand nombre 1, 2 ou 5 x 10^k inférieur à l'ATR journalier
//! (or vers 4000 : 50 ; EURUSD : 0,005 ; USDJPY : 1)
double AutoRoundStep()
{
   MqlRates d[];
   int n = CopyRates(g_Symbol, PERIOD_D1, 1, InpATRPeriod + 1, d);
   if(n < 3)
      return(0);
   double atr[];
   ComputeATR(d, atr);
   double a = 0;
   for(int i = n - 1; i >= 0 && a <= 0; i--)
      a = atr[i];
   if(a <= 0)
   {
      for(int i = 0; i < n; i++)
         a += (d[i].high - d[i].low) / n;
   }
   if(a <= 0)
      return(0);
   double base = MathPow(10.0, MathFloor(MathLog10(a)));
   double m    = a / base;
   return(base * (m >= 5 ? 5 : (m >= 2 ? 2 : 1)));
}

//! Plus haut / bas de la veille et de la semaine passée (jours et semaines du serveur)
void ComputePeriodLevels()
{
   g_PDH = iHigh(g_Symbol, PERIOD_D1, 1);
   g_PDL = iLow(g_Symbol, PERIOD_D1, 1);
   g_PWH = iHigh(g_Symbol, PERIOD_W1, 1);
   g_PWL = iLow(g_Symbol, PERIOD_W1, 1);
   g_DayStart  = iTime(g_Symbol, PERIOD_D1, 0);
   g_WeekStart = iTime(g_Symbol, PERIOD_W1, 0);
}

//+------------------------------------------------------------------+
//| Sélection des zones affichées                                     |
//+------------------------------------------------------------------+
//! Zones affichées : les plus proches de chaque côté du prix, au-dessus de la force minimale
void SelectZones(const double price)
{
   ArrayResize(g_Res, 0);
   ArrayResize(g_Sup, 0);
   g_Active = -1;
   int    n       = ArraySize(g_Zones);
   double maxDist = InpMaxDistanceATR * g_RefATR;
   // Zone qui contient le prix : la plus forte si plusieurs
   for(int k = 0; k < n; k++)
      if(price >= g_Zones[k].lo && price <= g_Zones[k].hi && g_Zones[k].force >= InpMinStrength)
         if(g_Active < 0 || g_Zones[k].force > g_Zones[g_Active].force)
            g_Active = k;
   // Résistances : zones au-dessus, par bas croissant (g_Zones est trié par bas)
   for(int k = 0; k < n && ArraySize(g_Res) < InpZonesPerSide; k++)
   {
      if(k == g_Active || g_Zones[k].lo <= price || g_Zones[k].force < InpMinStrength)
         continue;
      if(g_Zones[k].lo - price > maxDist)
         break;
      int m = ArraySize(g_Res);
      ArrayResize(g_Res, m + 1);
      g_Res[m] = k;
   }
   // Supports : zones en dessous, par haut décroissant
   int idx[];
   ArrayResize(idx, 0);
   for(int k = 0; k < n; k++)
      if(k != g_Active && g_Zones[k].hi < price && g_Zones[k].force >= InpMinStrength
         && price - g_Zones[k].hi <= maxDist)
      {
         int m = ArraySize(idx);
         ArrayResize(idx, m + 1);
         idx[m] = k;
      }
   for(int a = 1; a < ArraySize(idx); a++)
   {
      int v = idx[a];
      int b = a - 1;
      while(b >= 0 && g_Zones[idx[b]].hi < g_Zones[v].hi)
      {
         idx[b + 1] = idx[b];
         b--;
      }
      idx[b + 1] = v;
   }
   for(int a = 0; a < ArraySize(idx) && a < InpZonesPerSide; a++)
   {
      ArrayResize(g_Sup, a + 1);
      g_Sup[a] = idx[a];
   }
}

//! Signature de la sélection : les objets ne sont redessinés que si elle change
string SelectionSignature()
{
   string s = IntegerToString(g_Active) + "|";
   for(int i = 0; i < ArraySize(g_Res); i++) s += IntegerToString(g_Res[i]) + ",";
   s += "|";
   for(int i = 0; i < ArraySize(g_Sup); i++) s += IntegerToString(g_Sup[i]) + ",";
   return(s + "|" + IntegerToString((long)g_LastCalcBar));
}

//! Valeurs des buffers pour une barre (zones courantes)
void FillBuffers(const int i)
{
   bool hasR = (ArraySize(g_Res) > 0);
   bool hasS = (ArraySize(g_Sup) > 0);
   g_BufR1Lo[i]    = hasR ? g_Zones[g_Res[0]].lo    : EMPTY_VALUE;
   g_BufR1Hi[i]    = hasR ? g_Zones[g_Res[0]].hi    : EMPTY_VALUE;
   g_BufR1Force[i] = hasR ? g_Zones[g_Res[0]].force : EMPTY_VALUE;
   g_BufS1Hi[i]    = hasS ? g_Zones[g_Sup[0]].hi    : EMPTY_VALUE;
   g_BufS1Lo[i]    = hasS ? g_Zones[g_Sup[0]].lo    : EMPTY_VALUE;
   g_BufS1Force[i] = hasS ? g_Zones[g_Sup[0]].force : EMPTY_VALUE;
}

//+------------------------------------------------------------------+
//| Dessin                                                            |
//+------------------------------------------------------------------+
bool ShowChart() { return(InpDisplayMode != DISPLAY_PANEL_ONLY); }
bool ShowPanel() { return(InpDisplayMode != DISPLAY_CHART_ONLY); }

//! Mélange une couleur avec le fond du graphique (opacité simulée)
//! @param a opacité 0-1
color Blend(const color c, const color bg, const double a)
{
   int c1 = (int)c, c2 = (int)bg;
   int r = (int)MathRound((c1 & 0xFF) * a + (c2 & 0xFF) * (1 - a));
   int g = (int)MathRound(((c1 >> 8) & 0xFF) * a + ((c2 >> 8) & 0xFF) * (1 - a));
   int b = (int)MathRound(((c1 >> 16) & 0xFF) * a + ((c2 >> 16) & 0xFF) * (1 - a));
   return((color)((b << 16) | (g << 8) | r));
}

//! Unités de temps d'une zone, en texte (H1·H4·D1)
string ZoneTFText(const Zone &z)
{
   string s = "";
   for(int k = 0; k < ArraySize(g_TFs); k++)
      if((z.tfMask & (1 << k)) != 0)
         s += (s == "" ? "" : "·") + TFName(g_TFs[k]);
   return(s);
}

//! Redessine les zones affichées et les niveaux
void DrawAll()
{
   ObjectsDeleteAll(0, ZONE_PREFIX);
   ObjectsDeleteAll(0, LEVEL_PREFIX);
   datetime right = TimeCurrent() + (datetime)(InpExtendBars * PeriodSeconds(_Period));
   color bg = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);

   for(int i = 0; i < ArraySize(g_Res); i++)
      DrawZone("R" + IntegerToString(i + 1), g_Zones[g_Res[i]], InpResistanceColor, bg, right);
   for(int i = 0; i < ArraySize(g_Sup); i++)
      DrawZone("S" + IntegerToString(i + 1), g_Zones[g_Sup[i]], InpSupportColor, bg, right);
   if(g_Active >= 0)
      DrawZone("Z", g_Zones[g_Active], InpActiveColor, bg, right);

   if(InpShowPeriodLevels)
   {
      DrawLevel("PDH", g_PDH, g_DayStart,  right, "Haut veille");
      DrawLevel("PDL", g_PDL, g_DayStart,  right, "Bas veille");
      DrawLevel("PWH", g_PWH, g_WeekStart, right, "Haut sem. passée");
      DrawLevel("PWL", g_PWL, g_WeekStart, right, "Bas sem. passée");
   }
   if(InpShowRoundLevels && g_RoundStep > 0)
   {
      double price = SymbolInfoDouble(g_Symbol, SYMBOL_BID);
      if(price <= 0 && ArraySize(g_RefRates) > 0)
         price = g_RefRates[ArraySize(g_RefRates) - 1].close;
      double base = MathFloor(price / g_RoundStep) * g_RoundStep;
      for(int k = -InpRoundLevelsCount + 1; k <= InpRoundLevelsCount; k++)
      {
         double lvl  = base + k * g_RoundStep;
         string name = LEVEL_PREFIX + "RN" + IntegerToString(k + InpRoundLevelsCount);
         ObjectCreate(0, name, OBJ_HLINE, 0, 0, lvl);
         ObjectSetInteger(0, name, OBJPROP_COLOR, Blend(InpLevelColor, bg, 0.6));
         ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT);
         ObjectSetInteger(0, name, OBJPROP_BACK, true);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
         ObjectSetString(0, name, OBJPROP_TOOLTIP, "Chiffre rond " + DoubleToString(lvl, g_Digits));
      }
   }
   g_DrawSignature = SelectionSignature();
   ChartRedraw();
}

//! Dessine une zone (rectangle plein derrière les bougies) et son étiquette
void DrawZone(const string tag, const Zone &z, const color base, const color bg, const datetime right)
{
   string name = ZONE_PREFIX + tag;
   double alpha = 0.18 + 0.42 * z.force / 100.0;
   ObjectCreate(0, name, OBJ_RECTANGLE, 0, z.first, z.hi, right, z.lo);
   ObjectSetInteger(0, name, OBJPROP_COLOR, Blend(base, bg, alpha));
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   string flip = (z.highs > 0 && z.lows > 0) ? "oui (sommets et creux)" : "non";
   string tip  = StringFormat("%s  %s - %s\nForce %d / 100\nPivots %d (%d sommets, %d creux), unités %s\nPassages du prix (%s) : %d, ressortis du côté d'entrée : %d%s\nChangement de rôle : %s%s",
                              tag, DoubleToString(z.lo, g_Digits), DoubleToString(z.hi, g_Digits), z.force,
                              z.pivots, z.highs, z.lows, ZoneTFText(z), TFName(g_RefTF), z.tests, z.rejects,
                              (z.lastTest > 0 ? ", dernier " + TimeToString(z.lastTest, TIME_DATE | TIME_MINUTES) : ""),
                              flip, (z.round ? "\nContient un chiffre rond" : ""));
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tip);

   if(!InpShowLabels)
      return;
   string lbl  = name + "_T";
   string text = StringFormat("%s  F%d  %s%s", (tag == "Z" ? "Prix dans la zone" : tag), z.force,
                              ZoneTFText(z), (z.highs > 0 && z.lows > 0 ? "  flip" : ""));
   ObjectCreate(0, lbl, OBJ_TEXT, 0, right, (z.lo + z.hi) / 2.0);
   ObjectSetString(0, lbl, OBJPROP_TEXT, text);
   ObjectSetString(0, lbl, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, lbl, OBJPROP_COLOR, base);
   ObjectSetInteger(0, lbl, OBJPROP_ANCHOR, ANCHOR_RIGHT);
   ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, lbl, OBJPROP_HIDDEN, true);
   ObjectSetString(0, lbl, OBJPROP_TOOLTIP, tip);
}

//! Dessine un niveau horizontal du début de la période jusqu'à droite
void DrawLevel(const string tag, const double price, const datetime from, const datetime right, const string tip)
{
   if(price <= 0 || from <= 0)
      return;
   string name = LEVEL_PREFIX + tag;
   ObjectCreate(0, name, OBJ_TREND, 0, from, price, right, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, InpLevelColor);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DASH);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tip + " " + DoubleToString(price, g_Digits));
   string lbl = name + "_T";
   ObjectCreate(0, lbl, OBJ_TEXT, 0, from, price);
   ObjectSetString(0, lbl, OBJPROP_TEXT, tag);
   ObjectSetString(0, lbl, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE, 7);
   ObjectSetInteger(0, lbl, OBJPROP_COLOR, InpLevelColor);
   ObjectSetInteger(0, lbl, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, lbl, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| Tableau de bord                                                   |
//+------------------------------------------------------------------+
//! Crée le fond et les lignes du tableau de bord
void CreatePanel()
{
   string bg = PANEL_PREFIX + "Bg";
   ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, 380);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, 60);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'24,26,34');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, C'70,74,90');
   ObjectSetInteger(0, bg, OBJPROP_BACK, false);
   ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
   for(int k = 0; k < PANEL_ROWS; k++)
   {
      string name = PANEL_PREFIX + "R" + IntegerToString(k);
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, InpPanelX + 10);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, InpPanelY + 8 + k * (InpFontSize + 7));
      ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, InpFontSize);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clrWhiteSmoke);
      ObjectSetString(0, name, OBJPROP_TEXT, " ");
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   }
   ChartRedraw();
}

//! Écrit une ligne du tableau de bord
void PanelRow(int &row, const string text, const color clr)
{
   if(row >= PANEL_ROWS)
      return;
   string name = PANEL_PREFIX + "R" + IntegerToString(row);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   row++;
}

//! Ligne d'une zone : nom, bornes, distance au prix, force
string ZoneRow(const string tag, const Zone &z, const double price)
{
   double d = (price > z.hi) ? z.hi - price : (price < z.lo ? z.lo - price : 0);
   string dist = (d >= 0 ? "+" : "") + DoubleToString(d, g_Digits);
   return(StringFormat("%-3s %s-%s %10s %4.1f ATR  F%3d", tag, DoubleToString(z.lo, g_Digits),
                       DoubleToString(z.hi, g_Digits), dist, MathAbs(d) / g_RefATR, z.force));
}

//! Met à jour le tableau de bord
void UpdatePanel(const double price)
{
   if(g_RefATR <= 0)
      return;
   int row = 0;
   PanelRow(row, StringFormat("SRZones %s  %s %s", SRZ_VERSION, g_Symbol, TFName((ENUM_TIMEFRAMES)_Period)), clrGold);
   string tfs = "";
   for(int i = 0; i < ArraySize(g_TFs); i++)
      tfs += (i > 0 ? " " : "") + TFName(g_TFs[i]);
   PanelRow(row, StringFormat("Pivots %s | ATR %s %s", tfs, TFName(g_RefTF), DoubleToString(g_RefATR, g_Digits)), clrSilver);

   int shown = MathMin(ArraySize(g_Res), 4);
   for(int i = shown - 1; i >= 0; i--)
      PanelRow(row, ZoneRow("R" + IntegerToString(i + 1), g_Zones[g_Res[i]], price), InpResistanceColor);
   if(shown == 0)
      PanelRow(row, "R   aucune résistance à portée", clrGray);

   if(g_Active >= 0)
      PanelRow(row, StringFormat(">>  %s  DANS %s", DoubleToString(price, g_Digits),
                                 StringSubstr(ZoneRow("", g_Zones[g_Active], price), 4)), InpActiveColor);
   else
      PanelRow(row, StringFormat(">>  %s", DoubleToString(price, g_Digits)), clrWhite);

   shown = MathMin(ArraySize(g_Sup), 4);
   for(int i = 0; i < shown; i++)
      PanelRow(row, ZoneRow("S" + IntegerToString(i + 1), g_Zones[g_Sup[i]], price), InpSupportColor);
   if(shown == 0)
      PanelRow(row, "S   aucun support à portée", clrGray);

   // Rapport gain / risque si l'on entrait maintenant : stop derrière la zone, objectif à la zone opposée
   string rr = "R/R ici : ";
   int buyStop  = (g_Active >= 0) ? g_Active : (ArraySize(g_Sup) > 0 ? g_Sup[0] : -1);
   int sellStop = (g_Active >= 0) ? g_Active : (ArraySize(g_Res) > 0 ? g_Res[0] : -1);
   double pad = 0.1 * g_RefATR;
   if(buyStop >= 0 && ArraySize(g_Res) > 0)
   {
      double risk = price - (g_Zones[buyStop].lo - pad);
      double gain = g_Zones[g_Res[0]].lo - price;
      rr += (risk > 0 ? StringFormat("achat %.1f", gain / risk) : "achat -");
   }
   else
      rr += "achat -";
   if(sellStop >= 0 && ArraySize(g_Sup) > 0)
   {
      double risk = (g_Zones[sellStop].hi + pad) - price;
      double gain = price - g_Zones[g_Sup[0]].hi;
      rr += (risk > 0 ? StringFormat(" | vente %.1f", gain / risk) : " | vente -");
   }
   else
      rr += " | vente -";
   PanelRow(row, rr, clrSilver);

   if(InpShowPeriodLevels && g_PDH > 0)
   {
      PanelRow(row, StringFormat("Veille  H %s  B %s", DoubleToString(g_PDH, g_Digits), DoubleToString(g_PDL, g_Digits)), clrSilver);
      PanelRow(row, StringFormat("Semaine H %s  B %s", DoubleToString(g_PWH, g_Digits), DoubleToString(g_PWL, g_Digits)), clrSilver);
   }
   PanelRow(row, "Dernier : " + g_LastEventText, clrSilver);

   for(int k = row; k < PANEL_ROWS; k++)
      ObjectSetString(0, PANEL_PREFIX + "R" + IntegerToString(k), OBJPROP_TEXT, " ");
   int width = (int)MathRound(InpFontSize * 0.75 * 46) + 20;
   ObjectSetInteger(0, PANEL_PREFIX + "Bg", OBJPROP_XSIZE, width);
   ObjectSetInteger(0, PANEL_PREFIX + "Bg", OBJPROP_YSIZE, 14 + row * (InpFontSize + 7));
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Alertes                                                           |
//+------------------------------------------------------------------+
//! Zone affichée (résistances, supports ou zone qui contient le prix) et assez forte pour être alertée
bool IsAlertZone(const int k)
{
   if(k < 0 || g_Zones[k].force < InpAlertMinStrength)
      return(false);
   if(k == g_Active)
      return(true);
   for(int i = 0; i < ArraySize(g_Res); i++) if(g_Res[i] == k) return(true);
   for(int i = 0; i < ArraySize(g_Sup); i++) if(g_Sup[i] == k) return(true);
   return(false);
}

//! Alerte d'approche : une seule par visite. Une zone devient « proche » à moins du seuil
//! (ou dedans) et ne redevient « loin » qu'au-delà de 3 fois le seuil, pour que le prix qui
//! oscille autour du seuil ne déclenche pas d'alertes en rafale
void CheckTickAlerts(const double price)
{
   double near = InpApproachATR * g_RefATR;
   for(int k = 0; k < ArraySize(g_Zones) && k < ArraySize(g_ApproachState); k++)
   {
      double d = ZoneDistance(g_Zones[k], price);
      if(g_ApproachState[k] == 0 && d <= near)
      {
         g_ApproachState[k] = 1;
         if(InpAlertApproach && IsAlertZone(k))
            SendAlert(d == 0 ? "Prix dans la zone" :
                      (price < g_Zones[k].lo ? "Approche de la résistance" : "Approche du support"), g_Zones[k]);
      }
      else if(g_ApproachState[k] == 1 && d > 3.0 * near)
         g_ApproachState[k] = 0;
   }
}

//! État d'approche après un recalcul des zones (leurs index changent) : une zone hérite de
//! l'état des anciennes zones qu'elle recouvre, une zone nouvelle part de la distance courante,
//! sans alerte
void ResetApproachState(const double price)
{
   // Bornes des zones du calcul précédent : g_ApproachState leur correspond jusqu'ici
   static double oldLo[], oldHi[];
   int n    = ArraySize(g_Zones);
   int nOld = MathMin(ArraySize(oldLo), ArraySize(g_ApproachState));
   int nState[];
   ArrayResize(nState, n);
   for(int k = 0; k < n; k++)
   {
      bool matched = false;
      nState[k] = 0;
      for(int j = 0; j < nOld; j++)
         if(oldLo[j] <= g_Zones[k].hi && oldHi[j] >= g_Zones[k].lo)
         {
            matched = true;
            nState[k] = MathMax(nState[k], g_ApproachState[j]);
         }
      if(!matched)
         nState[k] = (ZoneDistance(g_Zones[k], price) <= InpApproachATR * g_RefATR) ? 1 : 0;
   }
   ArrayResize(g_ApproachState, n);
   ArrayResize(oldLo, n);
   ArrayResize(oldHi, n);
   for(int k = 0; k < n; k++)
   {
      g_ApproachState[k] = nState[k];
      oldLo[k] = g_Zones[k].lo;
      oldHi[k] = g_Zones[k].hi;
   }
}

//! Alertes de clôture sur la barre qui vient de se fermer, pour les zones affichées.
//! Le côté d'entrée est celui de la dernière clôture hors de la zone : une barre qui touche la
//! zone et clôture de ce côté est un rejet, de l'autre côté une cassure
void CheckCloseAlerts(const double &high[], const double &low[], const double &close[], const int idx)
{
   if((!InpAlertRejection && !InpAlertBreakout) || idx < 1)
      return;
   for(int k = 0; k < ArraySize(g_Zones); k++)
   {
      if(!IsAlertZone(k))
         continue;
      Zone   z  = g_Zones[k];
      double c  = close[idx];
      int    sc = (c > z.hi) ? +1 : (c < z.lo ? -1 : 0);
      if(sc == 0 || high[idx] < z.lo || low[idx] > z.hi)
         continue;   // clôture dans la zone, ou barre qui ne la touche pas
      int entry = 0;
      for(int j = idx - 1; j >= MathMax(0, idx - 500) && entry == 0; j--)
         entry = (close[j] > z.hi) ? +1 : (close[j] < z.lo ? -1 : 0);
      if(entry == 0)
         continue;
      if(sc == entry && InpAlertRejection)
         SendAlert(entry > 0 ? "Rejet du support" : "Rejet de la résistance", z);
      if(sc != entry && InpAlertBreakout)
         SendAlert(sc > 0 ? "Cassure haussière" : "Cassure baissière", z);
   }
}

//! Envoie une alerte sur les canaux choisis, une seule fois par zone et par événement
//! pendant le délai de répétition
void SendAlert(const string event, const Zone &z)
{
   double   mid = (z.lo + z.hi) / 2.0;
   datetime now = TimeCurrent();
   for(int k = 0; k < ALERT_MEMORY; k++)
      if(g_AlertEvent[k] == event && MathAbs(g_AlertPrice[k] - mid) < 0.5 * g_RefATR
         && now - g_AlertTime[k] < InpAlertCooldownMin * 60)
         return;
   g_AlertEvent[g_AlertNext] = event;
   g_AlertPrice[g_AlertNext] = mid;
   g_AlertTime[g_AlertNext]  = now;
   g_AlertNext = (g_AlertNext + 1) % ALERT_MEMORY;

   string zoneText = StringFormat("%s-%s (force %d, %s)", DoubleToString(z.lo, g_Digits),
                                  DoubleToString(z.hi, g_Digits), z.force, ZoneTFText(z));
   string msg = StringFormat("[%s %s] %s %s", g_Symbol, TFName((ENUM_TIMEFRAMES)_Period), event, zoneText);
   g_LastEventText = event + " " + TimeToString(now, TIME_MINUTES);
   Print("SRZones : ", msg);

   // Testeur sans visualisation : journal seulement
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   if(InpAlertPopup) Alert(msg);
   if(InpAlertSound) PlaySound(InpAlertSoundFile);
   if(InpAlertPush && !SendNotification(msg))
      Print("SRZones : notification impossible (", GetLastError(), "), vérifier le MetaQuotes ID dans Outils > Options > Notifications");
   if(InpAlertEmail && !SendMail("SRZones " + g_Symbol, msg))
      Print("SRZones : e-mail impossible (", GetLastError(), "), vérifier Outils > Options > E-mail");
}
//+------------------------------------------------------------------+
