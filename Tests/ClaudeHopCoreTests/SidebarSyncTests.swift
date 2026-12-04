import XCTest
@testable import ClaudeHopCore

final class SidebarSyncTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("claudehop-sidebar-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? fm.removeItem(at: root) }
    }

    private func makeDB(_ name: String) throws -> LevelDB {
        let dir = root.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return LevelDB(directory: dir)
    }

    private func put(_ db: LevelDB, _ name: String, _ json: Any) throws {
        try db.put([SidebarSync.storageKey(name): XCTUnwrap(SidebarSync.encode(json))])
    }

    private func get(_ db: LevelDB, _ name: String) throws -> [String: Any]? {
        try db.get(SidebarSync.storageKey(name)).flatMap(SidebarSync.decode) as? [String: Any]
    }

    func testLevelDBRoundTripAcrossBlocksKeepsLatestValue() throws {
        let db = try makeDB("db")
        let big = Data(repeating: 0x61, count: 80_000) // trải qua nhiều block 32 KiB
        try db.put([Data("a".utf8): Data("1".utf8), Data("big".utf8): big])
        try db.put([Data("a".utf8): Data("2".utf8)])

        XCTAssertEqual(try db.get(Data("a".utf8)), Data("2".utf8))
        XCTAssertEqual(try db.get(Data("big".utf8)), big)
        // Mọi record ghi ra đều có checksum hợp lệ.
        let log = try XCTUnwrap(fm.contentsOfDirectory(at: db.directory, includingPropertiesForKeys: nil).first { $0.pathExtension == "log" })
        XCTAssertEqual(LevelDB.logRecords(try Data(contentsOf: log)).count, 2)
    }

    func testValueEncodingUsesUTF16ForNonLatin1() throws {
        let latin = try XCTUnwrap(SidebarSync.encode(["name": "work"]))
        XCTAssertEqual(latin.first, 1)
        let vietnamese = try XCTUnwrap(SidebarSync.encode(["name": "Công việc"]))
        XCTAssertEqual(vietnamese.first, 0)
        XCTAssertEqual((SidebarSync.decode(vietnamese) as? [String: String])?["name"], "Công việc")
    }

    func testEmptySourceSidebarIsNeverCopied() throws {
        let source = try makeDB("empty")
        let target = try makeDB("full")
        try put(source, "dframe-store", ["state": ["customGroupsByScope": ["s/org": ["groups": []]]]])
        let full: [String: Any] = ["state": ["customGroupsByScope": ["t/org": ["groups": [["id": "cg-1"]]]]]]
        try put(target, "dframe-store", full)

        XCTAssertFalse(try SidebarSync.copy(from: source.directory, scope: "s/org", to: target.directory, scopes: ["t/org"]))
        let stored = try XCTUnwrap(get(target, "dframe-store"))
        XCTAssertEqual(SidebarSync.groupCount(in: stored, scope: "t/org"), 1)
        XCTAssertNil(try target.get(SidebarSync.storageKey(SidebarSync.pendingFlagName)))
    }

    func testCopyGraftsSourceScopeIntoTargetScopesOnly() throws {
        let source = try makeDB("master")
        let target = try makeDB("other")
        let groups: [String: Any] = ["groups": [["id": "cg-1", "name": "Dự án"]], "assignments": ["local_1": "cg-1"]]
        try put(source, "dframe-store", ["state": [
            "customGroupsByScope": ["m/org": groups],
            "lastSidebarScopeKey": "m/org",
            "sidebarWidth": 400,
        ]])
        try put(source, "LSS-persisted.dframe-code-sections", ["value": ["m/org": ["sections": ["s1"]]]])
        try put(target, "dframe-store", ["state": [
            "customGroupsByScope": ["x/keep": ["groups": []]],
            "lastSidebarScopeKey": "o/org1",
            "sidebarWidth": 300,
        ]])

        XCTAssertEqual(SidebarSync.lastScope(in: target.directory, account: "o"), "o/org1")
        XCTAssertTrue(try SidebarSync.copy(from: source.directory, scope: "m/org", to: target.directory, scopes: ["o/org1", "o/org2"]))
        // Chép lại lần nữa không đổi gì.
        XCTAssertFalse(try SidebarSync.copy(from: source.directory, scope: "m/org", to: target.directory, scopes: ["o/org1", "o/org2"]))

        let state = try XCTUnwrap(get(target, "dframe-store")?["state"] as? [String: Any])
        let byScope = try XCTUnwrap(state["customGroupsByScope"] as? [String: Any])
        for scope in ["o/org1", "o/org2"] {
            let entry = try XCTUnwrap(byScope[scope] as? [String: Any])
            XCTAssertEqual((entry["assignments"] as? [String: String])?["local_1"], "cg-1")
        }
        XCTAssertNotNil(byScope["x/keep"])
        XCTAssertNil(byScope["m/org"])
        // Trường không theo scope của tài khoản đích giữ nguyên.
        XCTAssertEqual(state["sidebarWidth"] as? Int, 300)
        XCTAssertEqual(state["lastSidebarScopeKey"] as? String, "o/org1")

        let sections = try XCTUnwrap(get(target, "LSS-persisted.dframe-code-sections")?["value"] as? [String: Any])
        XCTAssertNotNil(sections["o/org2"])

        // Cờ pending để Claude đẩy bản ở máy lên server thay vì lấy bản server đè xuống.
        XCTAssertEqual(try target.get(SidebarSync.storageKey(SidebarSync.pendingFlagName)), Data([1]) + Data("1".utf8))
    }
}

