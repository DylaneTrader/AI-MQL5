# SRZones : zones de supports et résistances multi-unités de temps

Indicateur MetaTrader 5 qui trace les zones de supports et résistances d'après les sommets et
creux du prix sur jusqu'à quatre unités de temps. Depuis la v1.10, il ajoute un profil de
volume, le classement des journées par volume et une lecture en quatre niveaux, avec des
setups. Il ne passe aucun ordre : il est donc utilisable sur un compte de prop firm qui
interdit les EA (FundedNext).

![Zones sur l'or](reports/apercu.png)

*Zones de l'or le 29 octobre 2026, avec les réglages par défaut. L'image est tracée en Python
par le même calcul que l'indicateur ; sur MT5, les zones se prolongent à droite avec leurs
étiquettes et le tableau de bord s'affiche en haut à gauche.*

## Ce qu'il affiche

- **Zones** : rectangles derrière les bougies, rouges au-dessus du prix (résistances R1, R2…),
  verts en dessous (supports S1, S2…), dorés quand le prix est dedans. Plus la zone est forte,
  plus la couleur est franche. L'étiquette donne la force (F0-100), les unités de temps où la
  zone apparaît et `flip` si la zone a servi de support et de résistance. Le survol de la
  souris détaille tout (bornes, pivots, passages du prix).
- **Niveaux** : plus haut et plus bas de la veille (PDH, PDL) et de la semaine passée (PWH,
  PWL), chiffres ronds autour du prix (pas automatique : 50 $ sur l'or, 50 pips sur EURUSD).
- **Tableau de bord** : les zones de part et d'autre du prix avec leur distance (en prix et en
  ATR) et leur force, le rapport gain / risque d'une entrée immédiate (stop derrière la zone
  la plus proche, objectif à la zone opposée), les niveaux de la veille et de la semaine, la
  dernière alerte.
- **Alertes** (fenêtre, son, mobile, e-mail), sur les zones affichées de force 60 ou plus :
  - approche (à moins de 0,25 ATR, ou entrée dans la zone), une fois par visite : il faut que
    le prix s'éloigne à plus de 0,75 ATR pour qu'elle se réarme ;
  - rejet : la barre fermée touche la zone et clôture du côté d'où le prix est arrivé ;
  - cassure : la barre fermée clôture de l'autre côté de la zone.

  La même alerte n'est pas répétée sur une zone avant 60 minutes. Dans le testeur, sur l'or en
  M15 (septembre-octobre 2026), cela fait une vingtaine d'alertes par jour (de 3 à 43). Le
  preset `SRZones_Prop_Alertes` (force 70+, deux zones de chaque côté) en donne moins.

## Volume et lecture (v1.10)

La v1.10 suit une méthode en quatre niveaux (contexte, localisation, participation,
déclenchement). Chaque outil a une seule fonction.

| Niveau | Outil dans SRZones | Question |
|---|---|---|
| 1. Contexte | Structure H4 et H1 (deux derniers sommets et creux : haussier, baissier ou range), prix par rapport à la zone de valeur | Dans quel marché suis-je ? |
| 2. Localisation | Zones S/R + profil de volume composite des 5 dernières journées : **POC** (prix le plus échangé), **VAH / VAL** (bornes des 70 % du volume), **HVN** (nœuds d'acceptation), **LVN** (creux d'activité). Profil de la veille en pointillés | Où se trouve une décision ? |
| 3. Participation | Volume par journée : volume rapporté à la médiane des 20 journées précédentes et corps de la bougie en ATR journalier. Expansion + / - (volume x1,2 et plus, corps 0,6 ATR et plus), **effort sans résultat** (volume x1,2 et plus, corps sous 0,35 ATR), faible activité (volume sous x0,8). Volume du jour à cette heure comparé aux jours précédents | Le marché s'engage-t-il ? |
| 4. Déclenchement | Setup en cours, avec stop, objectif et R/R | Que faire, et où ai-je tort ? |

Les trois setups :

- **Setup 1, rejet** : le prix arrive sur une zone affichée (à moins de 0,25 ATR). Le bloc
  dit s'il y a un nœud de volume dans la zone. Il reste à voir le rejet sur M5 : l'indicateur
  ne le confirme pas à la place du trader. Stop derrière la zone, objectif à la zone opposée.
