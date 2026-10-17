#!/usr/bin/env python3
"""
Rapport PDF de l'évaluation (à lancer après analysis.py) : out/Evaluation_strategie_inertie_CAC40.pdf
"""

import json
from pathlib import Path

import numpy as np
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_JUSTIFY
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import cm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (Image, KeepTogether, PageBreak, Paragraph, SimpleDocTemplate, Spacer, Table,
                                TableStyle)

OUT = Path(__file__).parent / "out"
PDF = OUT / "Evaluation_strategie_inertie_CAC40.pdf"
NAVY = colors.HexColor("#1f4e79")
LIGHT = colors.HexColor("#eaf1f8")

pdfmetrics.registerFont(TTFont("Arial", "C:/Windows/Fonts/arial.ttf"))
pdfmetrics.registerFont(TTFont("Arial-Bold", "C:/Windows/Fonts/arialbd.ttf"))
pdfmetrics.registerFont(TTFont("Arial-Italic", "C:/Windows/Fonts/ariali.ttf"))
pdfmetrics.registerFontFamily("Arial", normal="Arial", bold="Arial-Bold", italic="Arial-Italic")

ss = getSampleStyleSheet()
BODY = ParagraphStyle("body", parent=ss["Normal"], fontName="Arial", fontSize=10, leading=14, alignment=TA_JUSTIFY,
                      spaceAfter=6)
SMALL = ParagraphStyle("small", parent=BODY, fontSize=8, leading=10, textColor=colors.HexColor("#555555"))
H1 = ParagraphStyle("h1", parent=BODY, fontName="Arial-Bold", fontSize=15, leading=19, textColor=NAVY,
                    spaceBefore=10, spaceAfter=8, alignment=0)
H2 = ParagraphStyle("h2", parent=H1, fontSize=12, leading=15, spaceBefore=8, spaceAfter=5)
BULLET = ParagraphStyle("bullet", parent=BODY, leftIndent=14, bulletIndent=4, spaceAfter=3)
CELL = ParagraphStyle("cell", parent=BODY, fontSize=8.5, leading=10.5, alignment=0, spaceAfter=0)
CELLB = ParagraphStyle("cellb", parent=CELL, fontName="Arial-Bold", textColor=colors.white)
TITLE = ParagraphStyle("title", parent=H1, fontSize=24, leading=30, alignment=TA_CENTER)
SUB = ParagraphStyle("sub", parent=BODY, fontSize=13, leading=18, alignment=TA_CENTER)


def pct(x, d=1, sign=True):
    if x is None or (isinstance(x, float) and np.isnan(x)):
        return "-"
    s = f"{100 * x:+.{d}f}" if sign else f"{100 * x:.{d}f}"
    return s.replace(".", ",").replace("-", "−") + " %"


def num(x, d=2):
    x = 0.0 if abs(x) < 0.5 * 10 ** -d else x
    return f"{x:.{d}f}".replace(".", ",").replace("-", "−")


def p(text, style=BODY):
    return Paragraph(text, style)


def bullets(items):
    return [Paragraph(t, BULLET, bulletText="•") for t in items]


def table(rows, widths, header=True, zebra=True):
    data = [[Paragraph(str(c), CELLB if (header and i == 0) else CELL) for c in r] for i, r in enumerate(rows)]
    t = Table(data, colWidths=widths, repeatRows=1 if header else 0)
    style = [("GRID", (0, 0), (-1, -1), 0.3, colors.HexColor("#b0b7c3")),
             ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
             ("TOPPADDING", (0, 0), (-1, -1), 3), ("BOTTOMPADDING", (0, 0), (-1, -1), 3)]
    if header:
        style.append(("BACKGROUND", (0, 0), (-1, 0), NAVY))
    if zebra:
        for i in range(1 if header else 0, len(rows)):
            if i % 2 == 0:
                style.append(("BACKGROUND", (0, i), (-1, i), LIGHT))
    t.setStyle(TableStyle(style))
    return t


def figure(name, width_cm, caption):
    img = Image(str(OUT / name))
    ratio = img.imageHeight / img.imageWidth
    img.drawWidth, img.drawHeight = width_cm * cm, width_cm * cm * ratio
    return KeepTogether([img, p(caption, SMALL), Spacer(1, 6)])


