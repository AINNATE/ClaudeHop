import Foundation

struct Profile: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    // lastKnownAccountUuid của Claude lúc chụp snapshot; dùng để biết tài khoản nào đang đăng nhập.
    var accountUUID: String?
    var savedAt: Date
}

enum ProfileStoreError: LocalizedError {
    case snapshotMissing(String)

    var errorDescription: String? {
        switch self {
        case .snapshotMissing(let name):
            return String(format: L("Saved login data for \"%@\" is missing."), name)
        }
    }
}

// Lưu danh sách tài khoản và snapshot đăng nhập của từng tài khoản tại
// ~/Library/Application Support/ClaudeHop/.
final class ProfileStore {
    static let shared = ProfileStore()

    private let fileManager = FileManager.default
    let rootDirectory: URL
    private var indexURL: URL { rootDirectory.appendingPathComponent("profiles.json") }
    private var snapshotsDirectory: URL { rootDirectory.appendingPathComponent("profiles", isDirectory: true) }

    private static let authConfigFileName = "auth-config.json"

    private(set) var profiles: [Profile] = []

    // Tài khoản mà mọi tài khoản khác dùng chung session theo (nil = không đồng bộ).
    private(set) var masterProfileID: UUID?
    // Có tự chép section sidebar giữa master và tài khoản phụ khi đổi tài khoản hay không
    // (mặc định bật). Không ảnh hưởng việc đồng bộ session.
    private(set) var syncsSidebar = true
    // Có tự chép cài đặt Claude (Local Storage, xem SettingsSync) từ master sang tài khoản phụ
    // hay không (mặc định bật).
    private(set) var syncsSettings = true
    private var settingsURL: URL { rootDirectory.appendingPathComponent("settings.json") }
    var backupsDirectory: URL { rootDirectory.appendingPathComponent("session-backups", isDirectory: true) }

    var masterProfile: Profile? {
        guard let masterProfileID else { return nil }
        return profiles.first { $0.id == masterProfileID }
    }

    init(rootDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/ClaudeHop", isDirectory: true)) {
        self.rootDirectory = rootDirectory
        try? createPrivateDirectory(rootDirectory)
        try? createPrivateDirectory(snapshotsDirectory)
        load()
    }

    func snapshotDirectory(for profile: Profile) -> URL {
        snapshotsDirectory.appendingPathComponent(profile.id.uuidString, isDirectory: true)
    }

    func profile(forAccountUUID uuid: String?) -> Profile? {
        guard let uuid else { return nil }
        return profiles.first { $0.accountUUID == uuid }
    }

