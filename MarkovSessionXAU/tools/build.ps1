<#
.SYNOPSIS
  Compile un EA du dépôt avec MetaEditor. Le .ex5 est déposé par MetaEditor dans
  MQL5\Experts\Shared Projects\claude_botMT5\Experts (visible dans le Navigateur MT5 et le testeur).

.EXAMPLE
  pwsh -File tools\build.ps1
  pwsh -File tools\build.ps1 -Ea MarkovSessionXAU
#>
param(
    [string]$Ea = "MarkovSessionXAU",
    [string]$MetaEditor = "C:\Program Files\MetaTrader 5 EXNESS\MetaEditor64.exe"
)
$ErrorActionPreference = "Stop"

$repo  = Split-Path -Parent $PSScriptRoot                  # ...\MQL5\Shared Projects\claude_botMT5
$mql5  = (Get-Item $repo).Parent.Parent.FullName           # ...\MQL5
$src   = Join-Path $repo "Experts\$Ea.mq5"
$build = Join-Path $repo "build"
$log   = Join-Path $build "$Ea.compile.log"

if (-not (Test-Path $src)) { throw "Source introuvable : $src" }
New-Item -ItemType Directory -Force $build | Out-Null
if (Test-Path $log) { Remove-Item $log -Force }

$argList = @("/compile:`"$src`"", "/log:`"$log`"", "/inc:`"$mql5`"")
Start-Process -FilePath $MetaEditor -ArgumentList $argList -Wait -WindowStyle Hidden | Out-Null

if (-not (Test-Path $log)) { throw "MetaEditor n'a pas produit de journal de compilation" }
$text = Get-Content $log -Encoding Unicode -Raw
Write-Output $text

# Dernière ligne du journal : "Result: N errors, M warnings, ..." (ou équivalent localisé)
if ($text -notmatch '(?m)^\S.*\b0 (error|erreur)') { throw "Compilation échouée : voir $log" }

# Pour un projet de "Shared Projects", MetaEditor dépose le .ex5 dans MQL5\Experts\Shared Projects\<projet>\...
$ex5 = Join-Path $mql5 "Experts\Shared Projects\$((Get-Item $repo).Name)\Experts\$Ea.ex5"
if (-not (Test-Path $ex5)) { throw "Fichier compilé introuvable : $ex5" }
if ((Get-Item $ex5).LastWriteTime -lt (Get-Item $log).LastWriteTime.AddMinutes(-5)) { throw "Le .ex5 n'a pas été mis à jour : $ex5" }
Write-Output "EA compilé : $ex5"
