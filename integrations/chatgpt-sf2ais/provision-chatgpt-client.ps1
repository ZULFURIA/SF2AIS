param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Folder,
    [string]$ProfileId = "project-client",
    [string]$BaseUrl = "http://127.0.0.1:8000"
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Security -ErrorAction Stop

$resolvedFolder = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Folder -ErrorAction Stop).ProviderPath)
if (-not (Test-Path -LiteralPath $resolvedFolder -PathType Container)) { throw "The selected workspace must already exist." }
$currentPath = $resolvedFolder
while (-not [string]::IsNullOrWhiteSpace($currentPath)) {
    $item = Get-Item -LiteralPath $currentPath -Force -ErrorAction Stop
    if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Workspace paths cannot traverse symbolic links, junctions, or other reparse points." }
    $parent = [System.IO.Directory]::GetParent($item.FullName)
    if ($null -eq $parent) { break }
    $currentPath = $parent.FullName
}
$root = [System.IO.Path]::GetPathRoot($resolvedFolder)
if ($resolvedFolder.TrimEnd('\') -ieq $root.TrimEnd('\')) { throw "Filesystem roots cannot be shared." }
$resolvedFolder = $resolvedFolder.TrimEnd('\')
if ($ProfileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') { throw "Invalid profile ID." }
$base = [Uri]$BaseUrl
if ($base.Scheme -ne "http" -or $base.Host -notin @("127.0.0.1", "localhost", "::1")) { throw "Local ChatGPT provisioning accepts credentials only over loopback HTTP." }

$credentialRoot = Join-Path $env:LOCALAPPDATA "SF2AiS\AIClientProfiles"
$credentialPath = Join-Path $credentialRoot ($ProfileId + ".dpapi")
if (Test-Path -LiteralPath $credentialPath) { throw "Token profile '$ProfileId' already exists. Revoke/rotate it deliberately before retrying." }

Write-Output "Local ChatGPT Desktop access will be scoped to: $resolvedFolder"
Write-Output "Granted: project read/write/upload/download, isolated Docker CLI, IDE file access, desktop observation and (if separately approved) mouse/keyboard control."
Write-Output "Not granted: network tunnels or Git push. Git stage and commit remain individually confirmation-gated by MCP tools."
Write-Output "The CLI runs in an isolated Docker snapshot, not as an unrestricted host PowerShell process."
$approval = (Read-Host "Type PROVISION-LOCAL-CLIENT to continue").Trim()
if ($approval -cne "PROVISION-LOCAL-CLIENT") { throw "Provisioning cancelled. The phrase must match exactly; surrounding spaces are ignored." }
$controlApproval = Read-Host "To grant full desktop mouse/keyboard control, type ENABLE-DESKTOP-CONTROL (anything else grants observation only)"
$allowControl = ($controlApproval -ceq "ENABLE-DESKTOP-CONTROL")

$null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/openapi.json") -Method Get -TimeoutSec 5
$adminUser = Read-Host "SF2AiS local administrator username"
$adminPassword = Read-Host "SF2AiS local administrator password" -AsSecureString
if ([string]::IsNullOrWhiteSpace($adminUser) -or -not $adminPassword -or $adminPassword.Length -eq 0) { throw "Administrator authentication was cancelled." }
$credential = [System.Management.Automation.PSCredential]::new($adminUser, $adminPassword)
$pair = $credential.UserName + ":" + $credential.GetNetworkCredential().Password
$headers = @{ Authorization = "Basic " + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair)) }
$pair = $null
$adminPassword.Dispose(); $adminPassword = $null; $credential = $null

$shareId = $null
$clientId = $null
$token = $null
$stored = $false
try {
    $state = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/state") -Headers $headers -Method Get -TimeoutSec 10
    if ($state.app.version -ne "desktop-control-api-v1" -or $null -eq $state.shares) { throw "The authenticated desktop-control API is not available on this SF2AiS build." }
    $matches = @($state.shares | Where-Object { [System.IO.Path]::GetFullPath([string]$_.folder).TrimEnd('\') -ieq $resolvedFolder })
    if ($matches.Count -gt 1) { throw "Duplicate shares exist for this exact folder. Resolve them in the admin UI first." }
    if ($matches.Count -eq 1) { $shareId = [string]$matches[0].id }
    else {
        $shareBody = @{ folder = $resolvedFolder; workspace_write_enabled = $true; cli_enabled = $true; ide_enabled = $true; tunnel_enabled = $false } | ConvertTo-Json -Compress
        $createdShare = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares") -Headers $headers -Method Post -ContentType "application/json" -Body $shareBody -TimeoutSec 10
        $shareId = [string]$createdShare.share.id
    }
    $shareSettings = @{
        workspace_write_enabled = $true
        cli_enabled = $true
        ide_enabled = $true
        tunnel_enabled = $false
        computer_use_enabled = $true
        computer_use_observe_enabled = $true
        computer_use_control_enabled = $allowControl
    } | ConvertTo-Json -Compress
    $null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId) -Headers $headers -Method Patch -ContentType "application/json" -Body $shareSettings -TimeoutSec 10

    $clientPermissions = @{
        read = $true; write = $true; cli = $true; tunnel = $false
        git_stage = $true; git_commit = $true; git_push = $false; ide = $true
        computer_use = $true; computer_use_observe = $true; computer_use_control = $allowControl
    }
    $clientBody = @{ name = ("ChatGPT Desktop - " + $ProfileId); permissions = $clientPermissions } | ConvertTo-Json -Depth 5 -Compress
    $createdClient = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients") -Headers $headers -Method Post -ContentType "application/json" -Body $clientBody -TimeoutSec 10
    $clientId = [string]$createdClient.client.id
    $token = [string]$createdClient.token
    if ($clientId -notmatch '^[0-9a-f-]{16,80}$' -or $token.Length -lt 32) { throw "SF2AiS returned an invalid client identity or token." }

    $tokenBytes = [System.Text.Encoding]::UTF8.GetBytes($token)
    try {
        $protectedBytes = [System.Security.Cryptography.ProtectedData]::Protect($tokenBytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        $encryptedToken = "DPAPI1:" + [Convert]::ToBase64String($protectedBytes)
        [Array]::Clear($protectedBytes, 0, $protectedBytes.Length)
    }
    finally { [Array]::Clear($tokenBytes, 0, $tokenBytes.Length) }
    New-Item -ItemType Directory -Force -Path $credentialRoot | Out-Null
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
    $trustedPrincipals = @($sid, [System.Security.Principal.SecurityIdentifier]::new("S-1-5-18"), [System.Security.Principal.SecurityIdentifier]::new("S-1-5-32-544"))
    $directoryAcl = New-Object System.Security.AccessControl.DirectorySecurity
    $directoryAcl.SetOwner($sid); $directoryAcl.SetAccessRuleProtection($true, $false)
    foreach ($principal in $trustedPrincipals) {
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($principal, "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
        [void]$directoryAcl.AddAccessRule($rule)
    }
    (Get-Item -LiteralPath $credentialRoot).SetAccessControl($directoryAcl)
    [System.IO.File]::WriteAllText($credentialPath, $encryptedToken, [System.Text.UTF8Encoding]::new($false))
    $fileAcl = New-Object System.Security.AccessControl.FileSecurity
    $fileAcl.SetOwner($sid); $fileAcl.SetAccessRuleProtection($true, $false)
    foreach ($principal in $trustedPrincipals) {
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($principal, "FullControl", "Allow")
        [void]$fileAcl.AddAccessRule($rule)
    }
    (Get-Item -LiteralPath $credentialPath).SetAccessControl($fileAcl)
    $stored = $true

    $accessBody = @{ project_access = @{ read = $true; write = $true; upload = $true; download = $true; deny = $false; rules = @() } } | ConvertTo-Json -Depth 6 -Compress
    $accessResult = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients/" + $clientId + "/project-access") -Headers $headers -Method Patch -ContentType "application/json" -Body $accessBody -TimeoutSec 10
    if (-not ($accessResult.project_access.read -and $accessResult.project_access.write -and $accessResult.project_access.upload -and $accessResult.project_access.download)) { throw "SF2AiS did not confirm the requested project permissions." }

    $finalState = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/state") -Headers $headers -Method Get -TimeoutSec 10
    $finalShare = $finalState.shares | Where-Object { $_.id -eq $shareId } | Select-Object -First 1
    $finalClient = $finalShare.clients | Where-Object { $_.id -eq $clientId } | Select-Object -First 1
    if (-not $finalShare -or -not $finalClient -or -not $finalShare.workspace_write_enabled -or -not $finalShare.cli_enabled -or -not $finalShare.ide_enabled -or -not $finalShare.computer_use_enabled -or -not $finalShare.computer_use_observe_enabled) { throw "SF2AiS did not confirm all requested share capabilities." }
    if (-not $finalClient.permissions.read -or -not $finalClient.permissions.write -or -not $finalClient.permissions.cli -or -not $finalClient.permissions.ide -or -not $finalClient.permissions.computer_use -or -not $finalClient.permissions.computer_use_observe) { throw "SF2AiS did not confirm all requested client permissions." }
    if ($allowControl -and (-not $finalShare.computer_use_control_enabled -or -not $finalClient.permissions.computer_use_control)) { throw "SF2AiS did not confirm desktop-control permission." }
    if ($finalShare.tunnel_enabled -or $finalClient.permissions.tunnel) { throw "A prohibited capability was enabled." }
    if ($finalClient.permissions.git_push) { throw "Git push must remain disabled for ChatGPT-provisioned identities." }
}
catch {
    if ($clientId) { try { $null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients/" + $clientId) -Headers $headers -Method Delete -TimeoutSec 10 } catch { Write-Warning "Automatic client revocation failed. Revoke client $clientId in the SF2AiS admin UI." } }
    if (Test-Path -LiteralPath $credentialPath) { Remove-Item -LiteralPath $credentialPath -Force }
    throw
}
finally {
    if ($adminPassword -is [System.Security.SecureString]) { $adminPassword.Dispose() }
    if ($tokenSecure -is [System.Security.SecureString]) { $tokenSecure.Dispose() }
    $adminPassword = $null; $headers = $null; $token = $null; $encryptedToken = $null; $createdClient = $null
}

Write-Output "SF2AiS local ChatGPT identity provisioned successfully."
Write-Output "Workspace: $resolvedFolder"
Write-Output "Share ID: $shareId"
Write-Output "Client ID: $clientId"
Write-Output "DPAPI token profile: $ProfileId (token never displayed)"
Write-Output "CLI: isolated Docker sandbox; desktop control: $allowControl; Git stage/commit: explicit confirmation required; Git push and network tunnel: disabled."
Write-Output "Next: add the local stdio MCP server in ChatGPT Desktop Settings > MCP servers, then restart ChatGPT."
