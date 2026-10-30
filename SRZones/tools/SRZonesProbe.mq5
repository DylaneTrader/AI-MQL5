//+------------------------------------------------------------------+
//|                                               SRZonesProbe.mq5   |
//|                                   Copyright 2026, DylaneTrader   |
//+------------------------------------------------------------------+
//| Banc d'essai de SRZones dans le testeur de stratégie : charge    |
//| l'indicateur (réglages par défaut), ne passe aucun ordre, et     |
//| écrit à chaque heure R1, S1, POC, VAH, VAL lus dans ses buffers   |
//| (Terminal\Common\Files\SRZones_probe_<symbole>.csv), pour les    |
//| comparer au calcul Python de tools/sr_study.py.                  |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, DylaneTrader"
#property version     "1.00"
#property description "Banc d'essai : charge SRZones dans le testeur et journalise R1, S1 et le profil de volume chaque heure, sans aucun ordre."
#property tester_indicator "SRZones\\SRZones.ex5"

int      g_Handle   = INVALID_HANDLE;
int      g_File     = INVALID_HANDLE;
datetime g_LastHour = 0;
ulong    g_StartUs  = 0;
int      g_Rows     = 0;

int OnInit()
{
   g_StartUs = GetMicrosecondCount();
   g_Handle  = iCustom(_Symbol, _Period, "SRZones\\SRZones");
   if(g_Handle == INVALID_HANDLE)
   {
      Print("Erreur : SRZones introuvable (", GetLastError(), ")");
      return(INIT_FAILED);
   }
   if(MQLInfoInteger(MQL_VISUAL_MODE))
      ChartIndicatorAdd(0, 0, g_Handle);
   g_File = FileOpen("SRZones_probe_" + _Symbol + ".csv", FILE_WRITE | FILE_ANSI | FILE_COMMON);
   if(g_File == INVALID_HANDLE)
   {
      Print("Erreur : fichier du banc d'essai impossible à créer (", GetLastError(), ")");
      return(INIT_FAILED);
   }
   FileWriteString(g_File, "time,r1_lo,r1_hi,s1_hi,s1_lo,force_r1,force_s1,poc,vah,val\n");
   return(INIT_SUCCEEDED);
}

void OnTick()
{
   datetime hour = iTime(_Symbol, PERIOD_H1, 0);
   if(hour == g_LastHour)
      return;
   double v[9];
   for(int b = 0; b < 9; b++)
   {
      double buf[];
      if(CopyBuffer(g_Handle, b, 0, 1, buf) != 1)
         return;   // indicateur pas encore calculé : nouvel essai au tick suivant
      v[b] = (buf[0] == EMPTY_VALUE) ? 0 : buf[0];
   }
   g_LastHour = hour;
   FileWriteString(g_File, StringFormat("%s,%.5f,%.5f,%.5f,%.5f,%.0f,%.0f,%.5f,%.5f,%.5f\n",
                                        TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES),
                                        v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8]));
   g_Rows++;
}

void OnDeinit(const int reason)
{
   if(g_File != INVALID_HANDLE)
      FileClose(g_File);
   if(g_Handle != INVALID_HANDLE)
      IndicatorRelease(g_Handle);
   PrintFormat("Banc d'essai SRZones : %d lignes en %.1f s", g_Rows, (GetMicrosecondCount() - g_StartUs) / 1e6);
}
//+------------------------------------------------------------------+
