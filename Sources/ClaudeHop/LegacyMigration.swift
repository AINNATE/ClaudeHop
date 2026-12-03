import Foundation

// App từng tên là MultiClaude (bundle id local.multiclaude.menubar). Lần chạy đầu dưới tên
// ClaudeHop: chuyển thư mục dữ liệu và tuỳ chọn UserDefaults sang tên mới để không mất tài khoản
// đã lưu, master, backup và các tuỳ chọn. Chỉ chạy khi chỗ mới chưa có gì, nên an toàn khi gọi lại.
enum LegacyMigration {
    static let legacyBundleIdentifier = "local.multiclaude.menubar"
    static let legacyFolderName = "MultiClaude"
    static let folderName = "ClaudeHop"

    static func run() {
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        do {
            if try migrateDataFolder(in: support) {
                NSLog("ClaudeHop: moved data folder from %@", legacyFolderName)
            }
        } catch {
            NSLog("ClaudeHop: could not move the legacy data folder: %@", error.localizedDescription)
        }
        let copied = migrateDefaults(from: legacyBundleIdentifier, into: .standard)
        if copied > 0 {
            NSLog("ClaudeHop: copied %d preferences from %@", copied, legacyBundleIdentifier)
        }
    }

    // Đổi tên <support>/MultiClaude thành <support>/ClaudeHop nếu chỗ mới chưa tồn tại.
    @discardableResult
    static func migrateDataFolder(in support: URL) throws -> Bool {
        let fm = FileManager.default
        let legacy = support.appendingPathComponent(legacyFolderName, isDirectory: true)
        let current = support.appendingPathComponent(folderName, isDirectory: true)
        guard fm.fileExists(atPath: legacy.path), !fm.fileExists(atPath: current.path) else { return false }
        try fm.moveItem(at: legacy, to: current)
        return true
    }

    // Chép các khoá của domain cũ mà domain mới chưa có. Giữ nguyên domain cũ (không xoá gì).
    @discardableResult
    static func migrateDefaults(from legacyDomain: String, into defaults: UserDefaults) -> Int {
        guard let legacy = defaults.persistentDomain(forName: legacyDomain) else { return 0 }
        var copied = 0
        for (key, value) in legacy where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
            copied += 1
        }
        return copied
    }
}
