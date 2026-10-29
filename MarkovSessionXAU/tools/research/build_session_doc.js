// Rapport Word de l'étude « chaîne de sessions » (après tools/research/session_chain_study.py).
// Usage : node tools/research/build_session_doc.js reports/etude_chaine_sessions
// Dépendance : npm install docx (NODE_PATH vers le dossier node_modules si besoin).
"use strict";
const fs = require("fs");
const path = require("path");
const {
  Document, Packer, Paragraph, TextRun, HeadingLevel, AlignmentType, Table, TableRow, TableCell, WidthType,
  ShadingType, BorderStyle, ImageRun, TableOfContents, Footer, PageNumber, PageBreak, LevelFormat, VerticalAlign,
} = require("docx");

const DIR = process.argv[2] || "reports/etude_chaine_sessions";
const OUT = path.join(DIR, "Etude_chaine_sessions_XAUUSD.docx");
const R = JSON.parse(fs.readFileSync(path.join(DIR, "resultats.json"), "utf8"));
const TYPES = ["Asie", "Londres", "New York"];
const ST = ["I", "H", "L", "B"];
const STL = { I: "dedans", H: "haut seul", L: "bas seul", B: "les deux" };
const NAVY = "1F4E79", LIGHT = "EAF1F8", GREYB = "B0B7C3";
const TEXT_W = 9638;                         // A4, marges de 2 cm (DXA)

// ---------------------------------------------------------------- formats
const NB = " ";
function fr(x, d = 1, sign = false) {
  if (x === null || x === undefined || Number.isNaN(x)) return "-";
  const s = Math.abs(x).toFixed(d).replace(".", ",");
  const neg = x < 0 && Number(s.replace(",", ".")) !== 0;
  return (neg ? "−" : (sign && x > 0 ? "+" : "")) + s;
}
const pc = (x, d = 1) => (x === null || x === undefined ? "-" : fr(x, d) + NB + "%");
const zf = (z) => (z === null || z === undefined ? "-" : fr(z, 1, true));
const SUP = { "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶",
  "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻" };
function pval(p) {
  if (p >= 0.001) return fr(p, 3);
  const e = Math.floor(Math.log10(p)); const m = p / Math.pow(10, e);
  return `${fr(m, 0)}${NB}×${NB}10${String(e).split("").map((c) => SUP[c]).join("")}`;
}
const int = (n) => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, NB);

// ---------------------------------------------------------------- blocs
function runs(text, base = {}) {
  const out = [];
  String(text).split(/(\*\*[^*]+\*\*)/).forEach((part) => {
    if (!part) return;
    if (part.startsWith("**")) out.push(new TextRun({ ...base, text: part.slice(2, -2), bold: true }));
    else out.push(new TextRun({ ...base, text: part }));
  });
  return out;
}
const P = (text, opts = {}) => new Paragraph({ spacing: { before: 100, after: 120, line: 276 }, alignment: AlignmentType.JUSTIFIED,
  ...opts, children: runs(text, opts.run || {}) });
const H1 = (t) => new Paragraph({ heading: HeadingLevel.HEADING_1, children: [new TextRun(t)] });
const H2 = (t) => new Paragraph({ heading: HeadingLevel.HEADING_2, children: [new TextRun(t)] });
const H3 = (t) => new Paragraph({ heading: HeadingLevel.HEADING_3, children: [new TextRun(t)] });
const BUL = (text) => new Paragraph({ numbering: { reference: "puces", level: 0 }, spacing: { after: 80, line: 264 },
  alignment: AlignmentType.JUSTIFIED, children: runs(text) });
const NUM = (text, instance = 1) => new Paragraph({ numbering: { reference: "numeros", level: 0, instance }, spacing: { after: 80, line: 264 },
  alignment: AlignmentType.JUSTIFIED, children: runs(text) });
const NUM2 = (text) => NUM(text, 2);
const BREAK = () => new Paragraph({ children: [new PageBreak()] });
const NOTE = (text) => P(text, { run: { size: 17, color: "555555", italics: true }, spacing: { after: 160 } });

function box(text) {   // encadré de synthèse : paragraphe bordé, fond clair
  const b = { style: BorderStyle.SINGLE, size: 8, color: NAVY, space: 6 };
  return new Paragraph({ border: { top: b, bottom: b, left: b, right: b }, shading: { type: ShadingType.CLEAR, fill: LIGHT, color: "auto" },
    spacing: { before: 120, after: 200, line: 288 }, alignment: AlignmentType.LEFT, children: runs(text, { size: 22 }) });
}

function cell(text, w, { head = false, zebra = false, bold = false, align = AlignmentType.LEFT, color, keep = false } = {}) {
  return new TableCell({
    width: { size: w, type: WidthType.DXA }, verticalAlign: VerticalAlign.CENTER,
    margins: { top: 45, bottom: 45, left: 70, right: 70 },
    shading: head ? { fill: NAVY, type: ShadingType.CLEAR, color: "auto" } : (zebra ? { fill: LIGHT, type: ShadingType.CLEAR, color: "auto" } : undefined),
    children: [new Paragraph({ alignment: align, keepNext: keep, spacing: { after: 0, line: 240 },
      children: runs(String(text), { size: 17, bold: head || bold, color: head ? "FFFFFF" : color }) })],
  });
}
function table(headers, rows, widths, { numericFrom = 1 } = {}) {
  const total = widths.reduce((a, b) => a + b, 0);
  const brd = { style: BorderStyle.SINGLE, size: 4, color: GREYB };
  const mk = (r, i, head, last) => new TableRow({ tableHeader: head, cantSplit: true,
    children: r.map((c, j) => cell(c, widths[j], { head, zebra: !head && i % 2 === 1, keep: !last,
      align: j >= numericFrom ? AlignmentType.CENTER : AlignmentType.LEFT })) });
  return new Table({ width: { size: total, type: WidthType.DXA }, columnWidths: widths,
    borders: { top: brd, bottom: brd, left: brd, right: brd, insideHorizontal: brd, insideVertical: brd },
    rows: [mk(headers, 0, true, rows.length === 0), ...rows.map((r, i) => mk(r, i, false, i === rows.length - 1))] });
}
const caption = (t) => new Paragraph({ alignment: AlignmentType.CENTER, spacing: { before: 60, after: 220 },
  children: [new TextRun({ text: t, italics: true, size: 17, color: "555555" })] });
const tcap = (t) => new Paragraph({ spacing: { before: 160, after: 80 }, keepNext: true,
  children: [new TextRun({ text: t, bold: true, size: 18, color: NAVY })] });

function img(file, widthPx, cap) {
  const buf = fs.readFileSync(path.join(DIR, file));
  const w = buf.readUInt32BE(16), h = buf.readUInt32BE(20);
  return [new Paragraph({ alignment: AlignmentType.CENTER, keepNext: true, spacing: { before: 120, after: 0 },
    children: [new ImageRun({ type: "png", data: buf, transformation: { width: widthPx, height: Math.round(widthPx * h / w) },
      altText: { title: cap, description: cap, name: file } })] }), caption(cap)];
}

// ---------------------------------------------------------------- raccourcis sur les résultats
const FS = R.four_state, D = R.data;
const take = (t, side) => FS[t][side === "H" ? "takeH" : "takeL"];
const ord = R.order, AT = R.after_take, PO = R.pools, PR = R.prediction, TR = R.trading;
const lad = R.pools_ladder;
const sT = (t) => R.sessions_table.find((x) => x.type === t);
const anyTake = (t) => 100 - FS[t].marg.I.obs;