- **Setup 2, acceptation au-delà** : les 4 dernières clôtures sont au-delà d'une zone que le
  prix avait de l'autre côté dans les 20 barres précédentes. Entrée au retest, stop de l'autre
  côté de la zone.
- **Setup 3, retour dans la valeur** : le prix est sorti de la zone de valeur (VAH ou VAL),
  puis vient d'y revenir. Objectif au POC, stop au-delà de l'excursion.

Sur le graphique : l'histogramme du profil à droite (POC en orange, zone de valeur plus
foncée), les lignes POC, VAH, VAL (5 j, puis J-1 en pointillés), les marques HVN et LVN, et le
type de chaque journée au-dessus de son plus haut (`Effort x1.6`, `Exp. + x1.4`…). Les nœuds
de volume compris dans une zone s'ajoutent à son étiquette (`S1  F72  H4·D1  | POC HVN`).
Dans le tableau de bord, le bloc **Lecture** reprend les quatre niveaux (exemple) :

```
--- Lecture ---
Contexte    H4 haussier · H1 range · dans la valeur
Lieu        dans la zone F72 POC HVN · sur un HVN
Volume      veille Effort x1.6 | jour x0.9 à cette heure
Setup       1 : test support F72 + POC HVN, attendre le rejet M5
Exécution   achat stop 4017.80 obj. 4064.70 R/R 2.1
```

**Le volume est du tick volume.** Sur l'or et le forex au comptant, le volume de MT5 est le
nombre de variations de cotation chez le courtier, pas un volume centralisé. Le profil décrit
l'activité du flux Exness ou FundedNext, pas celle de tout le marché. Le volume réel des
futures COMEX (GC) n'est pas disponible chez ces deux courtiers.

## Comment les zones sont construites

1. **Pivots** : un sommet (creux) est une barre plus haute (basse) que les 3 barres de chaque
   côté, avec un mouvement d'au moins 0,8 ATR autour. Ils sont cherchés sur 400 barres du
   graphique et de H1, H4, D1. Un même extrême vu sur plusieurs unités (le sommet H1 est aussi
   un sommet M15) ne compte qu'une fois, sur l'unité la plus haute.
2. **Poids d'un pivot** : unité de temps (M15 0,5 ; H1 1 ; H4 2 ; D1 4) x fraîcheur (demi-vie
   de 150 barres de son unité) x amplitude du mouvement.
3. **Regroupement** : les pivots à moins de 0,35 ATR H1 les uns des autres forment une zone,
   la plus dense d'abord. Les zones qui se chevauchent fusionnent ; largeur minimale 0,15 ATR.
4. **Force** : somme des poids, bonus de 25 % par unité de temps supplémentaire et de 10 % pour
   un chiffre rond, ramenée sur 100 (100 = la zone la plus forte à 12 ATR du prix). Elle dit
   combien le marché a réagi à ce prix par le passé, pas la probabilité qu'il y réagisse encore
   (voir l'étude plus bas).
5. Une zone au-dessus du prix est une résistance, en dessous un support : une résistance
   cassée devient d'elle-même un support.

Le calcul est refait à chaque nouvelle barre, sur les barres fermées seulement.

## Ce que valent les zones : étude de tenue (2022-2026)

`tools/sr_study.py` refait exactement le calcul de l'indicateur en Python (réglages par défaut,
graphique M15), toutes les heures, sur les barres fermées, puis regarde ce qui se passe quand
le prix arrive sur une zone affichée. Données M1 d'Exness, de fin novembre 2022 à octobre
2026 : environ 34 000 à 37 000 événements par marché.

Chaque zone a un **témoin** : une zone de même largeur, du même côté du prix, décalée de 1 à
3 ATR, là où l'indicateur n'affiche rien. Si les zones apportent quelque chose, le prix doit y
rebondir plus souvent que sur les témoins. La géométrie étant la même, l'écart mesure l'apport
des zones et lui seul.

![Tenue des zones](reports/fig_tenue.png)

| | Or | EURUSD | GBPUSD |
|---|---|---|---|
| **Contact** : rebond de 1 ATR avant une cassure de 1 ATR (zones / témoins) | 59,4 % / 59,6 % | 61,0 % / 60,6 % | 61,1 % / 60,7 % |
| Écart (intervalle à 95 %) | -0,3 pt (-1,7 ; +1,1) | +0,4 pt (-0,9 ; +1,7) | +0,4 pt (-1,0 ; +1,7) |
| **Alerte de rejet** jouée seule : R moyen après spread (zones / témoins) | -0,03 / -0,02 | -0,08 / -0,07 | -0,06 / -0,10 |
| **Alerte de cassure** jouée seule : R moyen après spread (zones / témoins) | -0,03 / -0,04 | -0,08 / -0,11 | -0,09 / -0,12 |

