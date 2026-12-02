"""Génère Rapport_GoldTrendH4Regime.pdf à partir de results/rapport/ (lancer report_analysis.py avant)."""
from __future__ import annotations

import json
from pathlib import Path

from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import cm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (Image, KeepTogether, PageBreak, Paragraph, SimpleDocTemplate, Spacer, Table,
                                TableStyle)

HERE = Path(__file__).parent
R = HERE / "results" / "rapport"
M = json.load(open(R / "metrics.json", encoding="utf-8"))
OUT = HERE / "Rapport_GoldTrendH4Regime.pdf"

F = "C:/Windows/Fonts/"
pdfmetrics.registerFont(TTFont("UI", F + "segoeui.ttf"))
pdfmetrics.registerFont(TTFont("UI-B", F + "segoeuib.ttf"))
pdfmetrics.registerFont(TTFont("UI-I", F + "segoeuii.ttf"))
pdfmetrics.registerFont(TTFont("UI-SB", F + "seguisb.ttf"))
from reportlab.pdfbase.pdfmetrics import registerFontFamily  # noqa: E402

registerFontFamily("UI", normal="UI", bold="UI-B", italic="UI-I", boldItalic="UI-B")

INK, INK2, MUTED = colors.HexColor("#0b0b0b"), colors.HexColor("#52514e"), colors.HexColor("#8a8984")
BLUE, ORANGE, LINE, BAND = colors.HexColor("#2a78d6"), colors.HexColor("#eb6834"), colors.HexColor("#e4e3df"), colors.HexColor("#f5f4f1")
GOOD_BG = colors.HexColor("#eaf2fc")

S = {
    "title": ParagraphStyle("t", fontName="UI-B", fontSize=22, leading=27, textColor=INK, spaceAfter=4),
    "sub": ParagraphStyle("s", fontName="UI", fontSize=11.5, leading=15, textColor=INK2, spaceAfter=14),
    "h1": ParagraphStyle("h1", fontName="UI-B", fontSize=15, leading=19, textColor=INK, spaceBefore=6, spaceAfter=7, keepWithNext=1),
    "h2": ParagraphStyle("h2", fontName="UI-SB", fontSize=11.5, leading=15, textColor=INK, spaceBefore=8, spaceAfter=4, keepWithNext=1),
    "p": ParagraphStyle("p", fontName="UI", fontSize=9.6, leading=13.6, textColor=INK, spaceAfter=5, alignment=TA_LEFT),
    "b": ParagraphStyle("b", fontName="UI", fontSize=9.6, leading=13.4, textColor=INK, leftIndent=12, bulletIndent=2, spaceAfter=2.5),
    "cap": ParagraphStyle("c", fontName="UI-I", fontSize=8.3, leading=11, textColor=INK2, spaceAfter=8),
    "cell": ParagraphStyle("cell", fontName="UI", fontSize=8.6, leading=11, textColor=INK),
    "cellb": ParagraphStyle("cellb", fontName="UI-SB", fontSize=8.6, leading=11, textColor=INK),
    "kpi_v": ParagraphStyle("kv", fontName="UI-B", fontSize=17, leading=20, textColor=INK),
    "kpi_l": ParagraphStyle("kl", fontName="UI", fontSize=8.2, leading=10.5, textColor=INK2),
    "box": ParagraphStyle("box", fontName="UI", fontSize=9.6, leading=13.6, textColor=INK),
}


def pct(v, d=1, sign=False):
    s = f"{v:+.{d}f}" if sign else f"{v:.{d}f}"
    return s.replace(".", ",").replace("-", "−") + " %"


def num(v, d=2):
    return f"{v:.{d}f}".replace(".", ",").replace("-", "−")


def usd(v):
    return f"{v:,.0f}".replace(",", " ") + " $"


def P(t, st="p"):
    return Paragraph(t, S[st])


def bullets(items):
    return [Paragraph(t, S["b"], bulletText="•") for t in items]


def img(name, w=17.0, cap=None):
    from reportlab.lib.utils import ImageReader
    iw, ih = ImageReader(str(R / name)).getSize()
    out = [Image(str(R / name), width=w * cm, height=w * cm * ih / iw)]
    if cap:
        out.append(P(cap, "cap"))
    return out


def table(rows, widths, head=True, hl_rows=(), align_right_from=1, font=8.6):
    data = [[c if isinstance(c, Paragraph) else Paragraph(str(c), S["cellb" if (head and i == 0) else "cell"])
             for c in r] for i, r in enumerate(rows)]
    t = Table(data, colWidths=[w * cm for w in widths], repeatRows=1 if head else 0)
    st = [("VALIGN", (0, 0), (-1, -1), "MIDDLE"), ("TOPPADDING", (0, 0), (-1, -1), 3.2),
          ("BOTTOMPADDING", (0, 0), (-1, -1), 3.2), ("LEFTPADDING", (0, 0), (-1, -1), 4), ("RIGHTPADDING", (0, 0), (-1, -1), 4),
          ("LINEBELOW", (0, 0), (-1, -1), 0.4, LINE)]
    if head:
        st += [("LINEBELOW", (0, 0), (-1, 0), 0.9, INK2), ("BACKGROUND", (0, 0), (-1, 0), BAND)]
    for r in hl_rows:
        st.append(("BACKGROUND", (0, r), (-1, r), GOOD_BG))
    t.setStyle(TableStyle(st))
    for row in data:
        for j, c in enumerate(row):
            if j >= align_right_from:
                c.style = ParagraphStyle("r", parent=c.style, alignment=2)
    return t


def callout(text):
    t = Table([[Paragraph(text, S["box"])]], colWidths=[17 * cm])
    t.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), GOOD_BG), ("LINEBEFORE", (0, 0), (0, -1), 3, BLUE),
                           ("LEFTPADDING", (0, 0), (-1, -1), 10), ("RIGHTPADDING", (0, 0), (-1, -1), 10),
                           ("TOPPADDING", (0, 0), (-1, -1), 7), ("BOTTOMPADDING", (0, 0), (-1, -1), 7)]))
    return t