// Luồng đầy đủ qua ProfileStore trên thư mục Claude giả — chạy qua scripts/test.sh.
final class SidebarRoundTripTests: XCTestCase {
    private let fm = FileManager.default
    private var claudeDir: URL { ClaudeDesktop.dataDirectory }
    private var liveStorage: URL { SidebarSync.leveldbDirectory(in: claudeDir) }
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

    // Đăng nhập giả: config + thư mục session + Local Storage chứa sidebar của scope account/org.
    private func signIn(_ account: String, org: String, groups: [[String: Any]]) throws {
        var config = ClaudeDesktop.readConfig() ?? [:]
        config["lastKnownAccountUuid"] = account
        try ClaudeDesktop.writeConfig(config)
        try fm.createDirectory(at: claudeDir.appendingPathComponent("claude-code-sessions/\(account)/\(org)"), withIntermediateDirectories: true)
        try? fm.removeItem(at: claudeDir.appendingPathComponent("Local Storage"))
        try fm.createDirectory(at: liveStorage, withIntermediateDirectories: true)
        try writeLiveGroups(scope: "\(account)/\(org)", groups: groups)
    }

    private func writeLiveGroups(scope: String, groups: [[String: Any]]) throws {
        let store: [String: Any] = ["state": [
            "customGroupsByScope": [scope: ["groups": groups, "assignments": [String: String]()]],
            "lastSidebarScopeKey": scope,
        ]]
        try LevelDB(directory: liveStorage).put([SidebarSync.storageKey("dframe-store"): XCTUnwrap(SidebarSync.encode(store))])
    }

