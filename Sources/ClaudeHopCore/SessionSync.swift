import Foundation
#if os(Windows)
import WinSDK
#endif

// Đồng bộ session giữa các tài khoản theo một tài khoản "master".
//
// Claude lưu session tại <root>/<accountUuid>/<orgUuid>/ (root = claude-code-sessions,
// local-agent-mode-sessions). File session không chứa ID tài khoản, nên chỉ cần mọi thư mục org
// có cùng nội dung là tài khoản nào cũng thấy đủ session.
//
// KHÔNG dùng symlink: Claude Desktop (từ bản 18.x) mở thư mục session bằng safe-fs, từ chối đi qua
// symlink (ENOTDIR / ERR_SAFE_FS_SYMLINK). Khi thư mục org là symlink, mọi lần lưu session đều
// thất bại âm thầm và session mới chỉ còn trong bộ nhớ, mất khi Claude thoát. Vì vậy mỗi tài khoản
// giữ thư mục thật, và ClaudeHop chép qua lại lúc đổi tài khoản (bản mới hơn thắng).
//
// Chỉ gọi khi Claude Desktop đã thoát hẳn.
public enum SessionSync {
    static let roots = ["claude-code-sessions", "local-agent-mode-sessions"]

    public struct Report: Equatable {
        // Symlink cũ (do bản ClaudeHop trước tạo ra) đã được thay bằng thư mục thật.
        public var materialized = 0
        // Số file đã chép (vào master hoặc ra các tài khoản phụ).
        public var copied = 0
        // Số file session bị bỏ vì đã có tombstone deleted_<id> (đã chuyển vào backup).
        public var removed = 0

        public init() {}
    }

    private static var fm: FileManager { .default }

