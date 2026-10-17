# Analyste Claude de MarkovSessionXAU

Claude fait la veille, surveille le compte et tient le journal. L'EA garde seul l'exécution : il lit chaque jour
un fichier de directives qui ne peut que le rendre plus prudent.

```
 06:30  lancer_analyste.ps1 -Moment matin            EA MarkovSessionXAU (InpUseDirectives = true)
        agenda éco + état du compte                  relit les directives à chaque bougie M15
        -> Common\Files\MarkovSessionXAU_directives.txt ->  entrées, risque, annonces, fenêtres
        -> rapports\AAAA-MM-JJ_matin.md                    stops, sorties, limites de DD : inchangés
 21:15  lancer_analyste.ps1 -Moment soir     <-  MQL5\Files\MarkovSessionXAU_<symbole>_trades.csv
        -> rapports\AAAA-MM-JJ_soir.md, rapports\journal.md
```

## Directives comprises par l'EA (v1.40)

| Clé | Effet | Borne imposée par l'EA |
|---|---|---|
| `date` | jour de validité (AAAA.MM.JJ, heure serveur) | un fichier d'un autre jour est ignoré |
| `trading` | `0` = aucune nouvelle entrée | - |
| `risk_factor` | multiplie le risque par trade | ramené dans [0 ; 1] |
| `news_minutes` | fenêtre autour de 8h30 New York | retenue seulement si plus large que `InpAvoidUSDataMinutes` |
| `max_trades` | plafond de trades du jour | retenu seulement s'il est plus bas que `InpMaxTradesPerDay` |
| `no_entry` | fenêtres sans entrée `HH:MM-HH:MM,...` | s'ajoutent à `InpNewsExclusionWindows` |

Fichier absent, périmé ou illisible : l'EA applique ses réglages normaux. Si la sortie de l'analyste est invalide,
`lancer_analyste.ps1` écrit un fichier neutre daté du jour.

## Mise en route

1. Dans MT5, sur le graphique de l'EA : `InpUseDirectives = true`.
2. Installer Claude Code sur la machine qui fait tourner MT5 (PC ou VPS), puis s'y connecter une fois.
3. Tester à la main : `pwsh -File analyste\lancer_analyste.ps1 -Moment matin`, puis lire le rapport et le
   fichier de directives, et vérifier dans l'onglet Experts de MT5 la ligne « Analyste : directives du … ».
4. Planifier : `pwsh -File analyste\installer_taches.ps1 -Matin 06:30 -Soir 21:15` (heures locales de la
   machine).

## Garde-fous

- Claude ne reçoit ni shell ni serveur MCP (`--strict-mcp-config`) : il n'a aucun moyen de passer un ordre.
- Il ne peut lire et écrire que dans le dossier `analyste`, `MQL5\Files` et `Common\Files`.
- Dépense plafonnée à 0,50 $ par lancement (`-MaxBudgetUsd`) en facturation à l'API.
- Les règles de décision sont écrites dans `consignes_matin.md` : l'analyste n'en invente pas d'autres.

## Coût

Environ 44 lancements par mois (2 par jour ouvré). Avec un abonnement Claude, ils sont pris sur le quota de
l'abonnement. À l'API (Sonnet 5.5, avec recherche web), comptez environ 0,05 à 0,20 $ par lancement, soit 2 à
9 $ par mois.
