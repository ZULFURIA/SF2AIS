!macro customHeader
!ifndef BUILD_UNINSTALLER
  !include "LogicLib.nsh"
  !include "nsDialogs.nsh"
  Var SF2AiSStartupDialog
  Var SF2AiSStartupCheckbox
  Var SF2AiSStartAtLogin
  Var SF2AiSTransactionScript
  Var SF2AiSTransactionStarted
  Var SF2AiSTransactionPath

  Function SF2AiSRunTransaction
    Exch $1
    nsExec::ExecToStack '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$SF2AiSTransactionScript" -Action "$1" -InstallPath "$INSTDIR"'
    Pop $0
    Pop $1
    StrCmp $0 "0" sf2ais_transaction_ok
    MessageBox MB_ICONSTOP|MB_OK "SF2AiS installer recovery action failed. Do not delete the rollback snapshot. Review the installer log and recover manually before retrying."
    Abort
    sf2ais_transaction_ok:
  FunctionEnd

  Function SF2AiSBeginTransaction
    StrCmp $SF2AiSTransactionStarted "1" 0 sf2ais_begin_new
    StrCmp $SF2AiSTransactionPath "$INSTDIR" sf2ais_begin_done
    Push "Cancel"
    Call SF2AiSRunTransaction
    StrCpy $SF2AiSTransactionStarted "0"
    sf2ais_begin_new:
    Push "Begin"
    Call SF2AiSRunTransaction
    StrCpy $SF2AiSTransactionStarted "1"
    StrCpy $SF2AiSTransactionPath "$INSTDIR"
    sf2ais_begin_done:
  FunctionEnd

  Function .onVerifyInstDir
    StrCmp $SF2AiSTransactionPath "$INSTDIR" sf2ais_verify_done
    IfFileExists "$SF2AiSTransactionPath\resources\app.asar" 0 sf2ais_new_target
    MessageBox MB_ICONEXCLAMATION|MB_OK "An existing SF2AiS installation was detected. Keep its current folder so the upgrade can be rolled back safely."
    StrCpy $INSTDIR "$SF2AiSTransactionPath"
    Abort
    sf2ais_new_target:
    Push "Cancel"
    Call SF2AiSRunTransaction
    StrCpy $SF2AiSTransactionStarted "0"
    Call SF2AiSBeginTransaction
    sf2ais_verify_done:
  FunctionEnd

  Function SF2AiSStartupPageCreate
    nsDialogs::Create 1018
    Pop $SF2AiSStartupDialog
    ${If} $SF2AiSStartupDialog == error
      Abort
    ${EndIf}
    ${NSD_CreateLabel} 0 0 100% 22u "Choose whether the SF2AiS desktop app should start automatically when you sign in. You can change this later in System Settings."
    Pop $0
    ${NSD_CreateCheckbox} 0 34u 100% 14u "Start SF2AiS when I sign in to Windows"
    Pop $SF2AiSStartupCheckbox
    ${NSD_SetState} $SF2AiSStartupCheckbox ${BST_UNCHECKED}
    nsExec::ExecToStack '"$SYSDIR\schtasks.exe" /Query /TN "Sf2AiS Probe"'
    Pop $0
    Pop $1
    ${If} $0 == 0
      ${NSD_SetState} $SF2AiSStartupCheckbox ${BST_CHECKED}
    ${Else}
      ReadRegStr $0 HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "Sf2AiSProbe"
      ${If} $0 != ""
        ${NSD_SetState} $SF2AiSStartupCheckbox ${BST_CHECKED}
      ${EndIf}
    ${EndIf}
    nsDialogs::Show
  FunctionEnd

  Function SF2AiSStartupPageLeave
    ${NSD_GetState} $SF2AiSStartupCheckbox $SF2AiSStartAtLogin
  FunctionEnd

  Page custom SF2AiSStartupPageCreate SF2AiSStartupPageLeave

  Function .onInstFailed
    Push "Rollback"
    Call SF2AiSRunTransaction
  FunctionEnd

!endif
!macroend

!macro customInit
  InitPluginsDir
  File /oname=$PLUGINSDIR\Installer-Transaction.ps1 "${PROJECT_DIR}\scripts\Installer-Transaction.ps1"
  StrCpy $SF2AiSTransactionScript "$PLUGINSDIR\Installer-Transaction.ps1"
  Call SF2AiSBeginTransaction
!macroend

!macro customInstall
  Call SF2AiSBeginTransaction
  DetailPrint "Configuring the SF2AiS backend and browser workspace..."
  nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\resources\backend\Scripts\Install-Backend.ps1" -BackendRoot "$INSTDIR\resources\backend"'
  Pop $0
  StrCmp $0 "0" sf2ais_backend_ready
  MessageBox MB_ICONSTOP|MB_OK "Backend setup failed. SF2AiS is restoring the previous desktop installation and startup registrations."
  Push "Rollback"
  Call SF2AiSRunTransaction
  Abort

  sf2ais_backend_ready:
  DetailPrint "Applying the selected SF2AiS sign-in startup preference..."
  ${If} $SF2AiSStartAtLogin == ${BST_CHECKED}
    nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\scripts\Startup-win.ps1" -AppPath "$INSTDIR\SF2AiS Secure AI Workspace.exe" -AppDir "$INSTDIR" -ConfigDir "$PROFILE\.sf2ais-probe"'
  ${Else}
    nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\scripts\Startup-win.ps1" -Disable'
  ${EndIf}
  Pop $1
  StrCmp $1 "0" sf2ais_startup_reconciled
  MessageBox MB_ICONEXCLAMATION|MB_OK "SF2AiS installed, but the selected sign-in startup preference could not be applied. You can change it later in System Settings."
  sf2ais_startup_reconciled:
  Push "Commit"
  Call SF2AiSRunTransaction
!macroend

!macro customUnInstall
  DetailPrint "Removing SF2AiS startup entries and stopping managed services while preserving user data..."
  IfFileExists "$INSTDIR\resources\scripts\Startup-win.ps1" 0 sf2ais_uninstall_backend
  nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\scripts\Startup-win.ps1" -Disable'
  Pop $0
  sf2ais_uninstall_backend:
  IfFileExists "$INSTDIR\resources\backend\Scripts\Uninstall-Backend.ps1" 0 sf2ais_uninstall_done
  nsExec::ExecToLog '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$INSTDIR\resources\backend\Scripts\Uninstall-Backend.ps1"'
  Pop $0
  sf2ais_uninstall_done:
!macroend
