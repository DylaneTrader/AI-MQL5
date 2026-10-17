---
description: "Ajouter une nouvelle fonctionnalité à ClaudeSignalEA.mq5 de manière structurée et incrémentale"
agent: "mql5-expert"
argument-hint: "Décrivez la fonctionnalité à ajouter (ex: trailing stop ATR, filtre RSI, alerte Telegram...)"
---

Tu dois ajouter une fonctionnalité à l'Expert Advisor [ClaudeSignalEA.mq5](../../ClaudeSignalEA/ClaudeSignalEA.mq5).

## Processus obligatoire

### 1. Analyse d'impact
Avant de coder, identifie :
- Quelles **variables globales** `g_*` existantes sont impactées
- Quelles **fonctions** existantes doivent être modifiées (OnInit, OnTimer, OnTick, etc.)
- Si de **nouveaux handles** d'indicateurs sont nécessaires (→ créer dans OnInit, libérer dans OnDeinit)
- Si la fonctionnalité interagit avec le **sous-système mémoire** (TradeRecord, ConditionStats)

### 2. Implémentation incrémentale
Procéder dans cet ordre :
1. **Paramètres `input`** : ajouter dans un groupe existant ou créer un nouveau `input group`
2. **Variables globales** : ajouter les `g_*` nécessaires avec valeurs par défaut
3. **Structures** : modifier TradeRecord/ConditionStats si de nouveaux champs sont requis
4. **Initialisation** : code dans OnInit() (handles, validation des paramètres)
5. **Logique métier** : nouvelles fonctions ou modification des existantes
6. **Nettoyage** : libérer les ressources dans OnDeinit() (IndicatorRelease, FileClose)
7. **Panneau** : ajouter l'affichage dans UpdatePanel() si pertinent

### 3. Vérifications post-implémentation
- Le code compile sans erreur (syntaxe MQL5 stricte)
- Les conventions du projet sont respectées (préfixe `g_`, commentaires français, `FILE_ANSI`)
- Les calculs de pips utilisent `g_DigitsMult`
- Aucune clé API ou secret n'est codé en dur

### 4. Documentation
Résumer les changements effectués dans [Updates.md](../../ClaudeSignalEA/Updates.md) avec :
- Nom de la fonctionnalité
- Paramètres ajoutés
- Fonctions créées/modifiées