def kpis(items):
    cells = [[Paragraph(v, S["kpi_v"]), Paragraph(l, S["kpi_l"])] for v, l in items]
    t = Table([[Table([[c[0]], [c[1]]], colWidths=[4.05 * cm]) for c in cells]], colWidths=[4.25 * cm] * len(items))
    t.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), 0, colors.white), ("LINEAFTER", (0, 0), (-2, -1), 0.5, LINE),
                           ("VALIGN", (0, 0), (-1, -1), "TOP"), ("LEFTPADDING", (0, 0), (-1, -1), 6)]))
    return t


def footer(c, doc):
    c.saveState()
    c.setFont("UI", 7.8)
    c.setFillColor(MUTED)
    c.drawString(2 * cm, 1.2 * cm, "GoldTrendH4Regime — rapport de backtest XAUUSD 2003-2026 — outil d'étude, pas un conseil en investissement")
    c.drawRightString(19 * cm, 1.2 * cm, f"{doc.page}")
    c.restoreState()


def build():
    syn, ea, go, cfd = M["synthese"], M["synthese"]["EA"], M["synthese"]["Or"], M["synthese"]["Or CFD"]
    tr, gl, cap, bs, vo = M["trades"], M["glissant"], M["captures"], M["bootstrap"], M["voisins"]
    st = []

    # ------------------------------------------------------------ page 1 : synthèse
    st += [P("GoldTrendH4Regime", "title"),
           P("Rapport de backtest sur l'or (XAUUSD), de juin 2003 à octobre 2026, comparé à la simple détention d'or. "
             "Données Dukascopy H4, risque de 3 % par trade, capital de départ 10 000 $. Rapport du 20 novembre 2026.", "sub")]
    st.append(kpis([(pct(ea["cagr"]), f"rendement annuel moyen de l'EA<br/>or : {pct(go['cagr'])}"),
                    (pct(ea["maxdd"]), f"pire baisse de l'EA<br/>or : {pct(go['maxdd'])}"),
                    (num(ea["calmar"]), f"rendement annuel / pire baisse<br/>or : {num(go['calmar'])}"),
                    (pct(gl["12m"]["or_neg_ea_pos"], 0), "des années glissantes où l'or perd,<br/>l'EA reste positif")]))
    st.append(Spacer(1, 12))
    st.append(P("En bref", "h1"))
    st += bullets([
        f"<b>Même rendement que l'or, deux fois moins de risque.</b> Sur 23 ans, l'EA fait {pct(ea['cagr'])} par an contre "
        f"{pct(go['cagr'])} pour l'or, avec une pire baisse de {pct(ea['maxdd'])} contre {pct(go['maxdd'])}. "
        f"10 000 $ deviennent {usd(10000 * (1 + ea['total'] / 100))} (or : {usd(10000 * (1 + go['total'] / 100))}).",
        f"<b>Il bat nettement l'or détenu en CFD</b> (avec le coût de financement d'un courtier) : {pct(ea['cagr'])} par an contre {pct(cfd['cagr'])}.",
        f"<b>Il amortit les chutes de l'or.</b> Pendant le marché baissier 2011-2015 (or {pct(M['regimes'][2]['or'], 0, True)}), l'EA fait "
        f"{pct(M['regimes'][2]['ea'], 0, True)}. Sur 5 ans glissants, il n'a jamais perdu d'argent ; l'or, oui, {pct(gl['5a']['or_neg'], 0)} du temps.",
        f"<b>Il laisse passer une partie des grandes hausses.</b> Quand l'or gagne plus de 20 % sur un an, l'EA en fait environ "
        f"{pct(gl['12m']['or_up20_ea_med'], 0)} (or : {pct(gl['12m']['or_up20_or_med'], 0)}). Il ne bat l'or que dans "
        f"{pct(gl['12m']['ea_devant'], 0)} des fenêtres de 12 mois.",
        f"<b>Les tests de robustesse sont bons.</b> 24 réglages voisins sur 25 ont un meilleur rapport rendement/risque que l'or, "
        f"l'avantage résiste à des coûts doublés, deux simulations de Monte Carlo le confirment, et il est statistiquement solide (t = {num(tr['t_stat'])} sur {tr['tous']['n']} trades).",
        "<b>Vérifié dans le testeur MetaTrader 5</b> sur 2021-2026 : mêmes trades que le moteur de backtest, résultat proche.",
    ])
    st.append(Spacer(1, 6))
    st.append(callout(
        "<b>À retenir :</b> GoldTrendH4Regime n'est pas fait pour gagner plus que l'or quand l'or flambe. Il est fait pour obtenir "
        "un rendement comparable en subissant des baisses deux fois plus petites, et pour rester positif quand l'or baisse "
        "plusieurs années de suite. À risque égal (même pire baisse que l'or), il rapporterait environ "
        f"{pct(M['cagr_meme_dd'], 0)} par an au lieu de {pct(go['cagr'], 0)}."))

    # ------------------------------------------------------------ 1. l'EA
    st += [PageBreak(), P("1. L'EA et sa logique", "h1"),
           P("GoldTrendH4Regime est un robot de trading MetaTrader 5 (fichier <i>GoldTrendH4Regime.mq5</i>) qui suit les tendances de l'or. "
             "Il ne cherche pas à prédire les sommets ou les creux : il entre quand une tendance démarre, la suit, et sort quand elle s'essouffle. "
             "Il travaille sur des bougies de 4 heures (H4) et n'analyse le marché qu'à la clôture de chaque bougie."),
           P("Les règles", "h2")]
    st += bullets([
        "<b>Achat :</b> quand une bougie H4 clôture au-dessus du plus haut des 55 bougies précédentes (environ 9 jours de marché). "
        "Les achats sont toujours autorisés.",
        "<b>Vente :</b> quand une bougie H4 clôture sous le plus bas des 55 bougies précédentes, <b>mais seulement si la tendance de fond est baissière</b> : "
        "la dernière clôture quotidienne est plus basse que celle d'il y a 252 séances (environ 12 mois). En tendance de fond haussière, "
        "l'EA ne vend jamais.",
        "<b>Stop de protection :</b> placé dès l'entrée à 4 fois l'amplitude moyenne des 20 dernières bougies (ATR). Il s'adapte donc à l'agitation du marché.",
        "<b>Stop suiveur :</b> le stop suit le prix, toujours à 4 ATR du meilleur prix atteint depuis l'entrée, et ne recule jamais. "
        "Il finit par protéger le gain déjà acquis.",
        "<b>Sortie de tendance :</b> une position acheteuse est aussi fermée si une clôture casse le plus bas des 55 bougies (et inversement pour une vente). "
        "Si le régime le permet, l'EA se retourne dans l'autre sens sur la même bougie.",
        "<b>Pas d'objectif de gain :</b> les gains ne sont jamais coupés volontairement. C'est ce qui produit les très gros trades gagnants.",
        "<b>Taille de position :</b> calculée pour perdre 3 % du solde si le stop initial est touché. Une seule position à la fois.",
    ])
    st.append(P("Paramètres par défaut", "h2"))
    st.append(table([["Paramètre", "Valeur", "Rôle"],
                     ["InpTimeframe", "H4", "Unité de temps des signaux"],
                     ["InpChannel", "55", "Bougies du canal (plus haut / plus bas)"],
                     ["InpAtrPeriod / InpAtrMult", "20 / 4,0", "Mesure de l'agitation et distance du stop"],
                     ["InpShortMode", "SHORT_REGIME", "Ventes seulement en régime baissier"],
                     ["InpRegime / InpMomDays", "REG_MOMENTUM / 252", "Régime = clôture D1 contre clôture d'il y a 252 séances"],
                     ["InpRiskPercent", "3,0 %", "Risque par trade (perte au stop initial)"],
                     ["InpMaxRiskMinLot", "5,0 %", "Lot minimum accepté tant que son risque reste sous ce seuil"],
                     ["InpMaxSpreadPts", "600 points", "Pas d'entrée si l'écart achat/vente est trop large"],
                     ["InpAllowRealAccount", "false", "Refuse de démarrer sur un compte réel"]],
                    [5.0, 3.8, 8.2], align_right_from=9))
    st.append(Spacer(1, 4))
    st.append(P("Une variante de mesure du régime est disponible (<i>InpRegime = REG_MA_CROSS</i> : moyenne 50 jours sous moyenne 200 jours). "
                "Elle donne des résultats très proches (section 6.4)."))
    st.append(P("Pourquoi cette logique peut fonctionner sur l'or", "h2"))
    st.append(P("L'or évolue par grandes vagues de plusieurs semaines à plusieurs mois, portées par des facteurs lents (taux réels, dollar, achats des banques "
                "centrales, crises). Une stratégie qui perd peu sur les fausses cassures et garde longtemps les vraies tendances tire parti de ce comportement. "
                f"Le revers : l'EA perd plus souvent qu'il ne gagne ({pct(tr['tous']['win'], 0)} de trades gagnants) et dépend de quelques gros gains."))

    # ------------------------------------------------------------ 2. méthode
    st += [P("2. Comment le test a été fait", "h1")]
    st += bullets([
        "<b>Données :</b> bougies H1 de l'or chez Dukascopy (banque suisse), de mai 2003 à octobre 2026, regroupées en bougies H4 : 37 721 bougies. "
        "Sur 2021-2026, elles diffèrent de celles d'Exness de 0,11 $ en médiane (corrélation des variations : 0,9995).",
        "<b>Exécution simulée :</b> signal lu à la clôture d'une bougie, ordre exécuté à l'ouverture de la suivante. Le stop est vérifié sur le plus haut "
        "et le plus bas de chaque bougie ; en cas de saut de prix (week-end), la sortie se fait au prix d'ouverture, au-delà du stop.",
        "<b>Coûts :</b> écart achat/vente d'au moins 200 points (0,20 $), 20 points de glissement à chaque ordre, frais de financement (swap) de 4,5 % par an "
        "sur les achats, triplés le mercredi ; swap nul sur les ventes, comme chez Exness aujourd'hui.",
        "<b>Taille :</b> 3 % de risque, capital de 10 000 $, positions calculées au plus juste (sans arrondi au lot de 0,01).",
        "<b>Référence :</b> l'or acheté et conservé, sans aucun frais (le plus exigeant), et l'or détenu en CFD avec le même swap de 4,5 % par an "
        "(ce que coûterait sa détention chez un courtier).",
        "<b>Ce qui a été choisi, et quand :</b> le canal (55) et le stop (4 ATR) ont été choisis sur 2021-2023 ; la période 2003-2021 était donc inconnue "
        "pour eux. Le filtre de régime a en revanche été ajouté après avoir constaté les pertes de 2011-2015 sans ventes : sa période de test n'est pas "
        "vierge. La section 6 vérifie qu'il ne s'agit pas d'un réglage chanceux.",
    ])

    # ------------------------------------------------------------ 3. résultats globaux
    st += [Spacer(1, 6), P("3. Résultats sur 23 ans", "h1")]
    rows = [["", "GoldTrendH4Regime", "Or (sans frais)", "Or en CFD"]]
    for lab, k, f in (("Gain total", "total", lambda v: pct(v, 0, True)), ("Rendement annuel moyen", "cagr", pct),
                      ("Volatilité annuelle", "vol", pct), ("Pire baisse", "maxdd", pct),
                      ("Plus longue période sous un ancien sommet", "underwater_days", lambda v: f"{v / 365.25:.1f} ans".replace(".", ",")),
                      ("Sharpe (rendement / volatilité)", "sharpe", num), ("Calmar (rendement / pire baisse)", "calmar", num),
                      ("Mois positifs", "pct_months_pos", lambda v: pct(v, 0)), ("Pire mois", "worst_month", lambda v: pct(v, 1, True)),
                      ("Meilleur mois", "best_month", lambda v: pct(v, 1, True))):
        rows.append([lab, f(ea[k]), f(go[k]), f(cfd[k])])
    st.append(table(rows, [6.6, 3.6, 3.4, 3.4], hl_rows=(2, 4, 5, 7)))
    st.append(P("Lignes surlignées : là où l'EA fait nettement mieux que l'or.", "cap"))
    st.append(P("Les trades", "h2"))
    t_, l_, s_ = tr["tous"], tr["achats"], tr["ventes"]
    rows = [["", "Tous", "Achats", "Ventes"],
            ["Nombre de trades", t_["n"], l_["n"], s_["n"]],
            ["Gain net", usd(t_["pnl"]), usd(l_["pnl"]), usd(s_["pnl"])],
            ["Profit factor (gains / pertes)", num(t_["pf"]), num(l_["pf"]), num(s_["pf"])],
            ["Trades gagnants", pct(t_["win"], 0), pct(l_["win"], 0), pct(s_["win"], 0)],
            ["Gain moyen / perte moyenne (en R)", f"{num(t_['avg_win_r'])} / {num(t_['avg_loss_r'])}",
             f"{num(l_['avg_win_r'])} / {num(l_['avg_loss_r'])}", f"{num(s_['avg_win_r'])} / {num(s_['avg_loss_r'])}"],
            ["Meilleur trade (en R)", num(t_["best_r"], 1), num(l_["best_r"], 1), num(s_["best_r"], 1)],
            ["Durée moyenne", f"{t_['hold_days']:.1f} j".replace(".", ","), f"{l_['hold_days']:.1f} j".replace(".", ","),
             f"{s_['hold_days']:.1f} j".replace(".", ",")]]
    st.append(KeepTogether([table(rows, [6.6, 3.6, 3.4, 3.4]),
                            P(f"1 R = la perte prévue si le stop initial est touché (3 % du solde). Environ {tr['par_an']:.0f} trades par an ; l'EA est en position "
                              f"{pct(tr['exposure'], 0)} du temps. Les ventes, autorisées seulement en régime baissier (29 % du temps), "
                              f"ont apporté {pct(s_['pnl'] / t_['pnl'] * 100, 0)} du gain total. Le swap payé sur les achats a coûté "
                              f"{usd(-tr['swap'])} sur 23 ans.", "cap")]))

    st += img("f1_capital.png", 17, "Figure 1 – En haut, l'évolution de 10 000 $ (échelle logarithmique : une même pente = un même rendement en %). "
              "En bas, la baisse depuis le dernier sommet : l'or (orange) est resté plus de 8 ans sous son sommet de 2011 ; l'EA (bleu) n'a jamais dépassé "
              f"{pct(ea['maxdd'], 0)}.")
    # ------------------------------------------------------------ 4. années
    st += [PageBreak(), P("4. Année par année", "h1")]
    st += img("f2_annees.png", 17, "Figure 2 – Rendement par année civile.")
    a = M["annees"]
    half = (len(a["annee"]) + 1) // 2
    rows = [["Année", "EA", "Or", "Écart", "", "Année", "EA", "Or", "Écart"]]
    for i in range(half):
        r = []
        for j in (i, i + half):
            if j < len(a["annee"]):
                e, g = a["ea"][j], a["or"][j]
                r += [str(a["annee"][j]), pct(e, 1, True), pct(g, 1, True), pct(e - g, 1, True)]
            else:
                r += ["", "", "", ""]
            if j == i:
                r.append("")
        rows.append(r)
    st.append(table(rows, [1.5, 2.0, 2.0, 2.1, 0.4, 1.5, 2.0, 2.0, 2.1], align_right_from=1))
    yrs_pos = sum(1 for v in a["ea"] if v > 0)
    gold_neg = [(y, e) for y, e, g in zip(a["annee"], a["ea"], a["or"]) if g < 0]
    st.append(Spacer(1, 4))
    st += bullets([
        f"L'EA est positif {yrs_pos} années sur {len(a['annee'])} ; sa pire année est {pct(min(a['ea']), 1, True)} (or : {pct(min(a['or']), 1, True)}).",
        f"Les {len(gold_neg)} années où l'or baisse ({', '.join(str(y) for y, _ in gold_neg)}) : l'EA est positif ou à l'équilibre dans "
        f"{sum(1 for _, e in gold_neg if e >= -0.5)} d'entre elles. Le meilleur exemple est 2013 (or −28 %, EA +17,6 %).",
        "Les années de forte hausse de l'or (2007, 2009, 2010, 2024, 2025) sont celles où l'EA prend le plus de retard : il n'est investi qu'une partie du temps.",
    ])

    # ------------------------------------------------------------ 5. glissant
    st += [PageBreak(), P("5. Performance glissante : l'EA face à l'or à tout moment", "h1"),
           P("Plutôt que de juger sur des années civiles, on regarde chaque jour le rendement des 12 derniers mois (puis des 3 et 5 dernières années). "
             "C'est ce qu'aurait vécu un investisseur entré à n'importe quelle date.")]
    st += img("f3_glissant12.png", 17, "Figure 3 – Rendement glissant sur 12 mois. En bas, l'écart : bleu quand l'EA fait mieux que l'or, orange sinon.")
    g12, g3, g5 = gl["12m"], gl["3a"], gl["5a"]
    rows = [["Fenêtre glissante", "12 mois", "3 ans (par an)", "5 ans (par an)"],
            ["Rendement médian : EA / or", f"{pct(g12['ea_med'])} / {pct(g12['or_med'])}", f"{pct(g3['ea_med'])} / {pct(g3['or_med'])}",
             f"{pct(g5['ea_med'])} / {pct(g5['or_med'])}"],
            ["Pire fenêtre : EA / or", f"{pct(g12['ea_min'], 1, True)} / {pct(g12['or_min'], 1, True)}",
             f"{pct(g3['ea_min'], 1, True)} / {pct(g3['or_min'], 1, True)}", f"{pct(g5['ea_min'], 1, True)} / {pct(g5['or_min'], 1, True)}"],
            ["Fenêtres en perte : EA / or", f"{pct(g12['ea_neg'], 0)} / {pct(g12['or_neg'], 0)}", f"{pct(g3['ea_neg'], 0)} / {pct(g3['or_neg'], 0)}",
             f"{pct(g5['ea_neg'], 0)} / {pct(g5['or_neg'], 0)}"],
            ["L'EA rapporte plus que l'or", pct(g12["ea_devant"], 0), pct(g3["ea_devant"], 0), pct(g5["ea_devant"], 0)],
            ["La pire baisse de l'EA est plus petite", "—", pct(g3["dd_moindre"], 0), pct(g5["dd_moindre"], 0)],
            ["L'EA a un meilleur rendement / pire baisse", "—", pct(g3["ratio_devant"], 0), pct(g5["ratio_devant"], 0)]]
    st.append(table(rows, [6.4, 3.6, 3.5, 3.5], hl_rows=(3, 5, 6)))
    st.append(Spacer(1, 4))
    st += bullets([
        f"<b>Plus l'horizon s'allonge, plus l'EA est régulier.</b> Sur 5 ans glissants, il n'a jamais perdu d'argent (pire : {pct(g5['ea_min'], 1, True)} par an), "
        f"alors que l'or a perdu dans {pct(g5['or_neg'], 0)} des cas.",
        f"<b>Quand l'or perd sur 12 mois</b> ({pct(g12['or_neg'], 0)} du temps), l'EA reste positif {pct(g12['or_neg_ea_pos'], 0)} du temps, "
        f"avec un rendement médian de {pct(g12['or_neg_ea_med'], 1, True)} contre {pct(g12['or_neg_or_med'], 1, True)} pour l'or.",
        f"<b>Aujourd'hui</b> (fin octobre 2026), sur les 12 derniers mois : EA {pct(g12['dernier_ea'], 0, True)}, or {pct(g12['dernier_or'], 0, True)}.",
    ])

    # ------------------------------------------------------------ 6. robustesse
    st += [PageBreak(), P("6. Robustesse : l'avantage est-il solide ?", "h1"),
           P("Un bon backtest peut venir de la chance, d'un réglage trop ajusté ou de coûts sous-estimés. Sept tests cherchent à le prendre en défaut, dont deux simulations de Monte Carlo.")]
    st.append(P("6.1 Monte Carlo n° 1 : et si l'ordre des trades avait été différent ?", "h2"))
    st.append(P(f"On rejoue {bs['sims']:,} fois les {bs['n_trades']} trades réels dans un ordre tiré au hasard (avec remise). ".replace(",", " ") +
                "Cela donne l'éventail des historiques qu'on aurait pu vivre avec la même stratégie."))
    st += img("f6_bootstrap.png", 17)
    st += bullets([
        f"Rendement annuel : médiane {pct(bs['cagr_p50'])}, et 90 % des cas entre {pct(bs['cagr_p5'])} et {pct(bs['cagr_p95'])}. "
        f"Le risque de finir en perte sur 23 ans est quasi nul ({pct(bs['p_perte'], 2)}).",
        f"L'EA bat l'or sans frais dans {pct(bs['p_bat_or'], 0)} des cas, et l'or en CFD dans {pct(bs['p_bat_cfd'], 0)} des cas.",
        f"<b>La pire baisse historique ({pct(ea['maxdd'], 0)}) était plutôt favorable</b> : la médiane simulée est {pct(bs['dd_p50'], 0)}, et 1 cas sur 20 "
        f"dépasse {pct(bs['dd_p95'], 0)}. Une baisse supérieure à 30 % arrive dans {pct(bs['p_dd30'], 0)} des cas, mais une baisse aussi forte que celle "
        f"de l'or ({pct(go['maxdd'], 0)}) dans moins de {pct(max(1, bs['p_dd_or']), 0)} des cas.",
    ])
    mc5, mc10 = M["montecarlo"]["5a"], M["montecarlo"]["10a"]
    st += [P("6.2 Monte Carlo n° 2 : quels futurs possibles sur 5 et 10 ans ?", "h2"),
           P(f"On fabrique {bs['sims']:,} futurs de 5 et de 10 ans en recollant au hasard des blocs de 12 mois tirés de l'historique. ".replace(",", " ") +
             "Chaque bloc est pris <b>au même moment pour l'EA et pour l'or</b> : les deux restent liés comme dans la réalité (une année de krach pour l'or "
             "est aussi l'année correspondante pour l'EA). On compare ensuite les deux placements dans chacun de ces futurs.")]
    rows = [["Horizon", "5 ans : EA", "5 ans : or", "10 ans : EA", "10 ans : or"],
            ["Rendement annuel médian", pct(mc5["ea_p50"]), pct(mc5["or_p50"]), pct(mc10["ea_p50"]), pct(mc10["or_p50"])],
            ["Mauvais scénario (1 cas sur 20)", pct(mc5["ea_p5"], 1, True), pct(mc5["or_p5"], 1, True), pct(mc10["ea_p5"], 1, True), pct(mc10["or_p5"], 1, True)],
            ["Bon scénario (1 cas sur 20)", pct(mc5["ea_p95"], 1, True), pct(mc5["or_p95"], 1, True), pct(mc10["ea_p95"], 1, True), pct(mc10["or_p95"], 1, True)],
            ["Probabilité de finir en perte", pct(mc5["ea_perte"]), pct(mc5["or_perte"]), pct(mc10["ea_perte"]), pct(mc10["or_perte"])],
            ["Pire baisse médiane (fin de mois)", pct(mc5["ea_dd_p50"], 0), pct(mc5["or_dd_p50"], 0), pct(mc10["ea_dd_p50"], 0), pct(mc10["or_dd_p50"], 0)],
            ["Probabilité d'une baisse > 30 %", pct(mc5["ea_dd30"]), pct(mc5["or_dd30"]), pct(mc10["ea_dd30"]), pct(mc10["or_dd30"])]]
    st.append(table(rows, [5.4, 2.9, 2.9, 2.9, 2.9], hl_rows=(2, 4, 6)))
    st.append(Spacer(1, 4))
    st += bullets([
        f"<b>L'EA rapporte plus que l'or dans {pct(mc5['p_bat_or'], 0)} des futurs à 5 ans et {pct(mc10['p_bat_or'], 0)} à 10 ans</b> : "
        "en rendement pur, l'or reste le favori.",
        f"<b>Mais l'EA a un meilleur rendement par unité de baisse dans {pct(mc5['ratio_meilleur'], 0)} des cas à 5 ans et "
        f"{pct(mc10['ratio_meilleur'], 0)} à 10 ans</b>, et son mauvais scénario est meilleur que celui de l'or.",
        f"Sur 10 ans, une baisse de plus de 30 % touche l'or dans {pct(mc10['or_dd30'], 0)} des futurs, l'EA dans moins de 1 %.",
        "Limite : cette simulation travaille sur des rendements mensuels, qui masquent les baisses à l'intérieur d'un mois. Pour les pires baisses de l'EA, "
        "le Monte Carlo n° 1 (trade par trade) est plus réaliste.",
    ])
    st += [KeepTogether(img("f9_montecarlo.png", 17, "Figure 7 – Évolution de 10 000 $ dans les futurs simulés sur 10 ans : ligne = médiane, bande foncée = 50 % des cas, "
              "bande claire = 90 % des cas. La bande bleue (EA) est nettement plus étroite que la bande orange (or) : l'issue est plus prévisible."))]
    st += [P("6.3 Les réglages voisins fonctionnent-ils aussi ?", "h2")]
    vt = Table([[img("f7_voisins.png", 9.2)[0],
                 [P(f"On fait varier le canal (de 20 à 110 bougies) et le stop (de 2,5 à 6 ATR) : 25 combinaisons sur les 23 ans."),
                  *bullets([f"Toutes sont rentables : rendement de {pct(vo['cagr_min'])} à {pct(vo['cagr_max'])} par an.",
                            f"{vo['sharpe_sup_or']} sur 25 ont un meilleur Sharpe que l'or ({num(go['sharpe'])}).",
                            f"{vo['dd_inf_or']} sur 25 ont une pire baisse plus faible que l'or.",
                            "Le réglage retenu (55, 4 ATR) est au milieu du lot, pas sur un pic isolé : le résultat ne dépend pas d'un réglage précis."])]]],
               colWidths=[9.5 * cm, 7.5 * cm])
    vt.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"), ("LEFTPADDING", (0, 0), (-1, -1), 0)]))
    st.append(vt)
    st += [P("6.4 Et avec une autre mesure du régime ?", "h2"),
           P("Le filtre qui autorise les ventes peut se mesurer de plusieurs façons classiques. Aucune n'a été optimisée.")]
    names = {"mm100": "Prix sous sa moyenne 100 jours", "mm150": "Prix sous sa moyenne 150 jours", "mm200": "Prix sous sa moyenne 200 jours",
             "mm250": "Prix sous sa moyenne 250 jours", "x50_200": "Moyenne 50 j sous moyenne 200 j", "mom6": "Prix plus bas qu'il y a 6 mois",
             "mom9": "Prix plus bas qu'il y a 9 mois", "mom12": "Prix plus bas qu'il y a 12 mois (retenu)"}
    rows = [["Ventes autorisées si…", "Rendement / an", "Pire baisse", "Sharpe"]]
    hl = ()
    for i, d in enumerate(M["definitions"], 1):
        rows.append([names[d["regime"]], pct(d["cagr"]), pct(d["maxdd"]), num(d["sharpe"])])
        if d["regime"] == "mom12":
            hl = (i,)
    rows.append(["Or (référence)", pct(go["cagr"]), pct(go["maxdd"]), num(go["sharpe"])])
    st.append(table(rows, [7.6, 3.2, 3.1, 3.1], hl_rows=hl))
    st.append(P("Les 8 définitions donnent une pire baisse 2 fois plus faible que l'or et un Sharpe proche ou meilleur. La version retenue est la meilleure "
                "des 8 : il faut donc s'attendre, en usage réel, à un résultat un peu en dessous (plutôt 8 à 10 % par an, baisse de 22 à 28 %).", "cap"))

    rows = [["Hypothèse de coût", "Rendement / an", "Pire baisse", "Sharpe"]]
    for c in M["couts"]:
        rows.append([c["test"], pct(c["cagr"]), pct(c["maxdd"]), num(c["sharpe"])])
    st.append(KeepTogether([P("6.5 Et si les coûts étaient plus élevés ?", "h2"), table(rows, [7.6, 3.2, 3.1, 3.1], hl_rows=(1,)),
                            P("Le coût le plus influent est le swap des achats. Même dans le pire scénario cumulé (écart 5 fois plus large, swap acheteur de 8 % par an "
                              "et swap vendeur payé), l'EA reste rentable et garde une pire baisse bien plus faible que l'or. Il passe alors sous l'or en rendement.",
                              "cap")]))
    st += [P("6.6 L'avantage est-il stable dans le temps ?", "h2")]
    rows = [["Période", "Trades", "Profit factor", "R moyen", "EA / an", "Or / an"]]
    for s in M["stabilite"]:
        rows.append([s["periode"], s["trades"], num(s["pf"]), num(s["r_moy"]), pct(s["ea_an"]), pct(s["or_an"])])
    st.append(KeepTogether([table(rows, [3.6, 2.2, 2.8, 2.4, 3.0, 3.0]),
                            P("L'EA est rentable sur chacune des quatre périodes de 6 ans. La période 2021-2026 est nettement au-dessus de la moyenne "
                              "et ne doit pas servir de référence pour l'avenir.", "cap")]))
    st += [P("6.7 Une stratégie qui dépend de ses gros gains", "h2")]
    vt = Table([[img("f8_trades.png", 9.6)[0],
                 [P(f"La plupart des trades perdent un peu (en moyenne {num(t_['avg_loss_r'])} R) ; quelques-uns gagnent beaucoup (jusqu'à {num(t_['best_r'], 1)} R)."),
                  P(f"<b>Les 10 % meilleurs trades rapportent {pct(tr['top10pct_share'], 0)} du gain net</b> : sans eux, la stratégie perdrait. "
                    "C'est normal pour un suivi de tendance, mais cela impose une règle stricte : ne jamais couper un trade gagnant à la main ni sauter des signaux, "
                    "car on ne sait pas lequel sera le gros gain.")]]],
               colWidths=[9.8 * cm, 7.2 * cm])
    vt.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"), ("LEFTPADDING", (0, 0), (-1, -1), 0)]))
    st.append(vt)
    st.append(Spacer(1, 6))
    st.append(callout("<b>Bilan de robustesse :</b> l'avantage ne vient ni d'un réglage chanceux, ni d'une seule période, ni de coûts trop optimistes. "
                      "Les points faibles sont connus : une pire baisse probablement plus proche de 24 % que de 19 %, une forte sensibilité au swap, "
                      "et une dépendance à une poignée de gros trades."))

    # ------------------------------------------------------------ 7. face à l'or
    st += [PageBreak(), P("7. Comment l'EA se comporte face à l'or", "h1"), P("7.1 Dans les grandes chutes de l'or", "h2")]
    rows = [["Chute de l'or", "Durée", "Or", "EA sur la même période"]]
    for c in M["crises"]:
        rows.append([f"{c['sommet']} → {c['creux']}", f"{c['jours']} j", pct(c["or"], 1, True), pct(c["ea"], 1, True)])
    st.append(table(rows, [5.4, 2.6, 4.0, 5.0]))
    st.append(P("Les 6 plus fortes baisses de l'or depuis 2003, du sommet au creux. Dans toutes, l'EA est resté entre −2 % et +2 %.", "cap"))
    st += [P("7.2 Par grande phase de marché", "h2")]
    rows = [["Phase", "EA", "Or", "Pire baisse EA", "Pire baisse or"]]
    for r in M["regimes"]:
        rows.append([r["periode"], pct(r["ea"], 0, True), pct(r["or"], 0, True), pct(r["ea_dd"], 0), pct(r["or_dd"], 0)])
    st.append(table(rows, [6.6, 2.4, 2.4, 2.8, 2.8], hl_rows=(3, 4, 6)))
    st.append(P("L'EA fait mieux que l'or dans les phases baissières, sans direction ou de rechute (surlignées) ; il fait moins bien dans les envolées.", "cap"))
    st += [P("7.3 Mois par mois", "h2")]
    vt = Table([[img("f4_captures.png", 8.0)[0],
                 [P(f"Sur {cap['n_up']} mois de hausse de l'or (en moyenne {pct(cap['or_mois_hausse'], 1, True)}), l'EA fait en moyenne "
                    f"{pct(cap['ea_mois_or_hausse'], 1, True)} : il capte <b>{pct(cap['up_capture'], 0)}</b> des hausses."),
                  P(f"Sur {cap['n_dn']} mois de baisse de l'or (en moyenne {pct(cap['or_mois_baisse'], 1, True)}), l'EA fait en moyenne "
                    f"{pct(cap['ea_mois_or_baisse'], 1, True)} : il ne subit que <b>{pct(cap['down_capture'], 0)}</b> des baisses, et gagne dans "
                    f"{pct(cap['ea_pos_quand_or_baisse'], 0)} de ces mois."),
                  P(f"Sensibilité à l'or (bêta) : {num(cap['beta'])} ; corrélation mensuelle : {num(cap['correlation'])}. L'EA n'est pas une copie de l'or : "
                    "c'est un placement différent, qui peut se combiner avec une détention d'or.")]]],
               colWidths=[8.4 * cm, 8.6 * cm])
    vt.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"), ("LEFTPADDING", (0, 0), (-1, -1), 0)]))
    st.append(vt)

    # ------------------------------------------------------------ 8. dosage du risque
    st += [PageBreak(), P("8. Le bon dosage du risque", "h1")]
    vt = Table([[img("f5_risque.png", 9.8)[0],
                 [P("Le risque par trade change l'échelle des résultats, pas la qualité de la stratégie : le Sharpe reste autour de 0,63 quel que soit le réglage."),
                  *bullets([f"<b>À 3 % (réglage actuel)</b>, l'EA égale presque le rendement de l'or ({pct(ea['cagr'])} contre {pct(go['cagr'])}) "
                            f"avec une pire baisse de {pct(ea['maxdd'], 0)}.",
                            f"<b>Pour égaler exactement l'or</b>, il faudrait environ {num(M['risque_meme_cagr'], 1)} % de risque, pour une pire baisse "
                            f"d'environ {pct(M['dd_meme_cagr'], 0)}.",
                            f"<b>À pire baisse égale à celle de l'or</b> ({pct(go['maxdd'], 0)}), il faudrait environ {num(M['risque_meme_dd'], 1)} % de risque, "
                            f"pour environ {pct(M['cagr_meme_dd'], 0)} par an : plus du double de l'or."])]]],
               colWidths=[10.1 * cm, 6.9 * cm])
    vt.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"), ("LEFTPADDING", (0, 0), (-1, -1), 0)]))
    st.append(vt)
    rows = [["Risque par trade", "Rendement / an", "Pire baisse (historique)"]]
    for r in M["risque"]:
        rows.append([f"{r['risque']} %", pct(r["cagr"]), pct(r["maxdd"])])
    st.append(table(rows, [5.0, 5.0, 7.0], hl_rows=(3,)))
    st.append(P("Les pires baisses de ce tableau sont celles de l'historique réel ; d'après la section 6.1, il faut compter environ un quart de plus "
                "dans un scénario ordinaire, et le double dans un scénario défavorable. Au-delà de 4 %, le risque de baisse de plus de 40 % devient sérieux.", "cap"))
    st.append(P("La contrainte du petit compte", "h2"))
    st.append(P("Sur un compte de 3 000 $, le plus petit lot possible (0,01) impose souvent un risque supérieur à 3 % quand l'or est agité "
                "(en novembre 2026 : 4,4 % par trade). L'EA accepte ce lot minimum jusqu'à 5 % de risque (<i>InpMaxRiskMinLot</i>). "
                "C'est un choix assumé : chaque perte coûte alors plus cher que prévu. Avec 10 000 $ ou plus, ce problème disparaît."))

    # ------------------------------------------------------------ 9. MT5
    st += [PageBreak(), P("9. Vérification dans MetaTrader 5", "h1"),
           P("L'EA a été rejoué dans le testeur de stratégie MetaTrader 5, sur l'historique réel d'Exness (qualité 98 %, modèle « 1 minute OHLC », "
             "lots réels arrondis à 0,01, swaps réels du courtier), du 1er octobre 2021 au 17 novembre 2026. Exness ne fournit pas d'historique intraday "
             "plus ancien : les années 2003-2021 ne peuvent être vérifiées que par le moteur de backtest.")]
    rows = [["Compte, risque 3 %", "Moteur", "Trades (ventes)", "Profit factor", "Résultat", "Pire baisse"],
            ["3 000 $", "MetaTrader 5", "90 (14)", "2,24", "+3 069 $ (+102,3 %)", "11,0 %"],
            ["", "Moteur de backtest", "90 (14)", "2,31", "+107,9 %", "10,3 %"],
            ["10 000 $", "MetaTrader 5", "91 (14)", "2,10", "+10 933 $ (+109,3 %)", "10,2 %"],
            ["", "Moteur de backtest", "91 (14)", "2,31", "+131,9 %", "11,4 %"],
            ["Or sur la même période", "", "", "", "+119,5 %", "29,9 %"]]
    st.append(KeepTogether([table(rows, [3.6, 3.2, 2.5, 2.3, 3.4, 2.0], align_right_from=2), P("Les deux moteurs prennent exactement les mêmes trades. MetaTrader 5 donne un résultat un peu plus faible (exécution réelle, swaps du courtier), "
                "ce qui confirme que le moteur de backtest n'est pas trop optimiste sur cette période.", "cap")]))

    # ------------------------------------------------------------ 10. limites et conclusion
    st += [Spacer(1, 6), P("10. Limites et risques", "h1")]
    st += bullets([
        "<b>Biais de conception sur le régime.</b> L'idée de vendre seulement en tendance baissière est venue après avoir vu les pertes de 2011-2015. "
        "Le fait que 8 définitions différentes fonctionnent rassure, mais ce n'est pas un test parfaitement indépendant.",
        "<b>Un seul grand marché baissier.</b> 2011-2015 est le seul épisode long de baisse de l'or dans les données. Un marché baissier d'une autre nature "
        "(chute brutale suivie de rebonds violents, comme en 2008) est moins favorable : les ventes y ont coûté de l'argent.",
        "<b>Frais de financement inconnus avant 2021.</b> Le swap a été fixé à 4,5 % par an sur les achats et à zéro sur les ventes. Les conditions réelles "
        "ont pu être différentes ; c'est l'hypothèse qui pèse le plus sur le résultat (section 6.5).",
        "<b>Pire baisse probablement sous-estimée.</b> L'historique donne 19 %, mais les simulations suggèrent environ 24 % en scénario courant et jusqu'à 37 % "
        "en scénario défavorable.",
        "<b>Longues périodes sans nouveau sommet.</b> L'EA est resté jusqu'à 2,4 ans sous un ancien sommet de capital. Il faut accepter de longues phases "
        "sans progrès apparent.",
        "<b>Dépendance aux gros trades.</b> Rater ou couper un seul grand trade gagnant peut effacer une année de résultats.",
        "<b>Exécution réelle.</b> Les écarts de prix s'élargissent lors des annonces et des week-ends ; un stop peut être exécuté nettement au-delà de son niveau.",
        "<b>Les performances passées ne garantissent pas les performances futures.</b> Ce rapport décrit un outil d'étude, pas un conseil en investissement.",
    ])
    st += [P("11. Conclusion", "h1"),
           P("Sur 23 ans d'or, GoldTrendH4Regime obtient un rendement presque égal à celui de la simple détention d'or (10,0 % contre 10,6 % par an) en "
             "subissant des baisses deux fois plus petites, et il bat nettement l'or détenu à crédit chez un courtier. Son principal atout n'est pas de gagner "
             "plus, mais de gagner plus régulièrement : jamais de perte sur 5 ans glissants, et des résultats positifs pendant les grandes chutes de l'or. "
             "Son principal défaut est de laisser passer une partie des grandes hausses."),
           P("Les tests de robustesse (deux simulations de Monte Carlo, réglages voisins, mesures du régime, coûts, sous-périodes, vérification MetaTrader 5) "
             "vont tous dans le même sens. L'avantage paraît réel, mais il est moins spectaculaire que sur 2021-2026 : il est raisonnable d'attendre "
             "8 à 10 % par an, avec des baisses de 20 à 30 %, au risque de 3 % par trade."),
           P("Recommandations", "h2")]
    st += bullets([
        "Garder le risque à 3 % par trade, ou moins tant que le compte est petit (le lot minimum pousse déjà le risque réel vers 4,4 %).",
        "Ne pas intervenir à la main sur les positions : la stratégie vit de ses rares gros gains.",
        "Juger l'EA sur plusieurs années, pas sur quelques mois, et le comparer à l'or sur la même période.",
        "Surveiller le swap réel facturé par le courtier : c'est le coût qui pèse le plus sur la performance.",
        "Poursuivre le test en démo (en cours depuis le 19 novembre 2026) avant tout passage sur un compte réel.",
    ])
    st.append(Spacer(1, 10))
    st.append(P("Fichiers : GoldTrendH4Regime.mq5 (EA) ; report_analysis.py et build_report.py (calculs et rapport) ; fetch_dukascopy.py (données) ; "
                "results/rapport/ (figures, chiffres et liste des 421 trades).", "cap"))

    doc = SimpleDocTemplate(str(OUT), pagesize=A4, leftMargin=2 * cm, rightMargin=2 * cm, topMargin=1.7 * cm, bottomMargin=1.8 * cm,
                            title="GoldTrendH4Regime — rapport de backtest", author="Claude", subject="Backtest XAUUSD 2003-2026")
    doc.build(st, onFirstPage=footer, onLaterPages=footer)
    print("PDF :", OUT)


if __name__ == "__main__":
    build()
