import Foundation

public struct Profile: Codable, Identifiable, Equatable {
    public let id: UUID
    public var name: String
    // lastKnownAccountUuid của Claude lúc chụp snapshot; dùng để biết tài khoản nào đang đăng nhập.
    public var accountUUID: String?
    public var savedAt: Date
    // Đồng bộ gì từ master vào tài khoản này (nil = bản cũ chưa đặt → bật hết). Không áp dụng cho
    // chính master.
    public var sync: SyncOptions?

    public var syncOptions: SyncOptions { sync ?? SyncOptions() }
}

public struct SyncOptions: Codable, Equatable {
    // Dùng chung session Claude Code/Cowork với master.
    public var sessions = true
    // Nhận section sidebar từ master và gộp chỉnh sửa section về master.
    public var sidebar = true
    // Nhận cài đặt Claude (Local Storage, xem SettingsSync) từ master.
    public var settings = true

    public init(sessions: Bool = true, sidebar: Bool = true, settings: Bool = true) {
        self.sessions = sessions
        self.sidebar = sidebar
        self.settings = settings
    }
}

public enum ProfileStoreError: LocalizedError {
    case snapshotMissing(String)
    case nameInUse(String)

    public var errorDescription: String? {
        switch self {
        case .snapshotMissing(let name):
            return String(format: L("Saved login data for \"%@\" is missing."), name)
        case .nameInUse(let name):
            return String(format: L("Another account is already named \"%@\". Choose a different name."), name)
        }
    }
}

// Lưu danh sách tài khoản và snapshot đăng nhập của từng tài khoản tại
// thư mục dữ liệu của ClaudeHop (PlatformPaths.claudeHopData: macOS ~/Library/Application Support/ClaudeHop,
// Windows %APPDATA%\ClaudeHop, Linux ${XDG_CONFIG_HOME:-~/.config}/ClaudeHop).
public final class ProfileStore {
    public static let shared = ProfileStore()

    private let fileManager = FileManager.default
    public let rootDirectory: URL
    private var indexURL: URL { rootDirectory.appendingPathComponent("profiles.json") }
    private var snapshotsDirectory: URL { rootDirectory.appendingPathComponent("profiles", isDirectory: true) }

    private static let authConfigFileName = "auth-config.json"

    public private(set) var profiles: [Profile] = []

    // Tài khoản mà mọi tài khoản khác dùng chung session theo (nil = không đồng bộ). Mỗi tài khoản
    // phụ chọn riêng đồng bộ gì qua Profile.sync.
    public private(set) var masterProfileID: UUID?
    private var settingsURL: URL { rootDirectory.appendingPathComponent("settings.json") }

    // Dấu (giờ sửa, kích thước) của profiles.json và settings.json lúc đọc / ghi gần nhất. Tray và app
    // giữ một ProfileStore suốt lúc chạy, còn CLI (hay một bản ClaudeHop khác) có thể sửa hai file này
    // bất cứ lúc nào: thấy dấu đổi thì đọc lại, để không ghi đè thay đổi đó bằng danh sách cũ.
    private struct FileStamp: Equatable {
        let modified: Date?
        let size: UInt64?
    }
    private var indexStamp: FileStamp?
    private var settingsStamp: FileStamp?
    public var backupsDirectory: URL { rootDirectory.appendingPathComponent("session-backups", isDirectory: true) }

    public var masterProfile: Profile? {
        guard let masterProfileID else { return nil }
        return profiles.first { $0.id == masterProfileID }
    }

    public init(rootDirectory: URL = PlatformPaths.claudeHopData) {
        self.rootDirectory = rootDirectory
        try? createPrivateDirectory(rootDirectory)
        try? createPrivateDirectory(snapshotsDirectory)
        // createDirectory không đổi quyền của thư mục đã có (bản cũ, MultiClaude, hay tạo trước bởi
        // UpdateState): ép lại 0700, vì trong đó là cookie và token đã lưu của mọi tài khoản.
        restrictToOwner(rootDirectory)
        restrictToOwner(snapshotsDirectory)
        load()
    }

    public func snapshotDirectory(for profile: Profile) -> URL {
        snapshotsDirectory.appendingPathComponent(profile.id.uuidString, isDirectory: true)
    }

    public func profile(forAccountUUID uuid: String?) -> Profile? {
        guard let uuid else { return nil }
        return profiles.first { $0.accountUUID == uuid }
    }

    // Tuỳ chọn đồng bộ của tài khoản; tài khoản chưa lưu thành profile thì mặc định bật hết.
    public func syncOptions(forAccount account: String) -> SyncOptions {
        profile(forAccountUUID: account)?.syncOptions ?? SyncOptions()
    }

