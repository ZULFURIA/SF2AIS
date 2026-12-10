param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Folder,
    [string]$ProfileId = "project-client",
    [string]$BaseUrl = "http://127.0.0.1:8000"
)
$ErrorActionPreference = "Stop"
$script = Join-Path (Split-Path -Parent $PSScriptRoot) "remote-mcp\provision-ai-client.ps1"
& $script -Folder $Folder -ProfileId $ProfileId -BaseUrl $BaseUrl
if ($LASTEXITCODE) { exit $LASTEXITCODE }