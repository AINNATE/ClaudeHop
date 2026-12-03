# Chạy thử tray ClaudeHopTray.exe trên desktop thật (phiên đăng nhập của người dùng, không phải SSH) với
# thư mục Claude GIẢ và một "Claude Desktop" giả (như smoke-test.ps1). Điều khiển tray bằng message
# Win32: mở menu và đếm mục, mở Manage Accounts, bấm ô Sessions, đổi tài khoản (Claude giả phải thoát
# nhẹ nhàng bằng WM_CLOSE rồi mở lại), thoát tray. Không đụng dữ liệu Claude / ClaudeHop thật.
#
#   powershell -ExecutionPolicy Bypass -File .\scripts\windows\tray-test.ps1 [-BinDir <thư mục exe>]
#
# Mặc định lấy thư mục exe của bản debug từ `swift build --show-bin-path` (Swift 6.4 trên Windows đặt
# exe ở .build\out\Products\..., không còn .build\debug).
param([string]$BinDir = "")
$ErrorActionPreference = "Stop"
Set-Location (Resolve-Path "$PSScriptRoot\..\..")
$root = (Get-Location).Path
if (-not $BinDir) { $BinDir = (swift build --show-bin-path | Select-Object -Last 1).Trim() }
$BinDir = (Resolve-Path $BinDir).Path
$claudeHop = Join-Path $BinDir "claudehop.exe"
$trayExe = Join-Path $BinDir "ClaudeHopTray.exe"
# Tray đọc icon, manifest và bản dịch cạnh exe.
Copy-Item "$root\Resources\Windows\ClaudeHop.ico", "$root\Resources\Windows\ClaudeHopTray.manifest" $BinDir -Force
Copy-Item -Recurse -Force "$root\Resources\vi.lproj" "$BinDir\"

$work = Join-Path $env:TEMP ("claudehop-tray-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
$claudeData = Join-Path $work "claude"
$hopData = Join-Path $work "claudehop"
$env:CLAUDEHOP_CLAUDE_DATA_DIR = $claudeData
$env:CLAUDEHOP_DATA_DIR = $hopData
$fakeDir = Join-Path $work "AnthropicClaude\app-0.0.1"
$fakeExe = Join-Path $fakeDir "claude.exe"
$env:CLAUDEHOP_CLAUDE_COMMAND = $fakeExe
$env:FAKE_CLAUDE_LOG = Join-Path $work "fake-claude.log"
New-Item -ItemType Directory -Force $fakeDir, $claudeData | Out-Null

Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Windows.Forms;
static class FakeClaude {
    [STAThread]
    static void Main(string[] args) {
        string log = Environment.GetEnvironmentVariable("FAKE_CLAUDE_LOG");
        File.AppendAllText(log, "launch " + string.Join(" ", args) + Environment.NewLine);
        Form form = new Form();
        form.Text = "Fake Claude";
        form.FormClosed += delegate { File.AppendAllText(log, "quit" + Environment.NewLine); };
        Application.Run(form);
    }
}
"@ -ReferencedAssemblies System.Windows.Forms -OutputAssembly $fakeExe -OutputType WindowsApplication

Add-Type -Namespace ClaudeHopTest -Name User32 -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, IntPtr title);
[DllImport("user32.dll")] public static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after, IntPtr cls, IntPtr title);
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
[DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr hwnd, int id);
[DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr menu);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
'@
$U = [ClaudeHopTest.User32]
# Tìm cửa sổ theo tên lớp. Tiêu đề truyền con trỏ null: PowerShell đổi $null thành "" khi tham số là string,
# FindWindowW(lớp, "") chỉ khớp cửa sổ không có tiêu đề.
function FindClass([string]$cls) { $U::FindWindowW($cls, [IntPtr]::Zero) }

