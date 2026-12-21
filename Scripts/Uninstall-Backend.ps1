# Remove only SF2AiS-owned startup entries and verified backend processes.
# Runtime configuration, shares, credentials, audit data and logs are preserved.
$ErrorActionPreference = 'Continue'
$runtimeRoot = Join-Path $env:LOCALAPPDATA 'SF2AiS'
$venvPython = Join-Path $runtimeRoot 'venv\Scripts\python.exe'
$legacyPython = 'C:\SF2AIS\.venv\Scripts\python.exe'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

Remove-ItemProperty -Path $runKey -Name 'SF2AiS Backend' -ErrorAction SilentlyContinue
Remove-ItemProperty -Path $runKey -Name 'SF2AiS Caddy Reverse Proxy' -ErrorAction SilentlyContinue

# The venv launcher may spawn a base-Python child that owns the listening socket.
# Verify the expected command line, loopback binding, port and exact parent path
# before stopping either process. Unknown listeners are deliberately left alone.
try {
  $listeners = @(Get-NetTCPConnection -State Listen -LocalPort 8000 -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty OwningProcess -Unique)
  foreach ($listenerPid in $listeners) {
    $owner = Get-CimInstance Win32_Process -Filter "ProcessId = $listenerPid" -ErrorAction SilentlyContinue
    if (-not $owner) { continue }
    $parent = if ($owner.ParentProcessId) {
      Get-CimInstance Win32_Process -Filter "ProcessId = $($owner.ParentProcessId)" -ErrorAction SilentlyContinue
    } else { $null }

    $managedOwner = ($owner.ExecutablePath -ieq $venvPython -and $owner.CommandLine -match 'uvicorn\s+main:app')
    $managedChild = (
      $owner.CommandLine -match 'uvicorn\s+main:app' -and
      $owner.CommandLine -match '--host\s+127\.0\.0\.1' -and
      $owner.CommandLine -match '--port\s+8000' -and
      $parent -and
      $parent.ExecutablePath -ieq $venvPython -and
      $parent.CommandLine -match 'uvicorn\s+main:app'
    )
    $legacyOwner = ($owner.ExecutablePath -ieq $legacyPython -and $owner.CommandLine -match 'uvicorn\s+main:app')
    $legacyChild = (
      $owner.CommandLine -match 'uvicorn\s+main:app' -and
      $owner.CommandLine -match '--host\s+127\.0\.0\.1' -and
      $owner.CommandLine -match '--port\s+8000' -and
      $parent -and
      $parent.ExecutablePath -ieq $legacyPython -and
      $parent.CommandLine -match 'uvicorn\s+main:app'
    )

    if ($managedChild -or $legacyChild) {
      Stop-Process -Id $listenerPid -Force -ErrorAction SilentlyContinue
      Stop-Process -Id $parent.ProcessId -Force -ErrorAction SilentlyContinue
      Write-Output "Stopped the verified SF2AiS backend process tree (listener PID $listenerPid)."
    } elseif ($managedOwner -or $legacyOwner) {
      Stop-Process -Id $listenerPid -Force -ErrorAction SilentlyContinue
      Write-Output "Stopped the verified SF2AiS backend process (PID $listenerPid)."
    } else {
      Write-Warning "Port 8000 is owned by an unverified process (PID $listenerPid); it was left running."
    }
  }
} catch {
  Write-Warning "Could not verify or stop the SF2AiS backend process: $($_.Exception.Message)"
}

Get-CimInstance Win32_Process -Filter "Name='caddy.exe'" -ErrorAction SilentlyContinue |
  Where-Object { $_.CommandLine -like '*C:\SF2AIS\Caddyfile*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

Remove-Item (Join-Path $runtimeRoot 'backend.pid') -Force -ErrorAction SilentlyContinue
Write-Output 'SF2AiS startup entries stopped. Runtime configuration, shares, credentials, audit data and logs were preserved.'
