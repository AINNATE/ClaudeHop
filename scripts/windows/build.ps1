# Build ClaudeHop cho Windows (release) và đóng gói build\windows\ClaudeHop-windows-<arch>.zip:
# ClaudeHopTray.exe (+ claudehop.exe khi có CLI), runtime Swift, icon, manifest, bản dịch, install.ps1.
# Cần: Swift for Windows (winget install Swift.Toolchain) + Visual Studio Build Tools (VC tools, Windows SDK).
#   .\scripts\windows\build.ps1          # build + zip
#   .\scripts\windows\build.ps1 -Test    # chạy test.ps1 trước
param([switch]$Test)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
Set-Location $root

if ($Test) {
    & "$PSScriptRoot\test.ps1"
    if ($LASTEXITCODE -ne 0) { throw "tests failed" }
}

swift build -c release
if ($LASTEXITCODE -ne 0) { throw "swift build failed" }
$bin = (swift build -c release --show-bin-path | Select-Object -Last 1).Trim()

$arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
$out = Join-Path $root "build\windows"
$stage = Join-Path $out "ClaudeHop"
Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $stage | Out-Null

$exes = @("ClaudeHopTray.exe", "claudehop.exe") | Where-Object { Test-Path (Join-Path $bin $_) }
if (-not ($exes -contains "ClaudeHopTray.exe")) { throw "ClaudeHopTray.exe was not built" }
foreach ($exe in $exes) { Copy-Item (Join-Path $bin $exe) $stage }
Get-ChildItem $bin -Filter *.dll -ErrorAction SilentlyContinue | Copy-Item -Destination $stage

# Runtime Swift (swiftCore.dll, Foundation.dll, dispatch.dll…) để chạy được trên máy chưa cài Swift.
$swiftCore = (& where.exe swiftCore.dll 2>$null | Select-Object -First 1)
if (-not $swiftCore) { throw "swiftCore.dll not found on PATH (is the Swift runtime installed?)" }
Get-ChildItem (Split-Path $swiftCore) -Filter *.dll | Copy-Item -Destination $stage
# Runtime MSVC (thường đã có sẵn trên Windows; kèm theo cho chắc).
foreach ($dll in "vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll") {
    $path = Join-Path $env:SystemRoot "System32\$dll"
    if (Test-Path $path) { Copy-Item $path $stage }
}

Copy-Item "$root\Resources\Windows\ClaudeHop.ico", "$root\Resources\Windows\ClaudeHopTray.manifest" $stage
# Bảng dịch đặt cạnh exe: Bundle.main của CLI và tray đọc <lang>.lproj ở đây.
Copy-Item -Recurse "$root\Resources\vi.lproj" "$stage\"
Copy-Item "$PSScriptRoot\install.ps1", "$PSScriptRoot\uninstall.ps1" $stage

$zip = Join-Path $out "ClaudeHop-windows-$arch.zip"
Remove-Item -Force $zip -ErrorAction SilentlyContinue
Compress-Archive -Path "$stage\*" -DestinationPath $zip
Write-Output "Built: $stage"
Write-Output "Zip:   $zip"
