Tu es un expert développeur MQL5 spécialisé dans les Expert Advisors MetaTrader 5.
Ta mission est d'ajouter un sous-système complet de mémoire et d'apprentissage
au fichier ClaudeSignalEA.mq5 v4.01 fourni. Ce sous-système permet à l'EA
d'enregistrer l'historique de ses signaux, de suivre leurs résultats (succès/échec),
de calculer des statistiques par conditions de marché, et d'injecter ces
statistiques dans le prompt envoyé à Claude pour qu'il améliore ses décisions.

═══════════════════════════════════════════════════════════════
FICHIERS PRODUITS PAR CE SOUS-SYSTÈME
═══════════════════════════════════════════════════════════════

Deux fichiers CSV dans le dossier MQL5/Files/ du terminal :
  1. "ClaudeEA_Trades_<SYMBOL>.csv"  — journal brut de chaque trade
  2. "ClaudeEA_Stats_<SYMBOL>.csv"   — statistiques agrégées par condition

Le <SYMBOL> est remplacé par g_Symbol au runtime (ex: "EURUSD").

═══════════════════════════════════════════════════════════════
NOUVELLES STRUCTURES ET VARIABLES GLOBALES
═══════════════════════════════════════════════════════════════

──────────────────────────────────────────────────────────────
A. Structure TradeRecord
──────────────────────────────────────────────────────────────

Ajouter avant OnInit() :

  struct TradeRecord
  {
     ulong    ticket;          // Ticket de l'ordre
     datetime entryTime;       // Datetime d'entrée
     string   signal;          // "BUY" ou "SELL"
     int      confidence;      // Confiance Claude (%)
     double   stochK;          // %K au moment du signal
     double   stochD;          // %D au moment du signal
     string   stochZone;       // "Surachat" / "Survente" / "Neutre"
     string   hmmRegime;       // "TREND_UP" / "TREND_DOWN" / "RANGE" / "VOLATILE"
     double   hmmProb;         // Probabilité HMM (0.0-1.0)
     double   atr;             // ATR au moment du signal
     string   session;         // Session active
     int      dayOfWeek;       // Jour semaine (1=Lun..5=Ven)
     double   entryPrice;      // Prix d'entrée
     double   sl;              // Stop Loss
     double   tp;              // Take Profit
     double   spread;          // Spread en points au moment du signal
     // Champs remplis à la clôture
     datetime exitTime;        // Datetime de sortie (0 si encore ouvert)
     double   exitPrice;       // Prix de sortie
     double   pnl;             // P&L en devise du compte
     double   pnlPips;         // P&L en pips
     string   outcome;         // "WIN" / "LOSS" / "BREAKEVEN" / "MANUAL"
     int      durationMinutes; // Durée du trade en minutes
  };

──────────────────────────────────────────────────────────────
B. Structure ConditionStats
──────────────────────────────────────────────────────────────

  struct ConditionStats
  {
     string   key;             // Clé unique de la condition
     int      totalTrades;     // Nombre total de trades
     int      wins;            // Trades gagnants
     int      losses;          // Trades perdants
     double   winRate;         // wins / totalTrades * 100
     double   avgPnlPips;      // P&L moyen en pips
     double   avgConfidence;   // Confiance moyenne Claude
  };

──────────────────────────────────────────────────────────────
C. Variables globales à ajouter
──────────────────────────────────────────────────────────────

  TradeRecord    g_OpenTrades[];     // Trades actuellement ouverts et surveillés
  ConditionStats g_Stats[];          // Statistiques agrégées chargées en mémoire
  string         g_TradesFile  = ""; // Chemin fichier trades (init dans OnInit)
  string         g_StatsFile   = ""; // Chemin fichier stats (init dans OnInit)
  datetime       g_LastStatsUpdate = 0; // Dernière mise à jour des stats

═══════════════════════════════════════════════════════════════
NOUVELLES FONCTIONS À CRÉER
═══════════════════════════════════════════════════════════════

──────────────────────────────────────────────────────────────
F1. void InitMemorySystem()
──────────────────────────────────────────────────────────────

  Initialise les chemins de fichiers :
    g_TradesFile = "ClaudeEA_Trades_" + g_Symbol + ".csv";
    g_StatsFile  = "ClaudeEA_Stats_"  + g_Symbol + ".csv";

  Crée le fichier trades s'il n'existe pas, avec l'en-tête CSV :
    "Ticket,EntryTime,Signal,Confidence,StochK,StochD,StochZone,
     HMMRegime,HMMProb,ATR,Session,DayOfWeek,EntryPrice,SL,TP,Spread,
     ExitTime,ExitPrice,PnL,PnLPips,Outcome,DurationMin"

  Charge les statistiques existantes depuis g_StatsFile dans g_Stats[]
  via LoadStatsFromFile(). Si le fichier n'existe pas, g_Stats[] reste vide.

  Recharge également les trades ouverts non clôturés depuis g_TradesFile
  dans g_OpenTrades[] via LoadOpenTradesFromFile() :
    - Lire toutes les lignes où Outcome == "" (colonne vide)
    - Reconstruire les TradeRecord correspondants
    - Vérifier que le ticket est toujours dans PositionsTotal() — si non,
      marquer comme "MANUAL" et clôturer l'entrée CSV immédiatement.

  Print("MemorySystem: fichiers initialisés — ",
        g_TradesFile, " | ", g_StatsFile);

