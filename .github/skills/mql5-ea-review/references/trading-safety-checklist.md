# Checklist Sécurité Trading — EA MQL5

Référence utilisée par le skill `mql5-ea-review` à l'étape 2.

## Protection des positions

| # | Vérification | Sévérité | Détail |
|---|---|---|---|
| T1 | Stop Loss sur chaque trade | 🔴 Critique | Aucun `trade.Buy()` ou `trade.Sell()` sans SL > 0 |
| T2 | Take Profit ou sortie alternative | 🟡 Avertissement | TP défini, ou trailing/signal opposé implémenté |
| T3 | SL/TP cohérents | 🔴 Critique | SL < prix d'entrée (buy) / SL > prix d'entrée (sell), TP inverse |
| T4 | Break Even ne dépasse pas TP | 🟡 Avertissement | Vérifier que le BE ne crée pas un SL au-delà du TP |

## Limites de risque

| # | Vérification | Sévérité | Détail |
|---|---|---|---|
| R1 | Trades max par jour | 🟡 Avertissement | `MaxTradesPerDay` implémenté et vérifié avant chaque entrée |
| R2 | Perte journalière max | 🟡 Avertissement | `MaxDailyLossPct` calculé vs balance du jour, pas du compte |
| R3 | Lot validé | 🔴 Critique | Lot entre `SYMBOL_VOLUME_MIN` et `SYMBOL_VOLUME_MAX`, arrondi au `SYMBOL_VOLUME_STEP` |
| R4 | Lot jamais négatif/nul | 🔴 Critique | Vérification explicite `lot > 0` avant envoi d'ordre |

## Filtres pré-trade

| # | Vérification | Sévérité | Détail |
|---|---|---|---|
| F1 | Spread contrôlé | 🟡 Avertissement | Spread vérifié AVANT `trade.Buy()`/`trade.Sell()`, pas seulement loggé |
| F2 | Session active | 🔵 Info | Filtre horaire fonctionnel avec GMT offset correct |
| F3 | Vendredi/weekend | 🔵 Info | `NoTradeFriday` ou protection équivalente |
| F4 | Magic Number filtré | 🟡 Avertissement | `PositionGetInteger(POSITION_MAGIC) == MagicNumber` dans toute boucle de positions |

## Gestion d'ordres

| # | Vérification | Sévérité | Détail |
|---|---|---|---|
| O1 | Slippage configuré | 🔵 Info | `trade.SetDeviationInPoints(MaxSlippage)` dans OnInit |
| O2 | Résultat vérifié | 🟡 Avertissement | `trade.ResultRetcode()` vérifié après chaque opération |
| O3 | OneTradeAtATime respecté | 🟡 Avertissement | Si activé, vérification fiable des positions ouvertes avant entrée |
| O4 | CloseOnOpposite fonctionnel | 🔵 Info | Position existante fermée AVANT ouverture de la nouvelle |
