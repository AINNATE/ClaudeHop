import ClaudeHopCore
import Foundation
#if os(Windows)
import ClaudeHopWindows
#endif

// Bộ điều khiển Claude Desktop của nền tảng đang chạy, cho CLI.
@MainActor
public func makePlatformClaudeApp() -> ClaudeAppController {
    #if os(Linux)
    return LinuxClaudeApp()
    #elseif os(macOS)
    return MacCLIClaudeApp()
    #elseif os(Windows)
    return WindowsClaudeApp()
    #else
    return UnsupportedClaudeApp()
    #endif
}

// Nền tảng chưa có bộ điều khiển: không bao giờ tắt gì, không mở được Claude.
@MainActor
public final class UnsupportedClaudeApp: ClaudeAppController {
    public init() {}
    public var isInstalled: Bool { false }
    public var isRunning: Bool { false }
    public func quit(timeout: TimeInterval) async throws {}
    public func forceQuit() async throws {}
    public func launch() async throws { throw ClaudeDesktopError.appNotFound }
}

#if os(macOS)
// CLI trên macOS (chủ yếu để thử và viết script; app menu bar dùng NSWorkspace). Thoát/mở bằng
// osascript và open. Khi thư mục dữ liệu bị ghi đè (thư mục giả) thì không đụng tới Claude đang chạy.
@MainActor
public final class MacCLIClaudeApp: ClaudeAppController {
    public init() {}

    private var usesDefaultData: Bool {
        ClaudeDesktop.dataDirectory.standardizedFileURL.path == ClaudeDesktop.defaultDataDirectory.standardizedFileURL.path
    }

    public var isInstalled: Bool {
        run("/usr/bin/mdfind", ["kMDItemCFBundleIdentifier == '\(ClaudeDesktop.bundleIdentifier)'"]).output.contains(".app")
    }

    public var isRunning: Bool {
        guard usesDefaultData else { return false }
        let script = "application id \"\(ClaudeDesktop.bundleIdentifier)\" is running"
        return run("/usr/bin/osascript", ["-e", script]).output.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
    }

    public func quit(timeout: TimeInterval) async throws {
        guard isRunning else { return }
        _ = run("/usr/bin/osascript", ["-e", "quit app id \"\(ClaudeDesktop.bundleIdentifier)\""])
        if try await waitUntilStopped(timeout: timeout) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    public func forceQuit() async throws {
        guard usesDefaultData else { return }
        _ = run("/usr/bin/pkill", ["-9", "-x", "Claude"])
        if try await waitUntilStopped(timeout: 10) { return }
        throw ClaudeDesktopError.quitTimedOut
    }

    public func launch() async throws {
        var arguments = ["-b", ClaudeDesktop.bundleIdentifier]
        if !usesDefaultData { arguments += ["-n", "--args", "--user-data-dir=" + ClaudeDesktop.dataDirectory.path] }
        guard run("/usr/bin/open", arguments).status == 0 else { throw ClaudeDesktopError.appNotFound }
    }

    private func waitUntilStopped(timeout: TimeInterval) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isRunning {
                try await Task.sleep(nanoseconds: 1_500_000_000)
                return true
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    private func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
#endif
