# Variantes de MarkovSessionXAU v1.30 : apprentissage 2021-2024, validation 2025-2026

XAUUSDm M15, Exness (démo), modèle OHLC M1, dépôt 100 000 $, risque 0,5 %, DD global désactivé.
Apprentissage : 01/02/2021 → 31/12/2024 (les données M1 commencent en juillet 2021, soit 3,45 ans utiles).
Validation : 01/01/2025 → 16/10/2026 (1,79 an). 2026 seul (40 trades) est trop court pour juger une variante :
la validation couvre donc 2025 et 2026.

| Variante | Réglage | Trades (appr.) | R moyen (appr.) | t | Trades (valid.) | R moyen (valid.) | t | R/an appr. | R/an valid. |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| base | v1.30 par défaut | 207 | +0,124 | 0,58 | 79 | +0,175 | 0,61 | +7,5 | +7,7 |
| conf4 | 4 confluences minimum | 95 | +0,482 | 1,34 | 30 | +0,122 | 0,28 | +13,3 | +2,0 |
| **news10** | **pas d'entrée à ± 10 min de 8h30 New York** | 182 | +0,161 | 0,68 | 73 | +0,272 | 0,88 | +8,5 | **+11,1** |
| tpliq | TP au niveau de liquidité le plus proche s'il existe | 196 | +0,058 | 0,38 | 75 | +0,103 | 0,49 | +3,3 | +4,3 |
| hmmcalm | régime HMM calme seulement | 115 | +0,153 | 0,46 | 12 | +0,733 | 0,78 | +5,1 | +4,9 |
| hmmalign | poussée HMM dans le sens du trade | 68 | +0,245 | 0,81 | 49 | +0,140 | 0,37 | +4,8 | +3,8 |
| hmmagit | régime HMM agité seulement | 92 | +0,088 | 0,38 | 67 | +0,075 | 0,25 | +2,4 | +2,8 |
| mksess | filtre Markov sur les états de session | 152 | +0,164 | 0,71 | 54 | +0,451 | 1,13 | +7,2 | +13,6 |
| slzone | SL au bord de la zone d'entrée (plus serré) | 205 | +0,415 | 1,14 | 79 | −0,174 | −0,74 | +24,7 | −7,7 |
| be1 | break-even à 1 R | 207 | −0,035 | −0,22 | 79 | +0,119 | 0,61 | −2,1 | +5,3 |

## Lecture

- Aucune variante n'est significative (t < 1,4 partout). Le classement sur l'apprentissage ne prédit pas la
  validation : `slzone` est la meilleure en apprentissage (+24,7 R/an) et la pire en validation (−7,7 R/an),
  `conf4` passe de +13,3 à +2,0 R/an. Choisir sur l'apprentissage reviendrait à sur-ajuster.
- `news10` est la seule modification retenue (défaut de la v1.31). Elle améliore les deux périodes, mais surtout
  elle se justifie sans les chiffres : le spread et le slippage des minutes de NFP, CPI et PCE ne sont pas
  modélisés fidèlement par le testeur, et le README la conseillait déjà en réel.
- `mksess` fait mieux en validation, mais pas en apprentissage (+7,2 contre +7,5 R/an) : non retenue.

Sur toute la période (01/02/2021 → 16/10/2026), la v1.31 fait 255 trades, +0,193 R par trade (t = 1,01),
PF 1,24, DD 16,3 % à 0,5 % de risque ([résumé](../v1.31_baseline/summary.md)).
