# Chạy test trên Windows với thư mục dữ liệu giả trong %TEMP%: không đụng vào dữ liệu Claude thật
# (%APPDATA%\Claude) hay dữ liệu ClaudeHop thật (%APPDATA%\ClaudeHop).
#   .\scripts\windows\test.ps1                 # test core + Windows (không mở Claude)
#   .\scripts\windows\test.ps1 -Integration    # thêm test mở / thoát Claude Desktop trên thư mục giả
param([switch]$Integration, [string]$Filter)
$ErrorActionPreference = "Stop"
Set-Location (Resolve-Path "$PSScriptRoot\..\..")

$fake = Join-Path $env:TEMP "claudehop-test-$PID"
$env:CLAUDEHOP_CLAUDE_DATA_DIR = Join-Path $fake "Claude"
$env:CLAUDEHOP_DATA_DIR = Join-Path $fake "ClaudeHop"
$env:CLAUDEHOP_WINDOWS_INTEGRATION = if ($Integration) { "1" } else { "" }
try {
    $arguments = @("test")
    if ($Filter) { $arguments += @("--filter", $Filter) }
    & swift @arguments
    $status = $LASTEXITCODE
} finally {
    # Claude mở trong test integration có thể còn helper giữ file vài giây.
    Start-Sleep -Seconds 2
    Remove-Item -Recurse -Force $fake -ErrorAction SilentlyContinue
}
exit $status