Trades simulés : entrée à la clôture M15, objectif 1 ATR H1, stop 0,25 ATR derrière la zone.
L'étude prend les rejets et cassures en une barre (la clôture précédente est hors de la zone) ;
les alertes de l'indicateur couvrent aussi les sorties après quelques clôtures dans la zone.

**Le Python est bien l'indicateur.** Dans le testeur de FundedNext (or M15, septembre-octobre
2026), le banc d'essai `tools/SRZonesProbe.mq5` a relevé R1 et S1 toutes les heures : sur les
941 heures, les bornes et les forces sont identiques à celles du calcul Python sur les mêmes
barres. Il en va de même pour le POC, la VAH et la VAL du profil de volume (v1.10). Le calcul
de l'indicateur prend environ 4 ms par barre, profil de volume compris.

**Lecture honnête :**

- Le prix rebondit sur une zone environ 6 fois sur 10, mais **il fait la même chose sur un
  niveau quelconque** de même largeur. Ce taux vient de la géométrie (le bord opposé est plus
  loin que l'objectif de rebond), pas de la zone. Sur 2022-2026, les zones ne font pas
  mesurablement mieux que les témoins, ni sur l'or ni sur les deux paires.
- **La force ne prédit pas le rebond** (zones F70-100 au même niveau que F15-40), pas plus que
  le nombre d'unités de temps, le rang (R1 contre R2-R4) ou le taux de rejet des passages
  passés. Ce dernier a donc été retiré du calcul de la force et des étiquettes.
- Les alertes de rejet et de cassure, prises seules comme signal, perdent un peu après le
  spread, comme les mêmes signaux sur les témoins.
- Une première version, qui comptait deux fois un même sommet vu en M15 et en H1, donnait
  +1 à +1,5 point de rebond sur le forex. L'écart a disparu avec la version corrigée : un effet
  de cette taille dépend des détails de calcul, il ne faut pas compter dessus.

### Le volume change-t-il quelque chose ? (v1.10)

L'étude refait le profil composite (5 journées, tick volume M1) et le classement des journées
toutes les heures, exactement comme l'indicateur. Elle teste les idées de la méthode qu'on peut
mesurer, sur les trois marchés réunis (environ 45 000 contacts de zones réelles) :

| Question | Résultat | Intervalle à 95 % |
|---|---|---|
| Une zone qui contient un nœud de volume (POC, VAH, VAL, HVN) rebondit-elle plus ? | +1,5 pt (61,6 % contre 60,0 %) | +0,6 ; +2,4 |
| … à largeur de zone égale ? | **+0,3 pt** | -0,6 ; +1,2 |
| Le nœud de volume seul (témoin avec nœud contre témoin sans nœud) ? | -0,4 pt | -2,2 ; +1,3 |
| La veille était un « effort sans résultat » : la zone tient-elle mieux ? | +0,3 / +1,5 / +1,2 pt selon le marché | tous compris entre -5 et +8 pt |

| Setup joué comme règle (R moyen après spread) | Or | EURUSD | GBPUSD |
|---|---|---|---|
| Setup 2, entrée au retest (R/R médian 1,9) | -0,15 | -0,15 | -0,17 |
| Setup 2, entrée immédiate (R/R médian 0,4) | -0,06 | -0,08 | -0,09 |
| Setup 3, retour dans la valeur vers le POC (R/R médian 2) | -0,03 | -0,15 | -0,04 |

Tous les R moyens du setup 2 sont significativement négatifs. Le setup 3 compte environ
600 cas par marché, et ses intervalles vont d'environ -0,2 à +0,15.

**Lecture honnête :**

- Les zones avec un nœud de volume rebondissent un peu plus, mais **seulement parce qu'elles
  sont plus larges** (0,61 ATR contre 0,51). Une zone large rebondit plus souvent par simple
  géométrie. À largeur égale, l'apport du volume est nul. La confluence « support + POC / HVN »
  n'est donc pas une deuxième information indépendante, du moins avec le tick volume.
- Le classement des journées (effort sans résultat, expansion) ne change pas la tenue des
  zones le lendemain.
- Le setup 2 joué au retest perd plus qu'en entrée immédiate : le prix revient surtout sur la
  zone quand l'acceptation échoue, donc l'ordre limite se remplit au mauvais moment. Le setup 3
  n'a pas d'avantage mesurable.
- Ces outils restent utiles pour **décrire** le marché (où il a échangé, s'il s'engage) et
  pour imposer une routine de lecture et un journal, ce que recommande la méthode. Ils ne
  fournissent pas, à eux seuls, de signal gagnant. Les setups sont affichés pour classer les
  situations et tenir ce journal, pas comme des ordres.

Test regroupé : `python -X utf8 tools/sr_volume_test.py --events <evenements.parquet de chaque marché> --out reports/test_volume.json`.

**À quoi sert l'indicateur alors ?** C'est une carte : où le marché a réagi, où sont les
plus hauts et plus bas de la veille et de la semaine, à quelle distance en ATR, et ce que vaut
le rapport gain / risque d'une entrée maintenant. C'est utile pour placer un stop derrière une
structure, choisir un objectif réaliste ou éviter d'acheter juste sous une résistance. Ce
n'est pas un signal d'entrée en soi : il faut une autre raison d'entrer (le modèle de
MarkovSessionXAU par exemple).

