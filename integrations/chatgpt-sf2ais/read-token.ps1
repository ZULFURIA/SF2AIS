$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Security -ErrorAction Stop
$profileId = if ($env:SF2AIS_PROFILE_ID) { $env:SF2AIS_PROFILE_ID } else { "default" }
if ($profileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') { throw "SF2AiS profile ID is invalid." }
$credentialPath = Join-Path (Join-Path $env:LOCALAPPDATA "SF2AiS\AIClientProfiles") ($profileId + ".dpapi")
if (-not (Test-Path -LiteralPath $credentialPath -PathType Leaf)) {
    $legacy = Join-Path (Join-Path $env:LOCALAPPDATA "SF2AiS\ChatGPTPluginProfile") ($profileId + ".dpapi")
    if (Test-Path -LiteralPath $legacy) { $credentialPath = $legacy }
}
if (-not (Test-Path -LiteralPath $credentialPath -PathType Leaf)) { throw "SF2AiS token profile '$profileId' is not configured." }
$encrypted = [System.IO.File]::ReadAllText($credentialPath).Trim()
if (-not $encrypted.StartsWith("DPAPI1:")) { throw "Stored SF2AiS credential format is unsupported; reprovision the client." }
$protectedBytes = [Convert]::FromBase64String($encrypted.Substring(7))
$plainBytes = [System.Security.Cryptography.ProtectedData]::Unprotect($protectedBytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
try { [Console]::Out.Write([System.Text.Encoding]::UTF8.GetString($plainBytes)) }
finally {
    [Array]::Clear($plainBytes, 0, $plainBytes.Length)
    [Array]::Clear($protectedBytes, 0, $protectedBytes.Length)
}
