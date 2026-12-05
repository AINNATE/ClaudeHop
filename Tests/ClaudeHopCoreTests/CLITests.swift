import XCTest
@testable import ClaudeHopCLI
@testable import ClaudeHopCore

// Claude giả: ghi lại các lần thoát / mở, không đụng process thật.
@MainActor
final class FakeClaudeApp: ClaudeAppController {
    var isInstalled = true
    var isRunning = false
    var quitTimesOut = false
    var events: [String] = []

    func quit(timeout: TimeInterval) async throws {
        events.append("quit")
        if quitTimesOut, isRunning { throw ClaudeDesktopError.quitTimedOut }
        isRunning = false
    }

    func forceQuit() async throws {
        events.append("forceQuit")
        isRunning = false
    }

    func launch() async throws {
        events.append("launch")
        isRunning = true
    }
}

// Bộ đệm stdout/stderr và câu trả lời cho CLI trong test.
@MainActor
final class Capture {
    var output: [String] = []
    var errors: [String] = []
    var answers: [String] = []
}

// CLI chạy trên thư mục Claude giả (CLAUDEHOP_CLAUDE_DATA_DIR) — chạy qua scripts/test.sh.
final class CLITests: XCTestCase {
    private let fm = FileManager.default
    private var claudeDir: URL { ClaudeDesktop.dataDirectory }
    private var storeDir: URL!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["CLAUDEHOP_CLAUDE_DATA_DIR"] != nil else {
            throw XCTSkip("Run via scripts/test.sh so the real Claude data folder is never touched")
        }
        if fm.fileExists(atPath: claudeDir.path) { try fm.removeItem(at: claudeDir) }
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        storeDir = fm.temporaryDirectory.appendingPathComponent("claudehop-cli-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        if let storeDir { try? fm.removeItem(at: storeDir) }
    }

    private func signIn(as account: String) throws {
        try Data("cookies-\(account)".utf8).write(to: claudeDir.appendingPathComponent("Cookies"))
        var config = ClaudeDesktop.readConfig() ?? [:]
        config["oauth:tokenCache"] = "token-\(account)"
        config["lastKnownAccountUuid"] = account
        try ClaudeDesktop.writeConfig(config)
    }

    @MainActor
    private func cli(_ store: ProfileStore, _ app: FakeClaudeApp, _ io: Capture) -> CLI {
        CLI(store: store, app: app,
            out: { io.output.append($0) },
            err: { io.errors.append($0) },
            ask: { _ in io.answers.isEmpty ? nil : io.answers.removeFirst() })
    }

    @MainActor
    func testSaveAddSwitchFlow() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let app = FakeClaudeApp()
        app.isRunning = true
        let io = Capture()
        let cli = cli(store, app, io)

