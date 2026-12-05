import Foundation

public enum ClaudeDesktopError: LocalizedError {
    case appNotFound
    case quitTimedOut

    public var errorDescription: String? {
        switch self {
        case .appNotFound: return L("Claude Desktop is not installed (com.anthropic.claudefordesktop).")
        case .quitTimedOut: return L("Claude Desktop did not quit in time.")
        }
    }
}

// Phần không phụ thuộc nền tảng của Claude Desktop: thư mục dữ liệu, các file chứa đăng nhập,
// đọc/ghi config.json. Thoát / mở lại app là việc riêng của từng nền tảng (ClaudeAppController).
public enum ClaudeDesktop {
    public static let bundleIdentifier = "com.anthropic.claudefordesktop"

    // Biến môi trường trỏ thư mục dữ liệu Claude sang chỗ khác (test, hoặc bản cài đặt lạ).
    public static let dataDirectoryEnvironmentKey = "CLAUDEHOP_CLAUDE_DATA_DIR"

    // CLAUDEHOP_CLAUDE_DATA_DIR dùng cho test, để không đụng vào dữ liệu Claude thật.
    public static let dataDirectory: URL = {
        if let override = ProcessInfo.processInfo.environment[dataDirectoryEnvironmentKey], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return defaultDataDirectory
    }()

    // Thư mục dữ liệu mặc định của Claude Desktop theo nền tảng:
    // macOS ~/Library/Application Support/Claude, Windows %APPDATA%\Claude,
    // Linux ${XDG_CONFIG_HOME:-~/.config}/Claude (Electron dùng app name "Claude").
    // Windows: bản cài MSIX ghi vào %LOCALAPPDATA%\Packages\Claude_…\LocalCache\Roaming\Claude
    // (xem WindowsClaudeLayout.dataDirectory).
    public static var defaultDataDirectory: URL {
        #if os(Windows)
        return WindowsClaudeLayout.dataDirectory(
            appData: PlatformPaths.applicationSupport,
            localAppData: PlatformPaths.localAppData
        )
        #else
        return PlatformPaths.applicationSupport.appendingPathComponent("Claude", isDirectory: true)
        #endif
    }

    public static var configURL: URL { dataDirectory.appendingPathComponent("config.json") }
    public static var configJournalURL: URL { dataDirectory.appendingPathComponent("config.json.journal") }

    // File/thư mục giữ trạng thái đăng nhập claude.ai (cookie sessionKey, storage của web view).
    // Chỉ những thứ này được hoán đổi khi đổi tài khoản; mọi thứ khác (session Code,
    // cowork, MCP config, worktree...) dùng chung nên vẫn giữ nguyên.
    // Chromium trên Windows chuyển cookie vào Network/ (có file NetworkDataMigrated): thiếu hai item
    // này thì cookie sessionKey không được lưu / xoá / hoán đổi, Claude cứ đăng nhập lại tài khoản cũ
    // (đã thấy trên Claude Desktop 18.35363.2 cho Windows). macOS và Linux vẫn để Cookies ở gốc.
    public static let authItems = [
        "Cookies",
        "Cookies-journal",
        "Network/Cookies",
        "Network/Cookies-journal",
        "Local Storage",
        "Session Storage",
        "IndexedDB",
        "WebStorage",
    ]

    // Key trong config.json chứa token OAuth (đã mã hoá bằng khoá của Claude: Keychain "Claude Safe
    // Storage" trên macOS, libsecret/kwallet trên Linux, DPAPI trên Windows) và account đang đăng nhập.
    public static let authConfigKeys = [
        "oauth:tokenCache",
        "oauth:tokenCacheV2",
        "lastKnownAccountUuid",
    ]

    public static let accountUUIDKey = "lastKnownAccountUuid"

    public static func readConfig() -> [String: Any]? {
        guard let data = try? Data(contentsOf: configURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object
    }

    // Ghi config.json (đúng kiểu Claude ghi: tab-indent) rồi xoá journal còn sót,
    // để Claude không "replay" journal cũ đè lên token vừa đổi.
    public static func writeConfig(_ config: [String: Any]) throws {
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

    public static func currentAccountUUID() -> String? {
        guard let value = readConfig()?[accountUUIDKey] as? String, isValidAccountID(value) else { return nil }
        return value
    }

    // UUID tài khoản được ghép vào tên file/thư mục (sidebar-base/<uuid>.json, settings-backups,
    // claude-code-sessions/<uuid>) và dùng để thay chuỗi trong cài đặt chép từ master: chỉ nhận chữ,
    // số, "-" và "_", để giá trị lạ trong config.json ("../x", "a\b", "") không đi ra ngoài thư mục
    // hay làm hỏng việc thay chuỗi. Claude ghi UUID thường (8-4-4-4-12 chữ hex).
    public static func isValidAccountID(_ value: String) -> Bool {
        (1...128).contains(value.utf8.count) && value.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x2D || byte == 0x5F
        }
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

// Thư mục theo nền tảng cho dữ liệu của Claude và của ClaudeHop.
public enum PlatformPaths {
    // Gốc chứa thư mục dữ liệu của app: macOS ~/Library/Application Support, Windows %APPDATA%,
    // Linux/BSD ${XDG_CONFIG_HOME:-~/.config} (giống Electron app.getPath("appData")).
    public static var applicationSupport: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #if os(macOS)
        return home.appendingPathComponent("Library/Application Support", isDirectory: true)
        #elseif os(Windows)
        if let appData = ProcessInfo.processInfo.environment["APPDATA"], !appData.isEmpty {
            return URL(fileURLWithPath: appData, isDirectory: true)
        }
        return home.appendingPathComponent("AppData/Roaming", isDirectory: true)
        #else
        if let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], xdg.hasPrefix("/") {
            return URL(fileURLWithPath: xdg, isDirectory: true)
        }
        return home.appendingPathComponent(".config", isDirectory: true)
        #endif
    }

    #if os(Windows)
    // %LOCALAPPDATA% (nơi cài Claude bản Squirrel và thư mục Packages của bản MSIX).
    public static var localAppData: URL {
        if let local = ProcessInfo.processInfo.environment["LOCALAPPDATA"], !local.isEmpty {
            return URL(fileURLWithPath: local, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("AppData/Local", isDirectory: true)
    }
    #endif

    // Biến môi trường trỏ thư mục dữ liệu của ClaudeHop sang chỗ khác (test, chạy thử).
    public static let claudeHopDataEnvironmentKey = "CLAUDEHOP_DATA_DIR"

    // Thư mục dữ liệu của ClaudeHop: snapshot đăng nhập, profiles.json, backup...
    public static var claudeHopData: URL {
        if let override = ProcessInfo.processInfo.environment[claudeHopDataEnvironmentKey], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return applicationSupport.appendingPathComponent("ClaudeHop", isDirectory: true)
    }
}
