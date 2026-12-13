!macro customInstall
  DetailPrint "Configuring the SF2AiS backend and browser workspace..."
  nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\resources\backend\Scripts\Install-Backend.ps1" -BackendRoot "$INSTDIR\resources\backend"'
  Pop $0
  StrCmp $0 "0" sf2ais_backend_ready
  MessageBox MB_ICONEXCLAMATION|MB_OK "The desktop application installed, but automatic backend setup did not finish. The setup log is in %LOCALAPPDATA%\SF2AiS\logs\installer.log. Re-run the installer after resolving the reported prerequisite or network issue."
  sf2ais_backend_ready:
!macroend

!macro customUnInstall
  DetailPrint "Removing SF2AiS startup entries and stopping managed services while preserving user data..."
  IfFileExists "$INSTDIR\resources\backend\Scripts\Uninstall-Backend.ps1" 0 sf2ais_uninstall_done
  nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\resources\backend\Scripts\Uninstall-Backend.ps1"'
  Pop $0
  sf2ais_uninstall_done:
!macroend