    private func groups(in directory: URL, scope: String) throws -> [String] {
        let store = try XCTUnwrap(LevelDB(directory: directory).get(SidebarSync.storageKey("dframe-store")).flatMap(SidebarSync.decode))
        let state = (store as? [String: Any])?["state"] as? [String: Any]
        let entry = (state?["customGroupsByScope"] as? [String: Any])?[scope] as? [String: Any]
        return (entry?["groups"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
    }

    private func masterStorage(_ store: ProfileStore, _ master: Profile) -> URL {
        SidebarSync.leveldbDirectory(in: store.snapshotDirectory(for: master))
    }

    func testSecondaryEditsMergeIntoMaster() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"], ["id": "g2", "name": "Two"]])
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn("acc-b", org: "org-b", groups: [])
        let b = try store.saveCurrentLogin(into: nil, name: "B")
        try store.setMaster(a)

        // Vào B: nhận section của master.
        try store.restoreLogin(of: b)
        try store.pullSidebarFromMaster(intoLiveAccount: "acc-b")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-b/org-b"), ["One", "Two"])

        // Sửa trên B: đổi tên g1, xoá g2, thêm g3. Rời B: gộp về master.
        try writeLiveGroups(scope: "acc-b/org-b", groups: [["id": "g1", "name": "One!"], ["id": "g3", "name": "Three"]])
        try store.saveCurrentLogin(into: b, name: nil)
        try store.pushSidebarToMaster(from: b)
        XCTAssertEqual(try groups(in: masterStorage(store, a), scope: "acc-a/org-a"), ["One!", "Three"])
        XCTAssertNotNil(try LevelDB(directory: masterStorage(store, a)).get(SidebarSync.storageKey(SidebarSync.pendingFlagName)))

        // Không đổi gì thêm: lần rời B sau không đụng tới master.
        try writeLiveGroups(scope: "acc-a/org-a", groups: [])
        try store.pushSidebarToMaster(from: b)
        XCTAssertEqual(try groups(in: masterStorage(store, a), scope: "acc-a/org-a"), ["One!", "Three"])
    }

    // Thêm tài khoản rồi "Save Current Account…": tài khoản mới phải có section của master ngay,
    // không cần đổi đi rồi đổi lại.
    func testSavingNewAccountPullsMasterSidebar() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"], ["id": "g2", "name": "Two"]])
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        XCTAssertEqual(store.masterProfileID, a.id)

        try store.removeCurrentLogin()
        try signIn("acc-new", org: "org-new", groups: [])
        let added = try store.adoptCurrentLogin(into: nil, name: "New")

        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-new/org-new"), ["One", "Two"])
        XCTAssertNotNil(try LevelDB(directory: liveStorage).get(SidebarSync.storageKey(SidebarSync.pendingFlagName)))
        // Base được ghi, nên lần rời tài khoản mới sẽ gộp được chỉnh sửa về master.
        XCTAssertTrue(fm.fileExists(atPath: storeDir.appendingPathComponent("sidebar-base/acc-new.json").path))
        XCTAssertEqual(added.accountUUID, "acc-new")
    }

