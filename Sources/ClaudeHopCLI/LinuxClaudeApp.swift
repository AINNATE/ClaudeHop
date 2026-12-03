#if os(Linux)
import ClaudeHopCore
import Foundation
import Glibc

// Thoát / mở Claude Desktop trên Linux. Anthropic không phát hành bản Linux chính thức; các bản cộng
// đồng (vd claude-desktop-debian: /usr/bin/claude-desktop → electron + app.asar trong
// /usr/lib/claude-desktop, hoặc AppImage) đều là Electron dùng ${XDG_CONFIG_HOME:-~/.config}/Claude.
//
// Tìm process qua /proc của chính user: argv hoặc exe có "claude-desktop" / "Claude.AppImage" /
// ".mount_Claude" (KHÔNG khớp `claude` của Claude Code). Chỉ tính instance dùng đúng
// ClaudeDesktop.dataDirectory: instance mở bằng --user-data-dir khác bị bỏ qua, nên khi chạy thử trên
// thư mục giả (CLAUDEHOP_CLAUDE_DATA_DIR) Claude thật không bao giờ bị tắt.
@MainActor
public final class LinuxClaudeApp: ClaudeAppController {
    public init() {}

    // Lệnh mở Claude, ghi đè được bằng CLAUDEHOP_CLAUDE_COMMAND (vd "~/Apps/Claude.AppImage").
    static let commandEnvironmentKey = "CLAUDEHOP_CLAUDE_COMMAND"
    static let launcherNames = ["claude-desktop", "Claude", "claude-desktop.AppImage", "Claude.AppImage"]
    static let processMarkers = ["claude-desktop", "claude.appimage", ".mount_claude"]

    struct ClaudeProcess {
        let pid: pid_t
        let arguments: [String]
        var isMain: Bool { !arguments.contains { $0.hasPrefix("--type=") } }
    }

    public var isInstalled: Bool { launchCommand() != nil }

    public var isRunning: Bool { !processes().isEmpty }

