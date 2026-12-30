; vphone-windows installer (NSIS 3). Build with installer\build.ps1, which makes the package
; folder first and passes SRC, VERSION and OUT.
;
; Installs for the current user only, so it needs no administrator rights. It does not contain
; iOS or any Apple file: the first start asks for the VM folder the user made themselves.

Unicode true
SetCompressor /SOLID lzma
SetCompressorDictSize 32
RequestExecutionLevel user

!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!ifndef SRC
  !define SRC "..\dist\vphone-windows"
!endif
!ifndef OUT
  !define OUT "..\dist\vphone-windows-${VERSION}-setup.exe"
!endif

!define APP "vphone-cellular"
!define UNKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP}"
!define PS "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe"
!define PSARGS "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File"

Name "${APP} ${VERSION} Beta 2"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\${APP}"
InstallDirRegKey HKCU "Software\${APP}" "InstallDir"
VIProductVersion "${VERSION}.2"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "FileDescription" "${APP} installer"
VIAddVersionKey "FileVersion" "${VERSION}.2"
VIAddVersionKey "LegalCopyright" "MIT (launcher); QEMU and bundled libraries under their own licences"

!include "MUI2.nsh"
!include "FileFunc.nsh"
!define MUI_ICON "..\app\vphone.ico"
!define MUI_UNICON "..\app\vphone.ico"
!define MUI_ABORTWARNING
!ifdef UPDATE_ONLY
!define MUI_WELCOMEPAGE_TEXT "Update vphone-cellular 0.6.1 Beta 1 to Beta 2.$\r$\n$\r$\nShut down all virtual phones and close the app and phone maker before continuing. Leave Beta 1 installed.$\r$\n$\r$\nThis updates the launcher, maker scripts and guide. Your existing phones and device list stay in place.$\r$\n$\r$\nUse Phones > Performance... to change memory and CPU limits. Making an iOS 26 phone is optional."
!else
!define MUI_WELCOMEPAGE_TEXT "Install vphone-cellular 0.6.1 Beta 2. Shut down all virtual phones and close the app and phone maker first.$\r$\n$\r$\nAlready using Beta 1? Keep its installation folder. Your existing phones stay in place.$\r$\n$\r$\nThis includes the Windows emulator and launcher. iOS is downloaded separately only when you make a new phone. A simulated SIM provides no real radio or calls."
!endif
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "notice.txt"
!ifndef UPDATE_ONLY
!insertmacro MUI_PAGE_DIRECTORY
!endif
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_SHOWREADME "$INSTDIR\CELLULAR.txt"
!define MUI_FINISHPAGE_SHOWREADME_TEXT "Read the Cellular quick start"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Install"
!ifdef UPDATE_ONLY
  ReadRegStr $0 HKCU "Software\${APP}" "InstallDir"
  StrCmp $0 "" needfull
  StrCpy $INSTDIR "$0"
  IfFileExists "$INSTDIR\vphone-cellular.ps1" 0 needfull
  IfFileExists "$INSTDIR\bin\qemu-system-aarch64.exe" 0 needfull
  IfFileExists "$INSTDIR\maker\python\python.exe" 0 needfull
  IfFileExists "$INSTDIR\maker\vphone_make.py" 0 needfull
  ReadRegStr $0 HKCU "${UNKEY}" "DisplayVersion"
  StrCmp $0 "${VERSION}" +2
  StrCmp $0 "${VERSION} Beta 2" 0 needfull
  FileOpen $1 "$INSTDIR\VERSION" r
  IfErrors needfull
  FileRead $1 $2 5
  FileClose $1
  StrCmp $2 "${VERSION}" ours
  needfull:
  MessageBox MB_OK|MB_ICONSTOP "Could not find vphone-cellular 0.6.1 Beta 1. Use the complete Beta 2 installer." /SD IDOK
  Abort
!else
  ; This is a separate build. Never clean a standard vphone installation.
  IfFileExists "$INSTDIR\vphone-cellular.ps1" ours 0
  ${DirState} "$INSTDIR" $0
  StrCmp $0 "1" 0 ours
  StrCpy $INSTDIR "$INSTDIR\${APP}"
  IfFileExists "$INSTDIR\vphone-cellular.ps1" ours 0
  ${DirState} "$INSTDIR" $0
  StrCmp $0 "1" 0 ours
  MessageBox MB_OK|MB_ICONSTOP "Choose an empty directory for the Cellular beta." /SD IDOK
  Abort
!endif
  ours:
  IfFileExists "$INSTDIR\Disk.img" wrongfolder
  IfFileExists "$INSTDIR\config.plist" wrongfolder
  IfFileExists "$INSTDIR\.make\state.json" wrongfolder
  IfFileExists "$INSTDIR\bin\qemu-system-aarch64.exe" 0 copyfiles
  ; Opening the existing executable exclusively detects a running emulator.
  System::Call 'kernel32::CreateFileW(w "$INSTDIR\bin\qemu-system-aarch64.exe", i 0x40000000, i 0, p 0, i 3, i 0, p 0) p.r1'
  IntCmp $1 -1 busy
  System::Call 'kernel32::CloseHandle(p r1)'
  Goto copyfiles
  wrongfolder:
  MessageBox MB_OK|MB_ICONSTOP "This is a phone folder. Use the application directory." /SD IDOK
  Abort
  busy:
  MessageBox MB_OK|MB_ICONSTOP "Close the emulator and phone maker. Check that the application folder is writable and try again." /SD IDOK
  Abort
  copyfiles:
  SetOutPath "$INSTDIR"
  SetOverwrite on
