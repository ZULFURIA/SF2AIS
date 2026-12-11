param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Folder,
    [string]$ProfileId = "project-client",
    [string]$BaseUrl = "http://127.0.0.1:8000"
)
$ErrorActionPreference = "Stop"

$resolvedFolder = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Folder -ErrorAction Stop).ProviderPath)
if (-not (Test-Path -LiteralPath $resolvedFolder -PathType Container)) {
    throw "The selected project folder must already exist."
}

# PowerShell/.NET path normalization can preserve a junction or symlink alias.
# Reject reparse points in every path component so an alias cannot expose a drive root.
$currentPath = $resolvedFolder
while (-not [string]::IsNullOrWhiteSpace($currentPath)) {
    $pathItem = Get-Item -LiteralPath $currentPath -Force -ErrorAction Stop
    if (($pathItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Project folder paths cannot traverse symbolic links, junctions, or other reparse points. Select the real folder path."
    }
    $parentItem = [System.IO.Directory]::GetParent($pathItem.FullName)
    if ($null -eq $parentItem) {
        break
    }
    $currentPath = $parentItem.FullName
}

$folderRoot = [System.IO.Path]::GetPathRoot($resolvedFolder)
if ($resolvedFolder.TrimEnd('\') -ieq $folderRoot.TrimEnd('\')) {
    throw "Select a project folder below the filesystem root; drive roots cannot be provisioned as project shares."
}
$resolvedFolder = $resolvedFolder.TrimEnd('\')
if ($ProfileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') { throw "Invalid profile ID." }
$base = [Uri]$BaseUrl
if ($base.Scheme -ne "http" -or $base.Host -notin @("127.0.0.1", "localhost", "::1")) {
    throw "Provisioning credentials are accepted only by the local loopback API."
}

$credentialRoot = Join-Path $env:LOCALAPPDATA "SF2AiS\AIClientProfiles"
$credentialPath = Join-Path $credentialRoot ($ProfileId + ".dpapi")
if (Test-Path -LiteralPath $credentialPath) {
    throw "Token profile '$ProfileId' already exists. Revoke/rotate it deliberately before retrying."
}

Write-Output "Provisioning only this project scope: $resolvedFolder"
Write-Output "Transport: remote HTTPS MCP; no Desktop Commander or local stdio plugin."
Write-Output "Enabled: project read, write, upload and download."
Write-Output "Disabled: host CLI, IDE, Git writes, tunnels, computer use and file deletion."
$approval = Read-Host "Confirm this exact project folder. Type PROVISION-PROJECT to continue"
if ($approval -cne "PROVISION-PROJECT") { throw "Provisioning cancelled." }

$null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/openapi.json") -Method Get -TimeoutSec 5
$adminUser = Read-Host "SF2AiS local administrator username"
$adminPassword = Read-Host "SF2AiS local administrator password" -AsSecureString
if ([string]::IsNullOrWhiteSpace($adminUser) -or -not $adminPassword -or $adminPassword.Length -eq 0) {
    throw "Administrator authentication was cancelled."
}
$credential = [System.Management.Automation.PSCredential]::new($adminUser, $adminPassword)
$pair = $credential.UserName + ":" + $credential.GetNetworkCredential().Password
$headers = @{ Authorization = "Basic " + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair)) }
$pair = $null
$adminPassword.Dispose()
$adminPassword = $null

$state = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/state") -Headers $headers -Method Get -TimeoutSec 10
if (-not $state.capabilities.remote_mcp -or -not $state.capabilities.workspace_api) {
    throw "The remote MCP workspace API is not available on this server build."
}
$matches = @($state.shares | Where-Object {
    [System.IO.Path]::GetFullPath([string]$_.folder).TrimEnd('\') -ieq $resolvedFolder
})
if ($matches.Count -gt 1) { throw "Duplicate project shares exist for this folder. Resolve them in the admin UI first." }
if ($matches.Count -eq 1) {
    $share = $matches[0]
    $shareId = [string]$share.id
    if (@($share.clients).Count -eq 0) {
        $settings = @{
            workspace_write_enabled = $true
            cli_enabled = $false
            ide_enabled = $false
            tunnel_enabled = $false
            computer_use_enabled = $false
            computer_use_observe_enabled = $false
            computer_use_control_enabled = $false
        } | ConvertTo-Json -Compress
        $null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId) -Headers $headers -Method Patch -ContentType "application/json" -Body $settings -TimeoutSec 10
    }
    elseif (
        -not $share.workspace_write_enabled -or
        $share.cli_enabled -or $share.ide_enabled -or $share.tunnel_enabled -or
        $share.computer_use_enabled -or $share.computer_use_observe_enabled -or $share.computer_use_control_enabled
    ) {
        throw "The existing share has unsafe capabilities or lacks the write gate. Review it before adding another AI identity."
    }
}
else {
    $shareBody = @{
        folder = $resolvedFolder
        workspace_write_enabled = $true
        cli_enabled = $false
        ide_enabled = $false
        tunnel_enabled = $false
    } | ConvertTo-Json -Compress
    $createdShare = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares") -Headers $headers -Method Post -ContentType "application/json" -Body $shareBody -TimeoutSec 10
    $shareId = [string]$createdShare.share.id
}

$clientId = $null
$token = $null
$stored = $false
try {
    $clientBody = @{ name = ("SF2AiS Remote AI Client - " + $ProfileId) } | ConvertTo-Json -Compress
    $createdClient = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients") -Headers $headers -Method Post -ContentType "application/json" -Body $clientBody -TimeoutSec 10
    $clientId = [string]$createdClient.client.id
    $token = [string]$createdClient.token
    if ($clientId -notmatch '^[0-9a-f-]{16,80}$' -or $token.Length -lt 32) {
        throw "SF2AiS returned an invalid client identity or token."
    }

    $tokenSecure = ConvertTo-SecureString -String $token -AsPlainText -Force
    $encryptedToken = ConvertFrom-SecureString -SecureString $tokenSecure
    New-Item -ItemType Directory -Force -Path $credentialRoot | Out-Null
    [System.IO.File]::WriteAllText($credentialPath, $encryptedToken, [System.Text.UTF8Encoding]::new($false))
    $tokenSecure.Dispose()
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
    $fileAcl = New-Object System.Security.AccessControl.FileSecurity
    $fileAcl.SetOwner($sid)
    $fileAcl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($sid, [System.Security.Principal.SecurityIdentifier]::new("S-1-5-18"), [System.Security.Principal.SecurityIdentifier]::new("S-1-5-32-544"))) {
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($principal, "FullControl", "Allow")
        $fileAcl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $credentialPath -AclObject $fileAcl
    $stored = $true

    $accessBody = @{
        project_access = @{ read = $true; write = $true; upload = $true; download = $true; deny = $false; rules = @() }
    } | ConvertTo-Json -Depth 6 -Compress
    $accessResult = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients/" + $clientId + "/project-access") -Headers $headers -Method Patch -ContentType "application/json" -Body $accessBody -TimeoutSec 10
    $granted = $accessResult.project_access
    if (-not ($granted.read -and $granted.write -and $granted.upload -and $granted.download) -or $granted.rules.Count -ne 0) {
        throw "SF2AiS did not confirm the requested project permissions."
    }

    $finalState = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/state") -Headers $headers -Method Get -TimeoutSec 10
    $finalShare = $finalState.shares | Where-Object { $_.id -eq $shareId } | Select-Object -First 1
    $finalClient = $finalShare.clients | Where-Object { $_.id -eq $clientId } | Select-Object -First 1
    if (-not $finalShare -or -not $finalClient -or -not $finalShare.workspace_write_enabled) {
        throw "SF2AiS did not confirm the share and client identity."
    }
    if (
        $finalShare.cli_enabled -or $finalShare.ide_enabled -or $finalShare.tunnel_enabled -or
        $finalShare.computer_use_enabled -or $finalShare.computer_use_observe_enabled -or $finalShare.computer_use_control_enabled
    ) {
        throw "A prohibited share capability is enabled."
    }
    if (
        $finalClient.permissions.cli -or $finalClient.permissions.ide -or
        $finalClient.permissions.git_stage -or $finalClient.permissions.git_commit -or $finalClient.permissions.git_push -or
        $finalClient.permissions.tunnel -or $finalClient.permissions.computer_use -or
        $finalClient.permissions.computer_use_observe -or $finalClient.permissions.computer_use_control
    ) {
        throw "A prohibited client capability is enabled."
    }
}
catch {
    if ($clientId) {
        try {
            $null = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + "/api/desktop/shares/" + $shareId + "/clients/" + $clientId) -Headers $headers -Method Delete -TimeoutSec 10
        } catch {
            Write-Warning "Automatic client revocation failed. Revoke client $clientId in the SF2AiS admin UI."
        }
    }
    if ($stored -and (Test-Path -LiteralPath $credentialPath)) {
        Remove-Item -LiteralPath $credentialPath -Force
    }
    throw
}
finally {
    if ($adminPassword -is [System.Security.SecureString]) {
        $adminPassword.Dispose()
    }
    $adminPassword = $null
    $headers = $null
    $credential = $null
    $token = $null
    $encryptedToken = $null
}

Write-Output "SF2AiS remote MCP identity provisioned successfully."
Write-Output "Project folder: $resolvedFolder"
Write-Output "Share ID: $shareId"
Write-Output "Client ID: $clientId"
Write-Output "Token profile: $ProfileId (Windows DPAPI; token never displayed)"
Write-Output "Connect only to the HTTPS MCP endpoint: https://YOUR_HOSTNAME/mcp"
Write-Output "No Desktop Commander, local plugin, host CLI, IDE or computer-use access was granted."