    public func quit(timeout: TimeInterval) async throws {
        let running = processes()
        guard !running.isEmpty else { return }
        // SIGTERM vào process chính: Electron thoát êm như khi chọn Quit (đóng cửa sổ, ghi storage).
        let mains = running.filter(\.isMain)
        for process in mains.isEmpty ? running : mains { kill(process.pid, SIGTERM) }
        if try await waitUntilStopped(timeout: timeout) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    public func forceQuit() async throws {
        for process in processes() { kill(process.pid, SIGKILL) }
        if try await waitUntilStopped(timeout: 10) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    public func launch() async throws {
        guard var command = launchCommand() else { throw ClaudeDesktopError.appNotFound }
        let dataDirectory = ClaudeDesktop.dataDirectory.standardizedFileURL.path
        if dataDirectory != ClaudeDesktop.defaultDataDirectory.standardizedFileURL.path {
            command.append("--user-data-dir=" + dataDirectory)
        }
        // setsid -f: Claude chạy trong session riêng, không bị tắt theo terminal / tray đã mở nó.
        // Dùng posix_spawn + waitpid: Process.waitUntilExit() của Foundation trên Linux không bao giờ
        // trả về khi gọi từ main actor (process con thành zombie, CLI treo).
        guard let setsid = Self.findExecutable("setsid") else {
            _ = try Self.spawn([command[0]] + command.dropFirst(), wait: false)
            return
        }
        let status = try Self.spawn([setsid, "-f"] + command, wait: true)
        guard status == 0 else { throw ClaudeDesktopError.appNotFound }
    }

    // Chạy lệnh với stdin/stdout/stderr = /dev/null; wait = true thì chờ và trả về exit code.
    static func spawn(_ argv: [String], wait: Bool) throws -> Int32 {
        var actions = posix_spawn_file_actions_t()
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)

        // Process con không được kế thừa signal mask của thread đang gọi (thread của Swift
        // concurrency chặn gần hết tín hiệu): nếu không, Claude mở ra sẽ bỏ qua SIGTERM khi thoát.
        var attributes = posix_spawnattr_t()
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var emptyMask = sigset_t()
        sigemptyset(&emptyMask)
        var allSignals = sigset_t()
        sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attributes, &emptyMask)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        var cArguments: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        defer { cArguments.forEach { free($0) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, argv[0], &actions, &attributes, &cArguments, environ)
        guard result == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(result))
        }
        guard wait else { return 0 }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        // WIFEXITED / WEXITSTATUS là macro C, tính tay.
        return (status & 0x7f) == 0 ? (status >> 8) & 0xff : -1
    }

    private func waitUntilStopped(timeout: TimeInterval) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if processes().isEmpty {
                // Cho các helper process kịp nhả file (SQLite, leveldb) sau khi app chính thoát.
                try await Task.sleep(nanoseconds: 1_500_000_000)
                return true
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    // MARK: - Tìm process

    func processes() -> [ClaudeProcess] {
        let me = getuid()
        let selfPID = getpid()
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? []
        return entries.compactMap { entry -> ClaudeProcess? in
            guard let pid = pid_t(entry), pid != selfPID else { return nil }
            var info = stat()
            guard stat("/proc/\(entry)", &info) == 0, info.st_uid == me,
                  let raw = FileManager.default.contents(atPath: "/proc/\(entry)/cmdline"), !raw.isEmpty
            else { return nil }
            let arguments = raw.split(separator: 0, omittingEmptySubsequences: false)
                .map { String(decoding: $0, as: UTF8.self) }
                .filter { !$0.isEmpty }
            let exe = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(entry)/exe")) ?? ""
            guard Self.isClaudeDesktop(arguments: arguments, executable: exe),
                  Self.usesDataDirectory(arguments: arguments)
            else { return nil }
            return ClaudeProcess(pid: pid, arguments: arguments)
        }
    }

    static func isClaudeDesktop(arguments: [String], executable: String) -> Bool {
        if let pattern = ProcessInfo.processInfo.environment["CLAUDEHOP_CLAUDE_PROCESS"], !pattern.isEmpty {
            return ([executable] + arguments.prefix(2)).contains { $0.contains(pattern) }
        }
        // argv[0], argv[1] (electron <app.asar>), exe: đủ để nhận ra mà không khớp nhầm tham số khác
        // (vd một lệnh grep có chữ claude-desktop ở cuối).
        let candidates = ([executable] + arguments.prefix(2)).map { $0.lowercased() }
        return candidates.contains { candidate in processMarkers.contains { candidate.contains($0) } }
    }

    static func usesDataDirectory(arguments: [String]) -> Bool {
        let expected = ClaudeDesktop.dataDirectory.standardizedFileURL.path
        for argument in arguments where argument.hasPrefix("--user-data-dir") {
            var value = argument.dropFirst("--user-data-dir".count)
            if value.hasPrefix("=") { value = value.dropFirst() }
            let path = (String(value) as NSString).expandingTildeInPath
            return URL(fileURLWithPath: path).standardizedFileURL.path == expected
        }
        return expected == ClaudeDesktop.defaultDataDirectory.standardizedFileURL.path
    }

    // MARK: - Lệnh mở Claude

    func launchCommand() -> [String]? {
        if let override = ProcessInfo.processInfo.environment[Self.commandEnvironmentKey], !override.isEmpty {
            let words = override.split(separator: " ").map { (String($0) as NSString).expandingTildeInPath }
            return words.isEmpty ? nil : words
        }
        for name in Self.launcherNames {
            if let path = Self.findExecutable(name) { return [path] }
        }
        return Self.desktopEntryCommand()
    }

    static func findExecutable(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let directories = path.split(separator: ":").map(String.init) + [home + "/.local/bin", home + "/Applications"]
        for directory in directories {
            let candidate = directory + "/" + name
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    // Lấy dòng Exec= của file .desktop của Claude (bản cài qua .deb/.rpm/AppImageLauncher).
    static func desktopEntryCommand() -> [String]? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dataHome = ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? home + "/.local/share"
        let directories = [dataHome + "/applications", "/usr/local/share/applications", "/usr/share/applications"]
        for directory in directories {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).sorted()
            for name in names where name.hasSuffix(".desktop") && name.lowercased().contains("claude") && !name.lowercased().contains("claudehop") {
                guard let text = try? String(contentsOfFile: directory + "/" + name, encoding: .utf8),
                      let line = text.split(separator: "\n").first(where: { $0.hasPrefix("Exec=") })
                else { continue }
                // Bỏ các mã %u %U %f... của đặc tả desktop entry.
                let words = line.dropFirst("Exec=".count).split(separator: " ").map(String.init)
                    .filter { !$0.hasPrefix("%") }
                    .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                if let first = words.first, first.hasPrefix("/") || findExecutable(first) != nil {
                    return [first.hasPrefix("/") ? first : findExecutable(first)!] + words.dropFirst()
                }
            }
        }
        return nil
    }
}
#endif
