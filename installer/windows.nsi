; NSIS Modern UI 2 Installer for LaTeXaP (Windows 10/11 x64 — Native Rust + DirectX 12 / Vulkan)
; Builds `LaTeXaP-Windows-x64-Setup.exe` both on Windows CI (`windows-latest`) and on macOS (`brew install makensis`).

!include "MUI2.nsh"

!ifndef APP_VERSION
  !define APP_VERSION "0.7.0"
!endif
!ifndef DIST_DIR
  !define DIST_DIR "..\build\windows-dist\LaTeXaP"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "..\build\LaTeXaP-Windows-x64-Setup.exe"
!endif

Name "LaTeXaP ${APP_VERSION}"
OutFile "${OUT_FILE}"
Unicode True
InstallDir "$LOCALAPPDATA\Programs\LaTeXaP"
InstallDirRegKey HKCU "Software\LaTeXaP" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!define MUI_ICON "..\Resources\AppIcon.ico"
!define MUI_UNICON "..\Resources\AppIcon.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\LaTeXaP.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Launch LaTeXaP Studio"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

Section "LaTeXaP Studio (Required)" SecMain
  SectionIn RO
  SetOutPath "$INSTDIR"

  File "${DIST_DIR}\LaTeXaP.exe"
  File "${DIST_DIR}\tectonic.exe"
  File "${DIST_DIR}\AppIcon.ico"
  File "${DIST_DIR}\README.md"

  WriteRegStr HKCU "Software\LaTeXaP" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  ; Start Menu & Desktop Shortcuts
  CreateDirectory "$SMPROGRAMS\LaTeXaP"
  CreateShortcut "$SMPROGRAMS\LaTeXaP\LaTeXaP.lnk" "$INSTDIR\LaTeXaP.exe" "" "$INSTDIR\AppIcon.ico" 0
  CreateShortcut "$SMPROGRAMS\LaTeXaP\Uninstall LaTeXaP.lnk" "$INSTDIR\Uninstall.exe"
  CreateShortcut "$DESKTOP\LaTeXaP.lnk" "$INSTDIR\LaTeXaP.exe" "" "$INSTDIR\AppIcon.ico" 0

  ; Windows Add/Remove Programs Registration
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "DisplayName" "LaTeXaP — LaTeX3 Studio"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "Publisher" "LaTeXaP Contributors"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "URLInfoAbout" "https://github.com/jameslloyd/LaTeXaP"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "DisplayIcon" "$INSTDIR\AppIcon.ico"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP" "NoRepair" 1
SectionEnd

Section "Uninstall"
  Delete "$INSTDIR\LaTeXaP.exe"
  Delete "$INSTDIR\tectonic.exe"
  Delete "$INSTDIR\AppIcon.ico"
  Delete "$INSTDIR\README.md"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"

  Delete "$SMPROGRAMS\LaTeXaP\LaTeXaP.lnk"
  Delete "$SMPROGRAMS\LaTeXaP\Uninstall LaTeXaP.lnk"
  RMDir "$SMPROGRAMS\LaTeXaP"
  Delete "$DESKTOP\LaTeXaP.lnk"

  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LaTeXaP"
  DeleteRegKey HKCU "Software\LaTeXaP"
SectionEnd
