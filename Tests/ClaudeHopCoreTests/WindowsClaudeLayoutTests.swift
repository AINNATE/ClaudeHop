import XCTest
@testable import ClaudeHopCore

// Phần thuần logic của bản Windows (tìm bản cài, thư mục dữ liệu, dòng lệnh); chạy trên mọi nền tảng.
final class WindowsClaudeLayoutTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("claudehop-win-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func touch(_ relative: String) throws {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: url)
    }

    func testSquirrelExecutablePicksNewestAppVersion() throws {
        try touch("AnthropicClaude/claude.exe")
        try touch("AnthropicClaude/app-0.9.3/claude.exe")
        try touch("AnthropicClaude/app-0.10.1/claude.exe")
        try touch("AnthropicClaude/app-0.11.0/README.txt") // không có exe: bỏ qua
        let exe = WindowsClaudeLayout.squirrelExecutable(root: root.appendingPathComponent("AnthropicClaude"))
        XCTAssertEqual(exe?.deletingLastPathComponent().lastPathComponent, "app-0.10.1")
    }

    func testSquirrelExecutableFallsBackToStub() throws {
        try touch("AnthropicClaude/claude.exe")
        let exe = WindowsClaudeLayout.squirrelExecutable(root: root.appendingPathComponent("AnthropicClaude"))
        XCTAssertEqual(exe?.lastPathComponent, "claude.exe")
        XCTAssertEqual(exe?.deletingLastPathComponent().lastPathComponent, "AnthropicClaude")
        XCTAssertNil(WindowsClaudeLayout.squirrelExecutable(root: root.appendingPathComponent("Missing")))
    }

    func testCompareVersions() {
        XCTAssertEqual(WindowsClaudeLayout.compareVersions("1.2.10", "1.2.9"), .orderedDescending)
        XCTAssertEqual(WindowsClaudeLayout.compareVersions("1.2", "1.2.0"), .orderedSame)
        XCTAssertEqual(WindowsClaudeLayout.compareVersions("0.9.3", "0.10.0"), .orderedAscending)
    }

    func testPackageFamilyDetection() {
        XCTAssertTrue(WindowsClaudeLayout.isClaudePackageFamily("Claude_pzs8sxrjxfjjc"))
        XCTAssertTrue(WindowsClaudeLayout.isClaudePackageFamily("AnthropicPBC.Claude_abc123"))
        XCTAssertFalse(WindowsClaudeLayout.isClaudePackageFamily("ClaudeHelper_abc123"))
        XCTAssertFalse(WindowsClaudeLayout.isClaudePackageFamily("Microsoft.WindowsTerminal_8wekyb3d8bbwe"))
        XCTAssertFalse(WindowsClaudeLayout.isClaudePackageFamily("Claude"))
    }

    func testDataDirectoryPrefersRoamingWithConfig() throws {
        try touch("Roaming/Claude/config.json")
        try touch("Local/Packages/Claude_abc/LocalCache/Roaming/Claude/config.json")
        let dir = WindowsClaudeLayout.dataDirectory(appData: root.appendingPathComponent("Roaming"), localAppData: root.appendingPathComponent("Local"))
        XCTAssertEqual(dir.standardizedFileURL.path, root.appendingPathComponent("Roaming/Claude").standardizedFileURL.path)
    }

    func testDataDirectoryUsesPackagedLocationForMSIX() throws {
        try touch("Local/Packages/Claude_abc/LocalCache/Roaming/Claude/config.json")
        try touch("Local/Packages/Other_abc/LocalCache/Roaming/Claude/config.json")
        let dir = WindowsClaudeLayout.dataDirectory(appData: root.appendingPathComponent("Roaming"), localAppData: root.appendingPathComponent("Local"))
        XCTAssertEqual(dir.standardizedFileURL.path, root.appendingPathComponent("Local/Packages/Claude_abc/LocalCache/Roaming/Claude").standardizedFileURL.path)
    }

    func testDataDirectoryDefaultsToRoaming() {
        let dir = WindowsClaudeLayout.dataDirectory(appData: root.appendingPathComponent("Roaming"), localAppData: root.appendingPathComponent("Local"))
        XCTAssertEqual(dir.lastPathComponent, "Claude")
        XCTAssertEqual(dir.deletingLastPathComponent().lastPathComponent, "Roaming")
    }

    func testClaudeDesktopImageDetection() {
        XCTAssertTrue(WindowsClaudeLayout.isClaudeDesktopImage(#"C:\Users\me\AppData\Local\AnthropicClaude\app-0.10.1\claude.exe"#))
        XCTAssertTrue(WindowsClaudeLayout.isClaudeDesktopImage(#"C:\Program Files\WindowsApps\Claude_0.12.3.0_x64__pzs8sxrjxfjjc\app\Claude.exe"#))
        // claude.exe của Claude Code không phải Claude Desktop.
        XCTAssertFalse(WindowsClaudeLayout.isClaudeDesktopImage(#"C:\Users\me\.local\bin\claude.exe"#))
        XCTAssertFalse(WindowsClaudeLayout.isClaudeDesktopImage(#"C:\Users\me\AppData\Local\AnthropicClaude\Update.exe"#))
        XCTAssertEqual(
            WindowsClaudeLayout.packageFamily(fromImagePath: #"C:\Program Files\WindowsApps\Claude_0.12.3.0_x64__pzs8sxrjxfjjc\app\claude.exe"#),
            "Claude_pzs8sxrjxfjjc"
        )
    }

    func testApplicationIDFromManifest() {
        let xml = """
        <Package><Applications>
          <Application Id="Claude" Executable="app\\claude.exe" EntryPoint="Windows.FullTrustApplication">
          </Application></Applications></Package>
        """
        XCTAssertEqual(WindowsClaudeLayout.applicationID(fromManifest: xml), "Claude")
        XCTAssertNil(WindowsClaudeLayout.applicationID(fromManifest: "<Package/>"))
    }

    func testSplitCommandLine() {
        let line = #""C:\Program Files\Claude\claude.exe" --type=renderer "--user-data-dir=C:\fake dir\Claude" a\\\"b "c\\" d"#
        XCTAssertEqual(WindowsClaudeLayout.splitCommandLine(line), [
            #"C:\Program Files\Claude\claude.exe"#,
            "--type=renderer",
            #"--user-data-dir=C:\fake dir\Claude"#,
            #"a\"b"#,
            #"c\"#,
            "d",
        ])
        XCTAssertEqual(WindowsClaudeLayout.splitCommandLine("claude.exe"), ["claude.exe"])
        XCTAssertEqual(WindowsClaudeLayout.splitCommandLine(""), [])
    }

    func testQuoteArgumentRoundTrips() {
        let arguments = ["plain", "with space", #"C:\dir with space\"#, #"quote"inside"#, "", #"C:\no\space"#]
        let line = (["claude.exe"] + arguments).map(WindowsClaudeLayout.quoteArgument).joined(separator: " ")
        XCTAssertEqual(WindowsClaudeLayout.splitCommandLine(line), ["claude.exe"] + arguments)
    }

    func testDataDirectoryMatching() {
        let fake = #"C:\Temp\fake-claude"#
        let real = #"C:\Users\me\AppData\Roaming\Claude"#
        let main = ["claude.exe"]
        let fakeMain = ["claude.exe", #"--user-data-dir=c:\temp\FAKE-claude\"#]
        let fakeRenderer = ["claude.exe", "--type=renderer", "--user-data-dir", fake]
        XCTAssertTrue(WindowsClaudeLayout.usesDataDirectory(arguments: main, dataDirectory: real, defaultDataDirectory: real))
        XCTAssertFalse(WindowsClaudeLayout.usesDataDirectory(arguments: main, dataDirectory: fake, defaultDataDirectory: real))
        XCTAssertTrue(WindowsClaudeLayout.usesDataDirectory(arguments: fakeMain, dataDirectory: fake, defaultDataDirectory: real))
        XCTAssertTrue(WindowsClaudeLayout.usesDataDirectory(arguments: fakeRenderer, dataDirectory: fake, defaultDataDirectory: real))
        XCTAssertFalse(WindowsClaudeLayout.usesDataDirectory(arguments: fakeMain, dataDirectory: real, defaultDataDirectory: real))
        XCTAssertTrue(WindowsClaudeLayout.isMainProcess(arguments: fakeMain))
        XCTAssertFalse(WindowsClaudeLayout.isMainProcess(arguments: fakeRenderer))
    }

    func testNativePath() {
        XCTAssertEqual(WindowsClaudeLayout.nativePath("/C:/Users/me/AppData/Roaming/Claude"), #"C:\Users\me\AppData\Roaming\Claude"#)
        XCTAssertEqual(WindowsClaudeLayout.nativePath("C:/Temp/fake"), #"C:\Temp\fake"#)
        XCTAssertEqual(WindowsClaudeLayout.nativePath(#"\\server\share"#), #"\\server\share"#)
    }
}