// ---------------------------------------------------------------- contenu
const C = [];

// Couverture
C.push(new Paragraph({ spacing: { before: 2600 }, children: [] }));
C.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 240 },
  children: [new TextRun({ text: "Chaîne de Markov sur les états de session", bold: true, size: 48, color: NAVY })] }));
C.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 480 },
  children: [new TextRun({ text: "La probabilité d'aller chercher la liquidité des sessions sur l'or (XAUUSD)", size: 30, color: NAVY })] }));
C.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 120 },
  children: [new TextRun({ text: `Données Exness M1, du ${D.first.split("-").reverse().join("/")} au 28/10/2026 · ${int(D.usable)} sessions étudiées`, size: 22 })] }));
C.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 2400 },
  children: [new TextRun({ text: "Étude réalisée pour l'Expert Advisor MarkovSessionXAU et son indicateur · 29 octobre 2026", size: 22 })] }));
C.push(new Paragraph({ alignment: AlignmentType.CENTER, children: [new TextRun({ text:
  "Étude quantitative sur données historiques. Ce document ne constitue pas un conseil en investissement : les résultats passés ne préjugent pas des résultats futurs.",
  italics: true, size: 17, color: "555555" })] }));
C.push(BREAK());
C.push(new TableOfContents("Table des matières", { hyperlink: true, headingStyleRange: "1-2" }));
C.push(BREAK());

// 1. Synthèse
C.push(H1("1. Synthèse"));
C.push(P("La question étudiée est celle qui fonde la « chaîne de sessions » de MarkovSessionXAU (filtre MKF_SESSIONS) : la façon dont une session traite la liquidité de la précédente, c'est-à-dire son plus haut et son plus bas, permet-elle de prévoir ce que fera la session suivante, et donc de savoir quelle liquidité le prix ira chercher ?"));
C.push(box("**Réponse courte : non.** La distance entre l'ouverture d'une session et les niveaux de liquidité explique presque tout. L'état de la session précédente n'ajoute rien une fois cette distance connue. Et les niveaux de session n'« attirent » pas le prix : ils le retiennent légèrement plus souvent que ne le voudrait le hasard."));
C.push(H3("Les constats"));
C.push(NUM(`**Il y a 4 états par session, pas 6.** Une session peut prendre le haut, le bas, les deux ou aucun des niveaux de la session précédente : 4 combinaisons. Les « 6 » correspondent aux 6 niveaux (haut et bas d'Asie, de Londres et de New York). Ils sont emboîtés : un niveau plus ancien encore intact se trouve toujours au-delà du niveau de la session précédente, si bien que le premier niveau pris est celui de la session précédente dans ${pc(R.pools_first_is_prev_session["Londres"], 0)} des cas.`));
C.push(NUM(`**La dépendance entre états est réelle mais purement géométrique.** Le test classique d'indépendance la détecte nettement (χ², p de ${pval(FS["New York"].chi2_p)} à ${pval(FS["Asie"].chi2_p)}). Une fois la distance aux niveaux prise en compte, l'état précédent n'explique plus rien (p de ${fr(Math.min(FS["Londres"].resid_anova_H_p, 1), 2)} à ${fr(FS["New York"].resid_anova_H_p, 2)}). Par exemple, après une session qui a pris les deux côtés, la suivante reste plus souvent « dedans » simplement parce que ces niveaux sont loin.`));
C.push(NUM(`**La distance prévoit, l'état non.** Hors échantillon (${PR.period[0].split("-").reverse().join("/")} au ${PR.period[1].split("-").reverse().join("/")}, ${int(PR.n)} sessions), un modèle fondé sur la seule distance prévoit la prise du haut précédent avec une AUC de ${fr(PR.H.null.auc, 2)}, contre ${fr(PR.H.ea.auc, 2)} pour le modèle de l'EA fondé sur les états, et ${fr(PR.H.base.auc, 2)} pour une simple fréquence moyenne. Ajouter l'état à la distance dégrade la prévision sur 2024-2026.`));
C.push(NUM(`**Les niveaux retiennent légèrement le prix.** Les prises sont un peu moins fréquentes que ne le prévoit le hasard à géométrie identique, surtout en Asie : ${pc(take("Asie", "H").obs)} de prises du haut de New York contre ${pc(take("Asie", "H").null)} attendus (z = ${zf(take("Asie", "H").z)}). Les sessions qui prennent les deux côtés sont plus rares que le hasard dans les trois sessions (Londres : ${pc(FS["Londres"].marg.B.obs)} contre ${pc(FS["Londres"].marg.B.null)}, z = ${zf(FS["Londres"].marg.B.z)}).`));
C.push(NUM(`**Le « Judas swing » est moins fréquent que le hasard.** Quand une session prend d'abord un côté, elle va moins souvent chercher l'autre ensuite que ne le voudrait le hasard. À Londres, après la prise du bas, le haut n'est pris que dans ${pc(ord["Londres"].low_first_then_high_obs)} des cas, contre ${pc(ord["Londres"].low_first_then_high_null)} attendus.`));
C.push(NUM(`**Aucune exploitation directe.** Viser le niveau le plus proche avec un stop au niveau opposé rapporte en moyenne ${fr(TR.nearest_target["Londres"].obs, 3)} R à Londres et ${fr(TR.nearest_target["New York"].obs, 3)} R à New York, comme le hasard. En Asie, c'est ${fr(TR.nearest_target["Asie"].obs, 3)} R, moins que le hasard. Dans l'EA, le filtre de sessions n'a pas montré d'amélioration robuste.`));
C.push(NUM(`**Rien de stable dans les matrices.** Les écarts au hasard des matrices de transition ne se reproduisent pas d'une période à l'autre (corrélation entre 2021-2023 et 2024-2026 : ${fr(R.stability["Asie"].excess_corr, 2)} en Asie, ${fr(R.stability["Londres"].excess_corr, 2)} à Londres, ${fr(R.stability["New York"].excess_corr, 2)} à New York). Seul le déficit de prises en Asie se retrouve presque chaque année.`));
C.push(H3("Les recommandations"));
C.push(BUL("**Garder le filtre de sessions désactivé** dans l'EA (InpMarkovFilter = MKF_OFF, réglage par défaut)."));
C.push(BUL("**Pour afficher une probabilité de prise** dans l'indicateur, calculer la part des sessions passées du même type qui se sont étendues au moins jusqu'à la distance du niveau, plutôt que la chaîne d'états : elle est bien calibrée et nettement plus discriminante."));
C.push(BUL("**Lire les niveaux comme des zones qui tiennent un peu plus que le hasard** : ne pas compter sur un balayage du côté opposé dans la même session, et attendre en Asie que les extrêmes de New York tiennent un peu plus souvent que ne le voudrait le hasard."));
C.push(BREAK());

