# ClaudeAI EA v4.00 - Expert Advisor MT5 avec Claude AI + Stochastique + HMM

## Description
Expert Advisor MetaTrader 5 qui combine trois couches analytiques pour générer des signaux de trading :
1. **Claude AI** — Analyse contextuelle OHLCV via l'API Anthropic (BUY/SELL/WAIT + confiance)
2. **Oscillateur stochastique** — Filtre de confirmation directionnel (surachat/survente + croisements %K/%D)
3. **Hidden Markov Model (HMM)** — Détection du régime de marché (tendance, range, volatile)

Un trade n'est exécuté que si les **trois couches valident** simultanément le signal (validation croisée).

---

## Installation

### 1. Copier le fichier EA
Copiez `ClaudeSignalEA.mq5` dans le dossier Experts de MT5 :
```
C:\Users\[VotreNom]\AppData\Roaming\MetaQuotes\Terminal\[ID]\MQL5\Experts\
```
> **Astuce** : Dans MT5, cliquez sur `Fichier → Ouvrir le dossier de données`, puis naviguez vers `MQL5\Experts\`

### 2. Compiler l'EA
- Ouvrez MetaEditor (F4 dans MT5)
- Ouvrez le fichier `ClaudeSignalEA.mq5`
- Appuyez sur **F7** pour compiler
- Vérifiez qu'il n'y a aucune erreur

### 3. Autoriser les requêtes Web
**CRITIQUE** - Sans cette étape, l'EA ne peut pas contacter Claude :
1. Dans MT5 : `Outils → Options → Expert Advisors`
2. Cochez **"Autoriser les requêtes WebRequest pour les URLs listées"**
3. Ajoutez : `https://api.anthropic.com`
4. Cliquez OK

