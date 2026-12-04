import XCTest
@testable import ClaudeHopCore

// Test trên thư mục Claude giả (CLAUDEHOP_CLAUDE_DATA_DIR) — chạy qua scripts/test.sh.
final class ProfileStoreTests: XCTestCase {
    private let fm = FileManager.default
    private var claudeDir: URL { ClaudeDesktop.dataDirectory }
    private var storeDir: URL!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["CLAUDEHOP_CLAUDE_DATA_DIR"] != nil else {
            throw XCTSkip("Run via scripts/test.sh so the real Claude data folder is never touched")
        }
        if fm.fileExists(atPath: claudeDir.path) { try fm.removeItem(at: claudeDir) }
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        storeDir = fm.temporaryDirectory.appendingPathComponent("claudehop-store-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        if let storeDir { try? fm.removeItem(at: storeDir) }
    }

    // Tạo trạng thái "đang đăng nhập account X" trong thư mục Claude giả.
    private func signIn(as account: String, sharedSetting: String) throws {
        try Data("cookies-\(account)".utf8).write(to: claudeDir.appendingPathComponent("Cookies"))
        let ls = claudeDir.appendingPathComponent("Local Storage/leveldb", isDirectory: true)
        try? fm.removeItem(at: claudeDir.appendingPathComponent("Local Storage"))
        try fm.createDirectory(at: ls, withIntermediateDirectories: true)
        try Data("ls-\(account)".utf8).write(to: ls.appendingPathComponent("000001.log"))
        var config = ClaudeDesktop.readConfig() ?? [:]
        config["oauth:tokenCache"] = "token-\(account)"
        config["oauth:tokenCacheV2"] = "tokenV2-\(account)"
        config["lastKnownAccountUuid"] = account
        config["darkMode"] = sharedSetting
        try ClaudeDesktop.writeConfig(config)
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: claudeDir.appendingPathComponent(path), encoding: .utf8)
    }

    func testSwitchRestoresLoginAndKeepsSharedData() throws {
        let store = ProfileStore(rootDirectory: storeDir)

        // Session của cả hai account nằm chung trong thư mục Claude, không được động tới.
        let sessions = claudeDir.appendingPathComponent("claude-code-sessions/acc-a/org", isDirectory: true)
        try fm.createDirectory(at: sessions, withIntermediateDirectories: true)
        try Data("session".utf8).write(to: sessions.appendingPathComponent("s1.json"))

        try signIn(as: "acc-a", sharedSetting: "dark")
        let profileA = try store.saveCurrentLogin(into: nil, name: "A")
        XCTAssertEqual(profileA.accountUUID, "acc-a")

        try signIn(as: "acc-b", sharedSetting: "light")
        let profileB = try store.saveCurrentLogin(into: nil, name: "B")

        try store.restoreLogin(of: profileA)
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-a")
        XCTAssertEqual(try read("Cookies"), "cookies-acc-a")
        XCTAssertEqual(try read("Local Storage/leveldb/000001.log"), "ls-acc-a")
        let config = try XCTUnwrap(ClaudeDesktop.readConfig())
        XCTAssertEqual(config["oauth:tokenCacheV2"] as? String, "tokenV2-acc-a")
        // Cài đặt chung không bị snapshot ghi đè.
        XCTAssertEqual(config["darkMode"] as? String, "light")
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org/s1.json"), "session")

        try store.restoreLogin(of: profileB)
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-b")
        XCTAssertEqual(try read("Cookies"), "cookies-acc-b")
    }

    func testRestoreRemovesJournalAndStaleItems() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn(as: "acc-a", sharedSetting: "dark")
        let profileA = try store.saveCurrentLogin(into: nil, name: "A")

        try signIn(as: "acc-b", sharedSetting: "dark")
        // Item chỉ có ở account B phải bị xoá khi quay về A.
        try fm.createDirectory(at: claudeDir.appendingPathComponent("IndexedDB"), withIntermediateDirectories: true)
        try Data("journal".utf8).write(to: ClaudeDesktop.configJournalURL)

        try store.restoreLogin(of: profileA)
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("IndexedDB").path))
        XCTAssertFalse(fm.fileExists(atPath: ClaudeDesktop.configJournalURL.path))
    }

    func testRemoveCurrentLoginSignsOut() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn(as: "acc-a", sharedSetting: "dark")
        try store.removeCurrentLogin()
        XCTAssertNil(ClaudeDesktop.currentAccountUUID())
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("Cookies").path))
        XCTAssertEqual(ClaudeDesktop.readConfig()?["darkMode"] as? String, "dark")
    }

    // Thư mục dữ liệu có sẵn với quyền rộng (bản cũ, hay update-state.json ghi trước) được thu lại 0700.
    func testExistingDataFolderIsMadePrivate() throws {
        #if os(Windows)
        throw XCTSkip("POSIX permissions only")
        #else
        let snapshots = storeDir.appendingPathComponent("profiles", isDirectory: true)
        try fm.createDirectory(at: snapshots, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: storeDir.path)
        _ = ProfileStore(rootDirectory: storeDir)
        for url in [storeDir!, snapshots] {
            let mode = try XCTUnwrap(fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
            XCTAssertEqual(mode & 0o777, 0o700, url.path)
        }

        let fresh = storeDir.appendingPathComponent("update-only", isDirectory: true)
        UpdateState().save(to: UpdateState.url(in: fresh))
        let mode = try XCTUnwrap(fm.attributesOfItem(atPath: fresh.path)[.posixPermissions] as? Int)
        XCTAssertEqual(mode & 0o077, 0)
        #endif
    }

    // lastKnownAccountUuid lạ (đi ra ngoài thư mục khi ghép vào đường dẫn) bị coi như chưa đăng nhập.
    func testAccountIDFromConfigMustBeAPlainIdentifier() throws {
        XCTAssertTrue(ClaudeDesktop.isValidAccountID("0b4c3a1e-7f2d-4c55-9b1a-2f6e8d9c0a11"))
        XCTAssertTrue(ClaudeDesktop.isValidAccountID("acc-a"))
        for bad in ["", "../escape", "a/b", #"a\b"#, ".", "..", "a b", "é", String(repeating: "a", count: 129)] {
            XCTAssertFalse(ClaudeDesktop.isValidAccountID(bad), bad)
        }
        try ClaudeDesktop.writeConfig(["lastKnownAccountUuid": "../../outside"])
        XCTAssertNil(ClaudeDesktop.currentAccountUUID())
        try signIn(as: "acc-a", sharedSetting: "dark")
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-a")
    }

    func testFirstSavedAccountBecomesMaster() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn(as: "acc-a", sharedSetting: "dark")
        let first = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn(as: "acc-b", sharedSetting: "dark")
        try store.saveCurrentLogin(into: nil, name: "B")

        XCTAssertEqual(store.masterProfileID, first.id)
        XCTAssertEqual(ProfileStore(rootDirectory: storeDir).masterProfileID, first.id)
    }

    func testProfilesPersistAcrossReload() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn(as: "acc-a", sharedSetting: "dark")
        let profile = try store.saveCurrentLogin(into: nil, name: "A")
        try store.rename(profile, to: "Personal")

        let reloaded = ProfileStore(rootDirectory: storeDir)
        XCTAssertEqual(reloaded.profiles.map(\.name), ["Personal"])
        XCTAssertEqual(reloaded.profile(forAccountUUID: "acc-a")?.id, profile.id)

        try reloaded.delete(profile)
        XCTAssertTrue(reloaded.profiles.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: reloaded.snapshotDirectory(for: profile).path))
    }

    func testMoveToReordersLikeTableDrag() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        for name in ["A", "B", "C"] {
            try signIn(as: "acc-\(name.lowercased())", sharedSetting: "dark")
            try store.saveCurrentLogin(into: nil, name: name)
        }
        try store.move(store.profiles[0], to: 3)
        XCTAssertEqual(store.profiles.map(\.name), ["B", "C", "A"])
        try store.move(store.profiles[2], to: 0)
        XCTAssertEqual(ProfileStore(rootDirectory: storeDir).profiles.map(\.name), ["A", "B", "C"])
    }

    // Toggle chung của bản cũ được chuyển vào từng tài khoản rồi bỏ khỏi settings.json.
    func testLegacyGlobalSyncTogglesMoveIntoEachProfile() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn(as: "acc-a", sharedSetting: "dark")
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn(as: "acc-b", sharedSetting: "dark")
        try store.saveCurrentLogin(into: nil, name: "B")
        let settings = storeDir.appendingPathComponent("settings.json")
        try Data(#"{"masterProfileID":"\#(a.id.uuidString)","syncSidebar":false}"#.utf8).write(to: settings)

        let reloaded = ProfileStore(rootDirectory: storeDir)
        XCTAssertEqual(reloaded.masterProfileID, a.id)
        XCTAssertEqual(reloaded.profiles.map(\.syncOptions), Array(repeating: SyncOptions(sessions: true, sidebar: false, settings: true), count: 2))
        XCTAssertFalse(try String(contentsOf: settings, encoding: .utf8).contains("syncSidebar"))
    }
}
