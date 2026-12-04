import XCTest
@testable import ClaudeHopCore

final class LinuxClaudeLayoutTests: XCTestCase {
    private func isClaude(_ arguments: [String], exe: String) -> Bool {
        LinuxClaudeLayout.isClaudeDesktop(arguments: arguments, executable: exe)
    }

    func testRecognisesClaudeDesktopBuilds() {
        // claude-desktop-debian: Electron riêng trong /usr/lib/claude-desktop.
        let bundled = "/usr/lib/claude-desktop/node_modules/electron/dist/electron"
        XCTAssertTrue(isClaude([bundled, "/usr/lib/claude-desktop/node_modules/electron/dist/resources/app.asar"], exe: bundled))
        XCTAssertTrue(isClaude([bundled, "--type=renderer"], exe: bundled))
        // Electron của hệ thống chạy app.asar (vd gói AUR).
        XCTAssertTrue(isClaude(["/usr/bin/electron33", "/usr/lib/claude-desktop-bin/app.asar"], exe: "/usr/lib/electron33/electron"))
        // AppImage.
        XCTAssertTrue(isClaude(["/tmp/.mount_ClaudeAbC/claude-desktop"], exe: "/tmp/.mount_ClaudeAbC/claude-desktop"))
        XCTAssertTrue(isClaude(["/home/me/Apps/Claude.AppImage"], exe: "/home/me/Apps/Claude.AppImage"))
        // Script launcher chạy bằng shell (cũng là Claude giả của linux-smoke-test.sh).
        XCTAssertTrue(isClaude(["bash", "/tmp/smoke/bin/claude-desktop", "--user-data-dir=/tmp/smoke/claude"], exe: "/usr/bin/bash"))
        XCTAssertTrue(isClaude(["/bin/sh", "/usr/bin/claude-desktop"], exe: "/usr/bin/dash"))
    }

    // Những process này từng bị nhận là Claude (argv[1] có chữ claude-desktop) và bị SIGTERM/SIGKILL.
    func testIgnoresProgramsThatOnlyMentionClaudeDesktopInAnArgument() {
        XCTAssertFalse(isClaude(["vim", "claude-desktop.txt"], exe: "/usr/bin/vim.basic"))
        XCTAssertFalse(isClaude(["less", "/usr/lib/claude-desktop/README"], exe: "/usr/bin/less"))
        XCTAssertFalse(isClaude(["bash", "/home/me/src/claude-desktop-debian/build.sh"], exe: "/usr/bin/bash"))
        XCTAssertFalse(isClaude(["node", "/home/me/src/claude-desktop-debian/node_modules/.bin/eslint"], exe: "/usr/bin/node"))
        XCTAssertFalse(isClaude(["grep", "-r", "claude-desktop"], exe: "/usr/bin/grep"))
        XCTAssertFalse(isClaude(["/usr/bin/code", "/home/me/src/claude-desktop-debian"], exe: "/usr/share/code/code"))
        // `claude` của Claude Code.
        XCTAssertFalse(isClaude(["claude"], exe: "/home/me/.local/share/claude/versions/2.1.0"))
        XCTAssertFalse(isClaude([], exe: ""))
    }

    func testTestPatternStillMatchesSubstrings() {
        XCTAssertTrue(LinuxClaudeLayout.isClaudeDesktop(arguments: ["bash", "/tmp/x/fake-claude"], executable: "/usr/bin/bash", pattern: "fake-claude"))
        XCTAssertFalse(LinuxClaudeLayout.isClaudeDesktop(arguments: ["bash", "/tmp/x/other"], executable: "/usr/bin/bash", pattern: "fake-claude"))
    }

    func testDataDirectoryMatching() {
        let real = "/home/me/.config/Claude"
        let fake = "/tmp/fake-claude"
        XCTAssertTrue(LinuxClaudeLayout.usesDataDirectory(arguments: ["claude-desktop"], dataDirectory: real, defaultDataDirectory: real))
        XCTAssertFalse(LinuxClaudeLayout.usesDataDirectory(arguments: ["claude-desktop"], dataDirectory: fake, defaultDataDirectory: real))
        XCTAssertTrue(LinuxClaudeLayout.usesDataDirectory(arguments: ["claude-desktop", "--user-data-dir=/tmp/fake-claude/"],
                                                          dataDirectory: fake, defaultDataDirectory: real))
        // Dạng hai tham số "--user-data-dir <dir>" (trước đây bị coi là thư mục rỗng).
        XCTAssertTrue(LinuxClaudeLayout.usesDataDirectory(arguments: ["claude-desktop", "--type=renderer", "--user-data-dir", fake],
                                                          dataDirectory: fake, defaultDataDirectory: real))
        XCTAssertFalse(LinuxClaudeLayout.usesDataDirectory(arguments: ["claude-desktop", "--user-data-dir", fake],
                                                           dataDirectory: real, defaultDataDirectory: real))
        XCTAssertFalse(LinuxClaudeLayout.usesDataDirectory(arguments: ["claude-desktop", "--user-data-dir"],
                                                           dataDirectory: real, defaultDataDirectory: real))
    }
}
