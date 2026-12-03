#if os(Windows)
import ClaudeHopCore
import Foundation
import WinSDK

// Bước cuối của việc cập nhật trên Windows. Không đổi tên được thư mục cài khi ClaudeHopTray.exe hay
// claudehop.exe trong đó đang chạy, nên ClaudeHop ghi một script PowerShell vào %TEMP% và chạy nó
// tách khỏi process hiện tại: script chờ các process đó thoát, đổi thư mục cài sang .previous, đưa
// bản mới (UpdateInstaller.prepare) vào chỗ cũ (lỗi thì trả bản cũ về), xoá bản cũ rồi mở lại tray.
public enum WindowsUpdater {
    public static let trayWindowClass = "ClaudeHopTrayWindow"

    // Đóng mọi tray đang chạy (WM_CLOSE → tray gỡ icon và thoát); trả về PID của chúng để script chờ.
    public static func closeTrays() -> [DWORD] {
        var pids: [DWORD] = []
        var window: HWND? = nil
        let className = wide(trayWindowClass)
        while let next = FindWindowExW(nil, window, className, nil) {
            window = next
            var pid: DWORD = 0
            _ = GetWindowThreadProcessId(next, &pid)
            if pid != 0, pid != GetCurrentProcessId() { pids.append(pid) }
            _ = PostMessageW(next, UINT(WM_CLOSE), 0, 0)
        }
        return pids
    }

    // Chạy script đổi thư mục, tách hẳn khỏi process này (không cửa sổ, ra khỏi job của terminal).
    // `waitFor`: PID phải thoát trước khi đổi (process hiện tại luôn được thêm vào).
    public static func launchSwap(installDirectory: URL, staged: URL, waitFor pids: [DWORD], relaunchTray: Bool) throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudeHop-update-\(Foundation.UUID().uuidString).ps1")
        // BOM UTF-8 để PowerShell 5.1 đọc đúng đường dẫn có dấu.
        try (Data([0xEF, 0xBB, 0xBF]) + Data(swapScript.utf8)).write(to: script)

        let systemRoot = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows"
        let powershell = systemRoot + "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe"
        var arguments = [
            powershell, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden",
            "-File", nativePath(script),
            "-InstallDir", nativePath(installDirectory),
            "-Staged", nativePath(staged),
            "-WaitPids", (pids + [GetCurrentProcessId()]).map(String.init).joined(separator: ","),
            "-Log", nativePath(WindowsLog.fileURL),
        ]
        if relaunchTray { arguments.append("-Relaunch") }
        let commandLine = arguments.map(WindowsClaudeLayout.quoteArgument).joined(separator: " ")

        let CREATE_NO_WINDOW: DWORD = 0x0800_0000
        let CREATE_NEW_PROCESS_GROUP: DWORD = 0x0000_0200
        let CREATE_BREAKAWAY_FROM_JOB: DWORD = 0x0100_0000
        // Thoát khỏi job của terminal/SSH (bị huỷ khi terminal đóng); job không cho thì chạy trong job.
        for flags in [CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP | CREATE_BREAKAWAY_FROM_JOB,
                      CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP] {
            var startup = STARTUPINFOW()
            startup.cb = DWORD(MemoryLayout<STARTUPINFOW>.size)
            var info = PROCESS_INFORMATION()
            var line = wide(commandLine)
            // Thư mục làm việc ở %TEMP%: nếu kế thừa thư mục cài (tray mở từ shortcut có WorkingDirectory
            // là thư mục cài) thì chính script giữ thư mục đó và không đổi tên được.
            let workingDirectory = wide(nativePath(FileManager.default.temporaryDirectory))
            if CreateProcessW(nil, &line, nil, nil, false, flags, nil, workingDirectory, &startup, &info) {
                CloseHandle(info.hThread)
                CloseHandle(info.hProcess)
                WindowsLog.write("update: started swap script \(nativePath(script)) for \(nativePath(staged))")
                return
            }
            let error = GetLastError()
            if flags & CREATE_BREAKAWAY_FROM_JOB != 0 {
                // Job của process cha không cho tách ra (vd runner GitHub Actions): chạy trong job đó.
                WindowsLog.write("update: can't leave the parent job (GetLastError \(error)), starting the swap script inside it")
            } else {
                WindowsLog.write("update: CreateProcessW failed, GetLastError \(error)")
            }
        }
        throw SoftwareUpdate.Failure.tool(powershell, Int32(bitPattern: GetLastError()))
    }

    static let swapScript = #"""
    # Do ClaudeHop tạo để hoàn tất cập nhật (WindowsUpdater.swift); tự xoá khi xong.
    param(
        [Parameter(Mandatory = $true)][string]$InstallDir,
        [Parameter(Mandatory = $true)][string]$Staged,
        [string]$WaitPids = "",
        [string]$Log = "",
        [switch]$Relaunch
    )
    $ErrorActionPreference = "Stop"
    function Write-Log([string]$text) {
        if ($Log) { Add-Content -LiteralPath $Log -Value ("{0} update: {1}" -f (Get-Date -Format o), $text) -ErrorAction SilentlyContinue }
    }
    $previous = $InstallDir.TrimEnd("\") + ".previous"
    try {
        foreach ($id in ($WaitPids -split "," | Where-Object { $_ })) {
            Wait-Process -Id ([int]$id) -Timeout 60 -ErrorAction SilentlyContinue
        }
        # Mọi exe chạy từ thư mục cài (tray, CLI khác) phải thoát thì mới đổi tên được thư mục.
        $prefix = $InstallDir.TrimEnd("\") + "\"
        $deadline = (Get-Date).AddSeconds(60)
        while ((Get-Date) -lt $deadline) {
            $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
            if ($busy.Count -eq 0) { break }
            Start-Sleep -Milliseconds 300
        }
        if (Test-Path -LiteralPath $previous) { Remove-Item -LiteralPath $previous -Recurse -Force }
        # Trình quét virus có thể giữ file thêm một lúc: thử lại tới 20 giây.
        $moved = $false
        for ($i = 0; $i -lt 40 -and -not $moved; $i++) {
            try { [IO.Directory]::Move($InstallDir, $previous); $moved = $true } catch { Start-Sleep -Milliseconds 500 }
        }
        if (-not $moved) { throw "could not move $InstallDir aside (files still in use)" }
        try {
            [IO.Directory]::Move($Staged, $InstallDir)
        } catch {
            [IO.Directory]::Move($previous, $InstallDir)
            throw
        }
        Remove-Item -LiteralPath $previous -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log "installed $Staged into $InstallDir"
    } catch {
        Write-Log ("failed: " + $_.Exception.Message)
        Remove-Item -LiteralPath $Staged -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($Relaunch) {
        $tray = Join-Path $InstallDir "ClaudeHopTray.exe"
        if (Test-Path -LiteralPath $tray) { Start-Process -FilePath $tray -WorkingDirectory $InstallDir }
    }
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
    """#
}
#endif
