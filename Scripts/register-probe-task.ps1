param(
    [string]$PythonPath = "C:\Users\HP\AppData\Local\Programs\Python\Python312\python.exe"
)
$ErrorActionPreference = "Stop"
$scriptPath = Join-Path $PSScriptRoot "probe_local.py"
if (-not (Test-Path -LiteralPath $PythonPath -PathType Leaf)) { throw "Python executable not found: $PythonPath" }
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) { throw "Probe script not found: $scriptPath" }
$action = New-ScheduledTaskAction -Execute $PythonPath -Argument ('"' + $scriptPath + '"')
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 365)
$principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName "SF2AiS IP Probe" -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Reports the Firefly public IP to the local SF2AiS loopback API every five minutes." -Force | Out-Null
Write-Output "Scheduled task installed for the current Windows account."
Write-Output "It reports the public IP to 127.0.0.1:8000 and lets SF2AiS update DuckDNS."
Write-Output "No inbound port 8000 rule is required."
