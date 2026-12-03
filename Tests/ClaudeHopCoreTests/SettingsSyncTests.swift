import XCTest
@testable import ClaudeHopCore

final class SettingsSyncTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var source: URL { root.appendingPathComponent("master") }
    private var target: URL { root.appendingPathComponent("live") }

    private let master = "aaaaaaaa-0000-0000-0000-000000000001"
    private let masterOrg = "aaaaaaaa-0000-0000-0000-0000000000a1"
    private let secondary = "bbbbbbbb-0000-0000-0000-000000000002"
    private let secondaryOrg = "bbbbbbbb-0000-0000-0000-0000000000b2"
    private let other = "cccccccc-0000-0000-0000-000000000003"

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("settings-sync-\(UUID().uuidString)")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    private func put(_ directory: URL, _ values: [String: Any]) throws {
        var writes: [Data: Data] = [:]
        for (name, value) in values { writes[SidebarSync.storageKey(name)] = try encode(value) }
        try LevelDB(directory: directory).put(writes)
    }

    // Chuỗi thường lưu nguyên văn, còn lại lưu JSON; byte đầu 1 = Latin-1 như Local Storage của Chromium.
    private func encode(_ value: Any) throws -> Data {
        let text: String
        if let string = value as? String { text = string }
        else if let number = value as? Int { text = String(number) }
        else if let flag = value as? Bool { text = flag ? "true" : "false" }
        else { text = String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self) }
        return Data([1]) + Data(text.utf8)
    }

    private func get(_ name: String) throws -> Any? {
        guard let raw = try LevelDB(directory: target).get(SidebarSync.storageKey(name)) else { return nil }
        let body = raw.dropFirst()
        return (try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed]))
            .flatMap { $0 is NSNumber ? nil : $0 } ?? String(decoding: body, as: UTF8.self)
    }

    private var mapping: SettingsSync.Mapping {
        .init(masterAccount: master, masterOrg: masterOrg, targetAccount: secondary, targetOrg: secondaryOrg, otherAccounts: [other])
    }

    func testCopiesMasterSettingsUnderTheTargetAccount() throws {
        try put(source, [
            "LSS-persisted.epitaxy-auto-mode-consented.\(master)": ["value": true],
            "LSS-persisted.claude-code-preferred-editor": ["value": "zed"],
            "code-draft-settled-modes": ["\(master) \(masterOrg) scratch:": ["mode": "auto"]],
            "banner_dismissed:epitaxy_files_tree_nux": "1",
        ])
        try put(target, [
            "LSS-persisted.claude-code-preferred-editor": ["value": "vscode"],
            "LSS-persisted.own-only": ["value": 1],
        ])

        let written = try SettingsSync.copy(from: source, to: target, mapping: mapping)
        XCTAssertEqual(written, 4)
        // Khoá gắn UUID tài khoản được đổi sang tài khoản đích.
        XCTAssertEqual(try get("LSS-persisted.epitaxy-auto-mode-consented.\(secondary)") as? [String: Bool], ["value": true])
        XCTAssertNil(try get("LSS-persisted.epitaxy-auto-mode-consented.\(master)"))
        // UUID trong giá trị cũng được đổi.
        XCTAssertNotNil((try get("code-draft-settled-modes") as? [String: Any])?["\(secondary) \(secondaryOrg) scratch:"])
        // Bản master thắng; khoá chỉ tài khoản đích có thì giữ.
        XCTAssertEqual(try get("LSS-persisted.claude-code-preferred-editor") as? [String: String], ["value": "zed"])
        XCTAssertEqual(try get("LSS-persisted.own-only") as? [String: Int], ["value": 1])
        XCTAssertEqual(try get("banner_dismissed:epitaxy_files_tree_nux") as? String, "1")

        // Lần sau không còn gì để ghi.
        XCTAssertEqual(try SettingsSync.copy(from: source, to: target, mapping: mapping), 0)
    }

    func testSkipsIdentityConsentSidebarAndOtherAccounts() throws {
        try put(source, [
            "auth:last-signout": "x",
            "rq-cache-confirmed-account": master,
            "claudeai.gatedImports.v1": ["secret": "s"],
            "consentStoreStitched:v3:\(master)": 1,
            "persisted.elevated-auth.passkey-enroll-dismissed.\(master)": true,
            "epitaxy-session-result:local_1": ["ok": true],
            "dframe-store": ["state": [:]],
            "ccd-sync-pending:ccd/dframe-store": "1",
            "LSS-persisted.code-sessions-status-filter.\(other)": ["value": "all"],
        ])
        XCTAssertEqual(try SettingsSync.copy(from: source, to: target, mapping: mapping), 0)
        XCTAssertNil(try get("auth:last-signout"))
        XCTAssertNil(try get("consentStoreStitched:v3:\(secondary)"))
        XCTAssertNil(try get("dframe-store"))
    }

    func testDoesNothingForTheMasterItself() throws {
        try put(source, ["LSS-persisted.claude-code-preferred-editor": ["value": "zed"]])
        var same = mapping
        same.targetAccount = master
        XCTAssertEqual(try SettingsSync.copy(from: source, to: target, mapping: same), 0)
    }
}
