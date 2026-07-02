# Checklist Conventions MQL5 — Projet ClaudeSignalEA

Référence utilisée par le skill `mql5-ea-review` à l'étape 3.

## Nommage

| # | Règle | Exemple correct | Exemple incorrect |
|---|---|---|---|
| N1 | Globales préfixées `g_` | `g_LastATR`, `g_HMMRegime` | `lastATR`, `hmmRegime` |
| N2 | Handles : `g_` + indicateur + `Handle` | `g_ATRHandle`, `g_StochHandle` | `atrH`, `handleATR` |
| N3 | Enums : `ENUM_` + MAJUSCULES | `ENUM_SL_MODE` | `SlMode`, `eSLMode` |
| N4 | Structures : PascalCase | `TradeRecord`, `ConditionStats` | `trade_record`, `traderecord` |
| N5 | Constantes : `#define` MAJUSCULES | `PANEL_PREFIX`, `REASON_MAXCHARS` | `panelPrefix` |

## Symbole et calculs

| # | Règle | Pattern correct | Pattern incorrect |
|---|---|---|---|
| C1 | Toujours `g_Symbol` | `SymbolInfoDouble(g_Symbol, ...)` | `SymbolInfoDouble(Symbol(), ...)` |
| C2 | Pips via `g_DigitsMult` | `(price_diff / Point) / g_DigitsMult` | `price_diff / 0.0001` |
| C3 | Spread en points | `(Ask - Bid) / Point` | `Ask - Bid` directement |
| C4 | Point depuis symbole | `SymbolInfoDouble(g_Symbol, SYMBOL_POINT)` | Constante codée en dur |

## Fichiers CSV

| # | Règle | Détail |
|---|---|---|
| F1 | `FILE_ANSI` obligatoire | Toujours avec `FILE_CSV` pour compatibilité MT5 |
| F2 | Lecture | `FILE_READ\|FILE_CSV\|FILE_ANSI` avec séparateur `','` |
| F3 | Append | `FILE_READ\|FILE_WRITE\|FILE_CSV\|FILE_ANSI` puis `FileSeek(h, 0, SEEK_END)` |
| F4 | `FileClose` garanti | Dans tous les chemins de sortie y compris erreurs |
| F5 | Nommage | `"ClaudeEA_<Type>_" + g_Symbol + ".csv"` |

## Paramètres input

| # | Règle | Détail |
|---|---|---|
| P1 | Regroupés | `input group "=== NOM ==="` |
| P2 | Commentés | Commentaire sur la même ligne avec `//` |
| P3 | Valeurs par défaut | Explicites et raisonnables |

## Langue

| # | Règle | Détail |
|---|---|---|
| L1 | Commentaires | En français |
| L2 | Variables/fonctions | En anglais |
| L3 | Messages `Print()` | En français pour les logs utilisateur |

## Sécurité

| # | Règle | Détail |
|---|---|---|
| S1 | Pas de secrets en dur | Clés API via `input string`, jamais de valeur par défaut révélatrice |
| S2 | `GetLastError()` | Après opérations de trading |
| S3 | `INVALID_HANDLE` vérifié | Après création d'indicateurs et ouverture de fichiers |
