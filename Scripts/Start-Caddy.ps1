param(
  [Parameter(Mandatory=$true)][string]$CaddyExe,
  [Parameter(Mandatory=$true)][string]$Caddyfile,
  [string]$WorkingDirectory = 'C:\SF2AIS'
)
$ErrorActionPreference='Stop'
if(-not (Test-Path $CaddyExe -PathType Leaf)){throw 'Caddy executable not found.'}
if(-not (Test-Path $Caddyfile -PathType Leaf)){throw 'Caddyfile not found.'}
& $CaddyExe validate --config $Caddyfile --adapter caddyfile
if($LASTEXITCODE -ne 0){throw 'Caddy configuration validation failed.'}
$existing=@(Get-CimInstance Win32_Process -Filter "Name='caddy.exe'" -ErrorAction SilentlyContinue | Where-Object {$_.CommandLine -like "*$Caddyfile*"})
if($existing.Count -gt 0){Write-Output "Caddy is already running with the configured file (PID $($existing[0].ProcessId)).";exit 0}
$logs=Join-Path $env:LOCALAPPDATA 'SF2AiS\logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
Start-Process -FilePath $CaddyExe -ArgumentList @('run','--config',$Caddyfile,'--adapter','caddyfile') -WorkingDirectory $WorkingDirectory -RedirectStandardOutput (Join-Path $logs 'caddy.log') -RedirectStandardError (Join-Path $logs 'caddy-error.log') -WindowStyle Hidden | Out-Null
Write-Output 'Caddy reverse proxy started.'