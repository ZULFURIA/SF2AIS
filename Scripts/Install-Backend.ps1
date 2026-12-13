param(
  [string]$BackendRoot = (Join-Path $PSScriptRoot '..'),
  [switch]$NoBrowser
)
$ErrorActionPreference = 'Stop'
$runtimeRoot = Join-Path $env:LOCALAPPDATA 'SF2AiS'
$serverRoot = Join-Path $runtimeRoot 'server'
$venvRoot = Join-Path $runtimeRoot 'venv'
$dataRoot = Join-Path $runtimeRoot 'data'
$logsRoot = Join-Path $runtimeRoot 'logs'
$logPath = Join-Path $logsRoot 'installer.log'
New-Item -ItemType Directory -Force -Path $runtimeRoot,$serverRoot,$dataRoot,$logsRoot | Out-Null
Start-Transcript -Path $logPath -Append | Out-Null
try {
  if (-not (Test-Path (Join-Path $BackendRoot 'main.py'))) { throw "Backend package not found at $BackendRoot." }

  # Copy application assets only; never overwrite user runtime data.
  & robocopy $BackendRoot $serverRoot /E /NFL /NDL /NJH /NJS /NP /R:2 /W:1 /XD '.git' '.venv' '.venv-cua' 'node_modules' 'data' 'logs' '__pycache__' 'test-share' 'packaging' /XF '*.bak' '*.log' '.sf2ais-server.pid' | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Could not copy backend files (robocopy exit $LASTEXITCODE)." }

  # Migrate legacy state once; preserve the original files for rollback.
  $legacyData = 'C:\SF2AIS\data'
  foreach ($name in @('config.json','audit.jsonl')) {
    $source = Join-Path $legacyData $name
    $destination = Join-Path $dataRoot $name
    if (-not (Test-Path $destination) -and (Test-Path $source -PathType Leaf)) {
      Copy-Item -LiteralPath $source -Destination $destination
      Write-Output "Migrated existing SF2AiS $name into the managed data directory."
    }
  }
  $legacyEnv = 'C:\SF2AIS\.env'
  $serverEnv = Join-Path $serverRoot '.env'
  if (-not (Test-Path $serverEnv) -and (Test-Path $legacyEnv -PathType Leaf)) {
    Copy-Item -LiteralPath $legacyEnv -Destination $serverEnv
    Write-Output 'Migrated the existing local environment file; original preserved.'
  }
  if (-not (Test-Path $serverEnv)) {
    Copy-Item (Join-Path $serverRoot '.env.example') $serverEnv -ErrorAction SilentlyContinue
  }

  # Protect local credentials and share configuration.
  $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
  & icacls.exe $dataRoot /inheritance:r /grant:r "$($identity):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /T /C | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Could not apply secure permissions to the SF2AiS runtime data directory.' }

  # Prefer installed Python 3.12+; otherwise install official Python per-user.
  $basePython = $null
  if (Get-Command py.exe -ErrorAction SilentlyContinue) {
    try {
      $candidate = (& py.exe -3.12 -c "import sys;print(sys.executable)" 2>$null | Select-Object -First 1).Trim()
      if ($candidate -and (Test-Path $candidate)) { $basePython = $candidate }
    } catch {}
  }
  if (-not $basePython -and (Get-Command python.exe -ErrorAction SilentlyContinue)) {
    try {
      $candidate = (python.exe -c "import sys;print(sys.executable)" 2>$null | Select-Object -First 1).Trim()
      $version = python.exe -c "import sys;print('%s.%s'%sys.version_info[:2])" 2>$null
      if ($candidate -and (Test-Path $candidate) -and [version]$version -ge [version]'3.12') { $basePython = $candidate }
    } catch {}
  }
  if (-not $basePython) {
    $pythonHome = Join-Path $runtimeRoot 'python312'
    $pythonExe = Join-Path $pythonHome 'python.exe'
    if (-not (Test-Path $pythonExe)) {
      $installer = Join-Path $env:TEMP 'sf2ais-python-3.12.10-amd64.exe'
      [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
      Write-Output 'Downloading the official Python 3.12 installer from python.org...'
      Invoke-WebRequest -UseBasicParsing -Uri 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe' -OutFile $installer
      if ((Get-Item $installer).Length -lt 10000000) { throw 'The Python installer download is incomplete; refusing to execute it.' }
      $installResult = Start-Process -FilePath $installer -ArgumentList @('/quiet','InstallAllUsers=0','Include_launcher=0','Include_pip=1','PrependPath=0',"TargetDir=$pythonHome") -Wait -PassThru
      if ($installResult.ExitCode -ne 0 -or -not (Test-Path $pythonExe)) { throw "Python installation failed (exit $($installResult.ExitCode))." }
      Remove-Item $installer -Force -ErrorAction SilentlyContinue
    }
    $basePython = $pythonExe
  }

  if (-not (Test-Path (Join-Path $venvRoot 'Scripts\python.exe'))) {
    & $basePython -m venv $venvRoot
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the SF2AiS Python environment.' }
  }
  $python = Join-Path $venvRoot 'Scripts\python.exe'
  & $python -m pip install --disable-pip-version-check --upgrade pip
  if ($LASTEXITCODE -ne 0) { throw 'Could not prepare pip for the SF2AiS backend.' }
  & $python -m pip install --disable-pip-version-check -r (Join-Path $serverRoot 'requirements.txt')
  if ($LASTEXITCODE -ne 0) { throw 'Could not install the SF2AiS backend dependencies.' }

  # Per-user Run registration does not require administrator access or Task Scheduler ACLs.
  $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $startScript = Join-Path $serverRoot 'Scripts\Start-Backend.ps1'
  $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  New-Item -Path $runKey -Force | Out-Null
  $backendRun = '"' + $powershell + '" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $startScript + '" -NoWait'
  Set-ItemProperty -Path $runKey -Name 'SF2AiS Backend' -Value $backendRun
  & $powershell -NoProfile -ExecutionPolicy Bypass -File $startScript
  if ($LASTEXITCODE -ne 0) { throw 'The SF2AiS backend did not start successfully.' }

  # If a previous combined gateway task exists, preserve its Caddy reverse proxy separately.
  $legacyGateway = Get-ScheduledTask -TaskName 'SF2AiS Public Gateway Ready' -ErrorAction SilentlyContinue
  if ($legacyGateway -and [string]$legacyGateway.State -ne 'Disabled') {
    $caddyfile = 'C:\SF2AIS\Caddyfile'
    $oldCaddyTask = Get-ScheduledTask -TaskName 'SF2AiS Caddy Reverse Proxy' -ErrorAction SilentlyContinue
    $caddyExe = $null
    if ($oldCaddyTask -and $oldCaddyTask.Actions.Count -gt 0) { $caddyExe = $oldCaddyTask.Actions[0].Execute }
    if (-not $caddyExe -or -not (Test-Path $caddyExe)) {
      $caddyCommand = Get-Command caddy.exe -ErrorAction SilentlyContinue
      if ($caddyCommand) { $caddyExe = $caddyCommand.Source }
    }
    if ($caddyExe -and (Test-Path $caddyfile)) {
      & $caddyExe validate --config $caddyfile --adapter caddyfile
      if ($LASTEXITCODE -eq 0) {
        $caddyStart = Join-Path $serverRoot 'Scripts\Start-Caddy.ps1'
        $caddyRun = '"' + $powershell + '" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $caddyStart + '" -CaddyExe "' + $caddyExe + '" -Caddyfile "' + $caddyfile + '" -WorkingDirectory "C:\SF2AIS"'
        Set-ItemProperty -Path $runKey -Name 'SF2AiS Caddy Reverse Proxy' -Value $caddyRun
        & $powershell -NoProfile -ExecutionPolicy Bypass -File $caddyStart -CaddyExe $caddyExe -Caddyfile $caddyfile -WorkingDirectory 'C:\SF2AIS'
        if ($LASTEXITCODE -ne 0) { Write-Warning 'Caddy could not be started by the new startup entry; review its log.' }
        Write-Output 'Preserved the existing HTTPS reverse proxy as a separate per-user startup entry.'
      } else {
        Write-Warning 'The previous Caddy configuration did not validate. It was not started or changed.'
      }
    }
    try {
      & schtasks.exe /Change /TN '\SF2AiS Public Gateway Ready' /DISABLE | Out-Null
      if ($LASTEXITCODE -eq 0) { Write-Output 'Disabled the legacy combined gateway task.' }
      else { Write-Warning 'The legacy gateway task could not be disabled automatically; it may report an obsolete backend on next sign-in.' }
    } catch { Write-Warning 'The legacy gateway task could not be disabled automatically.' }
  }

  $dockerReady = $false
  if (Get-Command docker.exe -ErrorAction SilentlyContinue) {
    try { & docker.exe info *> $null; $dockerReady = ($LASTEXITCODE -eq 0) } catch {}
  }
  if ($dockerReady) {
    $sandboxScript = Join-Path $serverRoot 'Scripts\build-sandbox.ps1'
    if (Test-Path $sandboxScript) {
      Write-Output 'Docker is available; building the isolated SF2AiS workbench image...'
      & $powershell -NoProfile -ExecutionPolicy Bypass -File $sandboxScript
      if ($LASTEXITCODE -ne 0) { Write-Warning 'The backend is ready, but the Docker workbench image did not build. CLI remains unavailable until the Docker issue is resolved.' }
    }
  } else {
    Write-Output 'Docker Desktop/Engine was not detected or is not running. Core workspace features are installed; isolated CLI remains unavailable until Docker is installed and the workbench image is built.'
  }

  Write-Output "Backend installed and healthy at http://127.0.0.1:8000. Runtime configuration and audit data are stored under $runtimeRoot."
  if (-not $NoBrowser) { Start-Process 'http://127.0.0.1:8000/' }
} catch {
  Write-Error $_
  throw
} finally {
  Stop-Transcript | Out-Null
}