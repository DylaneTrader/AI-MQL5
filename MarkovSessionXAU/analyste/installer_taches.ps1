<#
.SYNOPSIS
  Crée deux tâches planifiées Windows qui lancent l'analyste du lundi au vendredi.

.DESCRIPTION
  À lancer une fois, par vous, sur la machine (ou le VPS) où tournent MT5 et Claude Code. Les heures sont en heure
  locale de la machine : choisissez le matin avant l'ouverture de Londres (7h UTC) et le soir après la fermeture
  forcée de l'EA (20h45 UTC). Supprimer : Unregister-ScheduledTask -TaskName "MarkovXAU analyste*"

.EXAMPLE
  pwsh -File analyste\installer_taches.ps1 -Matin 06:30 -Soir 21:15
#>
param(
    [string]$Matin = "06:30",
    [string]$Soir  = "21:15",
    [string]$TerminalId = "53785E099C927DB68A545C249CDBCE06",
    [string]$Symbol = "XAUUSDm"
)
$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "lancer_analyste.ps1"
$days = "Monday", "Tuesday", "Wednesday", "Thursday", "Friday"
foreach ($t in @(@{Moment = "matin"; Heure = $Matin}, @{Moment = "soir"; Heure = $Soir})) {
    $action  = New-ScheduledTaskAction -Execute "pwsh.exe" `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$script`" -Moment $($t.Moment) -TerminalId $TerminalId -Symbol $Symbol" `
        -WorkingDirectory $PSScriptRoot
    $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek $days -At $t.Heure
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 20)
    Register-ScheduledTask -TaskName "MarkovXAU analyste $($t.Moment)" -Action $action -Trigger $trigger `
        -Settings $settings -Description "Analyste Claude de MarkovSessionXAU ($($t.Moment))" -Force | Out-Null
    Write-Output "Tâche créée : MarkovXAU analyste $($t.Moment), du lundi au vendredi à $($t.Heure)"
}