// 2. Cadre
C.push(H1("2. Le cadre : sessions, liquidité et états"));
C.push(H2("2.1 Les trois sessions"));
C.push(P("L'étude reprend exactement le découpage de MarkovSessionXAU, en heure serveur Exness, qui est l'heure UTC toute l'année. Une session commence à l'heure indiquée et se termine au début de la suivante."));
C.push(table(["Session", "Heures (UTC)", "Durée", "Bougies M1 (médiane)", "Portée médiane", "Ouvertures déjà au-delà d'un niveau"],
  TYPES.map((t) => { const x = sT(t); return [t, { "Asie": "22h → 7h", "Londres": "7h → 12h", "New York": "12h → 22h" }[t],
    { "Asie": "9 h", "Londres": "5 h", "New York": "10 h" }[t], int(x.bars_median), fr(x.range_median, 2) + NB + "$", pc(x.gapped_open_pct)]; }),
  [1500, 1500, 1000, 1838, 1700, 2100]));
C.push(NOTE("Les heures sont fixes en UTC, comme dans l'EA : le passage à l'heure d'été de Londres et de New York n'est pas suivi. La pause quotidienne de l'or (21h-22h ou 22h-23h UTC selon la saison) tombe en début de session asiatique, ce qui explique que 5,5 % des sessions d'Asie ouvrent déjà au-delà d'un niveau de New York."));
C.push(H2("2.2 La liquidité d'une session"));
C.push(P("Le plus haut d'une session concentre les stops des vendeurs et les ordres d'achat sur cassure : c'est la liquidité acheteuse (BSL dans le vocabulaire ICT). Le plus bas concentre la liquidité vendeuse (SSL). Une session « va chercher » ou « prend » la liquidité de la précédente quand son prix dépasse strictement le plus haut (ou passe sous le plus bas) de celle-ci, ne serait-ce que d'un point."));
C.push(H2("2.3 Pourquoi 4 états et non 6"));
C.push(P("Chaque session répond à deux questions par oui ou par non : a-t-elle pris le haut de la session précédente ? A-t-elle pris son bas ? Deux questions binaires donnent quatre réponses possibles, donc quatre états, ceux de l'EA :"));
C.push(table(["Code", "État", "Définition", "Lecture ICT"], [
  ["I", "dedans", "ni le haut ni le bas de la session précédente", "consolidation à l'intérieur du range précédent"],
  ["H", "haut seul", "le haut est pris, le bas reste intact", "prise de la liquidité acheteuse (BSL)"],
  ["L", "bas seul", "le bas est pris, le haut reste intact", "prise de la liquidité vendeuse (SSL)"],
  ["B", "les deux", "le haut et le bas sont pris", "expansion, session « englobante »"],
], [700, 1300, 3800, 3838], { numericFrom: 9 }));
C.push(P("L'idée de « 6 états, 2 par session » correspond aux **6 niveaux** présents à un instant donné : le haut et le bas de la dernière session d'Asie, de Londres et de New York. Ces niveaux ne sont pas indépendants : ils sont **emboîtés**. Un niveau plus ancien encore intact se trouve forcément au-delà de l'extrême de la session précédente. S'il était en deçà, cette session l'aurait déjà pris. Le prix doit donc franchir le niveau de la session précédente avant d'atteindre un niveau plus ancien. Les 6 niveaux forment ainsi une échelle de chaque côté, et non 6 états. La section 8 les étudie sous cet angle, avec une chaîne à 6 états construite sur l'identité des niveaux pris."));
C.push(H2("2.4 La chaîne de sessions de l'EA"));
C.push(P("MarkovSessionXAU compte, sur les 750 dernières sessions, les transitions entre l'état de la session précédente et celui de la session, séparément pour chaque type de session (Asie, Londres, New York). Au moment d'un setup, il en déduit la probabilité que la session en cours aille chercher la liquidité visée :"));
C.push(BUL("**avant toute prise :** P(prendre le haut) = (n(H) + n(B) + 1) / (n + 2), où n compte les sessions du même type dont la session précédente était dans le même état (lissage de Laplace) ;"));
C.push(BUL("**si le bas est déjà pris :** P(prendre aussi le haut) = (n(B) + 1) / (n(L) + n(B) + 2), qui est la lecture « Judas swing » ;"));
C.push(BUL("**filtre MKF_SESSIONS :** un setup d'achat n'est accepté que si la probabilité de prendre le haut atteint InpSessionProbMin (0,50 par défaut), et symétriquement pour la vente."));
C.push(...img("fig_exemple.png", 620, `Figure 1 : journée réelle du ${R.example.date.split("-").reverse().join("/")}. L'Asie prend le bas de New York (bas seul), Londres prend le haut de l'Asie (haut seul), New York prend les deux niveaux de Londres.`));


// 3. Données et méthode
C.push(H1("3. Données et méthode"));
C.push(H2("3.1 Données"));
C.push(table(["Élément", "Valeur"], [
  ["Instrument et source", "XAUUSDm, Exness (compte démo), bougies M1, heure serveur = UTC"],
  ["Période", `du ${D.first.split("-").reverse().join("/")} au 28/10/2026`],
  ["Sessions", `${int(D.sessions)}, dont ${int(D.usable)} utilisables (${int(D.by_type["Asie"])} Asie, ${int(D.by_type["Londres"])} Londres, ${int(D.by_type["New York"])} New York)`],
  ["Sessions écartées", `${int(D.incomplete)} incomplètes (jours fériés, débuts et fins de semaine courts)`],
  ["Transitions de week-end", `${int(D.weekend_transitions)} (le vendredi New York précède le lundi Asie, comme dans l'EA)`],
], [2600, 7038], { numericFrom: 9 }));
C.push(P("**Une échelle commune.** La portée des sessions a été multipliée par plus de cinq entre 2021 et 2026 (portée médiane de 9,6 $ en 2021, de 51,5 $ en 2026). Les distances sont donc exprimées en **portées moyennes** : la moyenne des écarts entre plus haut et plus bas des 20 sessions précédentes du même type, connue à l'ouverture. Une distance de 0,5 signifie que le niveau se trouve à une demi-portée habituelle de l'ouverture."));
C.push(H2("3.2 Le modèle nul « même géométrie »"));
C.push(P("Une session qui ouvre tout près du haut de la précédente le prendra presque toujours, même si le prix se déplace au hasard. Comparer des fréquences brutes revient donc surtout à mesurer la géométrie des niveaux. Pour isoler un éventuel effet propre de la liquidité, chaque session est comparée à un **modèle nul** :"));
C.push(BUL("on garde ses distances réelles entre l'ouverture et chaque niveau, exprimées en portées moyennes ;"));
C.push(BUL("on y applique les trajectoires réelles de **toutes les autres sessions du même type** (environ 1 350), ramenées à son ouverture et à son échelle de volatilité ;"));
C.push(BUL("la proportion de trajectoires qui atteignent un niveau donne la probabilité qu'aurait la session de le prendre si ce niveau n'avait aucun rôle particulier."));
C.push(P("Ces trajectoires sont réelles : elles conservent les queues épaisses, le profil horaire de la volatilité et les accélérations propres à chaque session. Seul le lien entre l'emplacement des niveaux et le mouvement du prix est rompu. Trois cas se présentent :"));
C.push(BUL("**observé ≈ nul** : la géométrie suffit, le niveau n'a pas de rôle propre ;"));
C.push(BUL("**observé > nul** : le niveau attire le prix (effet « aimant ») ;"));
C.push(BUL("**observé < nul** : le niveau retient le prix (effet « barrière »)."));
C.push(P("L'écart est mesuré par un **z** : la différence entre observé et nul, divisée par son écart type sous le modèle nul (une somme de tirages indépendants, chacun avec sa propre probabilité). Un |z| inférieur à 2 reste compatible avec le hasard ; à partir de 3, l'effet est solide. L'étude fait une centaine de comparaisons : quelques |z| autour de 2 sont attendus par hasard."));
C.push(H2("3.3 Prévision hors échantillon"));
C.push(P("Pour juger l'utilité pratique de la chaîne, on prévoit à l'ouverture de chaque session si elle prendra le haut et le bas de la précédente, avec uniquement l'information disponible à ce moment :"));
C.push(BUL("**modèle de l'EA** : comptes des transitions sur les 750 dernières sessions, par type et état précédent, avec la formule de l'EA ;"));
C.push(BUL("**fréquence de base** : fréquence de prise du type de session sur les 750 dernières sessions, sans tenir compte de l'état ;"));
C.push(BUL("**modèle de distance** : le modèle nul limité aux 500 dernières sessions passées du même type ;"));
C.push(BUL("**logistique** : distance plus état précédent, ajustée sur 2021-2023 et testée sur 2024-2026."));
C.push(P("Trois mesures servent à les comparer. Le **score de Brier** est l'erreur quadratique moyenne de la probabilité (plus bas = mieux). La **perte logarithmique** pénalise fortement les certitudes erronées (plus bas = mieux). L'**AUC** mesure la capacité à classer les sessions qui prennent le niveau avant celles qui ne le prennent pas (0,5 = hasard, 1 = parfait)."));


