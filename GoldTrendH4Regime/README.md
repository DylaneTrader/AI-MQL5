# GoldTrendH4Regime : suivi de tendance sur l'or en H4, avec filtre de régime

Expert Advisor MetaTrader 5 pour XAUUSD en H4. Il suit les tendances de plusieurs jours : il entre
sur cassure, laisse courir avec un stop suiveur, et ne vend que quand la tendance de fond de l'or
est baissière. Il tourne en démo chez Exness (XAUUSDm, compte de 3 000 $).

Rapport complet : [reports/Rapport_GoldTrendH4Regime.pdf](reports/Rapport_GoldTrendH4Regime.pdf).

## Règles

- **Achat** à l'ouverture qui suit une clôture H4 au-dessus du plus haut des 55 bougies
  précédentes (environ 9 jours de marché).
- **Vente** sur la cassure inverse, **seulement en régime baissier** (`InpShortMode = SHORT_REGIME`).
  Le régime se lit sur les clôtures D1 de la veille : par défaut, la clôture est sous son niveau
  d'il y a 252 séances (momentum 12 mois). Variante possible : MM50 < MM200 (`InpRegime`).
- **Stop** initial à 4 × ATR(20) H4. Il suit ensuite le prix à 4 ATR du plus haut (ou du plus bas)
  atteint depuis l'entrée et ne recule jamais. Pas d'objectif fixe.
- **Sortie anticipée** sur cassure du canal opposé.
- **Taille** : 3 % de risque par trade par défaut, lot validé contre les limites du symbole.
- **Sécurité** : refuse de trader sur un compte réel sauf `InpAllowRealAccount = true` ;
  filtre de spread (600 points) ; magic 440457.

## Résultats

### Historique long, 2003 → 11/2026 (Dukascopy, moteur Python, risque 3 %)

Les réglages du canal et du stop ont été choisis sur 10/2021-2023 seulement : la période
2003 → 09/2021 n'a jamais servi à les choisir. Frais : spread d'au moins 200 points, 20 points de
glissement, swap acheteur de 4,5 %/an (triple le mercredi), swap vendeur nul.

| Variante (23 ans) | PF | Rendement | Par an | Pire baisse | Sharpe | 2003-2021 (jamais vu) | Marché baissier 09/2011-2015 |
|---|---|---|---|---|---|---|---|
| GoldTrendH4 (achats seulement) | 1,76 | +489 % | 7,9 % | 25,3 % | 0,60 | +162 % | −21,5 % |
| **GoldTrendH4Regime, momentum 12 mois** | 1,80 | **+838 %** | **10,0 %** | **19,3 %** | **0,68** | +284 % | +4,2 % |
| GoldTrendH4Regime, MM50 < MM200 | 1,79 | +861 % | 10,1 % | 22,3 % | 0,69 | +281 % | +3,4 % |
| Or acheté et gardé, sans frais | | +962 % | 10,6 % | 44,9 % | 0,58 | +380 % | −42 % |

- 421 trades (334 achats, 87 ventes), 44 % de gagnants, gain moyen +1,1 R contre une perte
  moyenne de −0,5 R, t-stat de 3,47. Position moyenne : environ 7 jours.
- Sur 7 définitions du régime (MM 100 à 250 jours, momentum 6 à 12 mois), ajouter les ventes en
  régime baissier améliore le rendement 7 fois sur 7.
- Moins de rendement brut que l'or, mais une baisse maximale deux fois plus faible
  (19 % contre 45 %) et un meilleur rendement par unité de risque.

### Testeur de stratégie MT5 (Exness, 01/10/2021 → 17/11/2026, 1 minute OHLC, lots réels)

| Configuration | EA | Trades (ventes) | PF | Résultat | DD max (fonds) |
|---|---|---|---|---|---|
| 3 000 $, 3 % | GoldTrendH4 | 75 (0) | 2,12 | +80,4 % | 9,6 % |
| | **GoldTrendH4Regime, momentum 12 mois** | 90 (14) | 2,24 | **+102,3 %** | 11,0 % |
| 10 000 $, 3 % | GoldTrendH4 | 77 (0) | 2,19 | +103,2 % | 10,0 % |
| | GoldTrendH4Regime, momentum 12 mois | 91 (14) | 2,10 | +109,3 % | 10,2 % |
| | GoldTrendH4Regime, MM50 < MM200 | 95 (18) | 2,12 | +125,9 % | 12,1 % |

