$ErrorActionPreference = "Stop"

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script from an elevated PowerShell window."
}

$approval = Read-Host "This opens only Caddy TCP 81 and 4444 for the SF2AiS HTTPS reverse proxy. Type ALLOW-CADDY"
if ($approval -cne "ALLOW-CADDY") { throw "Firewall change cancelled." }

$rules = @(
    @{ Name = "SF2AiS Caddy HTTP challenge"; Port = 81 },
    @{ Name = "SF2AiS Caddy HTTPS"; Port = 4444 }
)
foreach ($item in $rules) {
    $existing = Get-NetFirewallRule -DisplayName $item.Name -ErrorAction SilentlyContinue
    if ($existing) {
        $existing | Remove-NetFirewallRule
    }
    New-NetFirewallRule -DisplayName $item.Name -Direction Inbound -Action Allow -Protocol TCP -LocalPort $item.Port -Profile Domain,Private,Public -RemoteAddress Any | Out-Null
}
Write-Output "Allowed Caddy TCP 81 and 4444 only. Port 8000 was not opened."
