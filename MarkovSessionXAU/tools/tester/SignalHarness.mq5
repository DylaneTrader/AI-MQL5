//+------------------------------------------------------------------+
//|                                              SignalHarness.mq5   |
//|                                   Copyright 2026, DylaneTrader   |
//+------------------------------------------------------------------+
//| Banc d'essai de l'indicateur MarkovSessionXAU_Signal dans le      |
//| testeur de stratégie : charge l'indicateur (réglages par défaut)  |
//| et ne passe aucun ordre. Les messages de l'indicateur (setups,    |
//| exécutions, annulations, stops, fermetures) vont dans le journal  |
//| du testeur, à comparer au journal CSV de l'EA sur la même période.|
//| En mode visuel, l'indicateur est ajouté au graphique et une       |
//| capture est enregistrée au premier setup (MQL5\Files de l'agent). |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, DylaneTrader"
#property version     "1.00"
#property description "Banc d'essai : charge MarkovSessionXAU_Signal dans le testeur, sans aucun ordre."
#property tester_indicator "MarkovSessionXAU_Signal.ex5"

#define SIGNAL_INDICATOR "MarkovSessionXAU_Signal"   // dans MQL5\Indicators du terminal de test

input datetime InpShotAt = D'2026.06.04 04:31';   // Mode visuel : heure de la capture du graphique

int  g_Handle   = INVALID_HANDLE;
bool g_ShotDone = false;

int OnInit()
{
   g_Handle = iCustom(_Symbol, _Period, SIGNAL_INDICATOR);
   if(g_Handle == INVALID_HANDLE)
   {
      Print("Erreur : indicateur introuvable : ", SIGNAL_INDICATOR, " (", GetLastError(), ")");
      return(INIT_FAILED);
   }
   if(MQLInfoInteger(MQL_VISUAL_MODE))
   {
      bool added = ChartIndicatorAdd(0, 0, g_Handle);
      PrintFormat("Mode visuel : indicateur ajouté au graphique : %s (%d)", added ? "oui" : "non", GetLastError());
   }
   return(INIT_SUCCEEDED);
}

void OnTick()
{
   // L'indicateur (tester_everytick_calculate) est recalculé à chaque tick : rien d'autre à faire, sauf la
   // capture du graphique en mode visuel, à l'heure choisie
   if(!g_ShotDone && MQLInfoInteger(MQL_VISUAL_MODE) && TimeCurrent() >= InpShotAt)
   {
      ChartRedraw();
      g_ShotDone = ChartScreenShot(0, "SignalHarness_setup.png", 1600, 900, ALIGN_RIGHT);
      PrintFormat("Capture du graphique : %s | objets sur le graphique : %d | indicateurs : %d",
                  g_ShotDone ? "SignalHarness_setup.png" : "échec", ObjectsTotal(0), ChartIndicatorsTotal(0, 0));
      if(g_ShotDone)
         CopyToCommon("SignalHarness_setup.png");
   }
}

//! Le testeur vide le dossier Files de son agent en fin de test : copie dans Terminal\Common\Files
void CopyToCommon(const string name)
{
   int in = FileOpen(name, FILE_READ | FILE_BIN);
   if(in == INVALID_HANDLE)
   {
      Print("Capture illisible : ", GetLastError());
      return;
   }
   uchar data[];
   FileReadArray(in, data);
   FileClose(in);
   int out = FileOpen(name, FILE_WRITE | FILE_BIN | FILE_COMMON);
   if(out == INVALID_HANDLE)
   {
      Print("Copie impossible dans Common\\Files : ", GetLastError());
      return;
   }
   FileWriteArray(out, data);
   FileClose(out);
   PrintFormat("Capture copiée dans Common\\Files (%d octets)", ArraySize(data));
}

void OnDeinit(const int reason)
{
   if(g_Handle != INVALID_HANDLE)
      IndicatorRelease(g_Handle);
}
//+------------------------------------------------------------------+
