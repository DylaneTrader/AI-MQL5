# Taille de position : mêmes trades, règles de risque différentes

## Or, SMC sans TP (2022-2024) : 173 trades, R moyen +0.143, Kelly estimé +3.0%

| règle | rendement | DD max | rendement / DD | bootstrap : médiane | 5e centile | P(DD > 20 %) |
|---|---:|---:|---:|---:|---:|---:|
| Risque fixe 0,5 % | +10.8% | 11.8% | +0.91 | +9.6% | -19.9% | 22.9% |
| Risque fixe 1 % | +17.8% | 22.3% | +0.80 | +15.5% | -37.1% | 86.2% |
| Risque fixe 2 % | +20.1% | 39.9% | +0.50 | +15.8% | -63.1% | 100.0% |
| Réduit en drawdown (1 % -> 0,5 % -> 0,25 %) | -1.2% | 13.7% | -0.09 | +2.8% | -16.2% | 7.1% |
| Kelly / 4 (plafond 2 %) | -15.1% | 21.8% | -0.69 | -6.2% | -24.2% | 62.4% |
| Anti-martingale (1 % à 2 %) | +10.8% | 23.6% | +0.46 | +14.0% | -40.8% | 91.8% |

## Or, SMC TP de session v1.10 (2022-2024) : 140 trades, R moyen -0.013, Kelly estimé -0.6%

| règle | rendement | DD max | rendement / DD | bootstrap : médiane | 5e centile | P(DD > 20 %) |
|---|---:|---:|---:|---:|---:|---:|
| Risque fixe 0,5 % | -1.4% | 8.4% | -0.17 | -1.8% | -16.6% | 4.5% |
| Risque fixe 1 % | -3.8% | 16.4% | -0.23 | -4.5% | -30.9% | 51.9% |
| Risque fixe 2 % | -11.0% | 30.9% | -0.36 | -12.2% | -53.6% | 96.6% |
| Réduit en drawdown (1 % -> 0,5 % -> 0,25 %) | -8.5% | 12.3% | -0.69 | -5.1% | -14.5% | 0.3% |
| Kelly / 4 (plafond 2 %) | -5.4% | 7.7% | -0.70 | -5.4% | -17.5% | 29.9% |
| Anti-martingale (1 % à 2 %) | -3.1% | 18.4% | -0.17 | -6.9% | -35.8% | 70.0% |

