param(
    [string]$CaddyPath = ""
)
$ErrorActionPreference = "Stop"
if (-not $CaddyPath) {
    $caddyCommand = Get-Command caddy.exe -ErrorAction SilentlyContinue
    if (-not $caddyCommand) { throw "Caddy was not found on PATH. Supply -CaddyPath with your local caddy.exe path." }
    $CaddyPath = $caddyCommand.Source
}
$root = Split-Path -Parent $PSScriptRoot
$caddyfile = Join-Path $root "Caddyfile"
if (-not (Test-Path -LiteralPath $CaddyPath -PathType Leaf)) { throw "Caddy binary not found: $CaddyPath" }
if (-not (Test-Path -LiteralPath $caddyfile -PathType Leaf)) { throw "Caddyfile not found: $caddyfile" }

$approval = Read-Host "Register Caddy to start at this Windows user's logon. Type REGISTER-CADDY"
if ($approval -cne "REGISTER-CADDY") { throw "Caddy task registration cancelled." }

$action = New-ScheduledTaskAction -Execute $CaddyPath -Argument ('run --config "' + $caddyfile + '" --adapter caddyfile') -WorkingDirectory $root
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName "SF2AiS Caddy Reverse Proxy" -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Starts the SF2AiS HTTPS reverse proxy for the current Windows user." -Force | Out-Null
Write-Output "Caddy will start at the current Windows user's logon."