!ifdef UPDATE_ONLY
  File "${SRC}\vphone.ps1"
  File "${SRC}\vphone-ctl.ps1"
  File "${SRC}\vphone-devices.ps1"
  File "${SRC}\vphone-make.ps1"
  File "${SRC}\vphone-cellular.ps1"
  File "${SRC}\CELLULAR.txt"
  SetOutPath "$INSTDIR\maker"
  File "${SRC}\maker\vphone_make.py"
  SetOutPath "$INSTDIR"
!else
  File /r "${SRC}\*"
!endif
  WriteUninstaller "$INSTDIR\uninstall.exe"

  CreateDirectory "$SMPROGRAMS\${APP}"
  CreateShortcut "$SMPROGRAMS\${APP}\${APP}.lnk" "${PS}" '${PSARGS} "$INSTDIR\vphone.ps1" -Gui' "$INSTDIR\vphone.ico" 0
  CreateShortcut "$SMPROGRAMS\${APP}\Phones.lnk" "${PS}" '${PSARGS} "$INSTDIR\vphone.ps1" -Gui -ChooseVM' "$INSTDIR\vphone.ico" 0
  CreateShortcut "$SMPROGRAMS\${APP}\${APP} (safe mode).lnk" "${PS}" '${PSARGS} "$INSTDIR\vphone.ps1" -Gui -Safe' "$INSTDIR\vphone.ico" 0
  Delete "$SMPROGRAMS\${APP}\Choose VM folder.lnk"
  CreateShortcut "$SMPROGRAMS\${APP}\README.lnk" "$INSTDIR\README.txt"
  CreateShortcut "$SMPROGRAMS\${APP}\Uninstall.lnk" "$INSTDIR\uninstall.exe"

  WriteRegStr HKCU "Software\${APP}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNKEY}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${UNKEY}" "DisplayIcon" "$INSTDIR\vphone.ico"
  WriteRegStr HKCU "${UNKEY}" "DisplayVersion" "${VERSION} Beta 2"
  WriteRegStr HKCU "${UNKEY}" "Publisher" "Cellular beta (independent build)"
  WriteRegStr HKCU "${UNKEY}" "URLInfoAbout" "https://atomsprout.com/vphone-windows/"
  WriteRegStr HKCU "${UNKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNKEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${UNKEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNKEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNKEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  ; Remove only what the installer put there. The user's VM folder lives elsewhere and is
  ; never touched; neither is anything else they may have put in the install folder.
  RMDir /r "$INSTDIR\bin"
  RMDir /r "$INSTDIR\share"
  RMDir /r "$INSTDIR\licenses"
  RMDir /r "$INSTDIR\docs"
  RMDir /r "$INSTDIR\maker"
  Delete "$INSTDIR\vphone.cmd"
  Delete "$INSTDIR\vphone.ps1"
  Delete "$INSTDIR\vphone-make.ps1"
  Delete "$INSTDIR\vphone-devices.ps1"
  Delete "$INSTDIR\wsl-tools.txt"
  Delete "$INSTDIR\vphone-transfer.ps1"
  Delete "$INSTDIR\vphone-transfer-ui.ps1"
  Delete "$INSTDIR\vphone-glfix.ps1"
  Delete "$INSTDIR\vphone-ctl.ps1"
  Delete "$INSTDIR\vphone-cellular.ps1"
  Delete "$INSTDIR\CELLULAR.txt"
  Delete "$INSTDIR\vphone-window-control.cs"
  Delete "$INSTDIR\controls\Thumb stick and buttons.txt"
  Delete "$INSTDIR\controls\Drive.txt"
  RMDir "$INSTDIR\controls"
  Delete "$INSTDIR\frames\iphone-16\Black.png"
  Delete "$INSTDIR\frames\iphone-16\Red.png"
  Delete "$INSTDIR\frames\iphone-16\Pink.png"
  Delete "$INSTDIR\frames\iphone-16\Teal.png"
  Delete "$INSTDIR\frames\iphone-16\Ultramarine.png"
  Delete "$INSTDIR\frames\iphone-16\White.png"
  Delete "$INSTDIR\frames\iphone-16\CC0.txt"
  Delete "$INSTDIR\frames\iphone-16\SOURCE.txt"
  RMDir "$INSTDIR\frames\iphone-16"
  RMDir "$INSTDIR\frames"
  Delete "$INSTDIR\vphoned.py"
  Delete "$INSTDIR\vphone.ico"
  Delete "$INSTDIR\VERSION"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\README.txt"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  RMDir /r "$SMPROGRAMS\${APP}"
  Delete "$APPDATA\${APP}\vm-folder.txt"
  Delete "$APPDATA\${APP}\phones.txt"
  Delete "$APPDATA\${APP}\making.txt"
  Delete "$APPDATA\${APP}\two-phones.txt"
  Delete "$APPDATA\${APP}\running.json"
  Delete "$APPDATA\${APP}\running\*.json"
  RMDir "$APPDATA\${APP}\running"
  Delete "$APPDATA\${APP}\performance\*.json"
  RMDir "$APPDATA\${APP}\performance"
  Delete "$APPDATA\${APP}\window.json"
  RMDir "$APPDATA\${APP}"
  DeleteRegKey HKCU "${UNKEY}"
  DeleteRegKey HKCU "Software\${APP}"
SectionEnd
