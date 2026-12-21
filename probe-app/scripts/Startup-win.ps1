# SF2AiS per-user startup task manager. Idempotent and safe to run repeatedly.
[CmdletBinding()]
param(
  [string]$AppPath = "",
  [string]$AppDir = "",
  [string]$ConfigDir = "$env:USERPROFILE\.sf2ais-probe",
  [switch]$Disable
)
$ErrorActionPreference = "Stop"
$taskName = "Sf2AiS Probe"
$legacyRunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"

if ($Disable) {
  Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
  Remove-ItemProperty -Path $legacyRunKey -Name "Sf2AiSProbe" -ErrorAction SilentlyContinue
  Write-Output "Scheduled task '$taskName' removed (if it existed)."
  exit 0
}

if (-not $AppPath -or -not (Test-Path -LiteralPath $AppPath -PathType Leaf)) {
  throw "Sf2AiS Probe executable not found: $AppPath"
}
$workingDirectory = if ($AppDir -and (Test-Path -LiteralPath $AppDir -PathType Container)) {
  $AppDir
} else {
  Split-Path -Parent $AppPath
}

$action = New-ScheduledTaskAction -Execute $AppPath -WorkingDirectory $workingDirectory
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
$currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $currentUser -LogonType Interactive -RunLevel Limited

try {
  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
  # Remove the previous Run-key startup only after the replacement task is registered.
  Remove-ItemProperty -Path $legacyRunKey -Name "Sf2AiSProbe" -ErrorAction SilentlyContinue
  Write-Output "Scheduled task '$taskName' registered for $currentUser at logon."
  Write-Output "Executable: $AppPath"
  Write-Output "Working directory: $workingDirectory"
  Write-Output "Configuration directory: $ConfigDir"
} catch {
  throw "Failed to register scheduled task '$taskName': $($_.Exception.Message)"
}
