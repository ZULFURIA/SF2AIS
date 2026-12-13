$ErrorActionPreference='Continue'
$runtimeRoot=Join-Path $env:LOCALAPPDATA 'SF2AiS'
$venvPython=Join-Path $runtimeRoot 'venv\Scripts\python.exe'
$runKey='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
Remove-ItemProperty -Path $runKey -Name 'SF2AiS Backend' -ErrorAction SilentlyContinue
Remove-ItemProperty -Path $runKey -Name 'SF2AiS Caddy Reverse Proxy' -ErrorAction SilentlyContinue
if(Test-Path $venvPython){
  Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object {$_.ExecutablePath -eq $venvPython -and $_.CommandLine -match 'uvicorn\s+main:app'} |
    ForEach-Object {Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue}
}
Get-CimInstance Win32_Process -Filter "Name='caddy.exe'" -ErrorAction SilentlyContinue |
  Where-Object {$_.CommandLine -like '*C:\SF2AIS\Caddyfile*'} |
  ForEach-Object {Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue}
Remove-Item (Join-Path $runtimeRoot 'backend.pid') -Force -ErrorAction SilentlyContinue
Write-Output 'SF2AiS startup entries stopped. Runtime configuration, shares, credentials, audit data and logs were preserved.'