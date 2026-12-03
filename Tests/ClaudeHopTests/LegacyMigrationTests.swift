import XCTest
@testable import ClaudeHop

final class LegacyMigrationTests: XCTestCase {
    private var support: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        support = fm.temporaryDirectory.appendingPathComponent("claudehop-migration-\(UUID().uuidString)")
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: support)
    }

    func testMovesLegacyDataFolder() throws {
        let legacy = support.appendingPathComponent("MultiClaude")
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: legacy.appendingPathComponent("profiles.json"))

        XCTAssertTrue(try LegacyMigration.migrateDataFolder(in: support))
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("ClaudeHop/profiles.json").path))
    }

    func testKeepsExistingNewFolder() throws {
        try fm.createDirectory(at: support.appendingPathComponent("MultiClaude"), withIntermediateDirectories: true)
        try fm.createDirectory(at: support.appendingPathComponent("ClaudeHop"), withIntermediateDirectories: true)

        XCTAssertFalse(try LegacyMigration.migrateDataFolder(in: support))
        XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent("MultiClaude").path))
    }

    func testNoLegacyFolderIsNoOp() throws {
        XCTAssertFalse(try LegacyMigration.migrateDataFolder(in: support))
    }

    func testCopiesOnlyMissingDefaults() throws {
        let suite = "claudehop.tests.\(UUID().uuidString)"
        let legacyDomain = "claudehop.tests.legacy.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            defaults.removePersistentDomain(forName: legacyDomain)
        }
        defaults.setPersistentDomain(["showAccountNameInMenuBar": false, "autoUpdateCheck": false], forName: legacyDomain)
        defaults.set(true, forKey: "autoUpdateCheck")

        XCTAssertEqual(LegacyMigration.migrateDefaults(from: legacyDomain, into: defaults), 1)
        XCTAssertEqual(defaults.object(forKey: "showAccountNameInMenuBar") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "autoUpdateCheck") as? Bool, true)
    }
}
