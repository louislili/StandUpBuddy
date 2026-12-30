Unicode true
!include "MUI2.nsh"
!include "StrFunc.nsh"
${StrRep}
Name "StandUpBuddy"
OutFile "../dist/StandUpBuddy-Windows-Setup.exe"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\StandUpBuddy"
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
Section
  SetOutPath "$INSTDIR"
  File index.html
  File app.js
  File ../dist/bundle.js
  File Apache-2.0.txt
  File NOTICE.txt
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  ReadRegStr $0 HKLM "Software\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe" ""
  StrCmp $0 "" 0 edge
  StrCpy $0 "$PROGRAMFILES32\Microsoft\Edge\Application\msedge.exe"
  IfFileExists "$0" edge fallback
  edge:
  ${StrRep} $1 "$INSTDIR" "\" "/"
  CreateShortcut "$DESKTOP\StandUpBuddy.lnk" "$0" '--app="file:///$1/index.html"'
  CreateShortcut "$SMPROGRAMS\StandUpBuddy.lnk" "$0" '--app="file:///$1/index.html"'
  Goto register
  fallback:
  CreateShortcut "$DESKTOP\StandUpBuddy.lnk" "$INSTDIR\index.html"
  CreateShortcut "$SMPROGRAMS\StandUpBuddy.lnk" "$INSTDIR\index.html"
  register:
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\StandUpBuddy" "DisplayName" "StandUpBuddy"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\StandUpBuddy" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd
Section "Uninstall"
  Delete "$DESKTOP\StandUpBuddy.lnk"
  Delete "$SMPROGRAMS\StandUpBuddy.lnk"
  Delete "$INSTDIR\index.html"
  Delete "$INSTDIR\app.js"
  Delete "$INSTDIR\bundle.js"
  Delete "$INSTDIR\Apache-2.0.txt"
  Delete "$INSTDIR\NOTICE.txt"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\StandUpBuddy"
SectionEnd