    // MARK: - Index

    // Đọc lại profiles.json và settings.json nếu một process khác đã sửa chúng từ lần đọc / ghi gần
    // nhất. Các hàm ghi của store tự gọi trước khi sửa; giao diện gọi trước khi hiện danh sách.
    public func reloadIfChanged() {
        guard stamp(of: indexURL) != indexStamp || stamp(of: settingsURL) != settingsStamp else { return }
        profiles = []
        masterProfileID = nil
        load()
    }

    private func stamp(of url: URL) -> FileStamp? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path) else { return nil }
        return FileStamp(
            modified: attributes[.modificationDate] as? Date,
            size: (attributes[.size] as? NSNumber)?.uint64Value
        )
    }

    private func load() {
        defer {
            indexStamp = stamp(of: indexURL)
            settingsStamp = stamp(of: settingsURL)
        }
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        profiles = (try? decoder.decode([Profile].self, from: data)) ?? []
        if let settings = try? Data(contentsOf: settingsURL),
           let decoded = try? JSONDecoder().decode(Settings.self, from: settings) {
            masterProfileID = decoded.masterProfileID
            migrateGlobalSyncToggles(sidebar: decoded.syncSidebar, settings: decoded.syncSettings)
        }
    }

    private struct Settings: Codable {
        var masterProfileID: UUID?
        // Toggle chung của bản cũ, chỉ còn để đọc một lần rồi chuyển vào từng profile.
        var syncSidebar: Bool?
        var syncSettings: Bool?
    }

    // Bản cũ có toggle chung cho sidebar/cài đặt: đã tắt thì tắt cho mọi profile chưa có tuỳ chọn
    // riêng, rồi bỏ toggle chung khỏi settings.json.
    private func migrateGlobalSyncToggles(sidebar: Bool?, settings: Bool?) {
        guard sidebar != nil || settings != nil else { return }
        for index in profiles.indices where profiles[index].sync == nil {
            var options = SyncOptions()
            options.sidebar = sidebar ?? true
            options.settings = settings ?? true
            profiles[index].sync = options
        }
        try? persist()
        try? persistSettings()
    }

    private func persistSettings() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Settings(masterProfileID: masterProfileID)).write(to: settingsURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settingsURL.path)
        settingsStamp = stamp(of: settingsURL)
    }

    // MARK: - Session sync (chỉ gọi khi Claude Desktop đã thoát hẳn)

    // Đặt master mới. Nếu đổi từ master khác, bỏ đồng bộ cũ trước (chép dữ liệu dùng chung
    // thành bản thật) rồi mới liên kết lại theo master mới.
    public func setMaster(_ profile: Profile?) throws {
        reloadIfChanged()
        if masterProfileID != nil, masterProfileID != profile?.id {
            try SessionSync.unlink(accounts: profiles.compactMap(\.accountUUID))
        }
        masterProfileID = profile?.id
        try persistSettings()
        try syncSessions()
    }

    // Đổi tuỳ chọn đồng bộ của một tài khoản; có hiệu lực từ lần đổi tài khoản kế tiếp. Tắt sidebar
    // thì xoá "base" của tài khoản đó: nếu sau này bật lại, chỉnh sửa section làm trong lúc tắt
    // không bị gộp ngược về master; tài khoản chỉ gộp về master sau khi nhận lại sidebar từ master.
    public func setSyncOptions(_ options: SyncOptions, for profile: Profile) throws {
        reloadIfChanged()
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let old = profiles[index].syncOptions
        guard old != options else { return }
        profiles[index].sync = options
        try persist()
        if old.sidebar, !options.sidebar, let account = profile.accountUUID {
            let base = sidebarBaseURL(for: account)
            if fileManager.fileExists(atPath: base.path) { try fileManager.removeItem(at: base) }
        }
    }

    // Chép cài đặt Claude của master (snapshot Local Storage) sang Local Storage đang dùng của tài
    // khoản phụ. Bản Local Storage trước khi chép được giữ trong settings-backups/ (5 bản gần nhất
    // mỗi tài khoản) để quay lại được nếu có gì sai.
    @discardableResult
    public func pullSettingsFromMaster(intoLiveAccount account: String?) throws -> Int {
        guard let master = masterProfile, let masterAccount = master.accountUUID,
              let account, account != masterAccount, syncOptions(forAccount: account).settings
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
        let baseURL = rootDirectory.appendingPathComponent("settings-base", isDirectory: true)
            .appendingPathComponent("\(account).json")
        let base = (try? Data(contentsOf: baseURL)).flatMap { try? JSONDecoder().decode(SettingsSync.Base.self, from: $0) } ?? [:]
        let result = try SettingsSync.merge(from: source, to: target, mapping: mapping, base: base)
        try createPrivateDirectory(baseURL.deletingLastPathComponent())
        try JSONEncoder().encode(result.base).write(to: baseURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: baseURL.path)
        return result.written
    }

    // Lần backup Local Storage gần nhất (trong process này): một lần đổi tài khoản chép cài đặt rồi
    // section liền nhau, chỉ cần một bản backup cho cả hai.
    private var lastLocalStorageBackup: (account: String, at: Date)?
    static let localStorageBackupReuseWindow: TimeInterval = 60

    private func backUpLocalStorageUnlessJustDone(_ directory: URL, account: String) throws {
        if let last = lastLocalStorageBackup, last.account == account,
           Date().timeIntervalSince(last.at) < Self.localStorageBackupReuseWindow { return }
        try backUpLocalStorage(directory, account: account)
    }

    private func backUpLocalStorage(_ directory: URL, account: String) throws {
        let root = rootDirectory.appendingPathComponent("settings-backups", isDirectory: true)
        try createPrivateDirectory(root)
        // Có mili giây và tránh trùng tên: hai lần chép trong cùng một giây vẫn ra hai bản.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        var destination = root.appendingPathComponent("\(account)-\(stamp)", isDirectory: true)
        var suffix = 1
        while fileManager.fileExists(atPath: destination.path) {
            suffix += 1
            destination = root.appendingPathComponent("\(account)-\(stamp)-\(suffix)", isDirectory: true)
        }
        try fileManager.copyItem(at: directory, to: destination)
        lastLocalStorageBackup = (account, Date())
        let mine = ((try? fileManager.contentsOfDirectory(atPath: root.path)) ?? []).filter { $0.hasPrefix(account + "-") }.sorted()
        for name in mine.dropLast(5) {
            try? fileManager.removeItem(at: root.appendingPathComponent(name))
        }
    }

    // Chép section sidebar của master vào Local Storage đang dùng của Claude (tài khoản phụ),
    // và nhớ bản đã chép làm "base" để lần rời tài khoản này biết người dùng đã sửa gì. Local Storage
    // trước khi ghi được giữ trong settings-backups/ (dùng chung với pullSettingsFromMaster).
    public func pullSidebarFromMaster(intoLiveAccount account: String?) throws {
        guard let master = masterProfile, let masterAccount = master.accountUUID,
              let account, account != masterAccount, syncOptions(forAccount: account).sidebar
        else { return }
        let source = SidebarSync.leveldbDirectory(in: snapshotDirectory(for: master))
        let target = SidebarSync.leveldbDirectory(in: ClaudeDesktop.dataDirectory)
        guard let sourceScope = sidebarScopes(for: masterAccount, in: source).first,
              let projected = try SidebarSync.projection(in: source, scope: sourceScope),
              (SidebarSync.groupCount(in: projected) ?? 0) > 0,
              fileManager.fileExists(atPath: target.path)
        else { return }
        // Section của tài khoản đích bị thay bằng của master (rồi được Claude đẩy lên server), nên giữ
        // bản Local Storage trước đó như khi chép cài đặt, kể cả khi tài khoản tắt đồng bộ cài đặt.
        try backUpLocalStorageUnlessJustDone(target, account: account)
        try SidebarSync.apply(projected, to: target, scopes: sidebarScopes(for: account, in: target))
        try writeJSON(projected, to: sidebarBaseURL(for: account))
    }

    // Đưa chỉnh sửa section trên tài khoản phụ (đã lưu trong snapshot của nó) về master bằng
    // gộp ba chiều với base. Không làm gì nếu tài khoản chưa từng nhận sidebar từ master, nếu
    // không có thay đổi, hoặc nếu kết quả sẽ làm master từ có section thành rỗng.
    public func pushSidebarToMaster(from profile: Profile) throws {
        guard let master = masterProfile, let masterAccount = master.accountUUID,
              let account = profile.accountUUID, account != masterAccount, syncOptions(forAccount: account).sidebar,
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

    // Đồng bộ session giữa master và các tài khoản phụ có bật đồng bộ session (chép qua lại, bản
    // mới hơn thắng). Tài khoản tắt đồng bộ giữ nguyên bản session riêng đang có.
    // Gọi lại nhiều lần không sao: thư mục org mới (vd tài khoản vừa đăng nhập lần đầu) sẽ được
    // đồng bộ ở lần sau.
    @discardableResult
    public func syncSessions() throws -> SessionSync.Report {
        guard let master = masterProfile?.accountUUID else { return SessionSync.Report() }
        let others = profiles.filter(\.syncOptions.sessions).compactMap(\.accountUUID).filter { $0 != master }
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
        indexStamp = stamp(of: indexURL)
    }

    // Tên do người dùng đặt không được trùng (không phân biệt hoa thường) với tài khoản khác, vì
    // "claudehop switch <tên>" và các lệnh khác tìm tài khoản theo tên: trùng thì luôn ra tài khoản
    // đầu tiên. `profile` là tài khoản sắp mang tên này (nil = tài khoản mới), được giữ nguyên tên cũ.
    public func validateName(_ name: String, for profile: Profile?) throws {
        reloadIfChanged()
        let lowered = name.lowercased()
        if profiles.contains(where: { $0.id != profile?.id && $0.name.lowercased() == lowered }) {
            throw ProfileStoreError.nameInUse(name)
        }
    }

    public func rename(_ profile: Profile, to name: String) throws {
        reloadIfChanged()
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        try validateName(name, for: profile)
        profiles[index].name = name
        try persist()
    }

    public func delete(_ profile: Profile) throws {
        reloadIfChanged()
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

    // Đưa profile tới vị trí `index` (tính trên danh sách trước khi rút profile ra, như kéo thả
    // trong NSTableView). Chỉ đổi thứ tự hiển thị.
    public func move(_ profile: Profile, to index: Int) throws {
        reloadIfChanged()
        guard let from = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let item = profiles.remove(at: from)
        let target = min(max(from < index ? index - 1 : index, 0), profiles.count)
        profiles.insert(item, at: target)
        try persist()
    }

    public func move(_ profile: Profile, by offset: Int) throws {
        reloadIfChanged()
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let target = index + offset
        guard profiles.indices.contains(target) else { return }
        profiles.swapAt(index, target)
        try persist()
    }

    // MARK: - Snapshot / restore (chỉ gọi khi Claude Desktop đã thoát hẳn)

    // Chụp trạng thái đăng nhập hiện tại của Claude vào profile (tạo mới nếu profile == nil).
    @discardableResult
    public func saveCurrentLogin(into existing: Profile?, name: String?) throws -> Profile {
        reloadIfChanged()
        let accountUUID = ClaudeDesktop.currentAccountUUID()
        // Lấy bản mới nhất của profile (tên, tuỳ chọn đồng bộ có thể vừa được CLI đổi).
        let current = existing.flatMap { existing in profiles.first { $0.id == existing.id } } ?? existing
        var profile = current ?? Profile(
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
            try copyCreatingParent(source, to: tempDir.appendingPathComponent(item))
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
    public func adoptCurrentLogin(into existing: Profile?, name: String?) throws -> Profile {
        let profile = try saveCurrentLogin(into: existing, name: name)
        var syncError: Error?
        do { try syncSessions() } catch { syncError = error }
        do { try pullSettingsFromMaster(intoLiveAccount: profile.accountUUID) } catch { syncError = syncError ?? error }
        do { try pullSidebarFromMaster(intoLiveAccount: profile.accountUUID) } catch { syncError = syncError ?? error }
        if let syncError { throw syncError }
        return profile
    }

    // Đưa trạng thái đăng nhập của profile vào thư mục dữ liệu Claude.
    public func restoreLogin(of profile: Profile) throws {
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
            try copyCreatingParent(source, to: ClaudeDesktop.dataDirectory.appendingPathComponent(item))
        }

        var config = ClaudeDesktop.readConfig() ?? [:]
        for key in ClaudeDesktop.authConfigKeys {
            config[key] = authConfig[key]
        }
        try ClaudeDesktop.writeConfig(config)
    }

    // Xoá trạng thái đăng nhập hiện tại để Claude mở ra màn hình đăng nhập (thêm tài khoản mới).
    public func removeCurrentLogin() throws {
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

    // Item nằm trong thư mục con (Network/Cookies): tạo thư mục cha trước khi chép.
    private func copyCreatingParent(_ source: URL, to destination: URL) throws {
        let parent = destination.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try fileManager.copyItem(at: source, to: destination)
    }

    private func createPrivateDirectory(_ url: URL) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    // Windows: quyền theo ACL kế thừa từ hồ sơ người dùng (%APPDATA%), không có bit POSIX để ép.
    private func restrictToOwner(_ url: URL) {
        #if !os(Windows)
        guard let mode = (try? fileManager.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int,
              mode & 0o077 != 0
        else { return }
        try? fileManager.setAttributes([.posixPermissions: mode & 0o700], ofItemAtPath: url.path)
        #endif
    }
}