def footer(canvas, doc):
    canvas.saveState()
    canvas.setFont("Arial", 7.5)
    canvas.setFillColor(colors.HexColor("#777777"))
    canvas.drawString(2 * cm, 1.2 * cm, "Évaluation de la stratégie « inertie des actions » sur le CAC 40 · octobre 2026")
    canvas.drawRightString(A4[0] - 2 * cm, 1.2 * cm, f"page {doc.page}")
    canvas.restoreState()


def main():
    R = json.loads((OUT / "results.json").read_text(encoding="utf-8"))
    A, E = R["actuel"], R["élargi"]
    per = A["periods"]
    hm = A["heatmap"]
    wf = A["walk_forward"]
    oos = np.array([w["oos"] for w in wf])
    ins = np.array([w["is"] for w in wf])
    wf_years = 18 + 289 / 365
    wf_geo = np.prod(1 + oos) ** (1 / wf_years) - 1
    wf_t = oos.mean() / (oos.std(ddof=1) / np.sqrt(len(oos)))
    wf_corr = float(np.corrcoef(ins, oos)[0, 1])

    def m(period, label, cost):
        return per[f"{period} | {label} | {cost}"]

    T, F = "texte (29, 14)", "figure (14, 29)"
    story = []

    # Page de titre
    story += [Spacer(1, 5 * cm), p("Évaluation de la stratégie<br/>« inertie des actions » sur le CAC 40", TITLE),
              Spacer(1, 0.6 * cm),
              p("Reproduction sur 2005-2015 et test hors échantillon sur 2017-2026", SUB), Spacer(1, 0.4 * cm),
              p("Document évalué : <i>Une stratégie financière</i>, A. Messager, 20 janvier 2017", SUB),
              Spacer(1, 4 * cm), p("17 octobre 2026", SUB), Spacer(1, 2 * cm),
              p("Ce rapport est une étude quantitative sur données historiques. Il ne constitue pas un conseil en "
                "investissement. Les performances passées, simulées ou non, ne préjugent pas des performances futures.",
                SMALL), PageBreak()]

    # 1. Synthèse
    story += [p("1. Synthèse", H1)]
    story += [p("Le document décrit une stratégie de momentum en coupe transversale sur les valeurs du CAC 40 : acheter "
                "le titre qui a le plus progressé sur les <i>tp</i> derniers jours, vendre à découvert le panier "
                "équipondéré de tous les titres pour le même montant, et renouveler la position tous les <i>tf</i> "
                "jours. Il retient (<i>tp</i>, <i>tf</i>) = (29, 14) et annonce une croissance d'environ 15 % par an "
                "sur 2005-2015.")]
    story += [p("<b>Conclusion : la stratégie ne présente pas d'avantage exploitable.</b>")]
    story += bullets([
        f"<b>Le résultat annoncé n'est pas reproduit.</b> Avec les paramètres du texte (29, 14), la stratégie fait "
        f"{pct(m('2005-2015', T, 'brut')['cagr'])} par an sur 2005-2015 avant frais, et "
        f"{pct(m('2005-2015', T, 'réaliste')['cagr'])} après frais, loin des +15 % annoncés.",
        f"<b>Le texte et la figure 3 du document se contredisent.</b> La zone favorable de la figure correspond à "
        f"(<i>tp</i>, <i>tf</i>) ≈ (14, 29), soit l'inverse du texte. Ce réglage fait "
        f"{pct(m('2005-2015', F, 'brut')['cagr'])} par an sur 2005-2015 avant frais "
        f"({pct(E['periods']['2005-2015 | ' + F + ' | brut']['cagr'])} sur l'univers élargi). C'est mieux, mais "
        "toujours en dessous des 15 %.",
        f"<b>Hors échantillon (2017-2026), les deux réglages perdent :</b> "
        f"{pct(m('2017-2026', T, 'réaliste')['cagr'])} et {pct(m('2017-2026', F, 'réaliste')['cagr'])} par an "
        f"après frais. Sur la même période, l'indice CAC 40 fait {pct(per['2017-2026 | CAC 40']['cagr'])} par an "
        "(hors dividendes).",
        f"<b>Les bons réglages d'une décennie ne prédisent pas la suivante.</b> Sur 3 600 couples (<i>tp</i>, <i>tf</i>), "
        f"le rang de corrélation entre 2005-2015 et 2017-2026 est de {num(hm['spearman_is_oos'])}. Les 5 % meilleurs "
        f"de 2005-2015 font {pct(hm['top5pct_is_mean_oos'])} par an ensuite, contre {pct(hm['oos_mean_all'])} pour "
        "l'ensemble des réglages.",
        f"<b>Le titre choisi ne fait pas mieux qu'un titre tiré au hasard</b> (p = {num(A['placebo']['2005-2015']['p_value'])} "
        f"sur 2005-2015 et {num(A['placebo']['2017-2026']['p_value'])} sur 2017-2026).",
        f"<b>Le risque est élevé pour une stratégie dite neutre :</b> volatilité d'environ "
        f"{pct(m('2005-2015', T, 'brut')['vol'], 0, False)} par an et perte maximale de "
        f"{pct(m('2005-2015', T, 'brut')['maxdd'], 0)}. La jambe acheteuse ne contient qu'un seul titre.",
    ])
    rows = [["Réglage", "Période", "Rendement annuel brut", "Après frais", "Volatilité", "Perte max", "Années positives"]]
    for period in ["2005-2015", "2017-2026"]:
        for lab in [T, F]:
            b, r = m(period, lab, "brut"), m(period, lab, "réaliste")
            rows.append([lab, period, pct(b["cagr"]), pct(r["cagr"]), pct(b["vol"], 1, False), pct(b["maxdd"]),
                         pct(b["pos_years"], 0, False)])
        c = per[f"{period} | CAC 40"]
        rows.append(["Indice CAC 40 (prix)", period, pct(c["cagr"]), "-", pct(c["vol"], 1, False), pct(c["maxdd"]),
                     pct(c["pos_years"], 0, False)])
    story += [Spacer(1, 4), table(rows, [3.3 * cm, 1.9 * cm, 2.4 * cm, 2 * cm, 2 * cm, 2 * cm, 2.2 * cm]),
              p("Univers : les 40 membres actuels du CAC 40. Rendements de prix, sans dividendes, comme l'indice "
                "CAC 40. Frais : voir la section 3.", SMALL), PageBreak()]

    # 2. Stratégie
    story += [p("2. La stratégie évaluée", H1)]
    story += [p("Règles telles que décrites dans le document :")]
    story += bullets([
        "À chaque date de décision <i>t</i>, on classe les valeurs selon leur performance entre <i>t − tp</i> et <i>t</i>.",
        "Portefeuille P1 : achat des <i>n</i> meilleures valeurs à poids égaux (le document retient <i>n</i> = 1).",
        "Portefeuille P0 : vente à découvert, pour le même montant, du panier équipondéré des <i>N</i> valeurs.",
        "Les deux positions sont gardées <i>tf</i> jours, puis renouvelées selon le nouveau classement.",
        "La phase Φ (le jour de départ du cycle) n'ayant pas de sens économique, le document moyenne les résultats "
        "sur toutes les phases. Nous faisons de même : <i>tf</i> sous-portefeuilles décalés d'un jour reçoivent "
        "chacun 1/<i>tf</i> du capital.",
    ])
    story += [p("Le gain d'une période est le rendement du titre acheté moins celui du panier : la stratégie parie sur "
                "l'écart de performance, pas sur la direction du marché. Le document conclut sur (29, 14) dans le "
                "texte (« les 29 jours précédents… arrêter 14 jours après »), mais sa figure 3, où <i>tp</i> est en "
                "ordonnée et <i>tf</i> en abscisse, place la zone la plus favorable vers <i>tp</i> ≈ 15 et "
                "<i>tf</i> ≈ 29. Nous évaluons donc les deux lectures.")]

    # 3. Données et méthode
    story += [p("3. Données et méthode", H1)]
    story += bullets([
        f"<b>Cours :</b> clôtures quotidiennes Yahoo Finance de {A['first'][:4]} à {A['last']}, ajustées des "
        "divisions d'actions. Indice : CAC 40 (^FCHI), indice de prix.",
        "<b>Dividendes exclus.</b> Les cours ajustés des dividendes de Yahoo sont faux avant 2008 (prix négatifs sur "
        "Crédit Agricole, sauts de +130 % sur Accor). Une stratégie qui achète le titre le plus performant "
        "sélectionnerait précisément ces erreurs. Comme la stratégie est acheteuse d'un titre et vendeuse du "
        "panier, les dividendes se compensent en grande partie (écart typique : ±2 points par an).",
        "<b>Nettoyage :</b> Stellantis n'est retenu qu'après la fusion PSA-FCA (19/01/2021), Atos jusqu'au "
        "31/10/2024 (restructuration avec un saut de cours artificiel de +8 500 %) et Vivendi jusqu'au "
        "06/12/2024 (scission en quatre sociétés). Unibail-Rodamco-Westfield n'a d'historique qu'à partir de 2023.",
        f"<b>Univers « actuel » ({A['n_stocks']} titres)</b> : composition du CAC 40 de décembre 2025. Il souffre "
        "d'un biais du survivant : les sociétés sorties de l'indice, souvent après de mauvaises performances, en "
        "sont absentes.",
        f"<b>Univers « élargi » ({E['n_stocks']} titres)</b> : les 40 actuels plus dix anciens membres encore cotés "
        "(Alstom, Atos, Vivendi, Sodexo, Worldline, Teleperformance, Valeo, Edenred, Technip Energies, Arkema). Il "
        "sert à mesurer ce biais. La composition historique exacte, jour par jour, n'est pas disponible "
        "gratuitement.",
        "<b>Frais « réalistes » :</b> 0,10 % par sens sur la jambe acheteuse à chaque changement de titre, 0,10 % "
        "par sens sur le volume rééquilibré du panier vendeur, et 0,50 % par an d'emprunt de titres sur la jambe "
        "vendeuse. Les montants brut et après frais sont donnés partout.",
        "<b>Périodes :</b> 2005-2015 pour reproduire le document, puis 2017-2026 comme vrai test hors échantillon, "
        "puisque le document date de janvier 2017. Les jours sont des jours de bourse.",
        "<b>Contrôle :</b> le moteur vectorisé a été vérifié contre une implémentation naïve, boucle par boucle, "
        "avec un résultat identique (capital final 0,8903 sur une phase de 2005-2015).",
    ])
    story += [PageBreak()]

    # 4. Paramètres
    story += [p("4. Le choix de (tp, tf) : une carte qui change d'une décennie à l'autre", H1)]
    story += [figure("heatmaps.png", 16.5, "Figure 1 : rendement annuel brut pour chaque couple (tp, tf) de 1 à 60 "
                     "jours de bourse, n = 1, univers actuel. Bleu : gain, rouge : perte.")]
    b05, b17 = hm["best"]["2005-2015"], hm["best"]["2017-2026"]
    story += [p(f"Sur 2005-2015, on retrouve une zone favorable autour de <i>tp</i> ≈ 12-25 et <i>tf</i> ≈ 18-40, "
                f"cohérente avec la figure 3 du document. Le meilleur couple, ({b05['tp']}, {b05['tf']}), fait "
                f"{pct(b05['cagr'])} par an. Seuls {pct(hm['share_positive']['2005-2015'], 0, False)} des couples "
                f"sont gagnants, et la médiane est de {pct(hm['median']['2005-2015'])}.")]
    story += [p(f"Sur 2017-2026, cette zone devient perdante. Le meilleur couple, ({b17['tp']}, {b17['tf']}), se "
                f"trouve ailleurs ({pct(b17['cagr'])} par an). La part de couples gagnants "
                f"({pct(hm['share_positive']['2017-2026'], 0, False)}) et la médiane "
                f"({pct(hm['median']['2017-2026'])}) sont proches de 2005-2015 : la carte ressemble à du bruit dont "
                "les extrêmes se déplacent.")]
    story += [figure("stabilite.png", 9.2, f"Figure 2 : chaque point est un couple (tp, tf) : rendement en 2005-2015 en "
                     f"abscisse, en 2017-2026 en ordonnée. Corrélation de rang : {num(hm['spearman_is_oos'])}. En rouge, "
                     "les 5 % meilleurs de la première période.")]
    story += [p(f"Choisir les paramètres sur 2005-2015, comme le fait le document, aurait mené à une perte : les 5 % "
                f"meilleurs réglages, qui faisaient {pct(hm['top5pct_is_mean_is'])} par an, font "
                f"{pct(hm['top5pct_is_mean_oos'])} par an sur 2017-2026. Le document identifie lui-même ce risque pour "
                "la phase Φ (section 2.2) : moyenner sur Φ ne l'élimine pas pour (<i>tp</i>, <i>tf</i>).")]
    story += [PageBreak()]

    # 5. Performance
    story += [p("5. Performance des deux lectures du document", H1)]
    story += [figure("courbes.png", 16.5, "Figure 3 : valeur de 1 € investi depuis 2005 (échelle logarithmique). "
                     "Traits pleins : avant frais ; pointillés : après frais.")]
    rows = [["Réglage", "Rendement annuel 2005-2026", "Volatilité", "Perte max", "Rapport rendement/perte"]]
    for k in [f"{T} brut", f"{T} réaliste", f"{F} brut", f"{F} réaliste", "CAC 40", "Panier équipondéré"]:
        v = A["full"][k]
        rows.append([k.replace("CAC 40", "Indice CAC 40 (prix)"), pct(v["cagr"]), pct(v["vol"], 1, False),
                     pct(v["maxdd"]), num(v["calmar"]) if v["calmar"] == v["calmar"] else "-"])
    story += [table(rows, [5 * cm, 3.4 * cm, 2.4 * cm, 2.4 * cm, 3.2 * cm])]
    story += [p("Le panier équipondéré des 40 valeurs actuelles progresse plus que l'indice, en partie par le biais "
                "du survivant : il ne contient que des sociétés encore présentes en 2026. Ce biais touche les deux "
                "jambes de la stratégie ; la section 6.4 mesure son effet en ajoutant d'anciens membres.", SMALL)]

    # 6. Robustesse
    story += [PageBreak()]
    story += [KeepTogether([p("6. Tests de robustesse", H1), p("6.1 Taille du portefeuille acheteur", H2),
                            figure("taille_n.png", 11.5, "Figure 4 : rendement annuel brut selon le nombre n de titres "
                                   "achetés, (tp, tf) = (29, 14). Calcul par périodes complètes, comme pour les "
                                   "figures 1, 5 et 6 : l'écart avec la valorisation quotidienne des tableaux est de "
                                   "quelques dixièmes de point.")])]
    story += [p("Le document trouve un maximum net pour <i>n</i> = 1. Ici, aucune taille n'est gagnante sur l'une ou "
                "l'autre période : la supériorité de <i>n</i> = 1 n'est pas reproduite.")]
    pl05, pl17 = A["placebo"]["2005-2015"], A["placebo"]["2017-2026"]
    story += [KeepTogether([p("6.2 Test placebo : le meilleur titre contre un titre au hasard", H2), figure("placebo.png", 15.5, "Figure 5 : distribution du rendement annuel de 2 000 stratégies "
                     "identiques, sauf que le titre acheté est tiré au hasard. Trait rouge : la stratégie.")])]
    story += [p(f"Si l'inertie existait, acheter le meilleur titre battrait nettement un titre au hasard. La "
                f"stratégie fait {pct(pl05['actual'])} par an contre une médiane de {pct(pl05['median'])} pour le "
                f"hasard en 2005-2015 (p = {num(pl05['p_value'])}), et {pct(pl17['actual'])} contre "
                f"{pct(pl17['median'])} en 2017-2026 (p = {num(pl17['p_value'])}). Elle fait même moins bien que la "
                "médiane du hasard sur les deux périodes.")]
    story += [KeepTogether([p("6.3 Sélection glissante des paramètres", H2), figure("walk_forward.png", 15.5, "Figure 6 : chaque année, le meilleur couple (tp, tf) des trois années "
                     "précédentes (grille de 5 en 5 jours) est appliqué l'année suivante.")])]
    story += [p(f"C'est la façon la plus honnête d'utiliser la méthode du document. Sur 2008-2026, elle rapporte "
                f"{pct(wf_geo)} par an avant frais, avec une volatilité annuelle d'environ "
                f"{pct(oos.std(ddof=1), 0, False)} et un t de Student de {num(wf_t)} (non significatif). Les années "
                f"gagnantes sont {int((oos > 0).sum())} sur {len(oos)}. La corrélation entre la performance passée du "
                f"réglage choisi et sa performance l'année suivante est de {num(wf_corr)} : bien performer sur trois "
                "ans ne dit rien de l'année d'après.")]
    story += [p("6.4 Biais du survivant (univers élargi)", H2)]
    rows = [["Réglage", "Période", "Univers actuel, brut", "Univers élargi, brut", "Univers élargi, après frais"]]
    for period in ["2005-2015", "2017-2026"]:
        for lab in [T, F]:
            rows.append([lab, period, pct(m(period, lab, "brut")["cagr"]),
                         pct(E["periods"][f"{period} | {lab} | brut"]["cagr"]),
                         pct(E["periods"][f"{period} | {lab} | réaliste"]["cagr"])])
    story += [table(rows, [3.5 * cm, 2.2 * cm, 3.6 * cm, 3.6 * cm, 3.9 * cm])]
    story += [p("Ajouter d'anciens membres améliore la lecture (14, 29) sur 2005-2015, ce qui va dans le sens du "
                "document, dont l'univers était la composition de l'époque. Mais sur 2017-2026, les pertes "
                "s'aggravent : Atos, Worldline et Teleperformance, souvent achetés après un rebond, expliquent l'essentiel "
                "des pertes des titres ajoutés. Dans l'univers actuel, Eurofins et ArcelorMittal sont les plus "
                "coûteux. Le biais du survivant n'explique donc pas l'échec hors échantillon.")]

    # 7. Annual table
    story += [PageBreak(), p("7. Rendements par année (univers actuel, avant frais)", H1)]
    yt, yf, yc = (A["full"][k]["yearly"] for k in [f"{T} brut", f"{F} brut", "CAC 40"])
    rows = [["Année", "Lecture texte (29, 14)", "Lecture figure (14, 29)", "Indice CAC 40 (prix)"]]
    for y in sorted(yt):
        rows.append([y + (" (au 16/10)" if y == "2026" else ""), pct(yt[y]), pct(yf.get(y)), pct(yc.get(y))])
    story += [table(rows, [3.2 * cm, 4 * cm, 4 * cm, 4 * cm])]
    story += [p("Les résultats annuels varient de −30 % à +65 %, avec de longues séries négatives (2006-2009, "
                "2019-2024). La stratégie va parfois à contre-courant de l'indice (2010-2011 : +30 % et +65 % quand le CAC 40 "
                "perd), parce que la jambe vendeuse gagne quand le marché chute. Ce n'est pas pour autant une couverture fiable : elle perd "
                "aussi lors des baisses de 2020 et 2022.", SMALL)]

    # 8. Conclusion
    story += [p("8. Conclusion et pistes", H1)]
    story += [p("Sur données publiques, la stratégie telle que décrite ne reproduit pas les 15 % par an annoncés pour "
                "2005-2015. La lecture la plus favorable du document (14, 29) dégage un gain modeste sur cette seule "
                "période, puis perd après sa publication. Le choix des paramètres sur l'historique relève du "
                "sur-ajustement : la conclusion que le document tire pour la phase Φ (« un phénomène lié à la chance "
                "et donc non reproductible ») s'applique aussi à (<i>tp</i>, <i>tf</i>). Avec un seul titre en jambe "
                "acheteuse, le risque spécifique domine, avec une perte maximale de 50 à 75 %.")]
    story += [p("Si l'on veut exploiter le momentum sur les actions européennes, la littérature académique "
                "(Jegadeesh et Titman, 1993 ; Asness, Moskowitz et Pedersen, 2013) le mesure sur des horizons de 3 "
                "à 12 mois, avec des portefeuilles diversifiés (déciles, des dizaines de titres) et sur des univers "
                "plus larges que 40 valeurs. Un test sérieux demanderait :")]
    story += bullets([
        "la composition historique de l'indice, jour par jour, pour supprimer le biais du survivant ;",
        "des rendements dividendes compris, de source fiable ;",
        "un univers plus large (STOXX Europe 600, SBF 120) et des horizons de 3 à 12 mois ;",
        "un découpage fixé à l'avance entre apprentissage et validation, avec un test placebo comme ici ;",
        "les frais réels du support choisi : actions et prêt-emprunt, CFD avec financement overnight, ou contrat à "
        "terme sur indice pour la jambe vendeuse.",
    ])
    story += [p("Annexe : limites de l'étude", H2)]
    story += bullets([
        "Données gratuites (Yahoo Finance) : quelques erreurs résiduelles ne sont pas exclues malgré le nettoyage.",
        "Composition de l'indice approchée (actuelle ou élargie), et non historique.",
        "Exécution au cours de clôture du jour de décision, sans glissement ; frais forfaitaires.",
        "La vente à découvert d'un panier équipondéré de 40 titres est coûteuse à mettre en œuvre. Un contrat à "
        "terme sur le CAC 40 (pondéré par les capitalisations) en est une approximation, pas un équivalent.",
        "Scripts reproductibles : fetch_data.py (données), momentum.py (moteur), analysis.py (résultats), "
        "build_report.py (ce rapport).",
    ])

    doc = SimpleDocTemplate(str(PDF), pagesize=A4, leftMargin=2 * cm, rightMargin=2 * cm, topMargin=1.8 * cm,
                            bottomMargin=1.8 * cm, title="Évaluation de la stratégie « inertie des actions » sur le CAC 40",
                            author="", subject="Backtest CAC 40 2005-2026")
    doc.build(story, onFirstPage=lambda c, d: None, onLaterPages=footer)
    print(PDF)


if __name__ == "__main__":
    main()
