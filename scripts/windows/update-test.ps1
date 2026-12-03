# Test tự cập nhật trên Windows (workflow release chạy ở dry run; chạy được trên máy test). Dùng dữ liệu
# giả (CLAUDEHOP_DATA_DIR, CLAUDEHOP_CLAUDE_DATA_DIR) và feed release trên 127.0.0.1, không đụng GitHub.
# Bản A (build\windows\ClaudeHop) phải được build với một khoá thử nhúng trong BuildInfo
# (scripts/update-signing-key.sh public-key <key> > Resources/UpdatePublicKey.txt; scripts/stamp-version.sh).
#
#   update-test.ps1 -Prepare   tạo gói 9.9.0, 9.9.1, 9.9.2 (bản A + version.txt + file đánh dấu) trong -Feed;
#                              sau đó ký chúng: scripts/update-signing-key.sh sign <key> <feed>\*.zip
#   update-test.ps1 -Run       cài bản A vào thư mục tạm (đóng mọi ClaudeHopTray đang chạy), rồi:
#                              1. CLI `claudehop update --yes` khi tray đang chạy → 9.9.0, tray tự mở lại;
#                              2. tray: Check for Updates… → hộp thoại → Yes → 9.9.1, tray tự mở lại;
#                              3. gói có chữ ký sai (9.9.2) bị từ chối, thư mục cài không đổi.
param(
    [switch]$Prepare,
    [switch]$Run,
    [string]$Feed = (Join-Path $env:TEMP "claudehop-update-feed"),
    [string]$InstallDir = (Join-Path $env:TEMP "claudehop-update-test\ClaudeHop"),
    [int]$Port = 8765
)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$stage = Join-Path $root "build\windows\ClaudeHop"
$versions = @("9.9.0", "9.9.1", "9.9.2")

function Package-Name($version) { "ClaudeHop-$version-windows-x64.zip" }

if ($Prepare) {
    if (-not (Test-Path (Join-Path $stage "claudehop.exe"))) { throw "build\windows\ClaudeHop not found: run build.ps1 first" }
    Remove-Item -Recurse -Force $Feed -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $Feed | Out-Null
    foreach ($version in $versions) {
        $dir = Join-Path $Feed "pkg-$version"
        Copy-Item -Recurse $stage $dir
        [IO.File]::WriteAllText((Join-Path $dir "version.txt"), "$version`n")
        [IO.File]::WriteAllText((Join-Path $dir "update-test-marker.txt"), $version)
        & tar.exe -a -cf (Join-Path $Feed (Package-Name $version)) -C $dir @(Get-ChildItem -Name $dir)
        if ($LASTEXITCODE -ne 0) { throw "tar failed for $version" }
        Remove-Item -Recurse -Force $dir
    }
    Write-Output "Packages in $Feed (sign them next)"
    exit 0
}
if (-not $Run) { throw "use -Prepare or -Run" }

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class UpdateTestWin32 {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, IntPtr title);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after, string cls, IntPtr title);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
}
"@
$WM_COMMAND = 0x0111
$checkForUpdatesCommand = 107   # TrayApp.Command.checkForUpdates
$IDYES = 6

