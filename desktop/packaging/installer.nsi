; Yume installer. Installs for the current user only, so no administrator rights are needed.
Unicode true
Target amd64-unicode ; Yume itself is 64-bit
!include "MUI2.nsh"
Name "Yume"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\Yume"
InstallDirRegKey HKCU "Software\Yume" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "Yume"
VIAddVersionKey "FileDescription" "Yume installer"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "See the licenses folder"
!define UN "Software\Microsoft\Windows\CurrentVersion\Uninstall\Yume"
!define MUI_ICON "Yume.ico"
!define MUI_UNICON "Yume.ico"
!define MUI_WELCOMEFINISHPAGE_BITMAP "side.bmp"
!define MUI_FINISHPAGE_RUN "$INSTDIR\Yume.exe"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Yume" Main
  SectionIn RO
  again:
    ClearErrors
    Delete "$INSTDIR\engine\mpv.exe" ; its name up to 1.6.1
    Delete "$INSTDIR\engine\yume-player.exe"
    Delete "$INSTDIR\engine\libmpv-2.dll"
    Delete "$INSTDIR\Yume.exe"
    IfErrors 0 free
      MessageBox MB_RETRYCANCEL|MB_ICONINFORMATION "Yume is still open. Please close it, then choose Retry." /SD IDCANCEL IDRETRY again
      Abort
  free:
  SetOutPath "$INSTDIR"
  File "${SRC}\Yume.exe"
  File "${SRC}\README.txt"
  SetOutPath "$INSTDIR\engine"
  File "${SRC}\engine\libmpv-2.dll"
  File "${SRC}\engine\yume-core.exe"
  File "${SRC}\engine\yume-player.exe"
  File "${SRC}\engine\whisper-server.exe"
  File "${SRC}\engine\japanese.exe"
  File "${SRC}\engine\whisper-gpu.exe"
  File "${SRC}\engine\whisper-basic.exe"
  SetOutPath "$INSTDIR\art"
  File "${SRC}\art\*.*"
  SetOutPath "$INSTDIR\licenses"
  File "${SRC}\licenses\*.txt"
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\Yume.lnk" "$INSTDIR\Yume.exe"
  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, i 0, i 0)' ; Windows looks at the icons again
  WriteRegStr HKCU "Software\Yume" "InstallDir" "$INSTDIR"
  ; offer Yume under "Open with" without taking over any file type
  WriteRegStr HKCU "Software\Classes\Applications\Yume.exe" "FriendlyAppName" "Yume"
  WriteRegStr HKCU "Software\Classes\Applications\Yume.exe\shell\open\command" "" '"$INSTDIR\Yume.exe" "%1"'
  WriteRegStr HKCU "${UN}" "DisplayName" "Yume"
  WriteRegStr HKCU "${UN}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UN}" "DisplayIcon" "$INSTDIR\Yume.exe"
  WriteRegStr HKCU "${UN}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UN}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UN}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UN}" "NoModify" 1
  WriteRegDWORD HKCU "${UN}" "NoRepair" 1
  WriteRegDWORD HKCU "${UN}" "EstimatedSize" 235000
SectionEnd

Section "Desktop shortcut" Desk
  CreateShortcut "$DESKTOP\Yume.lnk" "$INSTDIR\Yume.exe"
SectionEnd

Section "Uninstall"
  Delete "$INSTDIR\Yume.exe"
  Delete "$INSTDIR\README.txt"
  Delete "$INSTDIR\engine\libmpv-2.dll"
  Delete "$INSTDIR\engine\yume-core.exe"
  Delete "$INSTDIR\engine\yume-player.exe"
  Delete "$INSTDIR\engine\whisper-server.exe"
  Delete "$INSTDIR\engine\japanese.exe"
  Delete "$INSTDIR\engine\whisper-gpu.exe"
  Delete "$INSTDIR\engine\whisper-basic.exe"
  RMDir "$INSTDIR\engine"
  Delete "$INSTDIR\art\*.*"
  RMDir "$INSTDIR\art"
  Delete "$INSTDIR\licenses\*.txt"
  RMDir "$INSTDIR\licenses"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\Yume.lnk"
  Delete "$DESKTOP\Yume.lnk"
  DeleteRegKey HKCU "${UN}"
  DeleteRegKey HKCU "Software\Yume"
  DeleteRegKey HKCU "Software\Classes\Applications\Yume.exe"
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Also delete your Yume settings and the downloaded subtitle models?" /SD IDNO IDNO keep
    RMDir /r "$LOCALAPPDATA\Yume\models"
    RMDir /r "$LOCALAPPDATA\Yume\player"
    RMDir /r "$LOCALAPPDATA\Yume\subtitles"
    RMDir /r "$LOCALAPPDATA\Yume\tools"
    RMDir /r "$LOCALAPPDATA\Yume\art"
    Delete "$LOCALAPPDATA\Yume\settings.json"
    Delete "$LOCALAPPDATA\Yume\window.json"
    Delete "$LOCALAPPDATA\Yume\log.txt"
    RMDir "$LOCALAPPDATA\Yume"
  keep:
SectionEnd