    // Hai chiều: gộp mọi thư mục org của tài khoản phụ vào thư mục org chính của master, rồi
    // chép kết quả ra lại từng thư mục đó. Cùng một file thì bản sửa sau cùng (mtime) thắng.
    // File của master bị thay hoặc bị bỏ được giữ trong backupDirectory.
    @discardableResult
    static func sync(master: String, others: [String], backupDirectory: URL) throws -> Report {
        var report = Report()
        guard isSafeComponent(master) else { return report }
        for root in roots {
            let rootURL = ClaudeDesktop.dataDirectory.appendingPathComponent(root, isDirectory: true)
            guard let masterOrg = primaryOrgDirectory(rootURL.appendingPathComponent(master, isDirectory: true)) else {
                continue
            }
            let backupRoot = backupDirectory.appendingPathComponent(root, isDirectory: true)
            var peers: [URL] = []
            for account in Set(others).sorted() where account != master && isSafeComponent(account) {
                let accountURL = rootURL.appendingPathComponent(account, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(atPath: accountURL.path) else { continue }
                for org in entries.sorted() where isSafeComponent(org) {
                    let orgURL = accountURL.appendingPathComponent(org, isDirectory: true)
                    if isSymlink(orgURL) {
                        let target = symlinkDestination(orgURL).map { URL(fileURLWithPath: $0, isDirectory: true) }
                        try fm.removeItem(at: orgURL)
                        try fm.createDirectory(at: orgURL, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                        // Trỏ về master cũ: lấy lại nội dung của nó để không mất gì.
                        if let target, isDirectory(target), target.standardizedFileURL.path != masterOrg.standardizedFileURL.path {
                            report.copied += try mirror(from: target, into: orgURL, backup: nil)
                        }
                        report.materialized += 1
                        peers.append(orgURL)
                    } else if isDirectory(orgURL) {
                        peers.append(orgURL)
                    }
                }
            }
            guard !peers.isEmpty else { continue }

            for peer in peers {
                report.copied += try mirror(from: peer, into: masterOrg, backup: backupRoot)
            }
            report.removed += try applyTombstones(in: masterOrg, backup: backupRoot)
            for peer in peers {
                report.copied += try mirror(from: masterOrg, into: peer, backup: nil)
                _ = try applyTombstones(in: peer, backup: nil)
            }
        }
        return report
    }

    // Bỏ đồng bộ: thư mục đã là thư mục thật nên chỉ cần thay các symlink cũ (nếu còn) bằng bản
    // sao thật của nội dung đang dùng chung.
    @discardableResult
    static func unlink(accounts: [String]) throws -> Int {
        var restored = 0
        for root in roots {
            let rootURL = ClaudeDesktop.dataDirectory.appendingPathComponent(root, isDirectory: true)
            for account in Set(accounts) where isSafeComponent(account) {
                let accountURL = rootURL.appendingPathComponent(account, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(atPath: accountURL.path) else { continue }
                for org in entries where isSymlink(accountURL.appendingPathComponent(org)) {
                    let orgURL = accountURL.appendingPathComponent(org, isDirectory: true)
                    let target = symlinkDestination(orgURL)
                    try fm.removeItem(at: orgURL)
                    if let target, isDirectory(URL(fileURLWithPath: target, isDirectory: true)) {
                        try fm.copyItem(atPath: target, toPath: orgURL.path)
                    } else {
                        try fm.createDirectory(at: orgURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                    }
                    restored += 1
                }
            }
        }
        return restored
    }

    // Thư mục org chính của một tài khoản: thư mục thật (không phải symlink) có nhiều mục nhất.
    static func primaryOrgDirectory(_ accountURL: URL) -> URL? {
        guard let entries = try? fm.contentsOfDirectory(atPath: accountURL.path) else { return nil }
        let candidates = entries.compactMap { name -> (URL, Int)? in
            let url = accountURL.appendingPathComponent(name, isDirectory: true)
            guard isSafeComponent(name), !isSymlink(url), isDirectory(url) else { return nil }
            let count = (try? fm.contentsOfDirectory(atPath: url.path).count) ?? 0
            return (url, count)
        }
        return candidates.max { lhs, rhs in
            lhs.1 != rhs.1 ? lhs.1 < rhs.1 : lhs.0.lastPathComponent > rhs.0.lastPathComponent
        }?.0
    }

    // Chép từ source sang destination những file destination chưa có hoặc có bản cũ hơn.
    // Không bao giờ xoá gì ở destination. Bỏ qua symlink và file tạm/ẩn.
    private static func mirror(from source: URL, into destination: URL, backup: URL?) throws -> Int {
        var copied = 0
        for name in try fm.contentsOfDirectory(atPath: source.path) where isSafeComponent(name) {
            let from = source.appendingPathComponent(name)
            let to = destination.appendingPathComponent(name)
            if isSymlink(from) || isSymlink(to) { continue }
            if isDirectory(from) {
                if !fm.fileExists(atPath: to.path) {
                    try fm.copyItem(at: from, to: to)
                    copied += 1
                } else if isDirectory(to) {
                    copied += try mirror(from: from, into: to, backup: backup?.appendingPathComponent(name, isDirectory: true))
                }
                continue
            }
            guard isRegularFile(from) else { continue }
            if fm.fileExists(atPath: to.path) {
                guard isRegularFile(to), isNewer(from, than: to) else { continue }
                if let backup { try keepCopy(of: to, in: backup) }
            }
            try replace(to, withCopyOf: from)
            copied += 1
        }
        return copied
    }

    // Claude xoá session bằng cách ghi deleted_<id> rồi xoá local_<id>.json. Sau khi chép qua lại,
    // một bản local_<id>.json cũ từ tài khoản khác có thể "sống lại": bỏ nó đi theo tombstone.
    private static func applyTombstones(in directory: URL, backup: URL?) throws -> Int {
        var removed = 0
        let names = Set((try? fm.contentsOfDirectory(atPath: directory.path)) ?? [])
        for name in names where name.hasPrefix("deleted_") {
            let sessionFile = "local_" + name.dropFirst("deleted_".count) + ".json"
            guard names.contains(sessionFile) else { continue }
            let url = directory.appendingPathComponent(sessionFile)
            if let backup {
                try keepCopy(of: url, in: backup)
            }
            try fm.removeItem(at: url)
            removed += 1
        }
        return removed
    }

    private static func isNewer(_ lhs: URL, than rhs: URL) -> Bool {
        guard let l = modificationDate(lhs), let r = modificationDate(rhs) else { return false }
        // Đặt lại mtime sau khi chép bị làm tròn (nano → micro giây), nên cần một dung sai nhỏ
        // để file vừa chép không bị coi là "cũ hơn" và chép lại mãi.
        return l.timeIntervalSince(r) > 0.001
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    // Ghi qua file tạm cùng thư mục rồi rename, giữ nguyên mtime của nguồn để lần sau so sánh đúng.
    private static func replace(_ destination: URL, withCopyOf source: URL) throws {
        let temp = destination.deletingLastPathComponent()
            .appendingPathComponent(".claudehop-\(UUID().uuidString).tmp")
        try fm.copyItem(at: source, to: temp)
        if let date = modificationDate(source) {
            try? fm.setAttributes([.modificationDate: date], ofItemAtPath: temp.path)
        }
        if let error = renameReplacing(temp, destination) {
            try? fm.removeItem(at: temp)
            throw error
        }
    }

    // rename() của POSIX thay file đích một cách nguyên tử; rename() của CRT trên Windows lại báo
    // EEXIST khi đích đã có, nên dùng MoveFileExW(MOVEFILE_REPLACE_EXISTING).
    private static func renameReplacing(_ source: URL, _ destination: URL) -> Error? {
        #if os(Windows)
        let from = Array(WindowsClaudeLayout.nativePath(source.path).utf16) + [0]
        let to = Array(WindowsClaudeLayout.nativePath(destination.path).utf16) + [0]
        let flags = DWORD(0x1 /* MOVEFILE_REPLACE_EXISTING */ | 0x8 /* MOVEFILE_WRITE_THROUGH */)
        guard MoveFileExW(from, to, flags) else {
            return NSError(domain: "ClaudeHop.Win32", code: Int(GetLastError()))
        }
        return nil
        #else
        guard rename(source.path, destination.path) == 0 else {
            return NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return nil
        #endif
    }

    private static func keepCopy(of url: URL, in backup: URL) throws {
        try fm.createDirectory(at: backup, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.copyItem(at: url, to: uniqueURL(backup.appendingPathComponent(url.lastPathComponent)))
    }

    private static func uniqueURL(_ url: URL) -> URL {
        var candidate = url
        var index = 2
        while fm.fileExists(atPath: candidate.path) || isSymlink(candidate) {
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent)-\(index)")
            index += 1
        }
        return candidate
    }

    static func isSymlink(_ url: URL) -> Bool {
        (try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    private static func symlinkDestination(_ url: URL) -> String? {
        try? fm.destinationOfSymbolicLink(atPath: url.path)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        (try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeRegular
    }

    // Chặn tên rỗng, "..", hay chứa "/" để không đi ra ngoài thư mục Claude.
    private static func isSafeComponent(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.hasPrefix(".") && !name.contains("/")
    }
}