    // MARK: - Index

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        profiles = (try? decoder.decode([Profile].self, from: data)) ?? []
        if let settings = try? Data(contentsOf: settingsURL),
           let decoded = try? JSONDecoder().decode(Settings.self, from: settings) {
            masterProfileID = decoded.masterProfileID
            syncsSidebar = decoded.syncSidebar ?? true
            syncsSettings = decoded.syncSettings ?? true
        }
    }

    private struct Settings: Codable {
        var masterProfileID: UUID?
        // nil = chưa từng đặt (file settings của bản cũ) → coi như bật.
        var syncSidebar: Bool?
        var syncSettings: Bool?
    }

    private func persistSettings() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Settings(masterProfileID: masterProfileID, syncSidebar: syncsSidebar, syncSettings: syncsSettings)).write(to: settingsURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settingsURL.path)
    }

    // MARK: - Session sync (chỉ gọi khi Claude Desktop đã thoát hẳn)

    // Đặt master mới. Nếu đổi từ master khác, bỏ đồng bộ cũ trước (chép dữ liệu dùng chung
    // thành bản thật) rồi mới liên kết lại theo master mới.
    func setMaster(_ profile: Profile?) throws {
        if masterProfileID != nil, masterProfileID != profile?.id {
            try SessionSync.unlink(accounts: profiles.compactMap(\.accountUUID))
        }
        masterProfileID = profile?.id
        try persistSettings()
        try syncSessions()
    }

    // Bật/tắt tự đồng bộ section sidebar. Khi tắt, xoá các "base" đã nhớ: nếu sau này bật lại,
    // chỉnh sửa section làm trong lúc tắt sẽ không bị coi là sửa từ master mà gộp ngược về master;
    // tài khoản phụ chỉ gộp về master sau khi đã nhận lại sidebar mới từ master.
    func setSidebarSync(_ enabled: Bool) throws {
        guard enabled != syncsSidebar else { return }
        syncsSidebar = enabled
        try persistSettings()
        if !enabled {
            let bases = rootDirectory.appendingPathComponent("sidebar-base", isDirectory: true)
            if fileManager.fileExists(atPath: bases.path) { try fileManager.removeItem(at: bases) }
        }
    }

    func setSettingsSync(_ enabled: Bool) throws {
        guard enabled != syncsSettings else { return }
        syncsSettings = enabled
        try persistSettings()
    }

    // Chép cài đặt Claude của master (snapshot Local Storage) sang Local Storage đang dùng của tài
    // khoản phụ. Bản Local Storage trước khi chép được giữ trong settings-backups/ (5 bản gần nhất
    // mỗi tài khoản) để quay lại được nếu có gì sai.
    @discardableResult
    func pullSettingsFromMaster(intoLiveAccount account: String?) throws -> Int {
        guard syncsSettings, let master = masterProfile, let masterAccount = master.accountUUID,
              let account, account != masterAccount
        else { return 0 }
        let source = SidebarSync.leveldbDirectory(in: snapshotDirectory(for: master))
        let target = SidebarSync.leveldbDirectory(in: ClaudeDesktop.dataDirectory)
        guard fileManager.fileExists(atPath: source.path), fileManager.fileExists(atPath: target.path) else { return 0 }
        let sessions = ClaudeDesktop.dataDirectory.appendingPathComponent("claude-code-sessions", isDirectory: true)
        let mapping = SettingsSync.Mapping(
            masterAccount: masterAccount,
            masterOrg: SessionSync.primaryOrgDirectory(sessions.appendingPathComponent(masterAccount))?.lastPathComponent,
            targetAccount: account,
            targetOrg: SessionSync.primaryOrgDirectory(sessions.appendingPathComponent(account))?.lastPathComponent,
            otherAccounts: profiles.compactMap(\.accountUUID).filter { $0 != masterAccount && $0 != account }
        )
        try backUpLocalStorage(target, account: account)
        return try SettingsSync.copy(from: source, to: target, mapping: mapping)
    }

    private func backUpLocalStorage(_ directory: URL, account: String) throws {
        let root = rootDirectory.appendingPathComponent("settings-backups", isDirectory: true)
        try createPrivateDirectory(root)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        try fileManager.copyItem(at: directory, to: root.appendingPathComponent("\(account)-\(stamp)", isDirectory: true))
        let mine = ((try? fileManager.contentsOfDirectory(atPath: root.path)) ?? []).filter { $0.hasPrefix(account + "-") }.sorted()
        for name in mine.dropLast(5) {
            try? fileManager.removeItem(at: root.appendingPathComponent(name))
        }
    }

    // Chép section sidebar của master vào Local Storage đang dùng của Claude (tài khoản phụ),
    // và nhớ bản đã chép làm "base" để lần rời tài khoản này biết người dùng đã sửa gì.
    func pullSidebarFromMaster(intoLiveAccount account: String?) throws {
        guard syncsSidebar, let master = masterProfile, let masterAccount = master.accountUUID,
              let account, account != masterAccount
        else { return }
        let source = SidebarSync.leveldbDirectory(in: snapshotDirectory(for: master))
        let target = SidebarSync.leveldbDirectory(in: ClaudeDesktop.dataDirectory)
        guard let sourceScope = sidebarScopes(for: masterAccount, in: source).first,
              let projected = try SidebarSync.projection(in: source, scope: sourceScope),
              (SidebarSync.groupCount(in: projected) ?? 0) > 0
        else { return }
        try SidebarSync.apply(projected, to: target, scopes: sidebarScopes(for: account, in: target))
        try writeJSON(projected, to: sidebarBaseURL(for: account))
    }

    // Đưa chỉnh sửa section trên tài khoản phụ (đã lưu trong snapshot của nó) về master bằng
    // gộp ba chiều với base. Không làm gì nếu tài khoản chưa từng nhận sidebar từ master, nếu
    // không có thay đổi, hoặc nếu kết quả sẽ làm master từ có section thành rỗng.
    func pushSidebarToMaster(from profile: Profile) throws {
        guard syncsSidebar, let master = masterProfile, let masterAccount = master.accountUUID,
              let account = profile.accountUUID, account != masterAccount,
              let base = readJSON(sidebarBaseURL(for: account)) as? SidebarSync.Projection
        else { return }
        let source = SidebarSync.leveldbDirectory(in: snapshotDirectory(for: profile))
        let target = SidebarSync.leveldbDirectory(in: snapshotDirectory(for: master))
        guard let sourceScope = SidebarSync.lastScope(in: source, account: account),
              let ours = try SidebarSync.projection(in: source, scope: sourceScope),
              !SidebarSync.same(ours, base),
              let masterScope = sidebarScopes(for: masterAccount, in: target).first
        else { return }
        let theirs = try SidebarSync.projection(in: target, scope: masterScope) ?? [:]
        guard let merged = SidebarSync.merge3(base: base, ours: ours, theirs: theirs) as? SidebarSync.Projection else { return }
        if (SidebarSync.groupCount(in: merged) ?? 0) == 0, (SidebarSync.groupCount(in: theirs) ?? 0) > 0 {
            NSLog("ClaudeHop: skipped pushing an empty sidebar from %@ to the master", account)
            return
        }
        try backUpSidebar(theirs)
        try SidebarSync.apply(merged, to: target, scopes: [masterScope])
        try writeJSON(ours, to: sidebarBaseURL(for: account))
    }

    private func sidebarBaseURL(for account: String) -> URL {
        rootDirectory.appendingPathComponent("sidebar-base", isDirectory: true).appendingPathComponent("\(account).json")
    }

    // Giữ 30 bản sidebar gần nhất của master, trước mỗi lần gộp từ tài khoản phụ.
    private func backUpSidebar(_ projection: SidebarSync.Projection) throws {
        let directory = rootDirectory.appendingPathComponent("sidebar-history", isDirectory: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        try writeJSON(projection, to: directory.appendingPathComponent("master-\(stamp).json"))
        let files = (try? fileManager.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".json") }.sorted()) ?? []
        for name in files.dropLast(30) {
            try? fileManager.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func writeJSON(_ json: Any, to url: URL) throws {
        try createPrivateDirectory(url.deletingLastPathComponent())
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func readJSON(_ url: URL) -> Any? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // Các scope "<account>/<org>" mà Claude có thể dùng cho tài khoản này: scope cuối cùng nó
    // dùng (ưu tiên), rồi mọi thư mục org của tài khoản trong claude-code-sessions.
    private func sidebarScopes(for account: String, in leveldb: URL) -> [String] {
        var scopes: [String] = []
        if let last = SidebarSync.lastScope(in: leveldb, account: account) { scopes.append(last) }
        let sessions = ClaudeDesktop.dataDirectory
            .appendingPathComponent("claude-code-sessions", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
        if let primary = SessionSync.primaryOrgDirectory(sessions) {
            scopes.append("\(account)/\(primary.lastPathComponent)")
        }
        let orgs = (try? fileManager.contentsOfDirectory(atPath: sessions.path)) ?? []
        for org in orgs.sorted() where !org.hasPrefix(".") {
            scopes.append("\(account)/\(org)")
        }
        var seen = Set<String>()
        return scopes.filter { seen.insert($0).inserted }
    }

    // Đồng bộ session giữa master và mọi tài khoản phụ (chép qua lại, bản mới hơn thắng).
    // Gọi lại nhiều lần không sao: thư mục org mới (vd tài khoản vừa đăng nhập lần đầu) sẽ được
    // đồng bộ ở lần sau.
    @discardableResult
    func syncSessions() throws -> SessionSync.Report {
        guard let master = masterProfile?.accountUUID else { return SessionSync.Report() }
        let others = profiles.compactMap(\.accountUUID).filter { $0 != master }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        return try SessionSync.sync(
            master: master,
            others: others,
            backupDirectory: backupsDirectory.appendingPathComponent(stamp, isDirectory: true)
        )
    }

    private func persist() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profiles).write(to: indexURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: indexURL.path)
    }

    func rename(_ profile: Profile, to name: String) throws {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index].name = name
        try persist()
    }

    func delete(_ profile: Profile) throws {
        if profile.id == masterProfileID {
            masterProfileID = nil
            try persistSettings()
        }
        profiles.removeAll { $0.id == profile.id }
        try persist()
        let dir = snapshotDirectory(for: profile)
        if fileManager.fileExists(atPath: dir.path) {
            try fileManager.removeItem(at: dir)
        }
    }

    func move(_ profile: Profile, by offset: Int) throws {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let target = index + offset
        guard profiles.indices.contains(target) else { return }
        profiles.swapAt(index, target)
        try persist()
    }

    // MARK: - Snapshot / restore (chỉ gọi khi Claude Desktop đã thoát hẳn)

    // Chụp trạng thái đăng nhập hiện tại của Claude vào profile (tạo mới nếu profile == nil).
    @discardableResult
    func saveCurrentLogin(into existing: Profile?, name: String?) throws -> Profile {
        let accountUUID = ClaudeDesktop.currentAccountUUID()
        var profile = existing ?? Profile(
            id: UUID(),
            name: name ?? L("Account"),
            accountUUID: accountUUID,
            savedAt: Date()
        )
        if let name { profile.name = name }
        profile.accountUUID = accountUUID
        profile.savedAt = Date()

        // Ghi vào thư mục tạm rồi mới thay thế, để snapshot cũ không hỏng nếu copy lỗi giữa chừng.
        let finalDir = snapshotDirectory(for: profile)
        let tempDir = snapshotsDirectory.appendingPathComponent(profile.id.uuidString + ".tmp", isDirectory: true)
        if fileManager.fileExists(atPath: tempDir.path) { try fileManager.removeItem(at: tempDir) }
        try createPrivateDirectory(tempDir)

        for item in ClaudeDesktop.authItems {
            let source = ClaudeDesktop.dataDirectory.appendingPathComponent(item)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try fileManager.copyItem(at: source, to: tempDir.appendingPathComponent(item))
        }

        let config = ClaudeDesktop.readConfig() ?? [:]
        var authConfig: [String: Any] = [:]
        for key in ClaudeDesktop.authConfigKeys {
            if let value = config[key] { authConfig[key] = value }
        }
        let authData = try JSONSerialization.data(withJSONObject: authConfig, options: [.prettyPrinted, .sortedKeys])
        let authURL = tempDir.appendingPathComponent(Self.authConfigFileName)
        try authData.write(to: authURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: authURL.path)

        if fileManager.fileExists(atPath: finalDir.path) { try fileManager.removeItem(at: finalDir) }
        try fileManager.moveItem(at: tempDir, to: finalDir)

        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        try persist()
        // Tài khoản đầu tiên được thêm mặc định là master.
        if masterProfileID == nil, profiles.count == 1 {
            masterProfileID = profile.id
            try persistSettings()
        }
        return profile
    }

    // Lưu tài khoản đang đăng nhập (thường là tài khoản vừa thêm) rồi đồng bộ ngay session và
    // sidebar từ master, để lần mở Claude kế tiếp đã thấy đủ section mà không cần đổi đi đổi lại.
    // Lỗi đồng bộ không làm hỏng việc lưu: profile đã được lưu, lỗi được báo sau.
    @discardableResult
    func adoptCurrentLogin(into existing: Profile?, name: String?) throws -> Profile {
        let profile = try saveCurrentLogin(into: existing, name: name)
        var syncError: Error?
        do { try syncSessions() } catch { syncError = error }
        do { try pullSettingsFromMaster(intoLiveAccount: profile.accountUUID) } catch { syncError = syncError ?? error }
        do { try pullSidebarFromMaster(intoLiveAccount: profile.accountUUID) } catch { syncError = syncError ?? error }
        if let syncError { throw syncError }
        return profile
    }

    // Đưa trạng thái đăng nhập của profile vào thư mục dữ liệu Claude.
    func restoreLogin(of profile: Profile) throws {
        let snapshot = snapshotDirectory(for: profile)
        let authURL = snapshot.appendingPathComponent(Self.authConfigFileName)
        guard fileManager.fileExists(atPath: authURL.path) else {
            throw ProfileStoreError.snapshotMissing(profile.name)
        }
        let authData = try Data(contentsOf: authURL)
        let authConfig = (try JSONSerialization.jsonObject(with: authData) as? [String: Any]) ?? [:]

        try removeCurrentLogin()

        for item in ClaudeDesktop.authItems {
            let source = snapshot.appendingPathComponent(item)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try fileManager.copyItem(at: source, to: ClaudeDesktop.dataDirectory.appendingPathComponent(item))
        }

        var config = ClaudeDesktop.readConfig() ?? [:]
        for key in ClaudeDesktop.authConfigKeys {
            config[key] = authConfig[key]
        }
        try ClaudeDesktop.writeConfig(config)
    }

    // Xoá trạng thái đăng nhập hiện tại để Claude mở ra màn hình đăng nhập (thêm tài khoản mới).
    func removeCurrentLogin() throws {
        for item in ClaudeDesktop.authItems {
            let url = ClaudeDesktop.dataDirectory.appendingPathComponent(item)
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
        if var config = ClaudeDesktop.readConfig() {
            for key in ClaudeDesktop.authConfigKeys { config.removeValue(forKey: key) }
            try ClaudeDesktop.writeConfig(config)
        }
    }

    private func createPrivateDirectory(_ url: URL) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
}
