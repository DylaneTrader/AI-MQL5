//+------------------------------------------------------------------+
//| HmmParams.mqh : HMM de régime de l'or (fichier généré)            |
//+------------------------------------------------------------------+
// Généré par tools/research/export_hmm.py ; ne pas modifier à la main.
// Apprentissage : bougies H1 XAUUSDm du 2022-03-01 au 2024-12-31 (16788 bougies).
// Entrées : r = ln(clôture / ouverture) x 1e4, lr = ln(max(amplitude / ouverture x 1e4 ; 0,5)), standardisées.
// États :
//   0 calme : rendement H1 +0.3 pb, amplitude typique 12 pb, P(rester) 0.81
//   1 poussée haussière : rendement H1 +13.6 pb, amplitude typique 29 pb, P(rester) 0.40
//   2 poussée baissière : rendement H1 -14.1 pb, amplitude typique 31 pb, P(rester) 0.43
#define HMM_STATES 3
const double HMM_IN_MEAN[2]  = {0.1730355305, 3.005030836};
const double HMM_IN_SD[2]    = {18.26809459, 0.6173753042};
const double HMM_START[3]    = {1, 7.930841255e-61, 1.898331145e-95};
const double HMM_TRANS[9]    = {0.8095472586, 0.1042247839, 0.08622795752, 0.1921669181, 0.403687648, 0.4041454339, 0.1255379041, 0.4475422164, 0.4269198796};   // [i * 3 + j] = P(j | i)
const double HMM_MEAN[6]     = {0.005676549117, -0.785994761, 0.7335525559, 0.6133640411, -0.7807933316, 0.7071554918};   // [k * 2 + entrée]
const double HMM_COV[12]     = {0.1214626633, 0.008364048561, 0.008364048561, 0.4073747804, 1.131970051, 0.5973761839, 0.5973761839, 0.5289968636, 1.196808314, -0.5889968652, -0.5889968652, 0.5560658207};   // [k * 4 + i * 2 + j]
const string HMM_TRAINED     = "2022-03-01 -> 2024-12-31";
