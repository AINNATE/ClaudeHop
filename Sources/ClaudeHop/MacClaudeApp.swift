import AppKit

// Thoát / mở Claude Desktop trên macOS qua NSWorkspace.
@MainActor
final class MacClaudeApp: ClaudeAppController {
    static let shared = MacClaudeApp()

    // Instance chính của Claude dùng thư mục dữ liệu mặc định. Bỏ qua các instance mở bằng
    // `open -n ... --user-data-dir=...` (vd "Claude Work") vì chúng có dữ liệu riêng.
    func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == ClaudeDesktop.bundleIdentifier && !Self.usesCustomDataDirectory($0.processIdentifier)
        }
    }

    var isRunning: Bool { !runningApps().isEmpty }

    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeDesktop.bundleIdentifier) != nil
    }

    private static func usesCustomDataDirectory(_ pid: pid_t) -> Bool {
        guard let arguments = processArguments(pid) else { return false }
        for argument in arguments where argument.hasPrefix("--user-data-dir") {
            var value = argument.dropFirst("--user-data-dir".count)
            if value.hasPrefix("=") { value = value.dropFirst() }
            let url = URL(fileURLWithPath: (String(value) as NSString).expandingTildeInPath).standardizedFileURL
            return url.path != ClaudeDesktop.dataDirectory.standardizedFileURL.path
        }
        return false
    }

    // Đọc argv của process qua sysctl KERN_PROCARGS2: [argc][exec path][\0...][argv0]\0[argv1]\0...
    private static func processArguments(_ pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }

        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 } // exec path
        while index < size, buffer[index] == 0 { index += 1 } // padding

        var arguments: [String] = []
        var start = index
        while index < size, arguments.count < argc {
            if buffer[index] == 0 {
                arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
                start = index + 1
            }
            index += 1
        }
        return arguments
    }

    // Thoát nhẹ nhàng (như Cmd+Q) rồi chờ mọi process của Claude tắt hẳn.
    func quit(timeout: TimeInterval) async throws {
        guard isRunning else { return }
        runningApps().forEach { $0.terminate() }
        if try await waitUntilStopped(timeout: timeout) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    func forceQuit() async throws {
        runningApps().forEach { $0.forceTerminate() }
        if try await waitUntilStopped(timeout: 10) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    private func waitUntilStopped(timeout: TimeInterval) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isRunning {
                // Cho các helper process kịp nhả file (SQLite, leveldb) sau khi app chính thoát.
                try await Task.sleep(nanoseconds: 1_500_000_000)
                return true
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    func launch() async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeDesktop.bundleIdentifier) else {
            throw ClaudeDesktopError.appNotFound
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
