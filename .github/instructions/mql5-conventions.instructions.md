---
description: "Use when writing, editing, or reviewing MQL5 Expert Advisor code. Covers naming conventions, variable prefixes, file I/O patterns, type safety, comment language, and trading calculation standards for MetaTrader 5."
applyTo: "ClaudeSignalEA/**/*.mq5"
---

# Conventions MQL5 — Expert Advisors MetaTrader 5

## Nommage

- Variables globales : préfixe `g_` (ex: `g_Symbol`, `g_LastATR`, `g_HMMRegime`)
- Handles d'indicateurs : préfixe `g_` + nom indicateur + `Handle` (ex: `g_ATRHandle`, `g_StochHandle`)
- Constantes panneau : `#define PANEL_PREFIX`, `REASON_MAXCHARS`, etc.
- Enums personnalisés : `ENUM_` suivi du nom en majuscules (ex: `ENUM_SL_MODE`, `ENUM_LOT_MODE`)
- Structures : PascalCase (ex: `TradeRecord`, `ConditionStats`)

## Paramètres d'entrée

- Toujours regrouper avec `input group "=== NOM DU GROUPE ==="` 
- Commenter chaque paramètre sur la même ligne avec `//`
- Valeurs par défaut explicites et raisonnables

## Calculs de trading

- Toujours utiliser `g_Symbol` au lieu de `Symbol()` pour la cohérence multi-symbole
- Conversion pips : diviser par `g_DigitsMult` (vaut 10 pour 3/5 digits, 1 sinon)
- Spread : `(Ask - Bid) / Point` — toujours en points
- Vérifier `SymbolInfoDouble(g_Symbol, SYMBOL_POINT)` pour les calculs de prix

## Fichiers CSV

- Toujours utiliser `FILE_ANSI` avec `FILE_CSV` pour la compatibilité MT5
- Lecture : `FileOpen(filename, FILE_READ|FILE_CSV|FILE_ANSI, ',')`
- Écriture append : `FileOpen(filename, FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI, ',')` puis `FileSeek(handle, 0, SEEK_END)`
- Réécriture complète : `FileOpen(filename, FILE_WRITE|FILE_CSV|FILE_ANSI, ',')`
- Toujours fermer avec `FileClose(handle)` dans un bloc protégé
- Nommage : `"ClaudeEA_<Type>_" + g_Symbol + ".csv"` dans MQL5/Files/

## Tableaux dynamiques

```mql5
// Ajouter un élément
int size = ArraySize(arr);
ArrayResize(arr, size + 1);
arr[size] = newElement;

// Supprimer un élément à l'index i (décalage)
for(int j = i; j < ArraySize(arr) - 1; j++)
   arr[j] = arr[j + 1];
ArrayResize(arr, ArraySize(arr) - 1);
```

## Gestion d'erreurs

- Vérifier `INVALID_HANDLE` après création d'indicateurs
- Vérifier le retour de `FileOpen` avant toute opération fichier
- Utiliser `Print()` pour les logs de diagnostic, `Alert()` uniquement pour les erreurs critiques bloquantes
- `GetLastError()` après les opérations de trading

## Langue

- Commentaires en français
- Noms de variables et fonctions en anglais
- Messages `Print()` en français pour les logs utilisateur