Pour refaire l'étude : `python -X utf8 tools/sr_study.py --data <dossier des parquet M1> --out <sortie>`,
puis `tools/sr_figures.py` pour les figures. Résultats détaillés (par côté, force, rang,
unité de temps, année) : `reports/resultats.json`.

## Installation

Les fichiers compilés sont déjà en place dans les deux terminaux :
`MQL5\Indicators\SRZones\SRZones.ex5` (Exness et FundedNext), presets dans `MQL5\Presets`.

1. Dans MT5 : Navigateur > Indicateurs > clic droit > Actualiser, puis glisser
   **SRZones > SRZones** sur le graphique.
2. Onglet *Paramètres* > *Charger* pour choisir un preset (voir plus bas), puis OK.
3. Pour voir les étiquettes à droite : bouton *Décaler la fin du graphique* (ou F8 >
   Commun > Décalage du graphique).

Pour recompiler après une modification : ouvrir `SRZones.mq5` dans MetaEditor et F7, ou
copier le dossier dans `MQL5\Indicators\SRZones\` de chaque terminal.

## Presets

| Preset | Graphique | Pivots | ATR | Pour |
|---|---|---|---|---|
| `SRZones_Intraday_M15` | M15 (ou M5) | graphique, H1, H4, D1 | H1 | Réglages par défaut, or et paires majeures |
| `SRZones_Scalping_M5` | M5 | M5, M15, H1, H4 | M15 | Zones plus serrées pour le scalping |
| `SRZones_Swing_H1` | H1 ou H4 | graphique, H4, D1, W1 | H4 | Swing sur plusieurs jours |
| `SRZones_Prop_Alertes` | M15 | comme Intraday | H1 | 2 zones de chaque côté, force 40+, alertes mobiles sur force 70+ |

Les presets se régénèrent avec `python -X utf8 tools/make_presets.py --install`.

## Lecture par un EA (iCustom)

```mql5
int h = iCustom(_Symbol, _Period, "SRZones\\SRZones");
// buffers : 0 R1 bas, 1 R1 haut, 2 S1 haut, 3 S1 bas, 4 force R1, 5 force S1,
//           6 POC, 7 VAH, 8 VAL (profil composite)
```

Les buffers sont remplis barre après barre pendant que l'indicateur tourne (en direct ou dans
le testeur) : ils ne contiennent rien sur l'historique déjà chargé au moment où on l'attache.
Il n'y a donc pas de biais de regard vers le futur dans un backtest.

## Fichiers

| Fichier | Rôle |
|---|---|
| `SRZones.mq5` | L'indicateur |
| `Presets/*.set` | Presets |
| `tools/sr_study.py` | Étude de la tenue des zones, du volume et des setups (copie conforme de l'algorithme en Python) |
| `tools/sr_volume_test.py` | Test regroupé de l'apport des nœuds de volume, à largeur de zone égale |
| `tools/SRZonesProbe.mq5` | Banc d'essai du testeur : journalise R1, S1, POC, VAH, VAL chaque heure |
| `tools/make_presets.py` | Génère les presets |
