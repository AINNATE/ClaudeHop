import Foundation

// Đồng bộ section trên sidebar (tên, thứ tự, session nào thuộc section nào) giữa các tài khoản.
//
// Claude lưu các thứ này trong Local Storage (LevelDB) của web view claude.ai, dưới dạng JSON
// và gắn theo scope "<accountUuid>/<orgUuid>". Mỗi tài khoản có Local Storage riêng (ClaudeHop
// hoán đổi nó khi đổi tài khoản) và scope riêng, nên phải chép phần dữ liệu của scope nguồn
// sang scope đích. Chỉ gọi khi Claude Desktop đã thoát hẳn.
enum SidebarSync {
    static let keys = [
        "dframe-store",
        "LSS-persisted.dframe-group-scopes",
        "LSS-persisted.dframe-code-sections",
    ]
    private static let origin = "_https://claude.ai"
    private static let scopeKeyField = "lastSidebarScopeKey"

    static func leveldbDirectory(in localStorageParent: URL) -> URL {
        localStorageParent.appendingPathComponent("Local Storage/leveldb", isDirectory: true)
    }

    // "Projection": phần dữ liệu sidebar của đúng một scope, tách khỏi tài khoản.
    // Dạng [tên key Local Storage: cây JSON chỉ gồm các nhánh dẫn tới scope], trong đó chỗ của
    // scope được thay bằng `placeholder`. Nhờ vậy so sánh, gộp, và ghi sang scope khác dễ dàng.
    typealias Projection = [String: Any]
    static let placeholder = "@scope"

    static func projection(in directory: URL, scope: String) throws -> Projection? {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        let values = try LevelDB(directory: directory).readAll()
        var result: Projection = [:]
        for name in keys {
            guard let raw = values[storageKey(name)] ?? nil,
                  let json = decode(raw),
                  let projected = project(json, scope: scope)
            else { continue }
            result[name] = projected
        }
        return result.isEmpty ? nil : result
    }

    // Ghi projection vào các scope đích. Scope khác và trường không theo scope được giữ nguyên.
    @discardableResult
    static func apply(_ projection: Projection, to directory: URL, scopes: [String]) throws -> Bool {
        guard !scopes.isEmpty, FileManager.default.fileExists(atPath: directory.path) else { return false }
        let db = LevelDB(directory: directory)
        let values = try db.readAll()
        var writes: [Data: Data] = [:]
        for (name, tree) in projection {
            guard keys.contains(name), let tree = tree as? [String: Any] else { continue }
            let key = storageKey(name)
            let merged = inject(tree, onto: (values[key] ?? nil).flatMap(decode) ?? [String: Any](), scopes: scopes)
            if name == serverSyncedKey {
                // dframe-store còn được Claude đồng bộ lên server theo từng tài khoản, và khi mở
                // app thì bản server thắng. Đánh dấu "có chỉnh sửa ở máy chưa đẩy lên" để Claude
                // giữ bản này và tải nó lên server, thay vì ghi đè bằng bản server cũ.
                let pendingKey = storageKey(pendingFlagName)
                if (values[pendingKey] ?? nil) != pendingFlagValue {
                    writes[pendingKey] = pendingFlagValue
                }
            }
            guard let encoded = encode(merged), encoded != (values[key] ?? nil) else { continue }
            writes[key] = encoded
        }
        try db.put(writes)
        return !writes.isEmpty
    }

    // Chép sidebar của sourceScope (trong source) sang từng targetScope (trong target).
    // Không bao giờ chép một sidebar rỗng: kèm cờ pending, nó sẽ được tải lên server và xoá
    // section của tài khoản đích.
    @discardableResult
    static func copy(from source: URL, scope sourceScope: String, to target: URL, scopes targetScopes: [String]) throws -> Bool {
        let sameDatabase = source.standardizedFileURL.path == target.standardizedFileURL.path
        let targets = sameDatabase ? targetScopes.filter { $0 != sourceScope } : targetScopes
        guard let projected = try projection(in: source, scope: sourceScope),
              (groupCount(in: projected) ?? 0) > 0
        else { return false }
        return try apply(projected, to: target, scopes: targets)
    }

    // Số section tự tạo trong projection (dframe-store → state.customGroupsByScope[scope].groups).
    static func groupCount(in projection: Projection) -> Int? {
        let state = (projection[serverSyncedKey] as? [String: Any])?["state"] as? [String: Any]
        let byScope = state?["customGroupsByScope"] as? [String: Any]
        return ((byScope?[placeholder] as? [String: Any])?["groups"] as? [Any])?.count
    }

