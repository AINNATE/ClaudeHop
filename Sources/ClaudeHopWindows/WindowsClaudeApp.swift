#if os(Windows)
import ClaudeHopCore
import Foundation
import WinSDK

// Thoát / mở Claude Desktop trên Windows (Win32). Hai kiểu cài: Squirrel (%LOCALAPPDATA%\AnthropicClaude)
// và MSIX (WindowsApps, mở qua shell:AppsFolder) — xem WindowsClaudeLayout.
//
// Tìm process bằng Toolhelp32: claude.exe nằm trong thư mục cài của Claude Desktop (KHÔNG khớp
// claude.exe của Claude Code). Chỉ tính instance dùng đúng ClaudeDesktop.dataDirectory (đọc dòng lệnh
// qua NtQueryInformationProcess): khi chạy thử trên thư mục giả (CLAUDEHOP_CLAUDE_DATA_DIR) thì
// Claude thật không bao giờ bị tắt.
@MainActor
public final class WindowsClaudeApp: ClaudeAppController {
    public init() {}

    // Đường dẫn claude.exe ghi đè (bản cài lạ, hoặc test).
    public static let commandEnvironmentKey = "CLAUDEHOP_CLAUDE_COMMAND"

    struct ClaudeProcess {
        let pid: DWORD
        let imagePath: String
        let arguments: [String]
        var isMain: Bool { WindowsClaudeLayout.isMainProcess(arguments: arguments) }
    }

    public enum Installation: Equatable {
        case executable(URL)
        case package(family: String)
    }

    // Ảnh exe của process Claude gần nhất đã thấy (để tìm AppxManifest.xml của bản MSIX khi mở lại).
    private var lastImagePath: String?

    public var installation: Installation? {
        let environment = ProcessInfo.processInfo.environment
        if let command = environment[Self.commandEnvironmentKey], !command.isEmpty {
            return FileManager.default.fileExists(atPath: command) ? .executable(URL(fileURLWithPath: command)) : nil
        }
        let local = PlatformPaths.localAppData
        if let exe = WindowsClaudeLayout.squirrelExecutable(root: WindowsClaudeLayout.squirrelRoot(localAppData: local)) {
            return .executable(exe)
        }
        if let package = WindowsClaudeLayout.packageDirectories(localAppData: local).first {
            return .package(family: package.lastPathComponent)
        }
        if let image = lastImagePath, let family = WindowsClaudeLayout.packageFamily(fromImagePath: image) {
            return .package(family: family)
        }
        return nil
    }

    public var isInstalled: Bool { installation != nil }

    public var isRunning: Bool { !processes().isEmpty }