// 4. Ce que font les sessions
C.push(H1("4. Ce que font les sessions"));
C.push(P(`New York, la plus longue et la plus volatile, prend au moins un niveau de Londres dans ${pc(anyTake("New York"))} des cas et les deux dans ${pc(FS["New York"].marg.B.obs)}. Londres prend au moins un niveau d'Asie dans ${pc(anyTake("Londres"))} des cas, mais rarement les deux (${pc(FS["Londres"].marg.B.obs)}). L'Asie reste le plus souvent dans le range de New York (${pc(FS["Asie"].marg.I.obs)} de sessions « dedans »).`));
C.push(tcap("Tableau 1 : états des sessions, observé contre modèle nul"));
const margRows = ST.map((s) => [STL[s], ...TYPES.flatMap((t) => [pc(FS[t].marg[s].obs), pc(FS[t].marg[s].null), zf(FS[t].marg[s].z)])]);
margRows.push(["prise du haut", ...TYPES.flatMap((t) => [pc(take(t, "H").obs), pc(take(t, "H").null), zf(take(t, "H").z)])]);
margRows.push(["prise du bas", ...TYPES.flatMap((t) => [pc(take(t, "L").obs), pc(take(t, "L").null), zf(take(t, "L").z)])]);
C.push(table(["État", "Asie obs.", "nul", "z", "Londres obs.", "nul", "z", "New York obs.", "nul", "z"], margRows,
  [1360, 1020, 900, 700, 1060, 900, 700, 1098, 900, 900]));
C.push(...img("fig_etats_frequences.png", 600, "Figure 2 : fréquence des quatre états par type de session ; les traits noirs donnent le modèle nul de même géométrie."));
C.push(P(`Dans les trois sessions, l'état « les deux » est moins fréquent que le hasard (z de ${zf(FS["Asie"].marg.B.z)} en Asie, ${zf(FS["Londres"].marg.B.z)} à Londres, ${zf(FS["New York"].marg.B.z)} à New York). En Asie, c'est l'état « dedans » qui est plus fréquent (z = ${zf(FS["Asie"].marg.I.z)}). Les extrêmes de la session précédente tiennent donc un peu plus souvent que ne le voudrait une trajectoire quelconque. L'effet reste modeste : 2 à 4 points de pourcentage.`));


// 5. La chaîne à 4 états
C.push(H1("5. La chaîne à 4 états (modèle de l'EA)"));
C.push(H2("5.1 Les matrices de transition"));
C.push(P("Chaque ligne donne, pour un état de la session précédente, la répartition des états de la session. Chaque case indique la fréquence observée et, entre parenthèses, celle du modèle nul. Les z d'au moins 2 en valeur absolue sont en gras."));
TYPES.forEach((t, k) => {
  C.push(tcap(`Tableau ${2 + k} : session ${t}, transitions observées (modèle nul)`));
  const rows = ST.map((ps) => { const r = FS[t].trans[ps];
    const c = (o) => { const s = `${pc(o.obs, 0)} (${pc(o.null, 0)})`; return (o.z !== null && Math.abs(o.z) >= 2) ? `**${s}**` : s; };
    return [STL[ps], int(r.n), ...ST.map((s) => c(r[s])), c(r.takeH), c(r.takeL)]; });
  C.push(table(["État précédent", "n", "dedans", "haut seul", "bas seul", "les deux", "prise du haut", "prise du bas"], rows,
    [1500, 700, 1240, 1240, 1240, 1240, 1239, 1239]));
});
C.push(...img("fig_matrices_4etats.png", 560, "Figure 3 : matrices de transition observées, du modèle nul, et leur écart (en points ; rouge = moins que le hasard, bleu = plus)."));
C.push(P("Les grands écarts de la figure 3 portent sur les lignes à faible effectif (Asie après une session « dedans » : 34 cas ; Londres après « les deux » : 55 cas). Sur les lignes bien remplies, les écarts restent de quelques points."));
C.push(H2("5.2 Dépendance brute et dépendance au-delà de la géométrie"));
C.push(P("Le test du χ² d'indépendance entre l'état précédent et l'état de la session est massivement significatif : pris tel quel, il « prouve » que la chaîne a de la mémoire. On teste ensuite si les écarts au modèle nul (observé moins probabilité nulle de chaque session) diffèrent selon l'état précédent, par une analyse de variance : c'est la mémoire au-delà de la géométrie."));
C.push(table(["Session", "χ² (9 ddl)", "p", "V de Cramér", "p au-delà de la géométrie : haut", "p au-delà de la géométrie : bas"],
  TYPES.map((t) => [t, fr(FS[t].chi2, 1), pval(FS[t].chi2_p), fr(FS[t].cramer_v, 3), fr(FS[t].resid_anova_H_p, 3), fr(FS[t].resid_anova_L_p, 3)]),
  [1400, 1300, 1400, 1300, 2119, 2119]));
C.push(P("Toute la dépendance s'explique par la géométrie. Après une session « les deux », la portée a été large et ses niveaux sont loin de l'ouverture suivante : la session suivante reste plus souvent « dedans ». Après une session « haut seul », le prix ouvre près du haut, que la suivante reprend souvent. Le modèle nul reproduit ces effets sans aucune mémoire : une fois la distance connue, l'état précédent n'apporte plus d'information (aucun p inférieur à 0,05)."));
C.push(H2("5.3 Stabilité dans le temps"));
C.push(table(["Session", "n 2021-2023", "n 2024-2026", "Plus grand écart entre périodes", "Corrélation des écarts au nul", "Cases de même signe (sur 16)"],
  TYPES.map((t) => { const s = R.stability[t]; return [t, int(s.n_train), int(s.n_test), fr(s.max_abs_diff, 1) + " points", fr(s.excess_corr, 2), String(s.excess_sign_agree)]; }),
  [1300, 1300, 1300, 1950, 1950, 1838]));
