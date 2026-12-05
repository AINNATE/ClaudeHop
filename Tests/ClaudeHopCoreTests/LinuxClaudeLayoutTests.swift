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

    // /proc/<pid>/cmdline thật của Claude Desktop chính thức 18.35363.2 trên Kali: process chính và
    // crashpad handler ngăn đối số bằng NUL, còn process con của Chromium chỉ có MỘT đối số nối bằng dấu
    // cách. Trước đây cả 11 process đều bị coi là chính, bị SIGTERM cùng lúc và Claude treo khi thoát.
    func testChromiumChildProcessesWithRewrittenCommandLineAreNotMain() {
        let binary = "/usr/lib/claude-desktop/claude-desktop"
        let children = [
            binary + " --type=zygote --no-zygote-sandbox",
            binary + " --type=gpu-process --gpu-recent-crash-count=0 --ozone-platform=x11",
            binary + " --type=utility --utility-sub-type=network.mojom.NetworkService --lang=en-GB --user-data-dir=/home/me/.config/Claude",
            binary + " --type=renderer --crashpad-handler-pid=349770 --enable-crash-reporter=x,no_channel",
        ]
        for child in children {
            let arguments = LinuxClaudeLayout.splitRewrittenCommandLine([child])
            XCTAssertEqual(arguments.first, binary)
            XCTAssertTrue(isClaude(arguments, exe: binary), child)
            XCTAssertFalse(LinuxClaudeLayout.isMainProcess(arguments: arguments), child)
        }
        let network = LinuxClaudeLayout.splitRewrittenCommandLine([children[2]])
        XCTAssertEqual(LinuxClaudeLayout.userDataDirectory(arguments: network), "/home/me/.config/Claude")

        XCTAssertTrue(LinuxClaudeLayout.isMainProcess(arguments: LinuxClaudeLayout.splitRewrittenCommandLine([binary])))
        // Dòng lệnh ngăn bằng NUL giữ nguyên, kể cả đường dẫn có dấu cách.
        let appImage = ["/home/me/My Apps/Claude.AppImage"]
        XCTAssertEqual(LinuxClaudeLayout.splitRewrittenCommandLine(appImage), appImage)
        let withFlags = [binary, "--user-data-dir=/tmp/a b --c"]
        XCTAssertEqual(LinuxClaudeLayout.splitRewrittenCommandLine(withFlags), withFlags)
        XCTAssertEqual(LinuxClaudeLayout.splitRewrittenCommandLine(["/home/me/My Apps/Claude.AppImage --type=gpu-process"]),
                       ["/home/me/My Apps/Claude.AppImage", "--type=gpu-process"])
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
