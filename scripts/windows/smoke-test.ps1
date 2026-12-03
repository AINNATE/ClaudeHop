# Chạy thử toàn bộ luồng của CLI `claudehop` trên Windows với thư mục Claude GIẢ và một "Claude Desktop"
# giả (exe WinForms biên dịch tại chỗ, nằm trong ...\AnthropicClaude\app-0.0.1\claude.exe để
# WindowsClaudeApp nhận ra; ghi lại lần mở / thoát, thoát khi nhận WM_CLOSE). Không đụng dữ liệu Claude
# thật hay Claude thật đang chạy: thư mục dữ liệu bị ghi đè nên chỉ process mở bằng
# --user-data-dir=<thư mục giả> được tính.
#
#   powershell -ExecutionPolicy Bypass -File .\scripts\windows\smoke-test.ps1 [-ClaudeHop <exe>] [-Force]
#
# Mặc định dùng claudehop.exe bản debug trong `swift build --show-bin-path`.
#
# -Force: chạy qua SSH. Cửa sổ mở từ phiên SSH nằm trên desktop không tương tác nên không bao giờ
# "hiện", WM_CLOSE không có chỗ gửi: lệnh chạy với --force (buộc thoát) và chỉ kiểm tra việc mở lại.
# Không có -Force (chạy trên desktop thật): kiểm tra cả việc thoát nhẹ nhàng bằng WM_CLOSE.
param([string]$ClaudeHop = "", [switch]$Force)
$ErrorActionPreference = "Stop"
Set-Location (Resolve-Path "$PSScriptRoot\..\..")
if (-not $ClaudeHop) { $ClaudeHop = Join-Path (swift build --show-bin-path | Select-Object -Last 1).Trim() "claudehop.exe" }
$ClaudeHop = (Resolve-Path $ClaudeHop).Path