C.push(P("Les probabilités de transition varient fortement d'une période à l'autre. Les écarts au modèle nul, eux, ne se reproduisent pas : leur corrélation entre les deux périodes est nulle, et ils ne gardent leur signe que dans 8 à 11 cases sur 16, à peu près comme le ferait le hasard. Aucune structure de la chaîne au-delà de la géométrie n'est donc stable."));
C.push(...img("fig_annees.png", 560, "Figure 4 : écart au modèle nul de la probabilité de prendre au moins un des deux niveaux de la session précédente, par année."));
const yr = (t) => Object.entries(R.yearly_vs_null[t]).map(([y, v]) => `${y} : ${fr(v.excess_any, 1, true)}`).join(" ; ");
C.push(P(`Un effet est constant : en Asie, la session prend moins souvent un niveau de New York que le hasard, presque chaque année (${yr("Asie")} points). C'est l'effet barrière le plus régulier de l'étude. Londres prend plutôt un peu plus souvent un niveau d'Asie que le hasard, mais rarement les deux.`));


// 6. Distance
C.push(H1("6. La distance, premier déterminant de la prise"));
C.push(P("La probabilité de prendre le haut ou le bas de la session précédente dépend d'abord de sa distance à l'ouverture, exprimée en portées moyennes. Elle passe de 84 à 92 % pour un niveau à moins d'un dixième de portée, à environ 50 % vers un tiers de portée, puis à moins de 10 % au-delà d'une portée (sauf à New York, où ces niveaux lointains sont rares)."));
C.push(...img("fig_distance.png", 620, "Figure 5 : probabilité de prise selon la distance à l'ouverture (portées moyennes) ; observé, modèle nul et mouvement brownien."));
const dRows = R.distance["Asie"].bins.map((b, i) => [b, ...TYPES.flatMap((t) => [int(R.distance[t].n[i]), pc(R.distance[t].obs[i], 0), pc(R.distance[t].null[i], 0)])]);
C.push(tcap("Tableau 5 : prise du haut ou du bas de la session précédente selon la distance"));
C.push(table(["Distance", "Asie n", "obs.", "nul", "Londres n", "obs.", "nul", "New York n", "obs.", "nul"], dRows,
  [1438, 800, 900, 900, 900, 900, 900, 1000, 900, 900]));
C.push(P("Le modèle nul suit de près les fréquences observées, et le mouvement brownien (formule de réflexion, P = 2 × (1 − Φ(d/σ))) en donne déjà l'allure générale. Entre un quart et une demi-portée, l'observé reste en dessous du nul dans les trois sessions, et en Asie jusqu'à trois quarts de portée (26 % contre 31 %) : c'est la même légère tendance des niveaux à retenir le prix. À New York, les rares niveaux éloignés (plus de trois quarts de portée, une centaine de cas) sont pris plus souvent que prévu, mais l'effectif est trop faible pour conclure."));


// 7. Moment et ordre
C.push(H1("7. Moment de la prise, ordre des côtés et « Judas swing »"));
C.push(H2("7.1 Quand et dans quel ordre"));
C.push(table(["Session", "Prises dans la 1re heure", "Minute médiane : haut / bas", "Sessions qui prennent les deux", "Haut pris en premier : obs. (nul)"],
  TYPES.map((t) => { const o = ord[t]; return [t, pc(o.taken_first_hour_pct), `${o.median_minutes_high} / ${o.median_minutes_low}`, int(o.both_n),
    `${pc(o.high_first_obs)} (${pc(o.high_first_null)})`]; }), [1400, 1900, 2100, 2100, 2138]));
C.push(...img("fig_timing.png", 600, "Figure 6 : moment de la prise (minutes après l'ouverture), observé et modèle nul."));
C.push(P("À Londres et à New York, plus de la moitié des prises du haut ont lieu dans la première heure, et la répartition des prises dans le temps suit celle du modèle nul (figure 6) : le calendrier des prises est celui de la volatilité, sans heure privilégiée. En Asie, les prises immédiates sont moins fréquentes que le hasard, ce qui est cohérent avec la barrière déjà observée."));
C.push(H2("7.2 Le « Judas swing » : après un côté, l'autre ?"));
C.push(P("La lecture ICT veut qu'une session balaie d'abord un côté pour mieux partir chercher l'autre. On mesure, parmi les sessions qui ont pris un côté en premier, la part qui prend ensuite le côté opposé, et on la compare au modèle nul."));
C.push(table(["Session", "Bas d'abord, puis haut : obs. (nul)", "z", "n", "Haut d'abord, puis bas : obs. (nul)", "z", "n"],
  TYPES.map((t) => { const o = ord[t]; return [t, `${pc(o.low_first_then_high_obs)} (${pc(o.low_first_then_high_null)})`, zf(o.z_low_then_high), int(o.n_low_first),
    `${pc(o.high_first_then_low_obs)} (${pc(o.high_first_then_low_null)})`, zf(o.z_high_then_low), int(o.n_high_first)]; }),
  [1300, 2400, 700, 800, 2400, 700, 1338]));
C.push(P("Dans les trois sessions, le côté opposé est pris **moins souvent** que le hasard ne le voudrait. Il n'y a pas de « Judas swing » au sens statistique : après la prise d'un côté, l'autre niveau tient plutôt mieux qu'une trajectoire quelconque."));
C.push(H2("7.3 Après la prise : retour ou continuation ?"));
C.push(P("Si les prises de liquidité étaient des « chasses aux stops » suivies d'un retournement, le prix finirait la session de l'autre côté du niveau plus souvent que le hasard. On mesure l'écart entre la clôture de la session et le niveau pris, en portées moyennes, positif quand le prix est revenu de l'autre côté."));
C.push(table(["Session", "Après la prise du bas : obs. / nul", "t", "n", "Après la prise du haut : obs. / nul", "t", "n"],
  TYPES.map((t) => { const a = AT[t]; return [t, `${fr(a.after_low_obs, 3, true)} / ${fr(a.after_low_null, 3, true)}`, fr(a.after_low_t, 2, true), int(a.n_low),
    `${fr(a.after_high_obs, 3, true)} / ${fr(a.after_high_null, 3, true)}`, fr(a.after_high_t, 2, true), int(a.n_high)]; }),
  [1300, 2300, 800, 800, 2300, 800, 1338]));
C.push(P(`Aucun retournement au-delà du hasard. Le seul écart notable va dans l'autre sens : en Asie, après la prise du haut de New York, le prix finit la session plus au-dessus du niveau que le hasard (t = ${fr(AT["Asie"].after_high_t, 2, true)}). Quand un niveau cède, il cède franchement. Ce comportement de support et résistance est cohérent : les niveaux tiennent un peu plus souvent, et leur cassure se prolonge.`));