    // Thoát nhẹ nhàng như khi Windows đăng xuất hay trình cài đặt cập nhật app (Restart Manager): hỏi
    // WM_QUERYENDSESSION rồi báo WM_ENDSESSION (ENDSESSION_CLOSEAPP) tới mọi cửa sổ top-level, kể cả cửa
    // sổ ẩn, của các process Claude. Claude Desktop (Electron) lưu dữ liệu và thoát hẳn trong khoảng một
    // giây; còn WM_CLOSE (nút đóng) thì nó chỉ ẩn xuống khay hệ thống (đã thử trên bản 18.19841.1).
    //
    // Không thoát được thì gửi thêm WM_CLOSE tới cửa sổ đang hiện của process chính (app khác kiểu
    // Electron, Claude giả trong scripts/windows). Nếu chỉ còn chạy ẩn quá vài giây thì báo quitTimedOut
    // sớm để người dùng chọn buộc thoát, thay vì chờ hết hạn.
    public func quit(timeout: TimeInterval) async throws {
        let running = processes()
        guard !running.isEmpty else { return }
        let deadline = Date().addingTimeInterval(timeout)

        let windows = Self.topLevelWindows(of: Set(running.map(\.pid))).map { UInt(bitPattern: $0) }
        let accepted = await Task.detached { Self.endSession(windows: windows) }.value
        log("quit: end session sent to \(windows.count) window(s), \(accepted ? "accepted" : "refused")")
        if accepted {
            let endSessionDeadline = min(deadline, Date().addingTimeInterval(10))
            while Date() < endSessionDeadline {
                if processes().isEmpty { return try await settleAfterExit() }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
        }

        let mains = processes().filter(\.isMain)
        let pids = Set((mains.isEmpty ? processes() : mains).map(\.pid))
        let closed = Self.postClose(toWindowsOf: pids)
        log("quit: WM_CLOSE sent to \(closed) window(s) of pid(s) \(pids.sorted())")

        let start = Date()
        var hiddenSince: Date? = closed == 0 ? start : nil
        while Date() < deadline {
            if processes().isEmpty { return try await settleAfterExit() }
            if Self.visibleWindowCount(of: pids) == 0 {
                let since = hiddenSince ?? Date()
                hiddenSince = since
                if Date().timeIntervalSince(since) > 4 {
                    log("quit: Claude is still running without a visible window (minimized to the tray?)")
                    break
                }
            } else {
                hiddenSince = nil
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw ClaudeDesktopError.quitTimedOut
    }

    // Cho các helper process kịp nhả file (SQLite, leveldb) sau khi app chính thoát.
    private func settleAfterExit() async throws {
        try await Task.sleep(nanoseconds: 1_500_000_000)
    }

    public func forceQuit() async throws {
        let running = processes()
        // Process chính trước để nó không kịp sinh lại helper.
        for process in running.sorted(by: { $0.isMain && !$1.isMain }) {
            Self.terminate(process.pid)
        }
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if processes().isEmpty {
                try await Task.sleep(nanoseconds: 1_500_000_000)
                return
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw ClaudeDesktopError.quitTimedOut
    }

    public func launch() async throws {
        guard let installation else { throw ClaudeDesktopError.appNotFound }
        var arguments: [String] = []
        if !usesDefaultData {
            arguments.append("--user-data-dir=" + nativePath(ClaudeDesktop.dataDirectory))
        }
        let parameters = arguments.map(WindowsClaudeLayout.quoteArgument).joined(separator: " ")
        let target: String
        switch installation {
        case .executable(let exe):
            target = nativePath(exe)
        case .package(let family):
            target = "shell:AppsFolder\\\(family)!\(packageApplicationID(family: family))"
        }
        log("launch: \(target) \(parameters)")
        let result = ShellExecuteW(nil, wide("open"), wide(target), wide(parameters), nil, 1 /* SW_SHOWNORMAL */)
        guard Int(bitPattern: result) > 32 else {
            log("launch failed: ShellExecuteW returned \(Int(bitPattern: result)), GetLastError \(GetLastError())")
            throw ClaudeDesktopError.appNotFound
        }
    }

    // MARK: - Processes

    private var usesDefaultData: Bool {
        WindowsClaudeLayout.samePath(ClaudeDesktop.dataDirectory.path, ClaudeDesktop.defaultDataDirectory.path)
    }

    func processes() -> [ClaudeProcess] {
        let dataDirectory = ClaudeDesktop.dataDirectory.path
        let defaultDataDirectory = ClaudeDesktop.defaultDataDirectory.path
        var result: [ClaudeProcess] = []
        for (pid, name) in Self.processList() where name.lowercased() == WindowsClaudeLayout.executableName {
            guard let image = Self.imagePath(of: pid), WindowsClaudeLayout.isClaudeDesktopImage(image) else { continue }
            // Không đọc được dòng lệnh (process chạy quyền admin…): coi như dùng thư mục mặc định.
            let arguments = Self.commandLine(of: pid).map(WindowsClaudeLayout.splitCommandLine) ?? [image]
            guard WindowsClaudeLayout.usesDataDirectory(
                arguments: arguments, dataDirectory: dataDirectory, defaultDataDirectory: defaultDataDirectory
            ) else { continue }
            result.append(ClaudeProcess(pid: pid, imagePath: image, arguments: arguments))
        }
        if let main = result.first(where: \.isMain) ?? result.first {
            lastImagePath = main.imagePath
        }
        return result
    }

    // (pid, tên exe) của mọi process đang chạy.
    static func processList() -> [(DWORD, String)] {
        guard let snapshot = CreateToolhelp32Snapshot(0x0000_0002 /* TH32CS_SNAPPROCESS */, 0),
              snapshot != invalidHandle
        else { return [] }
        defer { CloseHandle(snapshot) }
        var entry = PROCESSENTRY32W()
        entry.dwSize = DWORD(MemoryLayout<PROCESSENTRY32W>.size)
        var result: [(DWORD, String)] = []
        guard Process32FirstW(snapshot, &entry) else { return [] }
        repeat {
            let name = withUnsafeBytes(of: entry.szExeFile) { raw in
                String(decodingCString: raw.bindMemory(to: WCHAR.self).baseAddress!, as: UTF16.self)
            }
            result.append((entry.th32ProcessID, name))
        } while Process32NextW(snapshot, &entry)
        return result
    }

    static func imagePath(of pid: DWORD) -> String? {
        guard let handle = OpenProcess(0x1000 /* PROCESS_QUERY_LIMITED_INFORMATION */, false, pid) else { return nil }
        defer { CloseHandle(handle) }
        var buffer = [WCHAR](repeating: 0, count: 32_768)
        var size = DWORD(buffer.count)
        guard QueryFullProcessImageNameW(handle, 0, &buffer, &size) else { return nil }
        return String(decoding: buffer[0..<Int(size)], as: UTF16.self)
    }

    private typealias NtQueryInformationProcessFunction = @convention(c) (
        HANDLE?, Int32, UnsafeMutableRawPointer?, UInt32, UnsafeMutablePointer<UInt32>?
    ) -> Int32

    // NtQueryInformationProcess(ProcessCommandLineInformation = 60), có từ Windows 8.1. Không có
    // trong header công khai nên lấy địa chỉ từ ntdll.dll.
    private static let ntQueryInformationProcess: NtQueryInformationProcessFunction? = {
        guard let ntdll = GetModuleHandleW(wide("ntdll.dll")),
              let address = GetProcAddress(ntdll, "NtQueryInformationProcess")
        else { return nil }
        return unsafeBitCast(address, to: NtQueryInformationProcessFunction.self)
    }()

    static func commandLine(of pid: DWORD) -> String? {
        guard let query = ntQueryInformationProcess,
              let handle = OpenProcess(0x1000 /* PROCESS_QUERY_LIMITED_INFORMATION */, false, pid)
        else { return nil }
        defer { CloseHandle(handle) }
        let processCommandLineInformation: Int32 = 60
        var needed: UInt32 = 0
        _ = query(handle, processCommandLineInformation, nil, 0, &needed)
        guard needed > 0, needed < 1_048_576 else { return nil }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(needed), alignment: 16)
        defer { buffer.deallocate() }
        guard query(handle, processCommandLineInformation, buffer, needed, &needed) >= 0 else { return nil }
        // UNICODE_STRING { USHORT Length; USHORT MaximumLength; PWSTR Buffer; } — Buffer nằm sau
        // hai USHORT, căn theo kích thước con trỏ.
        let length = Int(buffer.load(as: UInt16.self)) / 2
        guard let characters = buffer.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UnsafePointer<WCHAR>?.self),
              length > 0
        else { return nil }
        return String(decoding: UnsafeBufferPointer(start: characters, count: length), as: UTF16.self)
    }

    static func terminate(_ pid: DWORD) {
        guard let handle = OpenProcess(0x0001 /* PROCESS_TERMINATE */, false, pid) else { return }
        defer { CloseHandle(handle) }
        _ = TerminateProcess(handle, 1)
    }

    // MARK: - Windows

    // Cửa sổ cấp cao nhất (top-level) của các process.
    static func topLevelWindows(of pids: Set<DWORD>) -> [HWND] {
        var windows: [HWND] = []
        var current: HWND? = nil
        while let next = FindWindowExW(nil, current, nil, nil) {
            var pid: DWORD = 0
            GetWindowThreadProcessId(next, &pid)
            if pids.contains(pid) { windows.append(next) }
            current = next
        }
        return windows
    }

    static func visibleWindowCount(of pids: Set<DWORD>) -> Int {
        topLevelWindows(of: pids).filter { IsWindowVisible($0) }.count
    }

    // Hỏi từng cửa sổ có cho kết thúc phiên không (WM_QUERYENDSESSION, bỏ qua cửa sổ treo), rồi báo
    // WM_ENDSESSION: TRUE nếu không cửa sổ nào từ chối, FALSE (huỷ) nếu có. Cửa sổ truyền dưới dạng số
    // (bit pattern của HWND) để chạy ngoài main actor: SendMessageTimeoutW chờ cửa sổ trả lời.
    nonisolated static func endSession(windows: [UInt]) -> Bool {
        let handles = windows.compactMap { HWND(bitPattern: $0) }
        guard !handles.isEmpty else { return false }
        let closeApp: LPARAM = 0x1 // ENDSESSION_CLOSEAPP
        var refused = false
        for window in handles {
            var answer: DWORD_PTR = 0
            let sent = SendMessageTimeoutW(window, 0x0011 /* WM_QUERYENDSESSION */, 0, closeApp,
                                           0x0002 /* SMTO_ABORTIFHUNG */, 3000, &answer)
            if sent != 0, answer == 0 { refused = true }
        }
        for window in handles {
            _ = PostMessageW(window, 0x0016 /* WM_ENDSESSION */, refused ? 0 : 1, closeApp)
        }
        return !refused
    }

    @discardableResult
    static func postClose(toWindowsOf pids: Set<DWORD>) -> Int {
        let visible = topLevelWindows(of: pids).filter { IsWindowVisible($0) }
        for window in visible {
            _ = PostMessageW(window, 0x0010 /* WM_CLOSE */, 0, 0)
        }
        return visible.count
    }

    // MARK: - MSIX

    // Id của <Application> trong AppxManifest.xml: tìm từ exe của process Claude gần nhất, không thì
    // hỏi PowerShell (Get-AppxPackage); mặc định "Claude".
    private func packageApplicationID(family: String) -> String {
        var candidates: [URL] = []
        if let image = lastImagePath {
            var directory = URL(fileURLWithPath: image).deletingLastPathComponent()
            for _ in 0..<3 {
                candidates.append(directory.appendingPathComponent("AppxManifest.xml"))
                directory = directory.deletingLastPathComponent()
            }
        }
        if let location = Self.packageInstallLocation(family: family) {
            candidates.append(URL(fileURLWithPath: location).appendingPathComponent("AppxManifest.xml"))
        }
        for manifest in candidates {
            if let text = try? String(contentsOf: manifest, encoding: .utf8),
               let id = WindowsClaudeLayout.applicationID(fromManifest: text) {
                return id
            }
        }
        return "Claude"
    }

    private static func packageInstallLocation(family: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: systemDirectory + "\\WindowsPowerShell\\v1.0\\powershell.exe")
        let script = "(Get-AppxPackage | Where-Object { $_.PackageFamilyName -eq '\(family.replacingOccurrences(of: "'", with: "''"))' } | Select-Object -First 1).InstallLocation"
        process.arguments = ["-NoProfile", "-NonInteractive", "-Command", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static var systemDirectory: String {
        var buffer = [WCHAR](repeating: 0, count: Int(MAX_PATH) + 1)
        let length = GetSystemDirectoryW(&buffer, UINT(buffer.count))
        guard length > 0 else { return "C:\\Windows\\System32" }
        return String(decoding: buffer[0..<Int(length)], as: UTF16.self)
    }

    private func log(_ message: String) {
        WindowsLog.write("WindowsClaudeApp: " + message)
    }
}

// INVALID_HANDLE_VALUE ((HANDLE)(LONG_PTR)-1) là macro có ép kiểu nên Swift không nhập được.
public let invalidHandle = HANDLE(bitPattern: -1)

// Đường dẫn kiểu Windows ("C:\\dir\\file") từ URL (Foundation có thể trả "/C:/dir/file").
public func nativePath(_ url: URL) -> String {
    WindowsClaudeLayout.nativePath(url.path)
}

// Chuỗi UTF-16 kết thúc bằng 0 cho tham số LPCWSTR.
public func wide(_ text: String) -> [WCHAR] {
    Array(text.utf16) + [0]
}

// Nhật ký nhỏ trong thư mục dữ liệu ClaudeHop (tray chạy subsystem Windows nên không có stderr).
public enum WindowsLog {
    public static var fileURL: URL { PlatformPaths.claudeHopData.appendingPathComponent("claudehop.log") }

    public static func write(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        let url = fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? NSNumber, size.intValue > 1_000_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
#endif
