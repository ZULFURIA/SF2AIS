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
$releasesRoot = Join-Path $runtimeRoot 'releases'
$rollbackRoot = Join-Path $runtimeRoot 'rollback'
$logPath = Join-Path $logsRoot 'installer.log'
New-Item -ItemType Directory -Force -Path $runtimeRoot,$serverRoot,$dataRoot,$logsRoot,$releasesRoot,$rollbackRoot | Out-Null
$hadBackendMain = Test-Path (Join-Path $serverRoot 'main.py')
$hadServer = $hadBackendMain -or (Test-Path (Join-Path $serverRoot '.env')) -or (@(Get-ChildItem -LiteralPath $serverRoot -Force -ErrorAction SilentlyContinue).Count -gt 0)
$hadVenv = Test-Path (Join-Path $venvRoot 'Scripts\python.exe')
$backupPath = $null
$transactionStarted = $false
$startupRunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$startupRunSnapshot = @{}
foreach ($name in @('SF2AiS Backend','SF2AiS Caddy Reverse Proxy')) {
  $value = Get-ItemProperty -Path $startupRunKey -Name $name -ErrorAction SilentlyContinue
  $startupRunSnapshot[$name] = if ($value) { [string]$value.$name } else { $null }
}
Start-Transcript -Path $logPath -Append | Out-Null
try {
  # Rollback copies can contain the backend .env file, so restrict access before creating them.
  $rollbackIdentity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
  & icacls.exe $rollbackRoot /inheritance:r /grant:r "$($rollbackIdentity):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /T /C | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Could not secure the backend rollback directory.' }
  if (-not (Test-Path (Join-Path $BackendRoot 'main.py'))) { throw "Backend package not found at $BackendRoot." }

  # Snapshot the previous executable backend and Python environment before mutating either.
  # Runtime data, credentials, shares, audit records, logs and release artifacts are excluded.
  if ($hadServer -or $hadVenv) {
    $backupPath = Join-Path $rollbackRoot ('backend-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $backupPath | Out-Null
    if ($hadServer) {
      New-Item -ItemType Directory -Force -Path (Join-Path $backupPath 'server') | Out-Null
      & robocopy $serverRoot (Join-Path $backupPath 'server') /E /COPY:DAT /DCOPY:DAT /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
      if ($LASTEXITCODE -ge 8) { throw "Could not snapshot the existing backend files (robocopy exit $LASTEXITCODE)." }
    }
    if ($hadVenv) {
      New-Item -ItemType Directory -Force -Path (Join-Path $backupPath 'venv') | Out-Null
      & robocopy $venvRoot (Join-Path $backupPath 'venv') /E /COPY:DAT /DCOPY:DAT /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
      if ($LASTEXITCODE -ge 8) { throw "Could not snapshot the existing Python environment (robocopy exit $LASTEXITCODE)." }
    }
    Write-Output "Created backend rollback snapshot at $backupPath."
  }
  if ($hadBackendMain -and $hadVenv) {
    $stopScript = Join-Path $BackendRoot 'Scripts\Start-Backend.ps1'
    $powershellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path $stopScript)) { throw 'The backend process controller is missing; refusing to replace live backend files.' }
    & $powershellExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $stopScript -StopManaged
    if ($LASTEXITCODE -ne 0) { throw 'The existing backend could not be safely stopped before its files were replaced.' }
  }
  $transactionStarted = $true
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
  & $powershell -NoProfile -ExecutionPolicy Bypass -File $startScript -RestartManaged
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

  # Keep the three most recent executable snapshots for controlled recovery.
  if ($backupPath -and (Test-Path $backupPath)) {
    try {
      $oldBackups = @(Get-ChildItem -LiteralPath $rollbackRoot -Directory | Sort-Object LastWriteTime -Descending | Select-Object -Skip 3)
      foreach ($oldBackup in $oldBackups) { Remove-Item -LiteralPath $oldBackup.FullName -Recurse -Force }
    } catch { Write-Warning "Could not prune old rollback snapshots: $($_.Exception.Message)" }
  }
  Write-Output "Backend installed and healthy at http://127.0.0.1:8000. Runtime configuration and audit data are stored under $runtimeRoot."
  if (-not $NoBrowser) { Start-Process 'http://127.0.0.1:8000/' }
} catch {
  $installFailure = $_
  Write-Warning ("Backend installation failed: " + $installFailure.Exception.Message)
  $rollbackStopFailed = $false
  if ($transactionStarted -and (Test-Path (Join-Path $serverRoot 'main.py')) -and (Test-Path (Join-Path $venvRoot 'Scripts\python.exe'))) {
    $rollbackStopScript = Join-Path $BackendRoot 'Scripts\Start-Backend.ps1'
    $rollbackPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (Test-Path $rollbackStopScript) {
      & $rollbackPowerShell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $rollbackStopScript -StopManaged
      if ($LASTEXITCODE -ne 0) { $rollbackStopFailed = $true; Write-Warning 'Could not safely stop the newly installed backend; preserving files and rollback snapshot.' }
    } else {
      $rollbackStopFailed = $true
      Write-Warning 'Backend stop controller is missing; preserving files and rollback snapshot.'
    }
  }
  if ($transactionStarted -and $backupPath -and (Test-Path $backupPath)) {
    Write-Warning "Backend installation failed. Restoring the previous executable snapshot from $backupPath."
    $rollbackFailed = $rollbackStopFailed
    if (-not $rollbackFailed) {
      foreach ($component in @(@{Name='server';WasPresent=$hadServer;Target=$serverRoot},@{Name='venv';WasPresent=$hadVenv;Target=$venvRoot})) {
      $saved = Join-Path $backupPath $component.Name
      try {
        if ($component.WasPresent -and (Test-Path $saved)) {
          New-Item -ItemType Directory -Force -Path $component.Target | Out-Null
          & robocopy $saved $component.Target /MIR /COPY:DAT /DCOPY:DAT /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
          if ($LASTEXITCODE -ge 8) { throw "Restore copy failed (robocopy exit $LASTEXITCODE)." }
        } elseif (-not $component.WasPresent -and (Test-Path $component.Target)) {
          Remove-Item -LiteralPath $component.Target -Recurse -Force
        }
      } catch {
        $rollbackFailed = $true
        Write-Warning "Could not restore $($component.Name): $($_.Exception.Message)"
      }
      }
    }
    try {
      New-Item -ItemType Directory -Force -Path $startupRunKey | Out-Null
      foreach ($name in $startupRunSnapshot.Keys) {
        if ($null -eq $startupRunSnapshot[$name]) {
          Remove-ItemProperty -Path $startupRunKey -Name $name -ErrorAction SilentlyContinue
        } else {
          Set-ItemProperty -Path $startupRunKey -Name $name -Value $startupRunSnapshot[$name]
        }
      }
    } catch { $rollbackFailed = $true; Write-Warning "Could not restore startup registry entries: $($_.Exception.Message)" }
    if ($hadBackendMain -and $hadVenv -and -not $rollbackFailed) {
      try {
        $restoreStart = Join-Path $serverRoot 'Scripts\Start-Backend.ps1'
        $powershellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        & $powershellExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $restoreStart -RestartManaged
        if ($LASTEXITCODE -ne 0) { throw "Restored backend did not restart (exit $LASTEXITCODE)." }
      } catch { $rollbackFailed = $true; Write-Warning "Restored backend health could not be confirmed: $($_.Exception.Message)" }
    }
    if ($rollbackFailed) {
      Write-Warning "Automatic rollback was incomplete. Preserve snapshot $backupPath and inspect $logPath before attempting another update."
    } else {
      Write-Warning 'Previous backend files and Python environment were restored. Runtime data and credentials were not modified.'
    }
  } else {
    if ($transactionStarted -and -not $rollbackStopFailed) {
      # On a first install there is no previous executable state to restore.
      # Remove only the application-code and venv directories created by this attempt.
      if (-not $hadServer -and (Test-Path $serverRoot)) {
        Remove-Item -LiteralPath $serverRoot -Recurse -Force
      }
      if (-not $hadVenv -and (Test-Path $venvRoot)) {
        Remove-Item -LiteralPath $venvRoot -Recurse -Force
      }
      try {
        New-Item -ItemType Directory -Force -Path $startupRunKey | Out-Null
        foreach ($name in $startupRunSnapshot.Keys) {
          if ($null -eq $startupRunSnapshot[$name]) {
            Remove-ItemProperty -Path $startupRunKey -Name $name -ErrorAction SilentlyContinue
          } else {
            Set-ItemProperty -Path $startupRunKey -Name $name -Value $startupRunSnapshot[$name]
          }
        }
      } catch { Write-Warning "Could not restore first-install startup entries: $($_.Exception.Message)" }
    } elseif ($rollbackStopFailed) {
      Write-Warning 'First-install cleanup was skipped because the managed backend could not be stopped safely.'
    }
    Write-Warning 'No complete previous executable snapshot was available. Runtime data, credentials and logs were not removed.'
  }
  throw $installFailure
} finally {
  Stop-Transcript | Out-Null
}