    func testSavingNewAccountPullsMasterSettings() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [])
        let live = LevelDB(directory: liveStorage)
        try live.put([
            SidebarSync.storageKey("LSS-persisted.epitaxy-auto-mode-consented.acc-a"): XCTUnwrap(SidebarSync.encode(["value": true])),
            SidebarSync.storageKey("auth:session"): XCTUnwrap(SidebarSync.encode(["who": "acc-a"])),
        ])
        try store.saveCurrentLogin(into: nil, name: "A")

        try store.removeCurrentLogin()
        try signIn("acc-new", org: "org-new", groups: [])
        try store.adoptCurrentLogin(into: nil, name: "New")

        let after = LevelDB(directory: liveStorage)
        XCTAssertNotNil(try after.get(SidebarSync.storageKey("LSS-persisted.epitaxy-auto-mode-consented.acc-new")))
        XCTAssertNil(try after.get(SidebarSync.storageKey("auth:session")))
        let backups = try fm.contentsOfDirectory(atPath: storeDir.appendingPathComponent("settings-backups").path)
        XCTAssertEqual(backups.filter { $0.hasPrefix("acc-new-") }.count, 1)
    }

    func testSettingsSyncCanBeTurnedOffPerAccount() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [])
        try LevelDB(directory: liveStorage).put([
            SidebarSync.storageKey("LSS-persisted.claude-code-preferred-editor"): XCTUnwrap(SidebarSync.encode(["value": "zed"])),
        ])
        try store.saveCurrentLogin(into: nil, name: "A")

        try store.removeCurrentLogin()
        try signIn("acc-new", org: "org-new", groups: [])
        let added = try store.saveCurrentLogin(into: nil, name: "New")
        XCTAssertTrue(added.syncOptions.settings)
        var options = added.syncOptions
        options.settings = false
        try store.setSyncOptions(options, for: added)
        XCTAssertEqual(ProfileStore(rootDirectory: storeDir).profile(forAccountUUID: "acc-new")?.syncOptions, options)

        XCTAssertEqual(try store.pullSettingsFromMaster(intoLiveAccount: "acc-new"), 0)
        XCTAssertNil(try LevelDB(directory: liveStorage).get(SidebarSync.storageKey("LSS-persisted.claude-code-preferred-editor")))
    }

    // Lần sau: khoá tài khoản phụ tự sửa mà master không đổi thì giữ; khoá master vừa đổi thì nhận.
    func testSettingsKeepSecondaryEditsUnlessMasterChanged() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let editor = SidebarSync.storageKey("LSS-persisted.claude-code-preferred-editor")
        let fast = SidebarSync.storageKey("LSS-persisted.fastMode")
        try signIn("acc-a", org: "org-a", groups: [])
        try LevelDB(directory: liveStorage).put([
            editor: XCTUnwrap(SidebarSync.encode(["value": "zed"])),
            fast: XCTUnwrap(SidebarSync.encode(["value": false])),
        ])
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        try store.removeCurrentLogin()
        try signIn("acc-b", org: "org-b", groups: [])
        let b = try store.adoptCurrentLogin(into: nil, name: "B")

        // Trên acc-b đổi editor; còn master đổi fastMode.
        try LevelDB(directory: liveStorage).put([editor: XCTUnwrap(SidebarSync.encode(["value": "vscode"]))])
        try store.saveCurrentLogin(into: b, name: nil)
        try store.restoreLogin(of: a)
        try LevelDB(directory: liveStorage).put([fast: XCTUnwrap(SidebarSync.encode(["value": true]))])
        try store.saveCurrentLogin(into: a, name: nil)

        try store.restoreLogin(of: b)
        try store.pullSettingsFromMaster(intoLiveAccount: "acc-b")
        let live = LevelDB(directory: liveStorage)
        XCTAssertEqual(try live.get(editor).flatMap(SidebarSync.decode) as? [String: String], ["value": "vscode"])
        XCTAssertEqual(try live.get(fast).flatMap(SidebarSync.decode) as? [String: Bool], ["value": true])
    }

    func testSavingTheMasterItselfLeavesSidebarAlone() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"]])
        try store.adoptCurrentLogin(into: nil, name: "A")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-a/org-a"), ["One"])
        XCTAssertFalse(fm.fileExists(atPath: storeDir.appendingPathComponent("sidebar-base").path))
    }

    func testSidebarSyncCanBeTurnedOffPerAccount() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"]])
        let a = try store.saveCurrentLogin(into: nil, name: "A")

        // Tắt cho acc-b: nó không nhận section của master.
        try store.removeCurrentLogin()
        try signIn("acc-b", org: "org-b", groups: [["id": "own", "name": "Own"]])
        var b = try store.saveCurrentLogin(into: nil, name: "B")
        try store.setSyncOptions(SyncOptions(sessions: true, sidebar: false, settings: true), for: b)
        b = try XCTUnwrap(store.profile(forAccountUUID: "acc-b"))
        try store.pullSidebarFromMaster(intoLiveAccount: "acc-b")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-b/org-b"), ["Own"])

        // Và section riêng của nó không bị đẩy về master.
        try store.pushSidebarToMaster(from: b)
        XCTAssertEqual(try groups(in: masterStorage(store, a), scope: "acc-a/org-a"), ["One"])
    }

    // Nhận section của master thay section riêng của tài khoản phụ: Local Storage trước đó phải được
    // backup, kể cả khi tài khoản tắt đồng bộ cài đặt (trước đây chỉ bước chép cài đặt mới backup).
    func testPullingSidebarBacksUpLocalStorageEvenWithSettingsSyncOff() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"]])
        try store.saveCurrentLogin(into: nil, name: "A")

        try store.removeCurrentLogin()
        try signIn("acc-b", org: "org-b", groups: [["id": "own", "name": "Own"]])
        let b = try store.saveCurrentLogin(into: nil, name: "B")
        try store.setSyncOptions(SyncOptions(sessions: true, sidebar: true, settings: false), for: b)

        XCTAssertEqual(try store.pullSettingsFromMaster(intoLiveAccount: "acc-b"), 0)
        try store.pullSidebarFromMaster(intoLiveAccount: "acc-b")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-b/org-b"), ["One"])

        let root = storeDir.appendingPathComponent("settings-backups")
        let backups = try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("acc-b-") }
        XCTAssertEqual(backups.count, 1)
        let backup = root.appendingPathComponent(try XCTUnwrap(backups.first))
        XCTAssertEqual(try groups(in: backup, scope: "acc-b/org-b"), ["Own"])

        // Chép cài đặt rồi section liền nhau (thêm tài khoản mới) chỉ tạo một bản backup.
        try store.removeCurrentLogin()
        try signIn("acc-c", org: "org-c", groups: [["id": "mine", "name": "Mine"]])
        try store.adoptCurrentLogin(into: nil, name: "C")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-c/org-c"), ["One"])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("acc-c-") }.count, 1)
    }

    // Bật lại: chỉnh sửa làm lúc tắt không được gộp về master trước khi tài khoản phụ nhận lại
    // sidebar từ master (base cũ đã bị xoá khi tắt).
    func testReEnablingDoesNotPushEditsMadeWhileOff() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"]])
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        try store.removeCurrentLogin()
        try signIn("acc-b", org: "org-b", groups: [])
        let b = try store.adoptCurrentLogin(into: nil, name: "B")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-b/org-b"), ["One"])

        try store.setSyncOptions(SyncOptions(sessions: true, sidebar: false, settings: true), for: b)
        try writeLiveGroups(scope: "acc-b/org-b", groups: [["id": "x", "name": "Made while off"]])
        try store.saveCurrentLogin(into: b, name: nil)
        try store.setSyncOptions(SyncOptions(), for: b)
        try store.pushSidebarToMaster(from: b)
        XCTAssertEqual(try groups(in: masterStorage(store, a), scope: "acc-a/org-a"), ["One"])

        // Lần vào tài khoản phụ kế tiếp nhận lại sidebar của master như bình thường.
        try store.restoreLogin(of: b)
        try store.pullSidebarFromMaster(intoLiveAccount: "acc-b")
        XCTAssertEqual(try groups(in: liveStorage, scope: "acc-b/org-b"), ["One"])
    }

    func testEmptiedSecondaryNeverWipesMaster() throws {
        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a", org: "org-a", groups: [["id": "g1", "name": "One"]])
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn("acc-b", org: "org-b", groups: [])
        let b = try store.saveCurrentLogin(into: nil, name: "B")
        try store.setMaster(a)

        // Chưa từng nhận sidebar từ master: không đẩy gì.
        try store.pushSidebarToMaster(from: b)
        XCTAssertEqual(try groups(in: masterStorage(store, a), scope: "acc-a/org-a"), ["One"])

        // Nhận rồi, nhưng server của B ghi đè thành rỗng: không được xoá section của master.
        try store.restoreLogin(of: b)
        try store.pullSidebarFromMaster(intoLiveAccount: "acc-b")
        try writeLiveGroups(scope: "acc-b/org-b", groups: [])
        try store.saveCurrentLogin(into: b, name: nil)
        try store.pushSidebarToMaster(from: b)
        XCTAssertEqual(try groups(in: masterStorage(store, a), scope: "acc-a/org-a"), ["One"])
    }
}