$script:pass = 0
function Check([string]$what, [scriptblock]$test) {
    if (& $test) { $script:pass++; Write-Output "ok   $what" }
    else { Write-Output "FAIL $what"; throw "tray test failed: $what" }
}
function WaitFor([scriptblock]$test, [int]$seconds = 15) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) { if (& $test) { return $true }; Start-Sleep -Milliseconds 250 }
    return $false
}
function Hop { $ErrorActionPreference = "Continue"; & $claudeHop @args 2>&1 | ForEach-Object { "  $_" } }
function Sign-In([string]$account) {
    $config = "{`n`t`"lastKnownAccountUuid`": `"$account`",`n`t`"oauth:tokenCacheV2`": `"token-$account`"`n}`n"
    [IO.File]::WriteAllText((Join-Path $claudeData "config.json"), $config)
    [IO.File]::WriteAllText((Join-Path $claudeData "Cookies"), "cookies-$account")
}
function Count([string]$prefix) { @(Get-Content $env:FAKE_CLAUDE_LOG -ErrorAction SilentlyContinue | Where-Object { $_.StartsWith($prefix) }).Count }
function FakeRunning { @(Get-CimInstance Win32_Process -Filter "Name = 'claude.exe'" | Where-Object { $_.ExecutablePath -eq $fakeExe }).Count -gt 0 }
function Profiles { Get-Content (Join-Path $hopData "profiles.json") -Raw | ConvertFrom-Json }
function Children([IntPtr]$parent) {
    $n = 0; $h = [IntPtr]::Zero
    while (($h = $U::FindWindowExW($parent, $h, [IntPtr]::Zero, [IntPtr]::Zero)) -ne [IntPtr]::Zero) { $n++ }
    $n
}

$WM_COMMAND = 0x0111
$WM_CANCELMODE = 0x001F
$MN_GETHMENU = 0x01E1
$trayCallback = 0x8001   # WM_APP + 1
$WM_RBUTTONUP = 0x0205
$A = "aaaaaaaa-1111-4111-8111-111111111111"
$B = "bbbbbbbb-2222-4222-8222-222222222222"
$tray = $null

try {
    # Hai tài khoản: Personal (master), Work (đang đăng nhập).
    Sign-In $A
    Hop save Personal --no-launch
    Hop add --no-launch
    Sign-In $B
    Hop save Work --no-launch
    Start-Process $fakeExe -ArgumentList "--user-data-dir=`"$claudeData`""
    Check "fake Claude started" { WaitFor { FakeRunning } }

    $tray = Start-Process $trayExe -PassThru
    Check "tray window created" { WaitFor { (FindClass "ClaudeHopTrayWindow") -ne [IntPtr]::Zero } }
    $trayWindow = (FindClass "ClaudeHopTrayWindow")
    $log = Join-Path $hopData "claudehop.log"
    Check "tray started and added its notify icon" {
        (WaitFor { (Get-Content $log -Raw -ErrorAction SilentlyContinue) -match "tray: started" }) -and
            -not ((Get-Content $log -Raw) -match "NIM_ADD\) failed")
    }

    # Menu: dòng trạng thái, 2 tài khoản, Save/Rename, Add, Manage, Settings, About, Quit + 3 vạch ngăn.
    [void]$U::PostMessageW($trayWindow, $trayCallback, [IntPtr]::Zero, [IntPtr]$WM_RBUTTONUP)
    Check "right click opens the menu" { WaitFor { (FindClass "#32768") -ne [IntPtr]::Zero } 5 }
    $menuWindow = (FindClass "#32768")
    $menu = $U::SendMessageW($menuWindow, $MN_GETHMENU, [IntPtr]::Zero, [IntPtr]::Zero)
    $items = $U::GetMenuItemCount($menu)
    Check "menu has 12 items (got $items)" { $items -eq 12 }
    [void]$U::PostMessageW($trayWindow, $WM_CANCELMODE, [IntPtr]::Zero, [IntPtr]::Zero)
    Check "menu closes" { WaitFor { (FindClass "#32768") -eq [IntPtr]::Zero } 5 }

    # Manage Accounts.
    [void]$U::PostMessageW($trayWindow, $WM_COMMAND, [IntPtr]102, [IntPtr]::Zero)
    Check "Manage Accounts window opens" {
        WaitFor { $w = (FindClass "ClaudeHopAccountsWindow"); $w -ne [IntPtr]::Zero -and $U::IsWindowVisible($w) } 5
    }
    $accounts = (FindClass "ClaudeHopAccountsWindow")
    $controls = Children $accounts
    Check "Manage Accounts shows a row per account ($controls controls)" { $controls -ge 25 }
    # Ô Sessions của dòng 2 (Work): id 2000 + 1*10 + 1.
    $box = $U::GetDlgItem($accounts, 2011)
    Check "Work's Sessions checkbox exists" { $box -ne [IntPtr]::Zero }
    [void]$U::PostMessageW($accounts, $WM_COMMAND, [IntPtr]2011, $box)
    Check "unticking Sessions saves Work's sync options" {
        WaitFor { $work = (Profiles) | Where-Object { $_.name -eq "Work" }; $work.sync -and $work.sync.sessions -eq $false } 5
    }

    # Đổi sang Personal (mục tài khoản đầu: id 1000).
    $quitBefore = Count "quit"
    $launchBefore = Count "launch"
    [void]$U::PostMessageW($trayWindow, $WM_COMMAND, [IntPtr]1000, [IntPtr]::Zero)
    Check "switch quit the fake Claude gracefully (WM_CLOSE)" { WaitFor { (Count "quit") -gt $quitBefore } 30 }
    Check "switch restored Personal's sign-in" {
        WaitFor { (Get-Content (Join-Path $claudeData "config.json") -Raw) -match "`"lastKnownAccountUuid`" ?: `"$A`"" } 15
    }
    Check "switch reopened Claude on the fake data folder" { WaitFor { (Count "launch") -gt $launchBefore -and (FakeRunning) } 15 }

    # Quit ClaudeHop.
    [void]$U::PostMessageW($trayWindow, $WM_COMMAND, [IntPtr]106, [IntPtr]::Zero)
    Check "Quit ClaudeHop exits the tray" { $tray.WaitForExit(10000) }
    Check "tray did not crash (exit code $($tray.ExitCode))" { $tray.ExitCode -eq 0 }

    Write-Output "windows-tray-test: $($script:pass) checks passed"
} catch {
    Write-Output "--- claudehop.log"
    Get-Content (Join-Path $hopData "claudehop.log") -ErrorAction SilentlyContinue
    Write-Output "--- fake-claude.log"
    Get-Content $env:FAKE_CLAUDE_LOG -ErrorAction SilentlyContinue
    throw
} finally {
    if ($tray -and -not $tray.HasExited) { Stop-Process -Id $tray.Id -Force -ErrorAction SilentlyContinue }
    Get-CimInstance Win32_Process -Filter "Name = 'claude.exe'" |
        Where-Object { $_.ExecutablePath -eq $fakeExe } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 500
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
