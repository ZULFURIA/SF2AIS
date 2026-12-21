[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateSet('Begin','Commit','Rollback','Cancel')][string]$Action,
  [Parameter(Mandatory)][string]$InstallPath
)
$ErrorActionPreference = 'Stop'
$runtime = Join-Path $env:LOCALAPPDATA 'SF2AiS'
$rollbackRoot = Join-Path $runtime 'rollback'
$journalPath = Join-Path $rollbackRoot 'desktop-transaction.json'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runNames = @('SF2AiS Backend','SF2AiS Caddy Reverse Proxy','Sf2AiSProbe')
if (-not (Test-Path $rollbackRoot)) { New-Item -ItemType Directory -Force -Path $rollbackRoot | Out-Null }
function Save-Journal($value) {
  $tmp = "$journalPath.tmp"
  $value | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding UTF8
  Move-Item -LiteralPath $tmp -Destination $journalPath -Force
}
function Restore-RunEntries($j) {
  New-Item -ItemType Directory -Force -Path $runKey | Out-Null
  foreach ($name in $runNames) {
    $saved = $j.runEntries.$name
    if ($null -eq $saved) { Remove-ItemProperty -Path $runKey -Name $name -ErrorAction SilentlyContinue }
    else { Set-ItemProperty -Path $runKey -Name $name -Value ([string]$saved) }
  }
}
function Restore-Task($j) {
  $current = Get-ScheduledTask -TaskName 'Sf2AiS Probe' -ErrorAction SilentlyContinue
  $currentXml = if ($current) { Export-ScheduledTask -TaskName 'Sf2AiS Probe' } else { $null }
  if ([string]$currentXml -eq [string]$j.taskXml) { return }
  if ($j.taskXml) {
    Register-ScheduledTask -TaskName 'Sf2AiS Probe' -Xml ([string]$j.taskXml) -Force | Out-Null
  } else {
    Unregister-ScheduledTask -TaskName 'Sf2AiS Probe' -Confirm:$false -ErrorAction SilentlyContinue
  }
}
switch ($Action) {
  'Begin' {
    if (Test-Path $journalPath) {
      $old = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
      if ($old.state -eq 'committed') {
        Remove-Item -LiteralPath $journalPath -Force
      } else {
        Write-Output 'Recovering an interrupted SF2AiS desktop installer transaction...'
        & $PSCommandPath -Action Rollback -InstallPath $InstallPath
        if (-not $?) { throw "Automatic recovery failed. Preserve the pending journal at $journalPath." }
      }
    }
    $full = [IO.Path]::GetFullPath($InstallPath).TrimEnd('\')
    $driveRoot = [IO.Path]::GetPathRoot($full).TrimEnd('\')
    if ($full -eq $driveRoot -or $full.Length -lt 8) { throw 'Refusing to snapshot an unsafe installation path.' }
    if (Test-Path -LiteralPath $full) {
      $item = Get-Item -LiteralPath $full -Force
      if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Installation path is a reparse point; refusing to snapshot it.' }
    }
    $id = 'desktop-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N')
    $snapshot = Join-Path $rollbackRoot $id
    New-Item -ItemType Directory -Force -Path $snapshot | Out-Null
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    & icacls.exe $snapshot /inheritance:r /grant:r "$($identity):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /T /C | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not secure the desktop rollback snapshot.' }
    $existed = Test-Path -LiteralPath $full
    if ($existed) {
      & robocopy $full (Join-Path $snapshot 'app') /E /COPY:DAT /DCOPY:DAT /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
      if ($LASTEXITCODE -ge 8) { throw "Desktop snapshot failed (robocopy exit $LASTEXITCODE)." }
    }
    $entries = @{}
    foreach ($name in $runNames) {
      $value = Get-ItemProperty -Path $runKey -Name $name -ErrorAction SilentlyContinue
      $entries[$name] = if ($value) { [string]$value.$name } else { $null }
    }
    $task = Get-ScheduledTask -TaskName 'Sf2AiS Probe' -ErrorAction SilentlyContinue
    $taskXml = if ($task) { Export-ScheduledTask -TaskName 'Sf2AiS Probe' } else { $null }
    $j = [ordered]@{
      schema = 1; state = 'prepared'; installPath = $full; installExisted = $existed
      snapshotPath = $snapshot; runEntries = $entries; taskXml = $taskXml
      createdAt = (Get-Date).ToUniversalTime().ToString('o')
      note = 'Desktop snapshot excludes user data and backend runtime; backend installer has a separate synchronous rollback.'
    }
    Save-Journal $j
    Write-Output "Desktop rollback snapshot prepared: $snapshot"
  }
  'Commit' {
    if (-not (Test-Path $journalPath)) { throw 'No active desktop installer transaction exists.' }
    $j = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
    $j.state = 'committed'
    Save-Journal $j
    Remove-Item -LiteralPath $journalPath -Force
    $snapshots = @(Get-ChildItem -LiteralPath $rollbackRoot -Directory | Where-Object Name -Like 'desktop-*' | Sort-Object LastWriteTime -Descending)
    foreach ($old in ($snapshots | Select-Object -Skip 3)) { Remove-Item -LiteralPath $old.FullName -Recurse -Force }
    Write-Output 'Desktop installer transaction committed.'
  }
  'Cancel' {
    if (Test-Path $journalPath) {
      $j = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
      if ($j.state -eq 'prepared') {
        Remove-Item -LiteralPath $j.snapshotPath -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $journalPath -Force
      }
    }
    Write-Output 'Unstarted installer transaction cancelled.'
  }
  'Rollback' {
    if (-not (Test-Path $journalPath)) { Write-Output 'No pending desktop transaction; rollback is already complete.'; break }
    $j = Get-Content -LiteralPath $journalPath -Raw | ConvertFrom-Json
    if ($j.state -eq 'committed') { Remove-Item -LiteralPath $journalPath -Force; break }
    $target = [string]$j.installPath
    $snapshotApp = Join-Path ([string]$j.snapshotPath) 'app'
    if ($j.installExisted) {
      if (-not (Test-Path -LiteralPath $snapshotApp)) { throw "Rollback snapshot is missing; preserving current install and journal: $snapshotApp" }
      New-Item -ItemType Directory -Force -Path $target | Out-Null
      & robocopy $snapshotApp $target /MIR /COPY:DAT /DCOPY:DAT /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
      if ($LASTEXITCODE -ge 8) { throw "Desktop restore failed (robocopy exit $LASTEXITCODE); snapshot retained." }
    } elseif (Test-Path -LiteralPath $target) {
      Remove-Item -LiteralPath $target -Recurse -Force
    }
    Restore-RunEntries $j
    Restore-Task $j
    Remove-Item -LiteralPath $journalPath -Force
    Write-Output 'Desktop files and prior startup registrations restored. Backend runtime recovery remains governed by its own installer snapshot.'
  }
}
