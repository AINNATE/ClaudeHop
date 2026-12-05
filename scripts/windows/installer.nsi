; Bộ cài ClaudeHop-<version>-windows-x64-setup.exe (NSIS), build bằng scripts/make-download-packages.sh.
; Chỉ là vỏ bọc gói zip Windows đã build và ký trên CI: giải nén vào thư mục tạm rồi chạy install.ps1
; (cài cho người dùng hiện tại, không cần admin), nên hành vi cài giống hệt hướng dẫn trong README.
;   makensis -DVERSION=1.1.0 -DSRCDIR=<thư mục giải nén zip> -DOUTFILE=<đường dẫn exe> installer.nsi
Unicode true
RequestExecutionLevel user
SetCompressor /SOLID lzma

!ifndef VERSION | SRCDIR | OUTFILE
  !error "Pass -DVERSION=, -DSRCDIR= and -DOUTFILE="
!endif

!include "MUI2.nsh"

Name "ClaudeHop ${VERSION}"
OutFile "${OUTFILE}"
; install.ps1 tự chọn %LOCALAPPDATA%\Programs\ClaudeHop; NSIS không ghi file nào ngoài thư mục tạm.
InstallDir "$LOCALAPPDATA\Programs\ClaudeHop"
ShowInstDetails show

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "ClaudeHop"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "FileDescription" "ClaudeHop ${VERSION} Setup"
VIAddVersionKey "CompanyName" "ClaudeHop"
VIAddVersionKey "LegalCopyright" "Apache License 2.0"

!define MUI_ICON "${SRCDIR}/ClaudeHop.ico"
!define MUI_ABORTWARNING
!define MUI_COMPONENTSPAGE_NODESC
!define MUI_FINISHPAGE_TEXT "ClaudeHop is installed in $LOCALAPPDATA\Programs\ClaudeHop and is running in the system tray.$\r$\n$\r$\nTo uninstall, run uninstall.ps1 from that folder."

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_LANGUAGE "English"

Var InstallFlags

; Các section tuỳ chọn chạy trước section cài (ẩn) và chỉ ghép cờ cho install.ps1.
Section "Start ClaudeHop when I sign in to Windows" SecLaunchAtLogin
  StrCpy $InstallFlags "$InstallFlags -LaunchAtLogin"
SectionEnd

Section /o "Add the claudehop command to PATH" SecAddToPath
  StrCpy $InstallFlags "$InstallFlags -AddToPath"
SectionEnd

Section "-Install"
  SetOutPath "$PLUGINSDIR\package"
  File /r "${SRCDIR}/*"
  DetailPrint "Running install.ps1$InstallFlags"
  nsExec::ExecToLog 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\package\install.ps1"$InstallFlags'
  Pop $0
  ; Thư mục làm việc phải rời $PLUGINSDIR để NSIS xoá được thư mục tạm khi thoát.
  SetOutPath "$TEMP"
  StrCmp $0 "0" +3
    MessageBox MB_ICONSTOP "ClaudeHop could not be installed (install.ps1 exited with $0). See the details above."
    Abort
SectionEnd
