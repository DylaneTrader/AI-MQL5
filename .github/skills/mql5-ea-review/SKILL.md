---
name: mql5-ea-review
description: "Use when: reviewing, auditing, or validating MQL5 Expert Advisor code before deployment. Covers trading safety audit (SL/TP, daily limits, session filters, spread control), MQL5 conventions compliance, resource leak detection (handles, files), compilation readiness check, and performance review. Produces a structured report with severity levels."
argument-hint: "Fichier EA à auditer (ex: ClaudeSignalEA/ClaudeSignalEA.mq5) ou 'all' pour tout le workspace"
---

# Revue & Audit de Sécurité — Expert Advisors MQL5

Workflow structuré pour auditer un Expert Advisor MQL5 avant déploiement en live. Produit un rapport avec les problèmes classés par sévérité.

## Quand utiliser

- Avant de déployer un EA sur un compte réel
- Après un refactoring majeur ou l'ajout d'une fonctionnalité
- Pour valider qu'un EA respecte les conventions du projet
- Pour identifier les fuites de ressources et problèmes de performance
- Pour vérifier la robustesse de la gestion des risques

## Procédure

### Étape 1 — Inventaire

Lire le fichier EA cible et lister :
- Tous les paramètres `input` avec leurs valeurs par défaut
- Toutes les variables globales `g_*`
- Toutes les fonctions événement (OnInit, OnTick, OnTimer, OnDeinit, OnChartEvent)
- Tous les handles d'indicateurs créés
- Tous les fichiers CSV ouverts/écrits

### Étape 2 — Audit de sécurité trading

Vérifier chaque point de la [checklist sécurité trading](./references/trading-safety-checklist.md) :

1. **Stop Loss obligatoire** — Chaque trade a un SL défini, jamais de position sans protection
2. **Take Profit cohérent** — TP défini ou mécanisme de sortie alternatif (trailing, signal opposé)
3. **Limites journalières** — MaxTradesPerDay et MaxDailyLossPct sont implémentés et fonctionnels
4. **Contrôle de spread** — Vérification du spread AVANT ouverture, pas seulement en log
5. **Filtre de session** — Sessions actives vérifiées avant chaque décision de trading
6. **Taille de lot** — Validation contre SYMBOL_VOLUME_MIN/MAX/STEP, pas de lot négatif ou nul
7. **Magic Number** — Utilisé systématiquement pour filtrer les positions propres à l'EA
8. **Slippage** — MaxSlippage configuré dans CTrade
9. **Vendredi/weekend** — Protection NoTradeFriday ou équivalent
10. **Break Even / Trailing** — Si implémenté, vérifié qu'il ne peut pas placer le SL au-dessus du TP (buy) ou en-dessous (sell)

### Étape 3 — Conformité conventions

Vérifier le respect des [conventions MQL5 du projet](./references/conventions-checklist.md) :

1. **Nommage** — Préfixe `g_` pour globales, `ENUM_` pour enums, PascalCase pour structures
2. **`g_Symbol`** — Utilisé partout au lieu de `Symbol()` direct
3. **`g_DigitsMult`** — Tous les calculs de pips passent par ce multiplicateur
4. **Fichiers CSV** — `FILE_ANSI` toujours présent, `FileClose()` garanti
5. **Paramètres input** — Regroupés avec `input group`, valeurs par défaut raisonnables
6. **Langue** — Commentaires en français, variables/fonctions en anglais
7. **Secrets** — Aucune clé API codée en dur (vérifier les `input string` pour les clés)

### Étape 4 — Ressources et fuites

1. **Handles indicateurs** — Chaque `iATR`, `iStochastic`, `iCustom` créé dans OnInit a un `IndicatorRelease` correspondant dans OnDeinit
2. **Fichiers** — Chaque `FileOpen` a un `FileClose` dans tous les chemins de sortie (y compris erreurs)
3. **Objets graphiques** — Les objets créés par `ObjectCreate` sont nettoyés dans OnDeinit avec `ObjectsDeleteAll` ou suppression individuelle
4. **Tableaux dynamiques** — `ArrayResize` n'est pas appelé en boucle infinie (vérifier les conditions de sortie)

### Étape 5 — Robustesse et edge cases

1. **Division par zéro** — ATR == 0, Point == 0, balance == 0 sont gérés
2. **Tableau vide** — `ArraySize() == 0` vérifié avant accès par index
3. **Handle invalide** — `INVALID_HANDLE` vérifié après création d'indicateurs et ouverture de fichiers
4. **Historique vide** — `HistoryDealsTotal() == 0` géré correctement
5. **Connexion réseau** — Timeout et codes d'erreur gérés pour `WebRequest` (si API externe)
6. **Multi-symbole** — Pas de `Symbol()`, `Ask`, `Bid` nu — toujours via `SymbolInfoDouble(g_Symbol, ...)`

### Étape 6 — Rapport

Produire un rapport structuré avec ce format :

```
## Rapport d'Audit — [NomEA] v[Version]

### 🔴 Critique (bloque le déploiement)
- [Description du problème + localisation + suggestion de fix]

### 🟡 Avertissement (à corriger avant live)
- [Description + localisation + suggestion]

### 🔵 Info (amélioration recommandée)
- [Description + suggestion]

### ✅ Points validés
- [Liste des vérifications passées avec succès]

### Résumé
- Critiques : X | Avertissements : Y | Infos : Z
- Recommandation : DÉPLOYER / CORRIGER D'ABORD / REFACTORER
```

## Références

- [Checklist sécurité trading](./references/trading-safety-checklist.md)
- [Checklist conventions](./references/conventions-checklist.md)