$failures = 0
function Check($ok, $what) {
    if ($ok) { Write-Output "ok   $what" } else { Write-Output "FAIL $what"; $script:failures++ }
}
function Wait-Until([scriptblock]$condition, [int]$seconds = 60) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if (& $condition) { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}
function Installed-Version { (Get-Content -Raw -ErrorAction SilentlyContinue (Join-Path $InstallDir "version.txt")) -replace '\s', '' }
function Tray-Process {
    Get-Process ClaudeHopTray -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and $_.Path.StartsWith($InstallDir + "\", [StringComparison]::OrdinalIgnoreCase) } |
        Select-Object -First 1
}
# Cửa sổ ẩn của đúng process tray (tray vừa mở lại có thể chưa kịp tạo cửa sổ: message gửi tới
# cửa sổ 0 sẽ mất).
function Tray-Window($trayPid) {
    $window = [IntPtr]::Zero
    while ($true) {
        $window = [UpdateTestWin32]::FindWindowExW([IntPtr]::Zero, $window, "ClaudeHopTrayWindow", [IntPtr]::Zero)
        if ($window -eq [IntPtr]::Zero) { return $window }
        $owner = [uint32]0
        [void][UpdateTestWin32]::GetWindowThreadProcessId($window, [ref]$owner)
        if ($owner -eq $trayPid) { return $window }
    }
}
function Write-Feed($version) {
    $name = Package-Name $version
    $base = "http://127.0.0.1:$Port"
    $release = [ordered]@{
        tag_name = "v$version"
        html_url = "https://github.com/AINNATE/ClaudeHop/releases/tag/v$version"
        body     = "Update test $version"
        assets   = @(
            [ordered]@{ name = $name; browser_download_url = "$base/$name" },
            [ordered]@{ name = "$name.sig"; browser_download_url = "$base/$name.sig" }
        )
    }
    [IO.File]::WriteAllText((Join-Path $Feed "latest.json"), ($release | ConvertTo-Json -Depth 5))
}

# Dữ liệu giả: không đụng tài khoản đã lưu hay dữ liệu Claude thật.
$data = Join-Path $env:TEMP "claudehop-update-test\data"
$env:CLAUDEHOP_DATA_DIR = Join-Path $data "ClaudeHop"
$env:CLAUDEHOP_CLAUDE_DATA_DIR = Join-Path $data "Claude"
$env:CLAUDEHOP_UPDATE_URL = "http://127.0.0.1:$Port/latest.json"
New-Item -ItemType Directory -Force $env:CLAUDEHOP_DATA_DIR, $env:CLAUDEHOP_CLAUDE_DATA_DIR | Out-Null

foreach ($version in $versions) {
    if (-not (Test-Path (Join-Path $Feed "$(Package-Name $version).sig"))) { throw "$(Package-Name $version).sig missing: sign the packages first" }
}
$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python) { $python = (Get-Command py).Source }
$server = Start-Process $python -ArgumentList "-m", "http.server", "$Port", "--bind", "127.0.0.1" -WorkingDirectory $Feed -WindowStyle Hidden -PassThru
try {
    Remove-Item -Recurse -Force (Split-Path $InstallDir) -ErrorAction SilentlyContinue
    & (Join-Path $stage "install.ps1") -InstallDir $InstallDir -NoStart | Out-Null
    $cli = Join-Path $InstallDir "claudehop.exe"
    $baseVersion = (& $cli version) -replace '^claudehop ', ''
    Check ((Installed-Version) -eq $baseVersion) "installed $baseVersion"
    Write-Feed "9.9.0"
    Check (Wait-Until { try { (Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$Port/latest.json").StatusCode -eq 200 } catch { $false } } 15) "feed server is up"

    # 1. CLI, tray đang chạy: CLI đóng tray, script đổi thư mục rồi mở lại tray.
    Write-Feed "9.9.0"
    Start-Process (Join-Path $InstallDir "ClaudeHopTray.exe") -WorkingDirectory $InstallDir
    Check (Wait-Until { [UpdateTestWin32]::FindWindowW("ClaudeHopTrayWindow", [IntPtr]::Zero) -ne [IntPtr]::Zero } 20) "tray is running"
    $oldTray = (Tray-Process).Id
    $info = (& $cli update --check --json | Out-String) | ConvertFrom-Json
    Check ($info.status -eq "update" -and $info.version -eq "9.9.0" -and $info.installable) "update --check sees 9.9.0 as installable ($($info | ConvertTo-Json -Compress))"
    & $cli update --yes
    Check ($LASTEXITCODE -eq 0) "update --yes exit $LASTEXITCODE"
    Check (Wait-Until { (Installed-Version) -eq "9.9.0" -and -not (Test-Path "$InstallDir.previous") }) "install folder is 9.9.0 (now $(Installed-Version))"
    Check ((Get-Content -Raw -ErrorAction SilentlyContinue (Join-Path $InstallDir "update-test-marker.txt")) -eq "9.9.0") "files come from the 9.9.0 package"
    Check (Wait-Until { $p = Tray-Process; $p -and $p.Id -ne $oldTray } 30) "tray reopened from the new folder"
    Check (-not (Test-Path "$InstallDir.new")) "no staging folder left"

    # 2. Tray: Check for Updates… → hộp thoại "ClaudeHop 9.9.1 is available" → Yes.
    Write-Feed "9.9.1"
    $oldTray = (Tray-Process).Id
    $tray = [IntPtr]::Zero
    Check (Wait-Until { $script:tray = Tray-Window $oldTray; $script:tray -ne [IntPtr]::Zero } 20) "reopened tray has its window"
    Start-Sleep -Seconds 1
    [void][UpdateTestWin32]::PostMessageW($tray, $WM_COMMAND, [IntPtr]$checkForUpdatesCommand, [IntPtr]::Zero)
    $dialog = [IntPtr]::Zero
    $found = Wait-Until { $script:dialog = [UpdateTestWin32]::FindWindowW("#32770", "ClaudeHop 9.9.1 is available"); $script:dialog -ne [IntPtr]::Zero } 30
    Check $found "tray shows the update dialog"
    if ($found) { [void][UpdateTestWin32]::PostMessageW($dialog, $WM_COMMAND, [IntPtr]$IDYES, [IntPtr]::Zero) }
    Check (Wait-Until { (Installed-Version) -eq "9.9.1" -and -not (Test-Path "$InstallDir.previous") }) "tray installed 9.9.1 (now $(Installed-Version))"
    Check (Wait-Until { $p = Tray-Process; $p -and $p.Id -ne $oldTray } 30) "tray reopened after its own update"

    # 3. Chữ ký không khớp gói: không cài, thư mục cài giữ nguyên.
    Copy-Item -Force (Join-Path $Feed "$(Package-Name '9.9.1').sig") (Join-Path $Feed "$(Package-Name '9.9.2').sig")
    Write-Feed "9.9.2"
    $ErrorActionPreference = "Continue"
    $output = & $cli update --yes 2>&1 | Out-String
    $ErrorActionPreference = "Stop"
    Check ($LASTEXITCODE -ne 0 -and $output -match "not signed") "bad signature refused: $($output.Trim())"
    Start-Sleep -Seconds 3
    Check ((Installed-Version) -eq "9.9.1") "install folder still 9.9.1"
} finally {
    Get-Process ClaudeHopTray -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$InstallDir\*" } | Stop-Process -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue
    $log = Join-Path $env:CLAUDEHOP_DATA_DIR "claudehop.log"
    if (Test-Path $log) { Write-Output "--- claudehop.log (update lines)"; Select-String -Path $log -Pattern "update" | ForEach-Object { $_.Line } }
}
if ($failures -gt 0) { Write-Output "$failures check(s) failed"; exit 1 }
Write-Output "Windows self-update test passed"
# Lệnh claudehop cuối cùng (chữ ký sai) cố ý lỗi: đừng để mã thoát của nó thành mã của script.
exit 0
