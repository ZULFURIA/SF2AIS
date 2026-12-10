param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-z0-9-]{1,63}$')]
    [string]$Domain
)
$ErrorActionPreference = "Stop"

if ($Domain -notmatch '^[a-z0-9-]{1,63}$') {
    throw "Supply only the DuckDNS subdomain label, not a URL."
}

$configPath = Join-Path (Split-Path -Parent $PSScriptRoot) "data\config.json"
if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw "SF2AiS data/config.json is missing. Run the server setup first."
}

$secureToken = Read-Host -Prompt "Enter the DuckDNS account token (hidden; never paste it into ChatGPT)" -AsSecureString
$pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken)
$token = $null
$tempPath = $configPath + ".ddns.tmp"

try {
    $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    if ($token.Length -lt 20) {
        throw "The DuckDNS token is unexpectedly short."
    }

    $publicIp = (Invoke-RestMethod -Uri "https://api.ipify.org" -TimeoutSec 10).ToString().Trim()
    if ($publicIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
        throw "The public IPv4 lookup returned an invalid address."
    }

    $query = "domains=$([Uri]::EscapeDataString($Domain))&token=$([Uri]::EscapeDataString($token))&ip=$([Uri]::EscapeDataString($publicIp))"
    $result = (Invoke-RestMethod -Uri ("https://www.duckdns.org/update?" + $query) -TimeoutSec 15).ToString().Trim()
    if ($result -notlike "OK*") {
        throw "DuckDNS rejected the update. Check the subdomain and token."
    }

    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $now = [DateTime]::UtcNow.ToString("o")
    $ddns = [pscustomobject]@{
        provider = "duckdns"
        domain = $Domain
        token = $token
        last_result = [pscustomobject]@{
            ok = $true
            message = "$Domain.duckdns.org -> $publicIp"
            at = $now
        }
    }
    if ($config.network.PSObject.Properties.Name -contains "ddns") {
        $config.network.ddns = $ddns
    }
    else {
        $config.network | Add-Member -NotePropertyName ddns -NotePropertyValue $ddns
    }
    $config.network.method = "ddns"
    $config.network.value = "$Domain.duckdns.org"
    $config.network.port = 443
    $config.network.last_public_ip = $publicIp
    $config.network.last_ip_update = $now

    $json = $config | ConvertTo-Json -Depth 30
    [System.IO.File]::WriteAllText($tempPath, $json, [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $tempPath -Destination $configPath -Force

    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $fileAcl = New-Object System.Security.AccessControl.FileSecurity
    $fileAcl.SetOwner($sid)
    $fileAcl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($sid, "SYSTEM", "BUILTIN\Administrators")) {
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($principal, "FullControl", "Allow")
        [void]$fileAcl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $configPath -AclObject $fileAcl

    $resolved = @()
    for ($attempt = 0; $attempt -lt 15; $attempt++) {
        try {
            $resolved = @(Resolve-DnsName "$Domain.duckdns.org" -Type A -ErrorAction Stop | Select-Object -ExpandProperty IPAddress)
            if ($resolved -contains $publicIp) { break }
        }
        catch {}
        Start-Sleep -Seconds 2
    }
    if ($resolved -notcontains $publicIp) {
        Write-Warning "DuckDNS accepted the update, but DNS has not yet converged. Current A record(s): $($resolved -join ', ')"
    }
    else {
        Write-Output "DuckDNS updated and verified: $Domain.duckdns.org -> $publicIp"
    }
    Write-Output "The DDNS token is stored only in the local gitignored data/config.json file with a restricted Windows ACL."
    Write-Output "The SF2AiS probe will keep this record updated when it reports future IP changes."
}
finally {
    if ($pointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
    if ($secureToken) { $secureToken.Dispose() }
    $token = $null
    if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force }
}
