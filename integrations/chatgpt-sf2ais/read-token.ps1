$ErrorActionPreference = "Stop"
$profileId = if ($env:SF2AIS_PROFILE_ID) { $env:SF2AIS_PROFILE_ID } else { "default" }
if ($profileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') {
    throw "SF2AiS profile ID is invalid."
}
$credentialPath = Join-Path (Join-Path $env:LOCALAPPDATA "SF2AiS\AIClientProfiles") ($profileId + ".dpapi")
if (-not (Test-Path -LiteralPath $credentialPath)) {
    $legacy = Join-Path (Join-Path $env:LOCALAPPDATA "SF2AiS\ChatGPTPluginProfile") ($profileId + ".dpapi")
    if (Test-Path -LiteralPath $legacy) { $credentialPath = $legacy }
}
if (-not (Test-Path -LiteralPath $credentialPath -PathType Leaf)) {
    throw "SF2AiS token profile '$profileId' is not configured. Run store-token.ps1 -ProfileId $profileId."
}
$encrypted = [System.IO.File]::ReadAllText($credentialPath).Trim()
if (-not $encrypted) { throw "Stored SF2AiS credential is empty." }
$secure = ConvertTo-SecureString -String $encrypted
$pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
    [Console]::Out.Write([Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer))
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    if ($secure) { $secure.Dispose() }
}
