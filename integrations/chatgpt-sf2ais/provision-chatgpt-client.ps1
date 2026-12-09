param(
    [string]$Folder = "C:\CreoDevo\CreoDevo-Personality-Robotics-Studio",
    [string]$ProfileId = "robotics-studio",
    [string]$BaseUrl = "http://127.0.0.1:8000"
)
$ErrorActionPreference = "Stop"

if ($ProfileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') {
    throw "ProfileId must be 1-48 lowercase letters, digits or hyphens."
}
$base = [Uri]$BaseUrl
if ($base.Scheme -ne "http" -or $base.Host -notin @("127.0.0.1", "localhost", "::1") -or $base.Port -ne 8000 -or $base.AbsolutePath -ne "/" -or $base.Query -or $base.Fragment) {
    throw "Provisioning is restricted to the local SF2AiS HTTP service at 127.0.0.1. No tunnel or remote host is permitted."
}
if (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
    throw "Project folder does not exist: $Folder"
}
$resolvedFolder = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\')
$expectedFolder = [System.IO.Path]::GetFullPath("C:\CreoDevo\CreoDevo-Personality-Robotics-Studio").TrimEnd('\')
if ($resolvedFolder -ine $expectedFolder) {
    throw "This provisioning helper is restricted to the Robotics Studio project directory: $expectedFolder"
}
$credentialRoot = Join-Path $env:LOCALAPPDATA "SF2AiS\ChatGPTPluginProfile"
$credentialPath = Join-Path $credentialRoot ($ProfileId + ".dpapi")
if (Test-Path -LiteralPath $credentialPath) {
    throw "Token profile '$ProfileId' already exists. Do not overwrite it; revoke/rotate it deliberately first."
}

Write-Output "Provisioning scope: $resolvedFolder"
Write-Output "Local API: $($base.Authority)"
Write-Output "Will enable: project read/write/upload/download, Docker CLI and IDE."
Write-Output "Will keep disabled: Git writes, network tunnel and all computer-use permissions."
$approval = Read-Host "Type PROVISION to continue"
if ($approval -cne "PROVISION") {
    throw "Provisioning cancelled."
}

New-Item -ItemType Directory -Path $credentialRoot -Force | Out-Null
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$directoryAcl = New-Object System.Security.AccessControl.DirectorySecurity
$directoryAcl.SetOwner($sid)
$directoryAcl.SetAccessRuleProtection($true, $false)
$directoryRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
    $sid, "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow"
)
[void]$directoryAcl.AddAccessRule($directoryRule)
Set-Acl -LiteralPath $credentialRoot -AclObject $directoryAcl

$null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/openapi.json") -Method Get -TimeoutSec 3
$credential = Get-Credential -Message "SF2AiS local administrator credentials (used only for this loopback provisioning request)"
if (-not $credential) { throw "Administrator authentication was cancelled." }

$networkCredential = $credential.GetNetworkCredential()
$basicValue = $credential.UserName + ":" + $networkCredential.Password
$basicBytes = [System.Text.Encoding]::UTF8.GetBytes($basicValue)
$headers = @{ Authorization = "Basic " + [Convert]::ToBase64String($basicBytes) }
$basicValue = $null
$networkCredential = $null
[Array]::Clear($basicBytes, 0, $basicBytes.Length)

$state = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/state") -Headers $headers -Method Get -TimeoutSec 10
if (-not $state.capabilities.sandbox) {
    throw "SF2AiS Docker sandbox is unavailable; do not provision a CLI-enabled identity yet."
}
$matches = @($state.shares | Where-Object {
    [System.IO.Path]::GetFullPath([string]$_.folder).TrimEnd('\') -ieq $resolvedFolder
})
if ($matches.Count -gt 1) {
    throw "More than one SF2AiS share already points to this folder. Resolve duplicates in the admin UI first."
}
if ($matches.Count -eq 1) {
    $share = $matches[0]
    if (@($share.clients).Count -gt 0) {
        throw "This project share already has client identities. Use a separate dedicated share rather than changing existing clients."
    }
    $shareId = [string]$share.id
    $settings = @{
        workspace_write_enabled = $true
        cli_enabled = $true
        ide_enabled = $true
        tunnel_enabled = $false
        computer_use_enabled = $false
        computer_use_observe_enabled = $false
        computer_use_control_enabled = $false
    } | ConvertTo-Json -Compress
    $null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId) -Headers $headers -Method Patch -ContentType "application/json" -Body $settings -TimeoutSec 10
}
else {
    $shareBody = @{
        folder = $resolvedFolder
        cli_enabled = $true
        workspace_write_enabled = $true
        ide_enabled = $true
        tunnel_enabled = $false
        computer_use_enabled = $false
        computer_use_observe_enabled = $false
        computer_use_control_enabled = $false
    } | ConvertTo-Json -Compress
    $createdShare = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares") -Headers $headers -Method Post -ContentType "application/json" -Body $shareBody -TimeoutSec 10
    $shareId = [string]$createdShare.share.id
}

