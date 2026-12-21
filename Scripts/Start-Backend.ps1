param([switch]$NoWait, [switch]$RestartManaged, [switch]$StopManaged)
$ErrorActionPreference = 'Stop'
if ($RestartManaged -and $StopManaged) { throw 'Choose either -RestartManaged or -StopManaged, not both.' }
$runtimeRoot = Join-Path $env:LOCALAPPDATA 'SF2AiS'
$serverRoot = Join-Path $runtimeRoot 'server'
$venvPython = Join-Path $runtimeRoot 'venv\Scripts\python.exe'
$dataRoot = Join-Path $runtimeRoot 'data'
$logsRoot = Join-Path $runtimeRoot 'logs'
$pidFile = Join-Path $runtimeRoot 'backend.pid'
$port = 8000
New-Item -ItemType Directory -Force -Path $dataRoot,$logsRoot | Out-Null
if (-not (Test-Path $venvPython)) { throw "SF2AiS Python environment is missing. Re-run the installer." }
if (-not (Test-Path (Join-Path $serverRoot 'main.py'))) { throw "SF2AiS backend files are missing. Re-run the installer." }
$env:CONFIG_PATH = Join-Path $dataRoot 'config.json'
Set-Location $serverRoot

function Test-Sf2AiSApi {
  try {
    $response = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$port/openapi.json" -TimeoutSec 3
    if ($response.StatusCode -ne 200) { return $false }
    $spec = $response.Content | ConvertFrom-Json
    return ([string]$spec.info.title -match 'SF2AiS')
  } catch { return $false }
}

$listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique)
foreach ($listenerPid in $listeners) {
  $owner = Get-CimInstance Win32_Process -Filter "ProcessId = $listenerPid" -ErrorAction SilentlyContinue
  if (-not $owner) { throw "Port $port is occupied by an unverified process (PID $listenerPid)." }
  $parent = if ($owner.ParentProcessId) { Get-CimInstance Win32_Process -Filter "ProcessId = $($owner.ParentProcessId)" -ErrorAction SilentlyContinue } else { $null }

  # A venv Python launcher can spawn a child using the base Python executable.
  # Verify both command lines and the exact managed venv parent before treating
  # that child as our service; never stop an arbitrary Python listener.
  $managedOwner = ($owner.ExecutablePath -ieq $venvPython -and $owner.CommandLine -match 'uvicorn\s+main:app')
  $managedChild = (
    $owner.CommandLine -match 'uvicorn\s+main:app' -and
    $owner.CommandLine -match '--host\s+127\.0\.0\.1' -and
    $owner.CommandLine -match '--port\s+8000' -and
    $parent -and
    $parent.ExecutablePath -ieq $venvPython -and
    $parent.CommandLine -match 'uvicorn\s+main:app'
  )
  if ($managedOwner -or $managedChild) {
    if ($StopManaged) {
      Write-Output "Stopping the verified managed SF2AiS backend (PID $listenerPid) before replacing application files."
      Stop-Process -Id $listenerPid -Force -ErrorAction Stop
      if ($managedChild) { Stop-Process -Id $parent.ProcessId -Force -ErrorAction SilentlyContinue }
      $released = $false
      for ($i=0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        if (-not (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) { $released = $true; break }
      }
      if (-not $released) { throw "The managed backend did not release port $port after stop was requested." }
      Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
      continue
    }
    if (-not $RestartManaged) {
      if (Test-Sf2AiSApi) {
        Set-Content -Path $pidFile -Value $listenerPid -Encoding ascii
        if (-not $NoWait) { Write-Output "SF2AiS backend is already healthy (PID $listenerPid)." }
        exit 0
      }
      throw "The SF2AiS backend process exists but its API health check failed. Review $logsRoot."
    }

    Write-Output "Restarting the verified managed SF2AiS backend (PID $listenerPid) to activate the installed version."
    Stop-Process -Id $listenerPid -Force -ErrorAction Stop
    if ($managedChild) { Stop-Process -Id $parent.ProcessId -Force -ErrorAction SilentlyContinue }
    $released = $false
    for ($i=0; $i -lt 30; $i++) {
      Start-Sleep -Milliseconds 500
      if (-not (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) { $released = $true; break }
    }
    if (-not $released) { throw "The managed backend did not release port $port after restart was requested." }
    Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
    continue
  }

  $legacyPython = 'C:\SF2AIS\.venv\Scripts\python.exe'
  $legacyOwner = ($owner.ExecutablePath -ieq $legacyPython -and $owner.CommandLine -match 'uvicorn\s+main:app')
  $legacyChild = (
    $owner.CommandLine -match 'uvicorn\s+main:app' -and
    $owner.CommandLine -match '--host\s+127\.0\.0\.1' -and
    $owner.CommandLine -match '--port\s+8000' -and
    $parent -and
    $parent.ExecutablePath -ieq $legacyPython -and
    $parent.CommandLine -match 'uvicorn\s+main:app'
  )
  if ($legacyOwner -or $legacyChild) {
    Write-Output "Stopping the verified previous C:\SF2AIS backend process tree for the managed upgrade."
    Stop-Process -Id $listenerPid -Force -ErrorAction SilentlyContinue
    if ($legacyChild) { Stop-Process -Id $parent.ProcessId -Force -ErrorAction SilentlyContinue }
    $released = $false
    for ($i=0; $i -lt 20; $i++) {
      Start-Sleep -Milliseconds 500
      if (-not (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) { $released = $true; break }
    }
    if (-not $released) { throw "The verified previous backend did not release port $port." }
  } else {
    throw "Port $port is occupied by an unverified process ($($owner.ExecutablePath)). SF2AiS will not terminate it."
  }
}

if ($StopManaged) { Write-Output 'Verified managed backend is stopped.'; exit 0 }

$stdoutLog = Join-Path $logsRoot 'backend.log'
$stderrLog = Join-Path $logsRoot 'backend-error.log'
$process = Start-Process -FilePath $venvPython -ArgumentList @(
  '-m','uvicorn','main:app','--host','127.0.0.1','--port',"$port",
  '--proxy-headers','--forwarded-allow-ips','127.0.0.1'
) -WorkingDirectory $serverRoot -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog -WindowStyle Hidden -PassThru
Set-Content -Path $pidFile -Value $process.Id -Encoding ascii
if (-not $NoWait) {
  $healthy = $false
  for ($attempt=0; $attempt -lt 30; $attempt++) {
    Start-Sleep -Seconds 1
    if (Test-Sf2AiSApi) { $healthy = $true; break }
    if ($process.HasExited) { break }
  }
  if (-not $healthy) { throw "SF2AiS backend did not become healthy. Review $stderrLog." }
  Write-Output "SF2AiS backend is ready at http://127.0.0.1:$port (PID $($process.Id))."
}
