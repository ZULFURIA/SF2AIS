param(
    [string]$ProfileId = "creodevo-workspace"
)
$ErrorActionPreference = "Stop"
if ($ProfileId -notmatch '^[a-z0-9][a-z0-9-]{0,47}$') { throw "Invalid profile ID." }
$credentialPath = Join-Path (Join-Path $env:LOCALAPPDATA "SF2AiS\AIClientProfiles") ($ProfileId + ".dpapi")
if (-not (Test-Path -LiteralPath $credentialPath)) {
    $legacy = Join-Path (Join-Path $env:LOCALAPPDATA "SF2AiS\ChatGPTPluginProfile") ($ProfileId + ".dpapi")
    if (Test-Path -LiteralPath $legacy) { $credentialPath = $legacy }
}
if (-not (Test-Path -LiteralPath $credentialPath -PathType Leaf)) { throw "Token profile not found." }

$encrypted = [System.IO.File]::ReadAllText($credentialPath).Trim()
$secure = ConvertTo-SecureString -String $encrypted
$pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
$token = $null
try {
    $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    if ($token.Length -lt 32) { throw "Stored token is invalid." }
    Set-Clipboard -Value $token
    Write-Output "The SF2AiS bearer token has been copied to the clipboard."
    Write-Output "Paste it only into the approved HTTPS MCP connector credential field. Do not paste it into chat."
    Write-Output "Clear the clipboard after connector setup."
}
finally {
    if ($pointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
    if ($secure) { $secure.Dispose() }
    $token = $null
}