$clientName = "ChatGPT Desktop Robotics Studio " + (Get-Date -Format "yyyyMMdd-HHmmss")
$clientBody = @{
    name = $clientName
    permissions = @{
        cli = $true
        ide = $true
        git_stage = $false
        git_commit = $false
        git_push = $false
        tunnel = $false
        computer_use = $false
        computer_use_observe = $false
        computer_use_control = $false
    }
} | ConvertTo-Json -Depth 8 -Compress

$createdClient = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients") -Headers $headers -Method Post -ContentType "application/json" -Body $clientBody -TimeoutSec 10
$clientId = [string]$createdClient.client.id
$token = [string]$createdClient.token
if ($clientId -notmatch '^[0-9a-f-]{16,80}$' -or $token.Length -lt 32) {
    throw "SF2AiS returned an invalid client identity or token. Do not continue."
}

try {
    $tokenSecure = ConvertTo-SecureString -String $token -AsPlainText -Force
    $encryptedToken = ConvertFrom-SecureString -SecureString $tokenSecure
    [System.IO.File]::WriteAllText($credentialPath, $encryptedToken, [System.Text.UTF8Encoding]::new($false))

    $fileAcl = New-Object System.Security.AccessControl.FileSecurity
    $fileAcl.SetOwner($sid)
    $fileAcl.SetAccessRuleProtection($true, $false)
    $fileRule = New-Object System.Security.AccessControl.FileSystemAccessRule($sid, "FullControl", "Allow")
    [void]$fileAcl.AddAccessRule($fileRule)
    Set-Acl -LiteralPath $credentialPath -AclObject $fileAcl
    $tokenSecure.Dispose()
    $encryptedToken = $null
    $token = $null
}
catch {
    try {
        $null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients/" + $clientId) -Headers $headers -Method Delete -TimeoutSec 10
    }
    catch {
        Write-Warning "Credential storage failed and automatic client revocation also failed. Revoke client $clientId in the SF2AiS admin UI."
    }
    throw "Token could not be stored securely. The new client was revoked where possible; inspect the SF2AiS admin UI before retrying."
}

$accessBody = @{
    project_access = @{
        read = $true
        write = $true
        upload = $true
        download = $true
        deny = $false
        rules = @()
    }
} | ConvertTo-Json -Depth 8 -Compress

$accessResult = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients/" + $clientId + "/project-access") -Headers $headers -Method Patch -ContentType "application/json" -Body $accessBody -TimeoutSec 10
$granted = $accessResult.project_access
if (-not ($granted.read -and $granted.write -and $granted.upload -and $granted.download) -or $granted.rules.Count -ne 0) {
    throw "SF2AiS did not confirm the expected project permissions. The token is stored but the profile is not ready; inspect the admin UI."
}
$finalState = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/state") -Headers $headers -Method Get -TimeoutSec 10
$finalShare = $finalState.shares | Where-Object { $_.id -eq $shareId } | Select-Object -First 1
$finalClient = $finalShare.clients | Where-Object { $_.id -eq $clientId } | Select-Object -First 1
if (-not $finalShare -or -not $finalClient -or -not $finalShare.cli_enabled -or -not $finalShare.ide_enabled -or -not $finalShare.workspace_write_enabled) {
    throw "SF2AiS did not confirm the expected share capabilities. The token is stored but the profile is not ready."
}
if ($finalShare.tunnel_enabled -or $finalShare.computer_use_enabled -or $finalShare.computer_use_control_enabled -or $finalShare.computer_use_observe_enabled) {
    throw "Unexpected network tunnel or computer-use capability was enabled. Review the share in the admin UI."
}
if (-not ($finalClient.permissions.cli -and $finalClient.permissions.ide) -or $finalClient.permissions.git_stage -or $finalClient.permissions.git_commit -or $finalClient.permissions.git_push) {
    throw "SF2AiS did not confirm the requested CLI/IDE permissions or unexpectedly enabled a Git write scope."
}
if ($finalClient.permissions.tunnel -or $finalClient.permissions.computer_use -or $finalClient.permissions.computer_use_observe -or $finalClient.permissions.computer_use_control) {
    throw "Unexpected tunnel or computer-use client permission was enabled."
}
$headers = $null
$credential = $null

Write-Output "SF2AiS ChatGPT Desktop project identity provisioned."
Write-Output "Project folder: $resolvedFolder"
Write-Output "Share ID: $shareId"
Write-Output "Client ID: $clientId"
Write-Output "Token profile: $ProfileId (stored with Windows DPAPI; token not displayed)"
Write-Output "Granted: project read/write/upload/download, Docker CLI and IDE."
Write-Output "Disabled: Git stage/commit/push pending explicit owner approval; tunnel and all computer-use scopes remain disabled."
Write-Output "Next: restart ChatGPT Desktop, open the Plugins Directory, choose CreoDevo Local Tools, and install SF2AiS Local Tools."