Les nombres de trades sont identiques à ceux du moteur Python. Rapports dans
[reports/testeur_mt5/](reports/testeur_mt5/).

### Pistes testées et écartées

- **Filtrer les achats par le régime** : on rate des tendances, rendement plus faible 7 fois sur 7.
- **Figures de retournement pour sortir** (avalement, étoile du soir, divergence RSI…) : les 18
  variantes font moins bien que le stop suiveur seul.
- **Filtre de volume** (`variantes/GoldTrendH4Vol.mq5`) : PF plus élevé, mais ni le rendement ni la
  baisse maximale ne s'améliorent dans le testeur MT5.

## Limites

- L'idée du filtre de régime vient de l'observation de 2011-2015, ce qui peut flatter le résultat.
- Le swap est l'hypothèse la plus sensible (PF 1,58 sans swap, 1,27 à 8 %/an sur 2003-2021).
- Stop large : vers 150 $ par once en 2026, donc 0,01 lot risque déjà environ 150 $.
  Avec 3 000 $ à 3 %, le lot minimum dépasse parfois le risque voulu
  (`InpMaxRiskMinLot` règle la tolérance).
- Les positions restent ouvertes plusieurs jours : exposées aux gaps du week-end.
- Le testeur MT5 ne couvre que 2021-2026, faute d'historique intraday Exness plus ancien.
- **Réservé à l'or.** Appliqué tel quel aux 7 paires majeures et au DXY (voir plus bas), il perd.

### Sur les paires majeures et le DXY : non rentable

Même EA, sans aucun réglage refait, à 0,1 lot fixe, sur Dukascopy H4 de 2003 à 11/2026 (DXY à
partir de 12/2017 seulement). Frais : spread médian Exness × 2, 2 points de glissement, swap Exness
actuel. La variante « symétrique » achète en régime haussier et vend en régime baissier, car sur
une paire de devises acheter n'a pas de sens particulier.

| 7 paires ensemble, 2003 → 2026 | Résultat | Pire creux | Années positives |
|---|---|---|---|
| EA tel quel, swap actuel | −20 017 $ | −27 703 $ | 8/24 |
| Symétrique, swap actuel | −11 318 $ | −18 383 $ | 9/24 |
| Symétrique, sans swap | −5 927 $ | −15 209 $ | 10/24 |
| Symétrique, sans swap ni aucun frais | −643 $ | | |

Aucune paire n'est rentable avec les règles de l'EA ; seule GBP/USD est à l'équilibre en version
symétrique. Même sans aucun frais, le résultat est nul : le suivi de tendance H4 n'a pas d'avantage
sur les devises sur 23 ans (seule la période 2003-2008 est positive). Le DXY perd dans toutes les
variantes. Détail par paire et par période : [reports/devises/](reports/devises/).

## Fichiers

| Chemin | Contenu |
|---|---|
| `GoldTrendH4Regime.mq5` | L'EA (installé dans `MQL5\Experts\Claude\` du terminal Exness) |
| `variantes/` | `GoldTrendH4.mq5` (achats seulement, version d'origine) et `GoldTrendH4Vol.mq5` (filtre de volume, écarté) |
| `Presets/` | Réglages `.set` (UTF-16, fins de ligne `\r\n` simples, sinon MT5 lit `false` comme `true`) et configurations `.ini` du testeur |
| `reports/Rapport_GoldTrendH4Regime.pdf` | Rapport complet : capital, années, fenêtres glissantes, risque, bootstrap, voisins, Monte-Carlo |
| `reports/figures/` | Figures du rapport, `metrics.json` et la liste des 421 trades |
| `reports/testeur_mt5/` | Rapports du testeur MT5 |
| `reports/devises/` | Test sur les 7 paires majeures et le DXY (tableau `fx_trend.csv` et journal `fx_trend_dukascopy.txt`) |
| `reports/*.txt` | Journaux de l'historique long et de l'étude de régime |
| `tools/` | Scripts Python de recherche (copie du projet de recherche local ; les données ne sont pas versionnées) |

Scripts principaux : `fetch_dukascopy.py` (historique H1 2003-2026), `swing.py` (moteur),
`swing_long.py` et `swing_regime.py` (historique long et régime), `report_analysis.py` puis
`build_report.py` (rapport PDF), `fetch_dukascopy_fx.py` et `fx_trend.py` (test sur les devises).