    // Gộp ba chiều: base là bản đã chép sang tài khoản phụ, ours là bản tài khoản phụ hiện có,
    // theirs là bản của master. Chỗ nào chỉ một bên đổi thì lấy bên đó; hai bên cùng đổi một
    // giá trị không phải object thì lấy ours (chỉnh sửa gần nhất). Key bị một bên xoá mà bên kia
    // không đổi thì bị xoá.
    static func merge3(base: Any?, ours: Any?, theirs: Any?) -> Any? {
        if same(ours, base) { return theirs }
        if same(theirs, base) { return ours }
        if same(ours, theirs) { return ours }
        if let o = ours as? [String: Any], let t = theirs as? [String: Any] {
            let b = base as? [String: Any] ?? [:]
            var out: [String: Any] = [:]
            for key in Set(o.keys).union(t.keys).union(b.keys) {
                if let value = merge3(base: b[key], ours: o[key], theirs: t[key]) { out[key] = value }
            }
            return out
        }
        return ours ?? theirs
    }

    static func same(_ lhs: Any?, _ rhs: Any?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (l?, r?): return canonical(l) == canonical(r)
        default: return false
        }
    }

    static func canonical(_ json: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: [json], options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static let serverSyncedKey = "dframe-store"
    // Claude chấp nhận "1" là cờ pending hợp lệ cho mọi tài khoản (xem README).
    static let pendingFlagName = "ccd-sync-pending:ccd/dframe-store"
    private static let pendingFlagValue = Data([1]) + Data("1".utf8)

    // Scope cuối cùng mà Claude dùng cho tài khoản này (nếu còn trong Local Storage).
    static func lastScope(in directory: URL, account: String) -> String? {
        guard FileManager.default.fileExists(atPath: directory.path),
              let raw = try? LevelDB(directory: directory).get(storageKey("dframe-store")),
              let json = decode(raw) as? [String: Any],
              let state = json["state"] as? [String: Any],
              let scope = state[scopeKeyField] as? String,
              scope.hasPrefix(account + "/")
        else { return nil }
        return scope
    }

    // MARK: - Chromium Local Storage encoding

    // Key: "_" + origin + "\0" + "\u{1}" + tên (Latin-1).
    static func storageKey(_ name: String) -> Data {
        var data = Data(origin.utf8)
        data.append(contentsOf: [0, 1])
        data.append(Data(name.utf8))
        return data
    }

    // Value: byte đầu 1 = Latin-1, 0 = UTF-16LE.
    static func decode(_ raw: Data) -> Any? {
        guard let marker = raw.first else { return nil }
        let body = raw.dropFirst()
        let text: String?
        switch marker {
        case 0: text = String(data: Data(body), encoding: .utf16LittleEndian)
        case 1: text = String(data: Data(body), encoding: .isoLatin1)
        default: text = nil
        }
        guard let data = text?.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    static func encode(_ json: Any) -> Data? {
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        if text.unicodeScalars.allSatisfy({ $0.value <= 0xFF }), let latin1 = text.data(using: .isoLatin1) {
            return Data([1]) + latin1
        }
        guard let utf16 = text.data(using: .utf16LittleEndian) else { return nil }
        return Data([0]) + utf16
    }

    // Số section tự tạo của scope trong dframe-store (state.customGroupsByScope[scope].groups).
    static func groupCount(in store: Any, scope: String) -> Int? {
        guard let state = (store as? [String: Any])?["state"] as? [String: Any],
              let byScope = state["customGroupsByScope"] as? [String: Any],
              let entry = byScope[scope] as? [String: Any],
              let groups = entry["groups"] as? [Any]
        else { return nil }
        return groups.count
    }

    // MARK: - JSON grafting

    // Giữ lại các nhánh dẫn tới key == scope; giá trị của scope đặt dưới `placeholder`.
    private static func project(_ json: Any, scope: String) -> [String: Any]? {
        guard let dict = json as? [String: Any] else { return nil }
        var out: [String: Any] = [:]
        if let scoped = dict[scope] { out[placeholder] = scoped }
        for (key, value) in dict where key != scope {
            if let sub = project(value, scope: scope) { out[key] = sub }
        }
        return out.isEmpty ? nil : out
    }

    // Ngược với project: đặt giá trị của `placeholder` vào từng scope đích, ở đúng vị trí.
    private static func inject(_ tree: [String: Any], onto target: Any, scopes: [String]) -> [String: Any] {
        var result = target as? [String: Any] ?? [:]
        for (key, value) in tree {
            if key == placeholder {
                for scope in scopes { result[scope] = value }
            } else if let sub = value as? [String: Any] {
                result[key] = inject(sub, onto: result[key] ?? [String: Any](), scopes: scopes)
            }
        }
        return result
    }
}
