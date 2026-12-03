#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

// Chép cài đặt của Claude (lưu trong Local Storage của web view claude.ai) từ master sang tài khoản
// phụ: chế độ quyền theo thư mục, đã đồng ý auto mode, editor ưa thích, các banner/onboarding đã
// tắt, v.v. Local Storage được ClaudeHop hoán đổi nguyên khối theo tài khoản, và nhiều khoá còn
// gắn UUID tài khoản/org ("...auto-mode-consented.<accountUuid>"), nên tài khoản mới không có gì
// và Claude hỏi lại từ đầu.
//
// Cách làm: mỗi khoá của origin claude.ai trong snapshot master được ghi sang Local Storage đang
// dùng, sau khi đổi UUID tài khoản/org của master thành của tài khoản đích (trong tên khoá lẫn giá
// trị). Gộp ba chiều theo "base" (hash của bản đã chép lần trước): khoá tài khoản đích đã tự sửa mà
// master không đổi thì giữ bản của đích; còn lại bản của master thắng. Khoá chỉ đích có thì giữ
// nguyên. Chỉ gọi khi Claude đã thoát.
enum SettingsSync {
    private static let originPrefix = Data("_https://claude.ai".utf8) + Data([0, 1])

    // Không chép: định danh/phiên đăng nhập và cache theo tài khoản, analytics, secret, đồng ý điều
    // khoản (mỗi tài khoản tự đồng ý), xác thực nâng cao, quyền tạm của artifact, chủ sở hữu đồng bộ
    // và danh tính shell (chứa UUID tài khoản/org đang mở), cache nhánh/PR, mốc thời gian nội bộ, dữ
    // liệu tạm theo session, và sidebar (SidebarSync lo riêng).
    static let excludedPrefixes = [
        "__qk_", "rq-cache", "react-query-cache", "claudeai.gatedImports", "claudeai.mcpBootstrapSnapshot",
        "auth:", "antalytics", "ajs_", "statsig", "intercom", "crash-report-device", "kyc",
        "consentStore", "persisted.elevated-auth", "LSS-cardinal-daily-visible-ms",
        "epitaxy-session-result:", "composer-draft", "chat-draft", "frame-comments-", "code-session-list",
        "spa", "test", "ccd-sync-", "ccd-settings-save-stamp", "shell", "frame_grant_ledger",
        "branch-status-cache", "local-pr-detected-cache", "session-diff-stats-store", "code-oniguruma",
        "cardinal-session-purge-epoch", "epitaxy-context-usage-logout-at", "claudeai-github-identity",
    ] + SidebarSync.keys

    static func isExcluded(_ name: String) -> Bool {
        excludedPrefixes.contains { name.hasPrefix($0) }
    }

    struct Mapping {
        var masterAccount: String
        var masterOrg: String?
        var targetAccount: String
        var targetOrg: String?
        // UUID của các tài khoản khác: khoá mang UUID của chúng thuộc về chúng, không chép.
        var otherAccounts: [String]

        func rewrite(_ text: String) -> String {
            var out = text.replacingOccurrences(of: masterAccount, with: targetAccount)
            if let masterOrg, let targetOrg { out = out.replacingOccurrences(of: masterOrg, with: targetOrg) }
            return out
        }
    }

    // Base: khoá (base64) → SHA-256 của giá trị master đã chép lần trước vào tài khoản đích.
    typealias Base = [String: String]

    struct Result {
        var written: Int
        var keptLocal: Int
        var base: Base
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    static func copy(from source: URL, to target: URL, mapping: Mapping) throws -> Int {
        try merge(from: source, to: target, mapping: mapping, base: [:]).written
    }

    static func merge(from source: URL, to target: URL, mapping: Mapping, base: Base) throws -> Result {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path), fm.fileExists(atPath: target.path),
              mapping.masterAccount != mapping.targetAccount
        else { return Result(written: 0, keptLocal: 0, base: base) }
        let sourceValues = try LevelDB(directory: source).readAll()
        let db = LevelDB(directory: target)
        let targetValues = try db.readAll()

        var writes: [Data: Data] = [:]
        var newBase: Base = [:]
        var kept = 0
        for (key, value) in sourceValues {
            guard let value, key.starts(with: originPrefix),
                  let name = String(data: key.dropFirst(originPrefix.count), encoding: .isoLatin1),
                  !isExcluded(name),
                  !mapping.otherAccounts.contains(where: { name.contains($0) })
            else { continue }
            let newName = mapping.rewrite(name)
            guard let newKeyName = newName.data(using: .isoLatin1) else { continue }
            let newKey = originPrefix + newKeyName
            let newValue = rewriteValue(value, mapping: mapping)
            let id = newKey.base64EncodedString()
            let masterDigest = digest(newValue)
            newBase[id] = masterDigest
            let current = targetValues[newKey] ?? nil
            guard current != newValue else { continue }
            // Đích đã sửa khác bản chép lần trước, còn master vẫn như cũ: giữ chỉnh sửa của đích.
            if base[id] == masterDigest {
                kept += 1
                continue
            }
            writes[newKey] = newValue
        }
        try db.put(writes)
        return Result(written: writes.count, keptLocal: kept, base: newBase)
    }

    // Giá trị Local Storage: byte đầu 1 = Latin-1, 0 = UTF-16LE. Đổi UUID trong chuỗi rồi mã hoá lại
    // đúng kiểu cũ; giá trị không đọc được thì chép nguyên.
    static func rewriteValue(_ raw: Data, mapping: Mapping) -> Data {
        guard let marker = raw.first else { return raw }
        let body = Data(raw.dropFirst())
        switch marker {
        case 1:
            guard let text = String(data: body, encoding: .isoLatin1),
                  let encoded = mapping.rewrite(text).data(using: .isoLatin1) else { return raw }
            return Data([1]) + encoded
        case 0:
            guard let text = String(data: body, encoding: .utf16LittleEndian),
                  let encoded = mapping.rewrite(text).data(using: .utf16LittleEndian) else { return raw }
            return Data([0]) + encoded
        default:
            return raw
        }
    }
}