// 8. Les 6 niveaux
C.push(H1("8. Les 6 niveaux de liquidité (2 par session)"));
C.push(H2("8.1 Construction et emboîtement"));
C.push(P(`À l'ouverture de chaque session, on recense le haut et le bas des trois sessions précédentes (une de chaque type) encore intacts, c'est-à-dire qu'aucune session plus récente n'a dépassés. On en compte ${int(PO.n_pools)} sur ${int(PO.n_sessions)} sessions, soit ${fr(PO.untaken_per_session, 2)} niveaux intacts en moyenne sur les 6 possibles.`));
C.push(P(`Comme annoncé en section 2.3, ces niveaux sont emboîtés : le premier niveau pris par une session est **toujours** celui de la session précédente (${pc(R.pools_first_is_prev_session["Asie"], 0)} en Asie, ${pc(R.pools_first_is_prev_session["Londres"], 0)} à Londres, ${pc(R.pools_first_is_prev_session["New York"], 0)} à New York). Les niveaux plus anciens ne deviennent accessibles qu'ensuite, comme les barreaux successifs d'une échelle.`));
C.push(H2("8.2 Probabilité de prise de chaque niveau"));
TYPES.forEach((t, k) => {
  C.push(tcap(`Tableau ${7 + k} : session ${t}, niveaux intacts à l'ouverture`));
  const rows = Object.entries(PO.take[t]).sort((a, b) => a[1].d_median - b[1].d_median).map(([id, v]) =>
    [id, int(v.n), fr(v.d_median, 2), pc(v.obs), pc(v.null), (v.z !== null && Math.abs(v.z) >= 2) ? `**${zf(v.z)}**` : zf(v.z)]);
  C.push(table(["Niveau", "Sessions où il est intact", "Distance médiane (portées)", "Pris (obs.)", "Pris (nul)", "z"], rows,
    [2000, 1700, 1900, 1400, 1400, 1238]));
});
C.push(P("La probabilité de prise décroît avec l'ancienneté du niveau, parce que les niveaux anciens encore intacts sont loin. Presque tous les écarts au modèle nul sont négatifs. Ils sont nets pour les **hauts** : Asie et Londres prennent nettement moins que le hasard les hauts de New York de la veille (z ≈ −4). Les plus hauts récents tiennent mieux que les plus bas, alors même que l'or a fortement monté sur la période."));
C.push(H2("8.3 L'échelle : après un barreau, le suivant ?"));
C.push(P("Puisque les niveaux d'un même côté sont emboîtés, une fois le premier barreau pris, la question devient : le prix continue-t-il jusqu'au barreau suivant ? Le modèle nul donne la réponse attendue par simple prolongement d'une trajectoire."));
C.push(table(["Session et barreau", "n", "Pris (obs.)", "Pris (nul)", "z"],
  Object.entries(lad).map(([k, v]) => [k.replace("->", " → "), int(v.n), pc(v.obs), pc(v.null), zf(v.z)]),
  [3238, 1400, 1700, 1700, 1600]));
C.push(P("En Asie et à Londres, la continuation d'un barreau au suivant est moins fréquente que le hasard (z ≈ −2,3) : chaque niveau supplémentaire freine encore un peu le prix. À New York, la session la plus directionnelle, la continuation suit le hasard."));
C.push(H2("8.4 La chaîne à 6 états"));
C.push(P("Voici la version « 6 états » de la chaîne. L'état est l'identité du **dernier niveau pris** avant la session (par exemple « New York haut »). On regarde quel est le **premier niveau pris** par la session suivante, ou s'il n'y en a aucun. Le modèle nul donne, pour chaque session, la répartition attendue à géométrie identique."));
C.push(...img("fig_chaine_6etats.png", 640, "Figure 7 : chaîne à 6 états ; pourcentage observé et, entre parenthèses, écart au modèle nul (bleu = plus que le hasard). Lignes d'au moins 25 cas."));
C.push(table(["Session", "Premier niveau pris du même côté que le dernier : obs.", "nul", "z", "n"],
  TYPES.map((t) => { const v = R.six_chain[t]; return [t, pc(v.same_side_obs), pc(v.same_side_null), zf(v.same_side_z), int(v.n)]; }),
  [1500, 3938, 1400, 1300, 1500]));
C.push(P("Après la prise d'un haut, la session suivante commence plus souvent par un haut, et symétriquement : 61 à 68 % de continuation du côté. Le modèle nul en prévoit autant, car la session ouvre alors près de ce côté. Les quelques écarts visibles sur la figure 7 portent sur des lignes de quelques dizaines de cas. Aucun ne dépasse ce que le hasard produit sur une centaine de cases."));
C.push(H2("8.5 Le niveau le plus proche est-il pris en premier ?"));
C.push(table(["Session", "Plus proche pris en premier : obs.", "nul", "z", "n"],
  TYPES.map((t) => { const v = PO.nearest_first[t]; return [t, pc(v.obs), pc(v.null), zf(v.z), int(v.n)]; }), [1500, 3538, 1600, 1500, 1500]));
C.push(P("Le niveau le plus proche est pris en premier dans 75 à 83 % des cas, exactement ce que donne le hasard. Une étude précédente sur la fenêtre de New York (71,5 % observé contre 71,8 % au hasard) arrivait déjà à ce résultat."));


// 9. Prévision
C.push(H1("9. Prévoir la prise : états contre distance"));
C.push(P(`Prévisions faites à l'ouverture de chaque session, du ${PR.period[0].split("-").reverse().join("/")} au ${PR.period[1].split("-").reverse().join("/")} (${int(PR.n)} sessions), avec seulement l'information disponible à ce moment.`));
const m = (side, k) => PR[side][k];
C.push(table(["Modèle", "Haut : Brier", "perte log.", "AUC", "Bas : Brier", "perte log.", "AUC"], [
  ["Modèle de l'EA (états)", fr(m("H", "ea").brier, 3), fr(m("H", "ea").logloss, 3), fr(m("H", "ea").auc, 3), fr(m("L", "ea").brier, 3), fr(m("L", "ea").logloss, 3), fr(m("L", "ea").auc, 3)],
  ["Fréquence de base", fr(m("H", "base").brier, 3), fr(m("H", "base").logloss, 3), fr(m("H", "base").auc, 3), fr(m("L", "base").brier, 3), fr(m("L", "base").logloss, 3), fr(m("L", "base").auc, 3)],
  ["**Modèle de distance**", `**${fr(m("H", "null").brier, 3)}**`, `**${fr(m("H", "null").logloss, 3)}**`, `**${fr(m("H", "null").auc, 3)}**`, `**${fr(m("L", "null").brier, 3)}**`, `**${fr(m("L", "null").logloss, 3)}**`, `**${fr(m("L", "null").auc, 3)}**`],
], [2638, 1150, 1150, 1100, 1150, 1150, 1300]));
C.push(...img("fig_calibration.png", 560, "Figure 8 : calibration hors échantillon (déciles de probabilité prévue) ; la diagonale correspond à une calibration parfaite."));
C.push(P("Le modèle de l'EA est correctement calibré, mais ses probabilités restent entre 20 et 75 % : il distingue mal les sessions. Le modèle de distance couvre toute l'échelle, de 3 à 95 %, et reste calibré. Son AUC de 0,84 en fait un bon classeur. L'avantage du modèle de l'EA sur la fréquence de base (AUC 0,67 contre 0,65) vient de ce que l'état précédent capture un peu de la géométrie, sans plus."));
const L = PR.logit;
C.push(tcap("Tableau 10 : l'état précédent ajoute-t-il de l'information à la distance ? (logistique)"));
C.push(table(["Niveau", "Test du rapport de vraisemblance (apprentissage)", "p", "Perte log. test : distance", "distance + état"], [
  ["Haut", `${fr(L.H.lr_stat, 1)} pour ${L.H.lr_df} ddl`, fr(L.H.lr_p, 3), fr(L.H.test_logloss_distance, 4), fr(L.H.test_logloss_distance_state, 4)],
  ["Bas", `${fr(L.L.lr_stat, 1)} pour ${L.L.lr_df} ddl`, fr(L.L.lr_p, 3), fr(L.L.test_logloss_distance, 4), fr(L.L.test_logloss_distance_state, 4)],
], [1000, 3238, 1200, 2100, 2100]));
C.push(P(`Sur la période d'apprentissage (${int(L.H.n_train)} sessions), les états n'améliorent pas significativement le modèle de distance. Sur la période de test (${int(L.H.n_test)} sessions, 2024-2026), ils dégradent la prévision. L'état de la session précédente n'est donc pas une information à ajouter : c'est du bruit une fois la distance connue.`));