### 4. Obtenir une clé API Anthropic
1. Rendez-vous sur [console.anthropic.com](https://console.anthropic.com)
2. Créez un compte et ajoutez des crédits
3. Allez dans `API Keys` → `Create Key`
4. Copiez la clé (format: `sk-ant-...`)

### 5. Attacher l'EA à un graphique
1. Dans le Navigateur MT5, trouvez `ClaudeSignalEA` sous `Expert Advisors`
2. Glissez-le sur le graphique souhaité
3. Dans l'onglet **Paramètres d'entrée**, renseignez votre clé API
4. Activez le **Trading Automatique** (bouton dans la barre d'outils)

---

## Paramètres

### API Claude
| Paramètre | Défaut | Description |
|---|---|---|
| **Clé API Anthropic** | *(vide)* | Votre clé API `sk-ant-...` |
| **Modèle Claude** | claude-opus-4-6 | Modèle à utiliser |
| **Max tokens** | 1000 | Taille max de la réponse |

### Symbole & Timeframe
| Paramètre | Défaut | Description |
|---|---|---|
| **Symbole** | *(vide = graphique actuel)* | Symbole à trader (ex: EURUSD) |
| **Timeframe** | H1 | Période d'analyse des bougies |
| **Nombre de bougies** | 30 | Chandeliers envoyés à Claude |

### Gestion des Trades
| Paramètre | Défaut | Description |
|---|---|---|
| **Taille du lot** | 0.1 | Volume de chaque trade |
| **Lot maximum** | 1.0 | Limite de sécurité |
| **Stop Loss (pips)** | 500 | SL par défaut si Claude ne suggère pas |
| **Take Profit (pips)** | 1000 | TP par défaut si Claude ne suggère pas |
| **Slippage max** | 10 | Slippage autorisé (points) |
| **Spread max** | 30 | Ne trade pas si spread trop élevé |
| **Magic Number** | 20250101 | Identifiant unique des trades EA |

### Timing & Comportement
| Paramètre | Défaut | Description |
|---|---|---|
| **Intervalle analyse** | 60 min | Temps minimum entre deux analyses |
| **Fermer sur opposé** | Oui | Ferme la position si signal inversé |
| **Un seul trade** | Oui | Limite à une position ouverte à la fois |

### Stochastique
| Paramètre | Défaut | Description |
|---|---|---|
| **Stoch_K_Period** | 14 | Période %K |
| **Stoch_D_Period** | 3 | Période %D (lissage) |
| **Stoch_Slowing** | 3 | Ralentissement |
| **Stoch_Overbought** | 80 | Seuil surachat |
| **Stoch_Oversold** | 20 | Seuil survente |
| **Stoch_Filter** | Oui | Activer/désactiver le filtre stochastique |

### HMM (Hidden Markov Model)
| Paramètre | Défaut | Description |
|---|---|---|
| **HMM_LookbackBars** | 50 | Bougies pour l'analyse HMM |
| **HMM_MinProbTrend** | 0.55 | Probabilité min pour régime tendance |
| **HMM_MinProbRange** | 0.60 | Probabilité min pour régime range |
| **HMM_BlockOnRange** | Oui | Bloquer les trades en régime range |
| **HMM_BlockOnVolatile** | Oui | Bloquer les trades en régime volatile |
| **MinConfidenceTrend** | 45 | Seuil confiance si tendance détectée |
| **MinConfidenceRange** | 70 | Seuil confiance si range détecté |

---

## Architecture & Méthodologie

### Schéma du pipeline de décision

```
╔═══════════════════════════════════════════════════════════════════════════╗
║                    CLAUDE AI EA v4.00 — PIPELINE                        ║
╚═══════════════════════════════════════════════════════════════════════════╝

  Timer / OnTick
       │
       ▼
  ┌─────────────────────┐
  │  FILTRES SÉCURITÉ   │  Session autorisée ? Vendredi coupé ?
  │  (pré-analyse)      │  Max trades/jour ? Perte max jour ?
  │                     │  Spread OK ?
  └────────┬────────────┘
           │ ✅ Tout OK
           ▼
  ┌─────────────────────────────────────────────────────────┐
  │               COLLECTE DE DONNÉES                       │
  │                                                         │
  │  ┌──────────┐  ┌──────────────┐  ┌───────────────────┐  │
  │  │  OHLCV   │  │  ATR(14)     │  │  Stochastique     │  │
  │  │ N bougies│  │  volatilité  │  │  %K, %D, zone     │  │
  │  └──────────┘  └──────────────┘  └───────────────────┘  │
  └────────────────────────┬────────────────────────────────┘
                           │
           ┌───────────────┼───────────────┐
           │               │               │
           ▼               ▼               ▼
  ┌─────────────┐  ┌─────────────┐  ┌─────────────────┐
  │  COUCHE 1   │  │  COUCHE 2   │  │   COUCHE 3      │
  │  Claude AI  │  │ Stochastique│  │   HMM           │
  │             │  │             │  │                 │
  │ Prompt avec │  │ Croisements │  │ Algorithme      │
  │ OHLCV+ATR+  │  │ %K / %D     │  │ Forward sur     │
  │ Stoch+HMM   │  │ Zones:      │  │ 50 bougies      │
  │      │      │  │ Surachat    │  │      │          │
  │      ▼      │  │ Survente    │  │      ▼          │
  │ SIGNAL:     │  │ Neutre      │  │ 3 états:        │
  │  BUY/SELL   │  │      │      │  │  TREND (↑↓)     │
  │ CONFIANCE:  │  │      ▼      │  │  RANGE          │
  │   0-100%    │  │ Confirme ?  │  │  VOLATILE       │
  │ SL: prix    │  │  OUI/NON    │  │      │          │
  │ TP: prix    │  │             │  │      ▼          │
  │             │  │             │  │ Autorise ?      │
  │             │  │             │  │  OUI/NON        │
  └──────┬──────┘  └──────┬──────┘  └────────┬────────┘
         │               │                   │
         ▼               ▼                   ▼
  ╔═══════════════════════════════════════════════════╗
  ║        VALIDATION CROISÉE À 3 NIVEAUX            ║
  ║                                                   ║
  ║  claudeOk  = signal ∈ {BUY,SELL}                 ║
  ║              ET confiance ≥ seuil adaptatif       ║
  ║                                                   ║
  ║  stochOk   = pas en zone extrême opposée          ║
  ║              OU croisement favorable               ║
  ║                                                   ║
  ║  hmmOk     = régime compatible avec le signal     ║
  ║              (pas de range, pas de contre-tend.)   ║
  ║                                                   ║
  ║  ┌──────────────────────────────────────────┐     ║
  ║  │ claudeOk  AND  stochOk  AND  hmmOk  ?   │     ║
  ║  └─────────────────┬────────────────────────┘     ║
  ╚════════════════════╪══════════════════════════════╝
                 ┌─────┴─────┐
                 │           │
              ✅ OUI      ❌ NON
                 │           │
                 ▼           ▼
          ┌───────────┐  ┌──────────────────┐
          │ EXÉCUTION │  │  TRADE BLOQUÉ    │
          │ DU TRADE  │  │  Log détaillé :  │
          │           │  │  raison(s) du    │
          │ BUY/SELL  │  │  blocage         │
          │ SL + TP   │  └──────────────────┘
          └───────────┘
```

### Détail des trois couches

#### Couche 1 — Claude AI (analyse contextuelle)
Claude reçoit un prompt enrichi contenant :
- Les N dernières bougies OHLCV
- Le prix Ask/Bid, le spread, l'ATR
- Les valeurs stochastiques (%K, %D, zone)
- Le régime HMM détecté et sa probabilité
- La session active et le jour de la semaine

Il retourne un signal (BUY/SELL/WAIT), un score de confiance (0-100%), des niveaux SL/TP et une raison.

#### Couche 2 — Oscillateur stochastique (filtre directionnel)
Le filtre vérifie la cohérence directionnelle :
- **BUY** : bloqué si %K est en zone de surachat (>80), sauf croisement haussier K>D
- **SELL** : bloqué si %K est en zone de survente (<20), sauf croisement baissier K<D
- Lit 2 barres pour détecter les croisements %K/%D

#### Couche 3 — Hidden Markov Model (régime de marché)
Un HMM à 3 états avec paramètres statiques expert-définis :

| État | Description | Comportement |
|------|-------------|--------------|
| **TREND** | Marché en tendance (UP ou DOWN) | Seuls les trades dans le sens de la tendance sont autorisés |
| **RANGE** | Marché latéral | Trades bloqués (si `HMM_BlockOnRange = true`) |
| **VOLATILE** | Forte volatilité | Trades bloqués (si `HMM_BlockOnVolatile = true`) |

L'algorithme Forward calcule les probabilités alpha sur les `HMM_LookbackBars` dernières bougies, avec normalisation à chaque pas pour éviter les underflows. Le régime dominant est l'état ayant la plus forte probabilité à la dernière bougie.

### Seuil de confiance adaptatif

Le seuil minimum de confiance requis s'adapte automatiquement au régime détecté :

| Régime | Seuil confiance | Logique |
|--------|----------------|---------|
| TREND_UP / TREND_DOWN | `MinConfidenceTrend` (45%) | En tendance, on peut être plus agressif |
| RANGE | `MinConfidenceRange` (70%) | En range, on exige plus de certitude |
| VOLATILE | `MinConfidence + 15` (65%) | En volatilité, on est plus prudent |
| UNKNOWN | `MinConfidence` (50%) | Seuil par défaut |

---

## Fonctionnement résumé

1. **À chaque intervalle** (60 min par défaut), l'EA vérifie les filtres de sécurité
2. Il lit l'ATR, le stochastique (%K, %D), et lance l'analyse HMM
3. Les données OHLCV + indicateurs + régime HMM sont envoyés à Claude
4. Claude répond avec : SIGNAL, CONFIANCE, SL, TP, RAISON
5. **Validation croisée** : le trade n'est exécuté que si Claude, le stochastique ET le HMM sont d'accord
6. En cas de blocage, la raison exacte est loguée (confiance insuffisante, stoch contraire, régime incompatible)
7. Le panneau graphique affiche en temps réel le signal, la confiance, la zone stochastique et le régime HMM

---

## Sécurités intégrées

- **Validation croisée 3 niveaux** : Claude + Stochastique + HMM doivent tous valider
- **Seuil de confiance adaptatif** : ajusté dynamiquement selon le régime de marché
- **Blocage en range / volatile** : le HMM empêche de trader en conditions défavorables
- **Anti-contre-tendance** : trades contraires à la tendance HMM détectée bloqués
- **Filtre stochastique** : bloque les achats en surachat et les ventes en survente
- **Vérification clé API** : l'EA refuse de démarrer sans clé valide
- **Spread maximum** : pas de trade en période de spread élevé
- **Filtres de session** : Asia, London, New York configurables
- **Stop vendredi** : arrêt automatique le vendredi après une heure configurable
- **Max trades/jour** : limite le nombre quotidien de trades
- **Perte max journalière** : arrêt si la perte dépasse X% du solde
- **Un seul trade à la fois** : évite la surexposition
- **Fermeture sur signal opposé** : gestion automatique des retournements
- **Lot maximum** : plafond de sécurité sur la taille des positions
- **Validation du lot** : respecte les contraintes du broker (min, max, step)
- **Détection du filling mode** : adapte automatiquement FOK/IOC/RETURN selon le broker
- **Magic Number** : ne touche qu'à ses propres trades
- **Cooldown** : évite les appels API excessifs

---

## Panneau graphique

Le panneau affiche en temps réel :
- **Signal Claude** : BUY ▲ / SELL ▼ / WAIT ◆ avec couleur
- **Confiance** : pourcentage + barre visuelle colorée
- **SL / TP** : niveaux de prix actifs
- **Stoch %K / %D** : valeurs + zone (Surachat/Survente/Neutre) en couleur
- **Régime HMM** : TREND_UP (vert), TREND_DOWN (rouge), RANGE (jaune), VOLATILE (orange)
- **Analyse Claude** : raison en word-wrap sur 3 lignes
- **News haut impact** : prochains événements du calendrier économique MT5
- **Stats** : compteur d'analyses, trades du jour, timer avant prochaine analyse

---

## Conseils

- **Testez d'abord sur un compte DEMO** avant tout trading réel
- Commencez avec un petit lot (0.01 - 0.1)
- Surveillez les logs dans l'onglet `Experts` de MT5
- Le coût API Claude dépend du modèle et des tokens envoyés
- Augmentez l'intervalle d'analyse si vous voulez réduire les coûts API
- Un timeframe plus élevé (H4, D1) = moins d'appels API
- Le mode SL_MODE_ATR est recommandé pour adapter les stops à la volatilité
- Désactivez `HMM_BlockOnRange` si vous tradez des stratégies de mean-reversion
- Désactivez `Stoch_Filter` si vous ne souhaitez pas le filtrage directionnel

---

## Dépannage

| Problème | Solution |
|---|---|
| "Veuillez entrer votre clé API" | Renseignez votre clé `sk-ant-...` dans les paramètres |
| "Erreur WebRequest: 4014" | Ajoutez `https://api.anthropic.com` dans Options → EA → WebRequest |
| "Erreur API Claude. Code HTTP 401" | Clé API invalide ou expirée |
| "Code HTTP 429" | Trop de requêtes — augmentez l'intervalle d'analyse |
| "Spread trop élevé" | Attendez une période de spread normal ou augmentez MaxSpread |
| "Confiance insuffisante" | Claude n'est pas assez confiant — pas de trade, c'est normal |
| L'EA ne trade pas | Vérifiez : Trading Auto activé, clé API, spread, position existante |

---

## Avertissement

⚠️ **Ce logiciel est fourni à titre éducatif et expérimental.**
- Le trading comporte des risques de perte en capital
- Les analyses de Claude AI ne garantissent aucun résultat
- Testez toujours sur un compte démo avant utilisation réelle
- L'auteur décline toute responsabilité pour les pertes financières
