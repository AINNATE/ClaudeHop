# Gỡ ClaudeHop: thoát tray, xoá thư mục cài, shortcut, mục tự mở khi đăng nhập và mục PATH.
# Dữ liệu (%APPDATA%\ClaudeHop: đăng nhập đã lưu của các tài khoản) được giữ lại, trừ khi có -RemoveData.
# Không đụng vào dữ liệu của Claude Desktop.
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA "Programs\ClaudeHop"),
    [switch]$RemoveData
)
$ErrorActionPreference = "Stop"
Get-Process ClaudeHopTray -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500

Remove-Item -Force (Join-Path ([Environment]::GetFolderPath("Programs")) "ClaudeHop.lnk") -ErrorAction SilentlyContinue
Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "ClaudeHop" -ErrorAction SilentlyContinue

if (Test-Path $InstallDir) {
    $target = (Resolve-Path $InstallDir).Path
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath) {
        $parts = @($userPath -split ";" | Where-Object { $_ -and $_ -ne $target })
        [Environment]::SetEnvironmentVariable("Path", ($parts -join ";"), "User")
    }
    Remove-Item -Recurse -Force $target
    Write-Output "Removed $target"
}
# Thư mục tạm của lần tự cập nhật dở dang (UpdateInstaller), nếu còn.
foreach ($suffix in ".new", ".previous", ".unpack") {
    Remove-Item -Recurse -Force ($InstallDir.TrimEnd("\") + $suffix) -ErrorAction SilentlyContinue
}

if ($RemoveData) {
    $data = Join-Path $env:APPDATA "ClaudeHop"
    Remove-Item -Recurse -Force $data -ErrorAction SilentlyContinue
    # Lựa chọn ngôn ngữ (UserDefaults suite "ClaudeHop").
    Remove-Item -Force (Join-Path $env:LOCALAPPDATA "ClaudeHop.plist") -ErrorAction SilentlyContinue
    Write-Output "Removed $data"
} else {
    Write-Output "Kept saved accounts in $(Join-Path $env:APPDATA 'ClaudeHop') (use -RemoveData to delete them)."
}
