; Per-user Windows installer for a Mind app (no admin rights).
; Same file in every app; the app is named on the command line:
;   makensis /DAPP_NAME=GameMind /DAPP_VERSION=0.25.0 /DSRC_DIR=build\windows /DOUT_FILE=GameMind-0.25.0-windows-x64-setup.exe tools\windows\installer.nsi
; Optional: /DAPP_PUBLISHER="Sean Cheren" (default), /DICON_FILE=path.ico
; SRC_DIR holds <APP_NAME>.exe and COPYRIGHT.txt (the exe is the Godot export, icon inside).
;
; Install:   %LOCALAPPDATA%\Programs\<APP_NAME>, a Start menu shortcut in the GameMind folder, an HKCU Uninstall entry.
;            Upgrades in place over an older setup or a bare exe copied to the same folder.
; Uninstall: removes only the files this setup put there (and the folder if then empty) and the shortcut.
;            Never touches user data (%APPDATA%\Godot\app_userdata\... or the app's custom user dir).
; Switches:  /S silent, /D=dir install folder (last switch), /UPDATE start the app again after the install
;            (the in-app updater runs "setup /S /UPDATE").
; A running copy of the app (from the install folder) is asked to close, then ended after 15 s.

Unicode true
SetCompressor /SOLID lzma
RequestExecutionLevel user

!ifndef APP_NAME
  !error "pass /DAPP_NAME=..."
!endif
!ifndef APP_VERSION
  !error "pass /DAPP_VERSION=x.y.z"
!endif
!ifndef SRC_DIR
  !error "pass /DSRC_DIR=folder holding the exe"
!endif
!define MENU_FOLDER "GameMind"  ; Start menu folder shared by the games (GameMind, BoardMind, QuipMind, JestMind)
!ifndef OUT_FILE
  !define OUT_FILE "${APP_NAME}-${APP_VERSION}-windows-x64-setup.exe"
!endif
!ifndef APP_PUBLISHER
  !define APP_PUBLISHER "Sean Cheren"
!endif
!define APP_EXE "${APP_NAME}.exe"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_NAME}"

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

Name "${APP_NAME}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\${APP_NAME}"
InstallDirRegKey HKCU "${UNINST_KEY}" "InstallLocation"
BrandingText "${APP_NAME} ${APP_VERSION}"
VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey "ProductName" "${APP_NAME}"
VIAddVersionKey "CompanyName" "${APP_PUBLISHER}"
VIAddVersionKey "FileDescription" "${APP_NAME} setup"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
VIAddVersionKey "ProductVersion" "${APP_VERSION}"
!ifdef ICON_FILE
  !define MUI_ICON "${ICON_FILE}"
  !define MUI_UNICON "${ICON_FILE}"
!endif

!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

; Asks the app in $INSTDIR to close (it saves on close), waits up to 15 s, then ends it.
!macro CloseApp un
Function ${un}CloseApp
  System::Call 'Kernel32::SetEnvironmentVariable(t "MIND_APP_EXE", t "$INSTDIR\${APP_EXE}")'
  ; NSIS is 32-bit: only the 64-bit PowerShell (Sysnative) can read another 64-bit process path.
  StrCpy $1 "$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
  ${IfNot} ${FileExists} $1
    StrCpy $1 "powershell.exe"
  ${EndIf}
  nsExec::Exec `"$1" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$$p=@(Get-Process -Name '${APP_NAME}' -ErrorAction SilentlyContinue | Where-Object { $$_.Path -eq $$env:MIND_APP_EXE }); foreach($$x in $$p){ [void]$$x.CloseMainWindow() }; $$end=(Get-Date).AddSeconds(15); while((Get-Date) -lt $$end -and ($$p | Where-Object { -not $$_.HasExited })){ Start-Sleep -Milliseconds 250 }; foreach($$x in $$p){ if(-not $$x.HasExited){ $$x.Kill(); $$x.WaitForExit(5000) | Out-Null } }"`
  Pop $0
FunctionEnd
!macroend
!insertmacro CloseApp ""
!insertmacro CloseApp "un."

Section "Install"
  SetShellVarContext current
  Call CloseApp
  SetOutPath "$INSTDIR"
  File "${SRC_DIR}\${APP_EXE}"
  File /nonfatal "${SRC_DIR}\COPYRIGHT.txt"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  CreateDirectory "$SMPROGRAMS\${MENU_FOLDER}"
  Delete "$SMPROGRAMS\${APP_NAME}.lnk"  ; the old root shortcut of an older setup
  CreateShortcut "$SMPROGRAMS\${MENU_FOLDER}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0

  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\${APP_EXE}"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" $0
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1

  ; /UPDATE: the in-app updater started this silent install; bring the app back.
  ${GetParameters} $R0
  ClearErrors
  ${GetOptions} $R0 "/UPDATE" $R1
  ${IfNot} ${Errors}
    Exec '"$INSTDIR\${APP_EXE}"'
  ${EndIf}
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Call un.CloseApp
  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\COPYRIGHT.txt"
  Delete "$SMPROGRAMS\${MENU_FOLDER}\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\${APP_NAME}.lnk"  ; old root shortcut, if still there
  RMDir "$SMPROGRAMS\${MENU_FOLDER}"  ; only when empty: the other games share it
  DeleteRegKey HKCU "${UNINST_KEY}"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"  ; only when empty: anything else in the folder is not ours
SectionEnd