──────────────────────────────────────────────────────────────
F2. void LogTradeEntry(ulong ticket, string signal, double entryPrice,
                        double sl, double tp)
──────────────────────────────────────────────────────────────

  Crée un TradeRecord avec toutes les valeurs courantes :
    - entryTime    = TimeCurrent()
    - signal, entryPrice, sl, tp (paramètres)
    - confidence   = g_LastConfidence
    - stochK       = g_LastStochK
    - stochD       = g_LastStochD
    - stochZone    = GetStochZone()
    - hmmRegime    = g_HMMRegime
    - hmmProb      = g_HMMProbability
    - atr          = g_LastATR
    - session      = g_CurrentSession
    - dayOfWeek    = DayOfWeekGMT()
    - spread       = (SymbolInfoDouble(g_Symbol, SYMBOL_ASK)
                      - SymbolInfoDouble(g_Symbol, SYMBOL_BID))
                     / SymbolInfoDouble(g_Symbol, SYMBOL_POINT)
    - exitTime = 0, exitPrice = 0, pnl = 0, pnlPips = 0
    - outcome = "" (vide = ouvert)
    - durationMinutes = 0

  Ajouter le record dans g_OpenTrades[] via ArrayResize + affectation.

  Écrire la ligne dans g_TradesFile (FileOpen en mode append FILE_CSV|FILE_WRITE|FILE_ANSI) :
    ticket + "," + TimeToString(entryTime) + "," + signal + "," +
    confidence + "," + stochK + "," + stochD + "," + stochZone + "," +
    hmmRegime + "," + hmmProb + "," + atr + "," + session + "," +
    dayOfWeek + "," + entryPrice + "," + sl + "," + tp + "," +
    spread + ",,,,,,"   ← les 6 champs de clôture vides

  Print("MemorySystem: trade ", ticket, " enregistré (", signal, ")");

──────────────────────────────────────────────────────────────
F3. void MonitorOpenTrades()
──────────────────────────────────────────────────────────────

  Appelée dans OnTimer() à chaque tick du timer (chaque minute).
  Parcourt g_OpenTrades[] et pour chaque record où outcome == "" :

    1) Vérifier si la position est encore ouverte via PositionSelectByTicket(ticket) :
       - Si la position EST encore ouverte → ne rien faire, continuer.
       - Si la position N'EST PLUS ouverte → elle a été fermée :

    2) Déterminer la raison de clôture via les deals historiques :
       - Utiliser HistoryDealSelect et parcourir HistoryDealsTotal()
         pour trouver le deal de sortie correspondant au ticket.
       - Lire le profit : double profit = HistoryDealGetDouble(deal, DEAL_PROFIT)
         + HistoryDealGetDouble(deal, DEAL_SWAP)
         + HistoryDealGetDouble(deal, DEAL_COMMISSION)
       - Lire le prix de sortie : HistoryDealGetDouble(deal, DEAL_PRICE)
       - Si HistoryDealGetInteger(deal, DEAL_REASON) == DEAL_REASON_SL → "LOSS"
       - Si HistoryDealGetInteger(deal, DEAL_REASON) == DEAL_REASON_TP → "WIN"
       - Sinon → "MANUAL"
       - Si profit > 0 et outcome == "MANUAL" → "WIN"
       - Si profit < 0 et outcome == "MANUAL" → "LOSS"
       - Si MathAbs(profit) < 0.01 → "BREAKEVEN"

    3) Mettre à jour le record en mémoire :
       - exitTime = HistoryDealGetInteger(deal, DEAL_TIME)
       - exitPrice = prix de sortie
       - pnl = profit total
       - pnlPips = (signal=="BUY") ? (exitPrice - entryPrice) / point
                                    : (entryPrice - exitPrice) / point
                   puis diviser par g_DigitsMult
       - outcome = résultat déterminé
       - durationMinutes = (int)((exitTime - entryTime) / 60)

    4) Mettre à jour la ligne dans g_TradesFile :
       Réécrire le fichier entier (FileOpen en mode FILE_WRITE, pas append)
       avec toutes les lignes existantes + les champs de clôture mis à jour.
       Utiliser un tableau string pour lire toutes les lignes d'abord, puis
       réécrire. (Alternative acceptable : créer un fichier temp et renommer.)

    5) Retirer le record de g_OpenTrades[] (ArrayResize en décalant).

    6) Appeler ComputeAndSaveStats() pour mettre à jour les statistiques.

    7) Print("MemorySystem: trade ", ticket, " clôturé — ",
             outcome, " | P&L: ", pnl, " | ", pnlPips, " pips");

