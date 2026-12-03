import XCTest
@testable import ClaudeHopCore

// Test trên thư mục Claude giả (CLAUDEHOP_CLAUDE_DATA_DIR) — chạy qua scripts/test.sh.
final class SessionSyncTests: XCTestCase {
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

    private func write(_ path: String, _ text: String) throws {
        let url = claudeDir.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: claudeDir.appendingPathComponent(path), encoding: .utf8)
    }

    private func signIn(_ account: String) throws {
        var config = ClaudeDesktop.readConfig() ?? [:]
        config["lastKnownAccountUuid"] = account
        try ClaudeDesktop.writeConfig(config)
    }

    // Hai tài khoản, mỗi tài khoản một org riêng; master là acc-a.
    private func makeStore() throws -> (ProfileStore, Profile, Profile) {
        try write("claude-code-sessions/acc-a/org-a/local_a1.json", "a1")
        try write("claude-code-sessions/acc-a/org-a/local_a2.json", "a2")
        try write("claude-code-sessions/acc-a/org-a/scheduled-tasks.json", "tasks-a")
        try write("claude-code-sessions/acc-a/org-b/scheduled-tasks.json", "stub")
        try write("claude-code-sessions/acc-b/org-b/local_b1.json", "b1")
        try write("claude-code-sessions/acc-b/org-b/scheduled-tasks.json", "tasks-b")
        try write("local-agent-mode-sessions/acc-b/org-b/local_c1/state", "cowork-b")

        let store = ProfileStore(rootDirectory: storeDir)
        try signIn("acc-a")
        let a = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn("acc-b")
        let b = try store.saveCurrentLogin(into: nil, name: "B")
        return (store, a, b)
    }

    private func setMtime(_ path: String, _ secondsAgo: TimeInterval) throws {
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-secondsAgo)],
                             ofItemAtPath: claudeDir.appendingPathComponent(path).path)
    }

    private func assertNoSymlinks(file: StaticString = #filePath, line: UInt = #line) throws {
        for path in try fm.subpathsOfDirectory(atPath: claudeDir.path) {
            XCTAssertFalse(SessionSync.isSymlink(claudeDir.appendingPathComponent(path)), "symlink at \(path)", file: file, line: line)
        }
    }

    func testSetMasterSharesSessionsWithoutSymlinks() throws {
        let (store, a, _) = try makeStore()
        try setMtime("claude-code-sessions/acc-a/org-a/scheduled-tasks.json", 100)
        try setMtime("claude-code-sessions/acc-b/org-b/scheduled-tasks.json", 10)
        try store.setMaster(a)

        // Claude Desktop từ chối ghi qua symlink, nên mọi thư mục phải là thư mục thật.
        try assertNoSymlinks()
        // Hai tài khoản thấy đủ session của nhau.
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a1.json"), "a1")
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/local_b1.json"), "b1")
        // Trùng tên: bản sửa sau cùng thắng, ở cả hai phía; bản master cũ nằm trong backup.
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/scheduled-tasks.json"), "tasks-b")
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/scheduled-tasks.json"), "tasks-b")
        let backups = try fm.subpathsOfDirectory(atPath: store.backupsDirectory.path)
        XCTAssertTrue(backups.contains { $0.hasSuffix("claude-code-sessions/scheduled-tasks.json") })
        // Org phụ của master không bị đụng tới.
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-b/scheduled-tasks.json"), "stub")
        // Master chưa có thư mục cowork thì bỏ qua root đó.
        XCTAssertEqual(try read("local-agent-mode-sessions/acc-b/org-b/local_c1/state"), "cowork-b")
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("local-agent-mode-sessions/acc-a").path))
    }

    // Tài khoản tắt đồng bộ session giữ bản riêng: không nhận session mới của master, không gửi
    // session của nó về master.
    func testAccountWithSessionSyncOffKeepsItsOwnSessions() throws {
        let (store, a, b) = try makeStore()
        try store.setSyncOptions(SyncOptions(sessions: false, sidebar: true, settings: true), for: b)
        try store.setMaster(a)
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("claude-code-sessions/acc-b/org-b/local_a1.json").path))
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("claude-code-sessions/acc-a/org-a/local_b1.json").path))

        // Bật lại: lần đồng bộ kế tiếp gộp hai bên như bình thường.
        try store.setSyncOptions(SyncOptions(), for: b)
        try store.syncSessions()
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a1.json"), "a1")
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/local_b1.json"), "b1")
    }

    func testSessionsWrittenOnSecondaryReachMasterOnNextSync() throws {
        let (store, a, _) = try makeStore()
        try store.setMaster(a)

        // Claude ghi session mới và sửa session cũ khi đang đăng nhập acc-b.
        try write("claude-code-sessions/acc-b/org-b/local_b2.json", "b2")
        try write("claude-code-sessions/acc-b/org-b/local_a1.json", "a1-edited")
        try setMtime("claude-code-sessions/acc-a/org-a/local_a1.json", 60)
        try store.syncSessions()
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/local_b2.json"), "b2")
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/local_a1.json"), "a1-edited")

        // Và ngược lại: session tạo trên master hiện ra ở acc-b.
        try write("claude-code-sessions/acc-a/org-a/local_a3.json", "a3")
        try store.syncSessions()
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a3.json"), "a3")
    }

    func testDeletedSessionsStayDeleted() throws {
        let (store, a, _) = try makeStore()
        try store.setMaster(a)

        // Xoá local_a2 khi đang ở acc-b: Claude ghi tombstone và xoá file session.
        try fm.removeItem(at: claudeDir.appendingPathComponent("claude-code-sessions/acc-b/org-b/local_a2.json"))
        try write("claude-code-sessions/acc-b/org-b/deleted_a2", "1796270302501")
        let report = try store.syncSessions()

        XCTAssertEqual(report.removed, 1)
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("claude-code-sessions/acc-a/org-a/local_a2.json").path))
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("claude-code-sessions/acc-b/org-b/local_a2.json").path))
        XCTAssertTrue(fm.fileExists(atPath: claudeDir.appendingPathComponent("claude-code-sessions/acc-a/org-a/deleted_a2").path))
        let backups = try fm.subpathsOfDirectory(atPath: store.backupsDirectory.path)
        XCTAssertTrue(backups.contains { $0.hasSuffix("local_a2.json") })
    }

    func testSyncIsIdempotentAndPicksUpNewOrgs() throws {
        let (store, a, _) = try makeStore()
        try store.setMaster(a)
        XCTAssertEqual(try store.syncSessions(), SessionSync.Report())

        // Claude tạo thư mục org mới cho acc-b: lần đồng bộ sau sẽ đồng bộ nó.
        try write("claude-code-sessions/acc-b/org-new/local_n1.json", "n1")
        try store.syncSessions()
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/local_n1.json"), "n1")
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-new/local_a1.json"), "a1")
        XCTAssertEqual(try store.syncSessions(), SessionSync.Report())
    }

    // Bản ClaudeHop cũ thay thư mục org bằng symlink: lần đồng bộ đầu tiên phải đổi lại thành
    // thư mục thật mà không mất session nào.
    func testLegacySymlinksAreMaterialized() throws {
        let (store, a, _) = try makeStore()
        let orgB = claudeDir.appendingPathComponent("claude-code-sessions/acc-b/org-b")
        try fm.removeItem(at: orgB)
        do {
            try fm.createSymbolicLink(at: orgB, withDestinationURL: claudeDir.appendingPathComponent("claude-code-sessions/acc-a/org-a"))
        } catch {
            #if os(Windows)
            // Windows chỉ cho tạo symlink khi chạy với quyền admin hoặc bật Developer Mode.
            throw XCTSkip("creating a symbolic link needs admin rights or Developer Mode on Windows: \(error)")
            #else
            throw error
            #endif
        }

        try store.setMaster(a)
        XCTAssertEqual(try store.syncSessions(), SessionSync.Report())
        try assertNoSymlinks()
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a1.json"), "a1")
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a2.json"), "a2")
    }

    func testStopSyncKeepsSharedSessions() throws {
        let (store, a, _) = try makeStore()
        try store.setMaster(a)
        try store.setMaster(nil)

        try assertNoSymlinks()
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a1.json"), "a1")
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_b1.json"), "b1")
        XCTAssertNil(ProfileStore(rootDirectory: storeDir).masterProfileID)

        // Đã dừng đồng bộ: session mới không còn chép sang tài khoản kia.
        try write("claude-code-sessions/acc-b/org-b/local_b9.json", "b9")
        try store.syncSessions()
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("claude-code-sessions/acc-a/org-a/local_b9.json").path))
    }

    func testChangingMasterKeepsEverySession() throws {
        let (store, a, b) = try makeStore()
        try store.setMaster(a)
        try store.setMaster(b)

        XCTAssertEqual(ProfileStore(rootDirectory: storeDir).masterProfileID, b.id)
        try assertNoSymlinks()
        XCTAssertEqual(try read("claude-code-sessions/acc-a/org-a/local_b1.json"), "b1")
        XCTAssertEqual(try read("claude-code-sessions/acc-b/org-b/local_a2.json"), "a2")
    }

    func testDeletingMasterClearsSetting() throws {
        let (store, a, _) = try makeStore()
        try store.setMaster(a)
        try store.delete(a)
        XCTAssertNil(store.masterProfileID)
    }
}