// 10. Trading
C.push(H1("10. Intérêt pour le trading"));
C.push(H2("10.1 Aller chercher le niveau le plus proche"));
C.push(P("Règle testée à l'ouverture de chaque session : acheter si le niveau intact le plus proche est au-dessus, vendre s'il est en dessous. L'objectif est ce niveau, le stop est le niveau intact le plus proche de l'autre côté, et la sortie se fait à la clôture de la session si ni l'un ni l'autre n'est atteint. Le résultat est exprimé en multiples du risque (R), et le modèle nul applique la même règle aux trajectoires des autres sessions."));
C.push(table(["Session", "Trades", "Gagnants", "R moyen observé", "R moyen nul", "t", "2021-2023 (obs. / nul)", "2024-2026 (obs. / nul)"],
  TYPES.map((t) => { const v = TR.nearest_target[t]; return [t, int(v.n), pc(v.win_obs, 0), fr(v.obs, 3, true), fr(v.null, 3, true), fr(v.t, 2, true),
    `${fr(v["2021-2023"].obs, 3, true)} / ${fr(v["2021-2023"].null, 3, true)}`, `${fr(v["2024-2026"].obs, 3, true)} / ${fr(v["2024-2026"].null, 3, true)}`]; }),
  [1100, 900, 1000, 1200, 1100, 700, 1819, 1819]));
C.push(P("Le taux de réussite est élevé (60 à 73 %), mais l'objectif est plus proche que le stop : l'espérance reste nulle, comme pour une marche au hasard. En Asie, elle est même négative (le niveau visé tient un peu plus souvent que le hasard). Viser la liquidité la plus proche n'est pas un avantage en soi."));
C.push(H2("10.2 La direction donnée par la chaîne de l'EA"));
C.push(P("Si la chaîne donne une probabilité de prendre le haut supérieure d'au moins 10 points à celle de prendre le bas, on mesure le rendement de la session dans ce sens, et inversement. Rendements en portées moyennes, de l'ouverture à la clôture de la session."));
C.push(table(["Session", "Achats / ventes", "Rendement moyen du signal", "t", "Sans la tendance de l'or", "t", "Rendement moyen de toutes les sessions"],
  TYPES.map((t) => { const v = TR.ea_direction[t]; return [t, `${int(v.n_long)} / ${int(v.n_short)}`, fr(v.mean_ret_signal, 3, true), fr(v.t, 2, true),
    fr(v.mean_ret_signal_detrended, 3, true), fr(v.t_detrended, 2, true), fr(v.mean_ret_all, 3, true)]; }),
  [1100, 1400, 1700, 900, 1700, 900, 1938]));
C.push(P(`Seule l'Asie montre un résultat positif (t = ${fr(TR.ea_direction["Asie"].t, 2, true)}). Il vient surtout de la hausse de l'or : la chaîne pousse à l'achat ${int(TR.ea_direction["Asie"].n_long)} fois contre ${int(TR.ea_direction["Asie"].n_short)} à la vente, et les sessions d'Asie ont monté en moyenne. Sans la tendance, il reste ${fr(TR.ea_direction["Asie"].mean_ret_signal_detrended, 3, true)} portée par session (t = ${fr(TR.ea_direction["Asie"].t_detrended, 2, true)}), non significatif une fois prises en compte les trois sessions testées.`));
C.push(H2("10.3 Le filtre de sessions dans l'EA (backtests)"));
C.push(P("Le filtre MKF_SESSIONS a été testé dans MarkovSessionXAU lors des recherches précédentes (XAUUSDm, modèle OHLC M1) :"));
C.push(table(["Version et période", "Configuration", "Trades", "R moyen par trade", "Commentaire"], [
  ["v1.10, 03/2022-12/2024", "SMC, règles de base", "140", "−0,01", "PF 0,96"],
  ["v1.10, 03/2022-12/2024", "SMC + filtre de sessions", "94", "−0,09", "PF 0,83 : moins bon"],
  ["v1.30, 2021-2024 (apprentissage)", "SMC par défaut", "207", "+0,12", "t = 0,58"],
  ["v1.30, 2021-2024 (apprentissage)", "SMC + filtre de sessions", "152", "+0,16", "t = 0,71"],
  ["v1.30, 2025-2026 (validation)", "SMC par défaut", "79", "+0,18", "t = 0,61"],
  ["v1.30, 2025-2026 (validation)", "SMC + filtre de sessions", "54", "+0,45", "t = 1,13"],
], [2500, 2338, 900, 1600, 2300], { numericFrom: 2 }));
C.push(P("Le filtre a dégradé la v1.10, et amélioré la v1.30 en validation sur 54 trades seulement (t = 1,1), après une période d'apprentissage où il ne faisait pas mieux que l'EA sans filtre. Avec ce que montre l'étude, ce résultat isolé relève très probablement du hasard."));


// 11. Conclusions
C.push(H1("11. Conclusions et recommandations"));
C.push(H2("11.1 Ce qu'il faut retenir"));
C.push(BUL("La chaîne de sessions ne contient pas d'information au-delà de la géométrie : sa mémoire apparente vient de la position des niveaux par rapport à l'ouverture."));
C.push(BUL("La probabilité d'aller chercher un niveau se lit dans sa distance à l'ouverture, rapportée à la portée habituelle de la session : environ 50 % à un tiers de portée, moins de 10 % au-delà d'une portée."));
C.push(BUL("Les niveaux de session ne sont pas des aimants. Ils freinent légèrement le prix (2 à 6 points de moins que le hasard), surtout en Asie. Une fois cassés, ils ne provoquent pas de retournement, et en Asie la cassure se prolonge."));
C.push(BUL("Le « Judas swing » (balayer un côté pour aller chercher l'autre) est moins fréquent que le hasard, dans les trois sessions."));
C.push(BUL("Aucun de ces effets ne donne, seul, une règle de trading rentable."));
C.push(H2("11.2 Pour MarkovSessionXAU et son indicateur"));
C.push(NUM2("**Laisser InpMarkovFilter = MKF_OFF**, le réglage par défaut : le filtre de sessions n'a pas d'avantage démontré."));
C.push(NUM2("**Remplacer la probabilité par états par une probabilité de distance** si l'on veut l'afficher dans le tableau de bord : la part des 500 dernières sessions du même type dont l'excursion depuis l'ouverture, en portées moyennes, a dépassé la distance du niveau. Ce calcul ne demande que les plus hauts, plus bas et ouvertures des sessions passées, déjà lus par l'EA."));
C.push(NUM2("**Utiliser les constats comme contexte, non comme signal** : en Asie, s'attendre à ce que les extrêmes de New York tiennent ; après la prise d'un côté, ne pas compter sur un balayage de l'autre côté dans la même session."));
C.push(NUM2("**Ne pas viser systématiquement la liquidité la plus proche comme TP** pour en tirer un avantage. L'étude des sorties avait déjà montré que l'absence de TP (sortie au stop ou en fin de journée) faisait mieux."));
C.push(H2("11.3 Limites"));
C.push(BUL("Un seul courtier (Exness) et 5 ans et 10 mois de données, dont une période de forte hausse de l'or (2024-2026)."));
C.push(BUL("Sessions à heures fixes en UTC, sans suivre l'heure d'été de Londres et de New York, comme dans l'EA."));
C.push(BUL("Le modèle nul suppose qu'en l'absence d'effet, la trajectoire d'une session est indépendante de l'emplacement des niveaux, à volatilité égale. La volatilité est estimée par la portée moyenne des 20 sessions précédentes."));
C.push(BUL("Les z supposent les sessions indépendantes. La volatilité est en partie persistante d'une session à l'autre, si bien que les z sont un peu surestimés : seuls les |z| supérieurs à 3 sont à considérer comme solides."));