        try signIn(as: "acc-aaaa-1111")
        var status = await cli.run(["save", "Personal"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertEqual(store.profiles.map(\.name), ["Personal"])
        XCTAssertEqual(store.masterProfile?.name, "Personal")

        status = await cli.run(["add", "--no-launch"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertNil(ClaudeDesktop.currentAccountUUID())
        XCTAssertFalse(fm.fileExists(atPath: claudeDir.appendingPathComponent("Cookies").path))

        try signIn(as: "acc-bbbb-2222")
        status = await cli.run(["save", "Work", "--no-launch"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertEqual(store.profiles.map(\.name), ["Personal", "Work"])

        app.events = []
        app.isRunning = true
        status = await cli.run(["switch", "personal"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-aaaa-1111")
        XCTAssertEqual(try String(contentsOf: claudeDir.appendingPathComponent("Cookies"), encoding: .utf8), "cookies-acc-aaaa-1111")
        XCTAssertEqual(app.events, ["quit", "launch"])

        app.events = []
        status = await cli.run(["switch", "2", "--no-launch"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-bbbb-2222")
        XCTAssertEqual(app.events, ["quit"])

        io.output = []
        status = await cli.run(["list"])
        XCTAssertEqual(status, 0)
        XCTAssertEqual(io.output.count, 2)
        XCTAssertTrue(io.output[0].hasPrefix("  1. Personal"), io.output[0])
        XCTAssertTrue(io.output[1].hasPrefix("* 2. Work"), io.output[1])
    }

    @MainActor
    func testListJSONAndSyncOptions() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let app = FakeClaudeApp()
        let io = Capture()
        let cli = cli(store, app, io)
        try signIn(as: "acc-a")
        _ = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn(as: "acc-b")
        _ = try store.saveCurrentLogin(into: nil, name: "B")

        var status = await cli.run(["sync-options", "B", "--settings", "off", "--sidebar=no"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertEqual(store.profiles[1].syncOptions, SyncOptions(sessions: true, sidebar: false, settings: false))

        status = await cli.run(["sync-options", "B", "--sessions", "maybe"])
        XCTAssertEqual(status, 2)

        io.output = []
        status = await cli.run(["list", "--json"])
        XCTAssertEqual(status, 0)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(io.output.joined().utf8)) as? [String: Any])
        let profiles = try XCTUnwrap(json["profiles"] as? [[String: Any]])
        XCTAssertEqual(profiles.map { $0["name"] as? String }, ["A", "B"])
        XCTAssertEqual(profiles[0]["isMaster"] as? Bool, true)
        XCTAssertEqual(profiles[1]["isCurrent"] as? Bool, true)
        XCTAssertEqual((profiles[1]["sync"] as? [String: Bool])?["settings"], false)
        XCTAssertEqual(json["currentAccount"] as? String, "acc-b")
    }

    @MainActor
    func testMasterNoneAndUnknownAccount() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let app = FakeClaudeApp()
        let io = Capture()
        let cli = cli(store, app, io)
        try signIn(as: "acc-a")
        _ = try store.saveCurrentLogin(into: nil, name: "A")
        XCTAssertNotNil(store.masterProfileID)

        var status = await cli.run(["master", "--none"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertNil(store.masterProfileID)

        status = await cli.run(["master", "A"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertEqual(store.masterProfile?.name, "A")

        status = await cli.run(["switch", "nobody"])
        XCTAssertEqual(status, 1)
        status = await cli.run(["frobnicate"])
        XCTAssertEqual(status, 2)
    }

    @MainActor
    func testSaveAndRenameRejectTheNameOfAnotherAccount() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let app = FakeClaudeApp()
        let io = Capture()
        let cli = cli(store, app, io)
        try signIn(as: "acc-a")
        _ = try store.saveCurrentLogin(into: nil, name: "Personal")
        try signIn(as: "acc-b")
        _ = try store.saveCurrentLogin(into: nil, name: "Work")

        var status = await cli.run(["rename", "Work", "personal"])
        XCTAssertEqual(status, 1)
        XCTAssertEqual(store.profiles.map(\.name), ["Personal", "Work"])

        // Đang đăng nhập acc-b ("Work"): "save Personal" là đổi tên, cũng bị chặn.
        status = await cli.run(["save", "Personal"])
        XCTAssertEqual(status, 1)

        // Tài khoản mới mang tên đã có: báo lỗi mà không tắt / mở lại Claude.
        try signIn(as: "acc-c")
        app.isRunning = true
        app.events = []
        io.errors = []
        status = await cli.run(["save", "work"])
        XCTAssertEqual(status, 1)
        XCTAssertTrue(io.errors.joined().contains("\"work\""), io.errors.joined())
        XCTAssertEqual(app.events, [])
        XCTAssertEqual(store.profiles.map(\.name), ["Personal", "Work"])
    }

    @MainActor
    func testForceQuitNeedsConfirmation() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let app = FakeClaudeApp()
        app.isRunning = true
        app.quitTimesOut = true
        try signIn(as: "acc-a")
        _ = try store.saveCurrentLogin(into: nil, name: "A")
        try signIn(as: "acc-b")
        let io = Capture()
        let cli = cli(store, app, io)

        // Không trả lời (không có terminal): huỷ với exit code 3, không buộc tắt, không đổi gì.
        var status = await cli.run(["switch", "A", "--no-launch"])
        XCTAssertEqual(status, 3)
        XCTAssertFalse(app.events.contains("forceQuit"))
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-b")

        // Trả lời "không": huỷ bình thường (exit code 1).
        io.answers = ["n"]
        status = await cli.run(["switch", "A", "--no-launch"])
        XCTAssertEqual(status, 1)
        XCTAssertFalse(app.events.contains("forceQuit"))

        status = await cli.run(["switch", "A", "--no-launch", "--force"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertTrue(app.events.contains("forceQuit"))
        XCTAssertEqual(ClaudeDesktop.currentAccountUUID(), "acc-a")
    }

    @MainActor
    func testSyncNowWithoutMasterIsHarmless() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        let app = FakeClaudeApp()
        app.isRunning = true
        let io = Capture()
        let cli = cli(store, app, io)
        let status = await cli.run(["sync"])
        XCTAssertEqual(status, 0, io.errors.joined())
        XCTAssertTrue(store.profiles.isEmpty)
        // Claude đang chạy không bị tắt rồi mở lại khi không có gì để đồng bộ.
        XCTAssertEqual(app.events, [])
        XCTAssertTrue(app.isRunning)
    }

    // Tray hỏi mỗi giờ với --if-due: chưa tới lịch (mỗi ngày một lần) thì không gọi mạng.
    @MainActor
    func testUpdateIfDueSkipsUntilTheDailyCheck() async throws {
        let store = ProfileStore(rootDirectory: storeDir)
        var state = UpdateState()
        state.record(.upToDate(CLI.version))
        state.save(to: UpdateState.url(in: storeDir))
        let io = Capture()
        let status = await cli(store, FakeClaudeApp(), io).run(["update", "--check", "--if-due", "--json"])
        XCTAssertEqual(status, 0, io.errors.joined())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(io.output.joined().utf8)) as? [String: Any])
        XCTAssertEqual(json["status"] as? String, "not-due")
        XCTAssertEqual(json["current"] as? String, BuildInfo.version)
    }
}

final class EnvironmentLocalizationTests: XCTestCase {
    func testPreferredLanguagesFollowGettextOrder() {
        XCTAssertEqual(EnvironmentLocalization.preferredLanguages(["LANG": "vi_VN.UTF-8"]), ["vi"])
        XCTAssertEqual(EnvironmentLocalization.preferredLanguages(["LANGUAGE": "vi:en_US", "LANG": "en_US.UTF-8"]), ["vi", "en"])
        XCTAssertEqual(EnvironmentLocalization.preferredLanguages(["LC_ALL": "C", "LANG": "vi_VN"]), [])
        XCTAssertEqual(EnvironmentLocalization.preferredLanguages(["LC_MESSAGES": "vi_VN@euro", "LANG": "fr_FR"]), ["vi"])
        XCTAssertEqual(EnvironmentLocalization.preferredLanguages([:]), [])
    }
}
