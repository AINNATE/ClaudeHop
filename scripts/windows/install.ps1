# Cài ClaudeHop cho người dùng hiện tại (không cần quyền admin), chạy từ thư mục giải nén của zip:
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 [-LaunchAtLogin] [-AddToPath] [-NoStart]
# Chép vào %LOCALAPPDATA%\Programs\ClaudeHop, tạo shortcut trong Start Menu, rồi mở tray.
# -LaunchAtLogin: tự mở khi đăng nhập Windows. -AddToPath: thêm thư mục cài vào PATH (để gọi claudehop).
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA "Programs\ClaudeHop"),
    [switch]$LaunchAtLogin,
    [switch]$AddToPath,
    [switch]$NoStart
)
$ErrorActionPreference = "Stop"
$source = $PSScriptRoot
if (-not (Test-Path (Join-Path $source "ClaudeHopTray.exe"))) {
    throw "ClaudeHopTray.exe not found next to install.ps1 (run it from the unzipped ClaudeHop folder)"
}

Get-Process ClaudeHopTray -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500

New-Item -ItemType Directory -Force $InstallDir | Out-Null
$target = (Resolve-Path $InstallDir).Path
if ($target -ne (Resolve-Path $source).Path) {
    Copy-Item -Recurse -Force (Join-Path $source "*") $target
}
$tray = Join-Path $target "ClaudeHopTray.exe"

$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath("Programs")) "ClaudeHop.lnk"))
$shortcut.TargetPath = $tray
$shortcut.WorkingDirectory = $target
$shortcut.IconLocation = Join-Path $target "ClaudeHop.ico"
$shortcut.Description = "Switch between Claude Desktop accounts"
$shortcut.Save()

$run = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
if ($LaunchAtLogin) {
    Set-ItemProperty -Path $run -Name "ClaudeHop" -Value "`"$tray`""
}

if ($AddToPath) {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $parts = @($userPath -split ";" | Where-Object { $_ })
    if (-not ($parts -contains $target)) {
        [Environment]::SetEnvironmentVariable("Path", (($parts + $target) -join ";"), "User")
        Write-Output "Added $target to the user PATH (open a new terminal to use claudehop)."
    }
}

Write-Output "Installed: $target"
if (-not $NoStart) { Start-Process $tray }