──────────────────────────────────────────────────────────────
F4. void ComputeAndSaveStats()
──────────────────────────────────────────────────────────────

  Relit TOUS les trades clôturés depuis g_TradesFile (lignes où Outcome != "").
  Calcule des statistiques pour les clés de conditions suivantes :

  Pour chaque trade clôturé, générer ces clés et accumuler wins/losses/pnl :

    Clés simples (5) :
      "REGIME:"   + hmmRegime         (ex: "REGIME:TREND_UP")
      "SESSION:"  + session            (ex: "SESSION:London")
      "STOCH:"    + stochZone          (ex: "STOCH:Neutre")
      "DOW:"      + dayOfWeek          (ex: "DOW:2")
      "SIGNAL:"   + signal             (ex: "SIGNAL:BUY")

    Clés composites (3) :
      "REGIME+STOCH:" + hmmRegime + "+" + stochZone
      "REGIME+SESSION:" + hmmRegime + "+" + session
      "CONF:" + ConfBucket(confidence)
        où ConfBucket retourne "<50", "50-60", "60-70", "70-80", ">80"

  Pour chaque clé, calculer :
    winRate     = wins / totalTrades * 100
    avgPnlPips  = somme pnlPips / totalTrades
    avgConfidence = somme confidence / totalTrades

  Stocker dans g_Stats[] (remplacer si clé existante, ajouter sinon).

  Écrire g_StatsFile en mode FILE_WRITE avec en-tête :
    "Key,TotalTrades,Wins,Losses,WinRate,AvgPnLPips,AvgConfidence"
  Puis une ligne par ConditionStats.

  Mettre à jour g_LastStatsUpdate = TimeCurrent().

──────────────────────────────────────────────────────────────
F5. string ConfBucket(int confidence)
──────────────────────────────────────────────────────────────

  Retourne une string de bucket :
    < 50  → "<50"
    50-59 → "50-60"
    60-69 → "60-70"
    70-79 → "70-80"
    >= 80 → ">80"

──────────────────────────────────────────────────────────────
F6. void LoadStatsFromFile()
──────────────────────────────────────────────────────────────

  Lit g_StatsFile ligne par ligne (FileOpen FILE_READ|FILE_CSV|FILE_ANSI).
  Ignore la ligne d'en-tête.
  Pour chaque ligne, reconstruit un ConditionStats et l'ajoute à g_Stats[].
  Si le fichier n'existe pas ou est vide, retourne sans erreur.

──────────────────────────────────────────────────────────────
F7. string BuildStatsContext()
──────────────────────────────────────────────────────────────

  Construit un bloc de texte résumant les statistiques pertinentes pour le
  prompt actuel. Ne retourner que les stats avec totalTrades >= 3 (minimum
  statistiquement significatif).

  Format de sortie (string) :

    "--- Performance history (last N closed trades) ---\n"
    "Current conditions: REGIME:" + g_HMMRegime +
    " | STOCH:" + GetStochZone() +
    " | SESSION:" + g_CurrentSession + "\n"

    Pour chaque clé pertinente au contexte actuel (régime, session, stoch,
    combinaisons régime+stoch, régime+session), si totalTrades >= 3 :
      "[KEY] WinRate: XX.X% | AvgPnL: +/-XX.X pips | N=XX trades\n"

    Résumé global si disponible :
      "Overall: WinRate: XX.X% | AvgPnL: +/-XX.X pips | N=XX trades\n"
    "---\n"

  Si g_Stats[] est vide ou aucune stat pertinente n'a N>=3, retourner "" (chaîne vide).

──────────────────────────────────────────────────────────────
F8. void LoadOpenTradesFromFile()
──────────────────────────────────────────────────────────────

  Lit g_Trad

═══════════════════════════════════════════════════════════════
HISTORIQUE — 2026-10-17 : v4.10 consolidée
═══════════════════════════════════════════════════════════════

Reprise du code de la copie de travail ClaudeAI_EA.mq5 (supprimée) avec :
  - NoTradeFriday comparé à l'heure UTC (TimeGMT) sans ajouter GMTOffset
  - Régime HMM "UNKNOWN" si la probabilité est sous HMM_MinProbTrend / HMM_MinProbRange
  - Avertissements dans OnInit() : seuils de confiance, LotSize > MaxLotSize,
    BarsCount < HMM_LookbackBars
  - Heure de session normalisée dans [0,24), fin de New York à 22h30 UTC
Réglages par défaut prudents conservés (H1, 5 trades/jour, perte max 3 %,
spread max 30). Clé API vide par défaut : la saisir dans les paramètres de l'EA.
