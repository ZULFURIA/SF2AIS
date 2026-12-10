param(
    [string]$ProfileId = "default"
)
$ErrorActionPreference = "Stop"
if ($ProfileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') {
    throw "ProfileId must be 1-48 lowercase letters, digits or hyphens and start with a letter/digit."
}
$token = Read-Host -Prompt "Paste the dedicated SF2AiS client token for profile '$ProfileId' (input is hidden)" -AsSecureString
if ($token.Length -lt 32) {
    throw "Token is too short. Create a dedicated SF2AiS per-client token first."
}

$root = Join-Path $env:LOCALAPPDATA "SF2AiS\AIClientProfiles"
$credentialPath = Join-Path $root ($ProfileId + ".dpapi")
New-Item -ItemType Directory -Path $root -Force | Out-Null

$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$directoryAcl = New-Object System.Security.AccessControl.DirectorySecurity
$directoryAcl.SetOwner($sid)
$directoryAcl.SetAccessRuleProtection($true, $false)
$directoryRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
    $sid, "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow"
)
[void]$directoryAcl.AddAccessRule($directoryRule)
Set-Acl -LiteralPath $root -AclObject $directoryAcl

$encrypted = ConvertFrom-SecureString -SecureString $token
[System.IO.File]::WriteAllText($credentialPath, $encrypted, [System.Text.UTF8Encoding]::new($false))

$fileAcl = New-Object System.Security.AccessControl.FileSecurity
$fileAcl.SetOwner($sid)
$fileAcl.SetAccessRuleProtection($true, $false)
$fileRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
    $sid, "FullControl", "Allow"
)
[void]$fileAcl.AddAccessRule($fileRule)
Set-Acl -LiteralPath $credentialPath -AclObject $fileAcl

Write-Output "SF2AiS token stored with Windows DPAPI for the current Windows account."
Write-Output "Profile: $ProfileId"
Write-Output "Credential file: $credentialPath"
