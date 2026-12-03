import AppKit

enum ClaudeDesktopError: LocalizedError {
    case appNotFound
    case quitTimedOut

    var errorDescription: String? {
        switch self {
        case .appNotFound: return L("Claude Desktop is not installed (com.anthropic.claudefordesktop).")
        case .quitTimedOut: return L("Claude Desktop did not quit in time.")
        }
    }
}

// Mọi thứ liên quan tới Claude Desktop: thư mục dữ liệu, các file chứa đăng nhập,
// thoát / mở lại app.
enum ClaudeDesktop {
    static let bundleIdentifier = "com.anthropic.claudefordesktop"

    // CLAUDEHOP_CLAUDE_DATA_DIR chỉ dùng cho test, để không đụng vào dữ liệu Claude thật.
    static let dataDirectory: URL = {
        if let override = ProcessInfo.processInfo.environment["CLAUDEHOP_CLAUDE_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
    }()

    static var configURL: URL { dataDirectory.appendingPathComponent("config.json") }
    static var configJournalURL: URL { dataDirectory.appendingPathComponent("config.json.journal") }

    // File/thư mục giữ trạng thái đăng nhập claude.ai (cookie sessionKey, storage của web view).
    // Chỉ những thứ này được hoán đổi khi đổi tài khoản; mọi thứ khác (session Code,
    // cowork, MCP config, worktree...) dùng chung nên vẫn giữ nguyên.
    static let authItems = [
        "Cookies",
        "Cookies-journal",
        "Local Storage",
        "Session Storage",
        "IndexedDB",
        "WebStorage",
    ]

    // Key trong config.json chứa token OAuth (đã mã hoá bằng Keychain "Claude Safe Storage")
    // và account đang đăng nhập.
    static let authConfigKeys = [
        "oauth:tokenCache",
        "oauth:tokenCacheV2",
        "lastKnownAccountUuid",
    ]

    static let accountUUIDKey = "lastKnownAccountUuid"

    // Instance chính của Claude dùng thư mục dữ liệu mặc định. Bỏ qua các instance mở bằng
    // `open -n ... --user-data-dir=...` (vd "Claude Work") vì chúng có dữ liệu riêng.
    static func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == bundleIdentifier && !usesCustomDataDirectory($0.processIdentifier)
        }
    }

    static var isRunning: Bool { !runningApps().isEmpty }

    private static func usesCustomDataDirectory(_ pid: pid_t) -> Bool {
        guard let arguments = processArguments(pid) else { return false }
        for argument in arguments where argument.hasPrefix("--user-data-dir") {
            var value = argument.dropFirst("--user-data-dir".count)
            if value.hasPrefix("=") { value = value.dropFirst() }
            let url = URL(fileURLWithPath: (String(value) as NSString).expandingTildeInPath).standardizedFileURL
            return url.path != dataDirectory.standardizedFileURL.path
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

    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil
    }

    static func readConfig() -> [String: Any]? {
        guard let data = try? Data(contentsOf: configURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object
    }

    // Ghi config.json (đúng kiểu Claude ghi: tab-indent) rồi xoá journal còn sót,
    // để Claude không "replay" journal cũ đè lên token vừa đổi.
    static func writeConfig(_ config: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        if let text = String(data: data, encoding: .utf8) {
            data = Data(tabIndented(text).utf8)
        }
        try data.write(to: configURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
        if FileManager.default.fileExists(atPath: configJournalURL.path) {
            try FileManager.default.removeItem(at: configJournalURL)
        }
    }

    static func currentAccountUUID() -> String? {
        guard let value = readConfig()?[accountUUIDKey] as? String, !value.isEmpty else { return nil }
        return value
    }

    // Thoát nhẹ nhàng (như Cmd+Q) rồi chờ mọi process của Claude tắt hẳn.
    @MainActor
    static func quit(timeout: TimeInterval = 20) async throws {
        guard isRunning else { return }
        runningApps().forEach { $0.terminate() }
        if try await waitUntilStopped(timeout: timeout) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    @MainActor
    static func forceQuit() async throws {
        runningApps().forEach { $0.forceTerminate() }
        if try await waitUntilStopped(timeout: 10) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    @MainActor
    private static func waitUntilStopped(timeout: TimeInterval) async throws -> Bool {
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

    @MainActor
    static func launch() async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            throw ClaudeDesktopError.appNotFound
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    // JSONSerialization indent 2 dấu cách; đổi sang tab cho giống file gốc của Claude.
    private static func tabIndented(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var spaces = 0
            for ch in line { if ch == " " { spaces += 1 } else { break } }
            return String(repeating: "\t", count: spaces / 2) + line.dropFirst(spaces)
        }.joined(separator: "\n")
    }
}
