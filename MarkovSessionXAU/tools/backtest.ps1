<#
.SYNOPSIS
  Lance un backtest MT5 en ligne de commande, récupère le rapport et le journal de l'EA, puis les résume.

.DESCRIPTION
  Le terminal doit être FERMÉ : avec /config, MT5 démarre, exécute le test puis se ferme.
  Les identifiants (facultatifs si le terminal est déjà connecté au compte) sont lus dans
  MT5_LOGIN / MT5_PASSWORD / MT5_SERVER et ne sont jamais écrits dans le dépôt.
  Résultats : build\runs\<Name>\ (report.htm, graphiques .png, trades.csv, summary.md).

.EXAMPLE
  pwsh -File tools\backtest.ps1 -Name baseline
  pwsh -File tools\backtest.ps1 -Name drift -Set "InpUseDriftFilter=true"
  pwsh -File tools\backtest.ps1 -Name h1 -Period H1 -Set "InpTfLower=PERIOD_H1"
#>
param(
    [string]$Name     = "baseline",
    [string]$Ea       = "MarkovSessionXAU",
    [string]$Symbol   = "XAUUSDm",
    [string]$Period   = "M15",
    [string]$From     = "2022.03.01",
    [string]$To       = "2026.10.09",
    [int]$Model       = 1,          # 0 = tous les ticks, 1 = OHLC M1, 2 = prix d'ouverture, 4 = ticks réels
    [int]$Deposit     = 2000,
    [string]$Leverage = "1:200",
    [string[]]$Set    = @(),        # surcharges d'inputs "Nom=valeur"
    [string]$Terminal = "C:\Program Files\MetaTrader 5 EXNESS\terminal64.exe",
    [int]$TimeoutMinutes = 90
)
$ErrorActionPreference = "Stop"

$repo    = Split-Path -Parent $PSScriptRoot
$project = (Get-Item $repo).Name
$mql5    = (Get-Item $repo).Parent.Parent.FullName
$data    = (Get-Item $mql5).Parent.FullName
$runDir  = Join-Path $repo "build\runs\$Name"
$csvName = "$Ea`_$Symbol`_trades.csv"   # journal de l'EA : un fichier par symbole

if (Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Terminal }) {
    throw "Le terminal MT5 est ouvert : fermez-le avant de lancer un backtest en ligne de commande."
}
New-Item -ItemType Directory -Force $runDir | Out-Null

# 1. Inputs de l'EA (valeurs par défaut + surcharges)
$pyArgs = @("-X", "utf8", (Join-Path $PSScriptRoot "mt5_inputs.py"), (Join-Path $repo "Experts\$Ea.mq5"), "--tester-inputs")
foreach ($s in $Set) { $pyArgs += @("--override", $s) }
$inputs = (& python @pyArgs) -join "`r`n"
if ($LASTEXITCODE -ne 0) { throw "Lecture des inputs impossible" }

# 2. Configuration du testeur
# MT5 n'écrit pas le rapport si son dossier n'existe pas, et un point dans le nom passe pour une extension
$reportName = $Name -replace '[^\w-]', '_'
$reportRel  = "Reports\$project\$reportName"
New-Item -ItemType Directory -Force (Join-Path $data "Reports\$project") | Out-Null
$common = ""
if ($env:MT5_LOGIN -and $env:MT5_PASSWORD -and $env:MT5_SERVER) {
    $common = "[Common]`r`nLogin=$($env:MT5_LOGIN)`r`nPassword=$($env:MT5_PASSWORD)`r`nServer=$($env:MT5_SERVER)`r`n"
}
$ini = @"
$common[Tester]
Expert=Shared Projects\$project\Experts\$Ea.ex5
Symbol=$Symbol
Period=$Period
Model=$Model
ExecutionMode=0
Optimization=0
FromDate=$From
ToDate=$To
ForwardMode=0
Deposit=$Deposit
Currency=USD
Leverage=$Leverage
Report=$reportRel
ReplaceReport=1
ShutdownTerminal=1
Visual=0
UseLocal=1
UseRemote=0
UseCloud=0
[TesterInputs]
$inputs
"@
# Le fichier de config contient éventuellement le mot de passe : il reste hors du dépôt (dossier temporaire)
$iniPath = Join-Path ([IO.Path]::GetTempPath()) "mt5_tester_$Name.ini"
Set-Content -Path $iniPath -Value $ini -Encoding Unicode
$inputs | Set-Content -Path (Join-Path $runDir "inputs.txt") -Encoding UTF8

# 3. Exécution
$started = Get-Date
Write-Output "Backtest '$Name' : $Ea $Symbol $Period du $From au $To (modèle $Model)..."
$proc = Start-Process -FilePath $Terminal -ArgumentList "/config:`"$iniPath`"" -PassThru
if (-not $proc.WaitForExit($TimeoutMinutes * 60 * 1000)) {
    Stop-Process -Id $proc.Id -Force
    Remove-Item $iniPath -Force
    throw "Délai dépassé ($TimeoutMinutes min)"
}
Remove-Item $iniPath -Force
Write-Output ("Terminé en {0:N1} min" -f ((Get-Date) - $started).TotalMinutes)

# 4. Récupération du rapport (+ graphiques) et du journal CSV de l'EA
$report = Get-ChildItem -Path (Join-Path $data "Reports\$project") -Filter "$reportName.htm*" -ErrorAction SilentlyContinue |
          Where-Object { $_.LastWriteTime -ge $started } | Select-Object -First 1
if (-not $report) { throw "Rapport introuvable : $data\$reportRel.htm (voir $data\Tester\logs)" }
Copy-Item $report.FullName (Join-Path $runDir "report.htm") -Force
Get-ChildItem -Path $report.DirectoryName -Filter "$reportName*.png" | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $runDir ($_.Name -replace [regex]::Escape($reportName), "report")) -Force
}

$searchRoots = @((Join-Path $env:APPDATA "MetaQuotes\Tester"), (Join-Path $data "Tester")) | Where-Object { Test-Path $_ }
$csv = Get-ChildItem -Path $searchRoots -Recurse -Filter $csvName -ErrorAction SilentlyContinue |
       Where-Object { $_.LastWriteTime -ge $started } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($csv) { Copy-Item $csv.FullName (Join-Path $runDir "trades.csv") -Force }
else { Write-Warning "Journal CSV de l'EA introuvable" }

# 5. Résumé
& python -X utf8 (Join-Path $PSScriptRoot "parse_report.py") `
    --report (Join-Path $runDir "report.htm") `
    --trades (Join-Path $runDir "trades.csv") `
    --out (Join-Path $runDir "summary.md") `
    --title "Backtest $Name : $Ea $Symbol $Period, $From - $To (modèle $Model)"
