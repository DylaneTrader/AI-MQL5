# AI MQL5 — Conventions et instructions pour Claude Code

## Organisation du dépôt

| Dossier | Contenu |
|---|---|
| `ClaudeSignalEA/` | EA propulsé par l'API Claude (fichier principal `ClaudeSignalEA/ClaudeSignalEA.mq5`) |
| `ClaudeAI_EA/` | EA Claude + HMM + stochastique + contexte D1/W1 (v5.10, variante v5.00 dans `variantes/`), sources versées telles quelles |
| `GoldTrendH4Regime/` | EA de suivi de tendance sur l'or en H4 avec filtre de régime (installé dans `MQL5\Experts\Claude\` du terminal Exness), presets, rapports et scripts de recherche |
| `MarkovSessionXAU/` | EA SMC/ICT + Markov + HMM sur l'or, avec outils de backtest et recherche |
| `SRZones/` | Indicateur de zones de supports / résistances (installé dans `MQL5\Indicators\SRZones\` des terminaux Exness et FundedNext), étude de tenue des zones |
| `indicateurs/` | Indicateurs retrouvés (ICT_Structures v2.10 dans `ictEA.mq5`, RSI_MTF_Confluence v1.00), sources versées telles quelles |
| `tiers/` | Fiches d'outils tiers du Marché MQL5 à évaluer (aucun binaire ni source versé) |
| `docs/` | Documentation de référence (MT5 Exness, PyMT5, article sur les agents de trading IA) |

`MarkovSessionXAU/` est une copie du dépôt Algo Forge cloné dans
`MQL5\Shared Projects\claude_botMT5` du terminal Exness. Il suit ses propres conventions (préfixe `Inp`
pour les inputs) décrites dans `MarkovSessionXAU/README.md` : les règles ci-dessous s'appliquent à
`ClaudeSignalEA/`.

## Projet ClaudeSignalEA

Expert Advisor MetaTrader 5 (MQL5) propulsé par l'API Claude. Combine trois couches analytiques :
1. **Claude AI** — Analyse OHLCV via API Anthropic (BUY/SELL/WAIT + confiance)
2. **Stochastique** — Filtre de confirmation directionnel (surachat/survente, croisements %K/%D)
3. **HMM (Hidden Markov Model)** — Détection de régime de marché (TREND, RANGE, VOLATILE)

Fichier principal : `ClaudeSignalEA/ClaudeSignalEA.mq5`

## Contraintes absolues

- NE JAMAIS modifier la logique de trading sans demande explicite de l'utilisateur
- NE JAMAIS supprimer ou écraser des données CSV existantes sans confirmation
- NE JAMAIS coder en dur de clés API ou secrets dans le code source
- TOUJOURS utiliser `g_Symbol` au lieu de `Symbol()` pour la cohérence multi-symbole
- TOUJOURS utiliser `g_DigitsMult` dans les calculs de pips
- TOUJOURS utiliser `FILE_ANSI` avec les fichiers CSV pour la compatibilité MT5
- TOUJOURS préserver les commentaires en français existants
- Écrire les nouveaux commentaires en français

## Conventions de nommage MQL5

- Variables globales : préfixe `g_` (ex: `g_Symbol`, `g_LastATR`, `g_HMMRegime`)
- Handles indicateurs : `g_` + nom + `Handle` (ex: `g_ATRHandle`, `g_StochHandle`)
- Constantes : `#define` MAJUSCULES (ex: `PANEL_PREFIX`, `REASON_MAXCHARS`)
- Enums : `ENUM_` + MAJUSCULES (ex: `ENUM_SL_MODE`, `ENUM_LOT_MODE`)
- Structures : PascalCase (ex: `TradeRecord`, `ConditionStats`)
- Paramètres : regroupés avec `input group "=== NOM ==="`, commentés sur la même ligne

## Calculs de trading

- Conversion pips : `(price_diff / Point) / g_DigitsMult` (vaut 10 pour 3/5 digits, 1 sinon)
- Spread : `(Ask - Bid) / Point` — toujours en points
- Point depuis symbole : `SymbolInfoDouble(g_Symbol, SYMBOL_POINT)`, jamais codé en dur
- Lot : valider contre `SYMBOL_VOLUME_MIN/MAX/STEP` avant envoi d'ordre

## Fichiers CSV (pattern du projet)

Le projet utilise `FileReadString` (ligne entière) + `StringSplit` pour parser les CSV.
Ne PAS ajouter `FILE_CSV` aux `FileOpen` — cela changerait `FileReadString` en lecture champ-par-champ et casserait le parsing.

```mql5
// Lecture (ligne entière)
int h = FileOpen(filename, FILE_READ | FILE_ANSI);
string line = FileReadString(h); // lit une ligne entière
StringSplit(line, ',', parts);   // parse manuellement

// Écriture (append)
int h = FileOpen(filename, FILE_READ | FILE_WRITE | FILE_ANSI);
FileSeek(h, 0, SEEK_END);
FileWriteString(h, data + "\n");

// Réécriture complète
int h = FileOpen(filename, FILE_WRITE | FILE_ANSI);
```

- Nommage : `"ClaudeEA_<Type>_" + g_Symbol + ".csv"` dans MQL5/Files/
- Toujours fermer avec `FileClose(handle)` dans tous les chemins de sortie

## Tableaux dynamiques

```mql5
// Ajouter un élément
int size = ArraySize(arr);
ArrayResize(arr, size + 1);
arr[size] = newElement;

// Supprimer à l'index i
for(int j = i; j < ArraySize(arr) - 1; j++)
   arr[j] = arr[j + 1];
ArrayResize(arr, ArraySize(arr) - 1);
```

## Gestion d'erreurs

- Vérifier `INVALID_HANDLE` après création d'indicateurs et ouverture de fichiers
- `Print()` pour les logs de diagnostic, `Alert()` uniquement pour erreurs critiques bloquantes
- `GetLastError()` après les opérations de trading
- Vérifier `result.retcode` après `OrderSend`

## Langue

- Commentaires : français
- Variables et fonctions : anglais
- Messages `Print()` : français

## Processus d'ajout de fonctionnalité

1. **Analyse d'impact** : identifier les `g_*`, fonctions, handles et structures impactées
2. **Paramètres `input`** : ajouter dans un groupe existant ou nouveau
3. **Variables globales** : ajouter les `g_*` nécessaires
4. **Structures** : modifier `TradeRecord`/`ConditionStats` si nouveaux champs requis
5. **Initialisation** : code dans `OnInit()` (handles, validation paramètres)
6. **Logique métier** : nouvelles fonctions ou modification des existantes
7. **Nettoyage** : libérer ressources dans `OnDeinit()` (`IndicatorRelease`, `FileClose`)
8. **Panneau** : ajouter l'affichage dans `UpdatePanel()` si pertinent
9. **Documentation** : résumer dans `ClaudeSignalEA/Updates.md`

## Audit de sécurité trading (checklist rapide)

Avant déploiement, vérifier :
- [ ] Stop Loss sur chaque trade (jamais de position sans SL)
- [ ] Take Profit ou mécanisme de sortie alternatif
- [ ] `MaxTradesPerDay` et `MaxDailyLossPct` fonctionnels
- [ ] Spread vérifié AVANT ouverture de position
- [ ] Sessions actives vérifiées
- [ ] Lot validé contre `SYMBOL_VOLUME_MIN/MAX/STEP`
- [ ] `MagicNumber` filtré dans toutes les boucles de positions
- [ ] `MaxSlippage` configuré
- [ ] Protection `NoTradeFriday`
- [ ] Break Even ne place pas le SL au-delà du TP
- [ ] Handles indicateurs libérés dans `OnDeinit`
- [ ] Division par zéro gérée (ATR, Point, balance)
- [ ] `INVALID_HANDLE` vérifié après création indicateurs/fichiers