$work = Join-Path $env:TEMP ("claudehop-smoke-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
$claudeData = Join-Path $work "claude"
$env:CLAUDEHOP_CLAUDE_DATA_DIR = $claudeData
$env:CLAUDEHOP_DATA_DIR = Join-Path $work "claudehop"
$fakeDir = Join-Path $work "AnthropicClaude\app-0.0.1"
$fakeExe = Join-Path $fakeDir "claude.exe"
$env:CLAUDEHOP_CLAUDE_COMMAND = $fakeExe
$env:FAKE_CLAUDE_LOG = Join-Path $work "fake-claude.log"
New-Item -ItemType Directory -Force $fakeDir, $claudeData | Out-Null

# Claude Desktop giả: một cửa sổ; ghi "launch <args>" khi mở và "quit" khi đóng.
$source = @"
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
"@
Add-Type -TypeDefinition $source -ReferencedAssemblies System.Windows.Forms -OutputAssembly $fakeExe -OutputType WindowsApplication

function Stop-Fake {
    Get-CimInstance Win32_Process -Filter "Name = 'claude.exe'" |
        Where-Object { $_.ExecutablePath -eq $fakeExe } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

$script:pass = 0
function Check([string]$what, [scriptblock]$test) {
    if (& $test) { $script:pass++; Write-Output "ok   $what" }
    else { Write-Output "FAIL $what"; throw "smoke test failed: $what" }
}
# stderr của lệnh ngoài không được thành lỗi dừng script (PowerShell 5.1 với ErrorActionPreference=Stop).
function Hop {
    Write-Output "> claudehop $($args -join ' ')"
    $ErrorActionPreference = "Continue"
    $arguments = @($args)
    if ($Force -and $arguments.Count -gt 0 -and @("save", "add", "switch", "sync", "master") -contains $arguments[0]) {
        $arguments += "--force"
    }
    $output = & $ClaudeHop @arguments 2>&1 | ForEach-Object { "$_" }
    $script:hopStatus = $LASTEXITCODE
    $output | ForEach-Object { Write-Output "  $_" }
}
function HopOutput { $ErrorActionPreference = "Continue"; (& $ClaudeHop @args 2>&1 | ForEach-Object { "$_" }) -join "`n" }

# Đăng nhập giả: config.json + Cookies + Local Storage của tài khoản, session trong org.
function Sign-In([string]$account, [string]$org) {
    $config = "{`n`t`"darkMode`": `"dark`",`n`t`"lastKnownAccountUuid`": `"$account`",`n`t`"oauth:tokenCacheV2`": `"token-$account`"`n}`n"
    [IO.File]::WriteAllText((Join-Path $claudeData "config.json"), $config)
    [IO.File]::WriteAllText((Join-Path $claudeData "Cookies"), "cookies-$account")
    Remove-Item -Recurse -Force (Join-Path $claudeData "Local Storage") -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force (Join-Path $claudeData "Local Storage\leveldb") | Out-Null
    [IO.File]::WriteAllText((Join-Path $claudeData "Local Storage\leveldb\LOG"), "ls-$account")
    $sessions = Join-Path $claudeData "claude-code-sessions\$account\$org"
    New-Item -ItemType Directory -Force $sessions | Out-Null
    [IO.File]::WriteAllText((Join-Path $sessions "local_$account.json"), "{`"session`": `"$account`"}")
}
function Running { @(Get-CimInstance Win32_Process -Filter "Name = 'claude.exe'" | Where-Object { $_.ExecutablePath -eq $fakeExe }).Count -gt 0 }
function Count([string]$prefix) { @(Get-Content $env:FAKE_CLAUDE_LOG -ErrorAction SilentlyContinue | Where-Object { $_.StartsWith($prefix) }).Count }
function Config { Get-Content (Join-Path $claudeData "config.json") -Raw }

$A = "aaaaaaaa-1111-4111-8111-111111111111"
$B = "bbbbbbbb-2222-4222-8222-222222222222"

try {
    Sign-In $A "org-a"
    Start-Process $fakeExe -ArgumentList "--user-data-dir=`"$claudeData`""
    Start-Sleep -Seconds 2

    Check "status sees the fake Claude running" { (HopOutput status) -match "Claude Desktop: running" }
    Check "status reports the unsaved account" { (HopOutput status --json) -match "`"currentAccount`" ?: `"$A`"" }

    Hop save Personal
    Start-Sleep -Seconds 1
    if ($Force) {
        Check "save force quit and reopened Claude" { (Count "launch") -ge 2 -and (Running) }
    } else {
        Check "save quit Claude gracefully (WM_CLOSE) and reopened it" { (Count "quit") -eq 1 -and (Count "launch") -ge 2 }
    }
    Check "reopened Claude uses the fake data folder" { (Get-Content $env:FAKE_CLAUDE_LOG -Raw).Contains("--user-data-dir=$claudeData") }
    Check "first saved account is the master" { (HopOutput list) -match "Personal \(master\)" }

    Hop add --no-launch
    Check "add signed out" { -not ((Config) -match "lastKnownAccountUuid") }
    Check "add removed the cookies" { -not (Test-Path (Join-Path $claudeData "Cookies")) }
    Check "add --no-launch left Claude closed" { -not (Running) }

    Sign-In $B "org-b"
    Hop save Work --no-launch
    Check "two accounts, Work signed in" { (HopOutput list) -match "(?m)^\* 2\. Work" }

    Hop sync-options Work --settings off
    Check "sync-options saved" { (HopOutput sync-options Work --json) -match "`"settings`" ?: false" }

    Hop switch Personal
    Start-Sleep -Seconds 1
    Check "switch restored Personal's sign-in" { (Config) -match "`"lastKnownAccountUuid`" ?: `"$A`"" }
    Check "switch restored Personal's cookies" { (Get-Content (Join-Path $claudeData "Cookies") -Raw) -match "cookies-$A" }
    Check "shared config keys untouched" { (Config) -match "`"darkMode`" ?: `"dark`"" }
    Check "sessions from Work synced into the master" { Test-Path (Join-Path $claudeData "claude-code-sessions\$A\org-a\local_$B.json") }
    Check "sessions from the master synced into Work" { Test-Path (Join-Path $claudeData "claude-code-sessions\$B\org-b\local_$A.json") }
    Check "switch reopened Claude" { Running }

    Hop switch 2
    Start-Sleep -Seconds 1
    Check "switch by number restored Work" { (Get-Content (Join-Path $claudeData "Cookies") -Raw) -match "cookies-$B" }
    $quitBefore = Count "quit"
    $launchBefore = Count "launch"
    Hop sync
    Start-Sleep -Seconds 1
    if ($Force) {
        Check "sync restarted Claude" { (Count "launch") -gt $launchBefore }
    } else {
        Check "sync quit Claude" { (Count "quit") -gt $quitBefore }
    }
    Check "sync reopened Claude (it was running)" { Running }

    Hop master --none --no-launch
    Check "master --none stopped syncing" { (HopOutput master) -match "No master account" }
    Hop master Personal --no-launch
    Check "master set again" { (HopOutput master) -match "Master: Personal" }

    Hop rename Work Office
    Hop delete Office --yes
    Check "rename + delete" { $l = HopOutput list; ($l -match "Personal") -and -not ($l -match "Office") }
    Hop switch nobody
    Check "unknown account fails with exit code 1" { $script:hopStatus -eq 1 }
    Hop frobnicate
    Check "unknown command fails with exit code 2" { $script:hopStatus -eq 2 }

    Write-Output "windows-smoke-test: $($script:pass) checks passed"
} catch {
    Write-Output "--- claudehop.log"
    Get-Content (Join-Path $env:CLAUDEHOP_DATA_DIR "claudehop.log") -ErrorAction SilentlyContinue
    Write-Output "--- fake-claude.log"
    Get-Content $env:FAKE_CLAUDE_LOG -ErrorAction SilentlyContinue
    throw
} finally {
    Stop-Fake
    Start-Sleep -Milliseconds 500
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