// Annexes
C.push(H1("Annexe A : définitions et formules"));
C.push(BUL("**Portée moyenne** à l'ouverture de la session g : σ(g) = moyenne de (plus haut − plus bas) des 20 sessions complètes précédentes du même type."));
C.push(BUL("**Distances** : dH = (plus haut de g−1 − ouverture de g) / σ(g) et dL = (ouverture de g − plus bas de g−1) / σ(g). Une distance négative signifie que l'ouverture est déjà au-delà du niveau."));
C.push(BUL("**États** : H pris si plus haut(g) > plus haut(g−1) ; L pris si plus bas(g) < plus bas(g−1) ; I, H seul, L seul ou B selon la combinaison."));
C.push(BUL("**Modèle nul** : pour chaque session g et chaque autre session j du même type, excursions U(j) = (plus haut(j) − ouverture(j)) / σ(j) et D(j) = (ouverture(j) − plus bas(j)) / σ(j). P_nul(H) = part des j avec U(j) > dH ; P_nul(B) = part des j avec U(j) > dH et D(j) > dL. Pour l'ordre et le moment, on utilise la minute où la trajectoire de j franchit la distance."));
C.push(BUL("**z** = n × (fréquence observée − moyenne des P_nul) / √(Σ P_nul × (1 − P_nul)), pour n sessions : l'écart observé rapporté à son écart type sous le modèle nul."));
C.push(BUL("**Mouvement brownien** : P(atteindre d avant la fin) = 2 × (1 − Φ(d / σ_T)), où σ_T est l'écart type de la variation ouverture → clôture de la session, en portées moyennes."));
C.push(BUL("**Brier** = moyenne de (p − y)² ; **perte logarithmique** = −moyenne de [y ln p + (1 − y) ln(1 − p)] ; **AUC** = probabilité qu'une session qui prend le niveau reçoive une probabilité plus élevée qu'une session qui ne le prend pas."));
C.push(H1("Annexe B : états par année"));
C.push(table(["Année", "Sessions", "Portée médiane", "dedans", "haut seul", "bas seul", "les deux"],
  Object.entries(R.by_year).map(([y, v]) => [y, int(v.n), fr(v.range_usd, 1) + NB + "$", pc(100 * v.p_I), pc(100 * v.p_H), pc(100 * v.p_L), pc(100 * v.p_B)]),
  [1200, 1300, 1600, 1384, 1384, 1384, 1386]));
C.push(NOTE("Toutes sessions confondues. 2021 commence en janvier ; 2026 s'arrête au 28 octobre."));
C.push(H1("Annexe C : reproductibilité"));
C.push(BUL("Données : build/data/XAUUSDm_M1_20261028.parquet (export M1 du terminal Exness, voir tools/research/fetch_rates.py)."));
C.push(BUL("Calculs : python tools/research/session_chain_study.py --data build/data/XAUUSDm_M1_20261028.parquet --out reports/etude_chaine_sessions (résultats dans resultats.json, figures PNG)."));
C.push(BUL("Ce document : node tools/research/build_session_doc.js reports/etude_chaine_sessions (bibliothèque npm docx)."));
C.push(H1("Annexe D : glossaire"));
C.push(BUL("**Liquidité acheteuse (BSL) / vendeuse (SSL)** : ordres en attente au-dessus d'un plus haut (stops des vendeurs, achats sur cassure) ou sous un plus bas."));
C.push(BUL("**Prise de liquidité (sweep)** : dépassement d'un plus haut ou d'un plus bas qui déclenche ces ordres."));
C.push(BUL("**Judas swing** : faux départ d'une session, qui prend la liquidité d'un côté avant de repartir vers l'autre."));
C.push(BUL("**Chaîne de Markov** : modèle où la probabilité de l'état suivant ne dépend que de l'état présent."));
C.push(BUL("**Modèle nul** : version « sans effet » qui sert de référence ; ici, mêmes distances et mêmes trajectoires typiques, sans rôle particulier des niveaux."));
C.push(BUL("**R** : résultat d'un trade en multiples du risque pris (distance entre l'entrée et le stop)."));

// ---------------------------------------------------------------- document
const doc = new Document({
  creator: "MarkovSessionXAU", title: "Chaîne de Markov sur les états de session : XAUUSD",
  description: "Étude de la probabilité d'aller chercher la liquidité des sessions sur l'or",
  styles: {
    default: { document: { run: { font: "Calibri", size: 21 } } },
    paragraphStyles: [
      { id: "Heading1", name: "Heading 1", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { size: 32, bold: true, color: NAVY }, paragraph: { spacing: { before: 240, after: 160 }, outlineLevel: 0, keepNext: true } },
      { id: "Heading2", name: "Heading 2", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { size: 26, bold: true, color: NAVY }, paragraph: { spacing: { before: 240, after: 120 }, outlineLevel: 1, keepNext: true } },
      { id: "Heading3", name: "Heading 3", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { size: 22, bold: true, color: NAVY }, paragraph: { spacing: { before: 200, after: 100 }, outlineLevel: 2, keepNext: true } },
    ],
  },
  numbering: { config: [
    { reference: "puces", levels: [{ level: 0, format: LevelFormat.BULLET, text: "•", alignment: AlignmentType.LEFT,
      style: { paragraph: { indent: { left: 400, hanging: 260 } } } }] },
    { reference: "numeros", levels: [{ level: 0, format: LevelFormat.DECIMAL, text: "%1.", alignment: AlignmentType.LEFT,
      style: { paragraph: { indent: { left: 400, hanging: 300 } } } }] },
  ] },
  sections: [{
    properties: { titlePage: true, page: { margin: { top: 1134, bottom: 1134, left: 1134, right: 1134 } } },
    footers: {
      first: new Footer({ children: [new Paragraph({ children: [] })] }),
      default: new Footer({ children: [new Paragraph({ alignment: AlignmentType.RIGHT, children: [
        new TextRun({ text: "Chaîne de sessions XAUUSD · ", size: 16, color: "777777" }),
        new TextRun({ children: ["page ", PageNumber.CURRENT, " / ", PageNumber.TOTAL_PAGES], size: 16, color: "777777" })] })] }),
    },
    children: C,
  }],
});
Packer.toBuffer(doc).then((buf) => { fs.writeFileSync(OUT, buf); console.log("Document écrit :", OUT); });
