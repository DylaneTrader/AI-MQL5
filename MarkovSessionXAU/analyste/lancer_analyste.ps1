<#
.SYNOPSIS
  Lance l'analyste Claude (matin ou soir) en mode non interactif.

.DESCRIPTION
  Matin : agenda économique, état du compte, puis écriture du fichier de directives du jour (lu par l'EA si
  InpUseDirectives = true) et d'un rapport. Soir : journal des trades du jour.
  Claude n'a accès qu'à la lecture et l'écriture de fichiers et à la recherche web : ni shell, ni serveur MCP
  (aucun outil de trading). L'EA borne de toute façon les directives : elles ne peuvent que réduire le risque.

.EXAMPLE
  pwsh -File analyste\lancer_analyste.ps1 -Moment matin
  pwsh -File analyste\lancer_analyste.ps1 -Moment soir -TerminalId 53785E099C927DB68A545C249CDBCE06 -Symbol XAUUSDm
#>
param(
    [ValidateSet("matin", "soir")] [string]$Moment = "matin",
    [string]$TerminalId = "53785E099C927DB68A545C249CDBCE06",   # dossier du terminal MT5 qui fait tourner l'EA
    [string]$Symbol     = "XAUUSDm",
    [string]$Model      = "sonnet",
    [double]$MaxBudgetUsd = 0.50                                # plafond de dépense API par lancement
)
$ErrorActionPreference = "Stop"

$here       = $PSScriptRoot
$mt5Files   = Join-Path $env:APPDATA "MetaQuotes\Terminal\$TerminalId\MQL5\Files"
$common     = Join-Path $env:APPDATA "MetaQuotes\Terminal\Common\Files"
$journalCsv = Join-Path $mt5Files "MarkovSessionXAU_${Symbol}_trades.csv"
$directives = Join-Path $common "MarkovSessionXAU_directives.txt"
$reports    = Join-Path $here "rapports"
$logs       = Join-Path $here "logs"
New-Item -ItemType Directory -Force $reports, $logs, $common | Out-Null

# Heure serveur Exness = UTC : la date des directives est la date UTC
$today = (Get-Date).ToUniversalTime().ToString("yyyy.MM.dd")
$consignes = Get-Content (Join-Path $here "consignes_$Moment.md") -Raw -Encoding UTF8
$prompt = @"
$consignes

## Contexte de ce lancement
- Date du jour (heure serveur, UTC) : $today
- Journal CSV de l'EA : $journalCsv
- Fichier de directives : $directives
- Dossier des rapports : $reports
"@

$log = Join-Path $logs ("{0}_{1}.log" -f $today.Replace(".", "-"), $Moment)
$claudeArgs = @(
    "-p", $prompt,
    "--model", $Model,
    "--max-budget-usd", $MaxBudgetUsd,
    "--add-dir", $mt5Files, $common, $reports,
    "--strict-mcp-config",                                     # aucun serveur MCP chargé (donc aucun outil MetaTrader)
    "--allowedTools", "Read", "Glob", "Grep", "Write", "Edit", "WebSearch", "WebFetch",
    "--disallowedTools", "Bash", "PowerShell"
)
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # sortie de Claude en UTF-8 (accents corrects dans le log)
Push-Location $here
try {
    & claude @claudeArgs *>&1 | Tee-Object -FilePath $log | Out-Null
} finally {
    Pop-Location
}

# Contrôle du fichier de directives écrit le matin : date du jour, clés connues, valeurs dans les bornes
if ($Moment -eq "matin") {
    $ok = $false
    if (Test-Path $directives) {
        $kv = @{}
        foreach ($line in Get-Content $directives) {
            $l = ($line -split "#")[0]
            if ($l -match "^\s*([a-z_]+)\s*=\s*(.*?)\s*$") { $kv[$Matches[1]] = $Matches[2] }
        }
        $known = "date", "trading", "risk_factor", "news_minutes", "max_trades", "no_entry"
        $ok = ($kv["date"] -eq $today) -and (@($kv.Keys | Where-Object { $_ -notin $known }).Count -eq 0)
    }
    if (-not $ok) {
        # Directives invalides ou absentes : on écrit un fichier neutre daté du jour (aucune restriction)
        "# Directives neutres écrites par lancer_analyste.ps1 (sortie de l'analyste invalide, voir $log)`r`ndate = $today" |
            Set-Content -Path $directives -Encoding ascii
        Add-Content $log "`r`n[lancer_analyste] Directives invalides ou absentes : fichier neutre écrit."
    }
}
Write-Output "Analyste $Moment terminé : $log"
