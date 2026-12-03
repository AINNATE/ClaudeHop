#if os(Windows)
import ClaudeHopCore
@testable import ClaudeHopWindows
import Foundation
import WinSDK
import XCTest

// Bộ điều khiển Claude Desktop trên Windows. Phần Win32 cơ bản (liệt kê process, đọc đường dẫn exe,
// đọc dòng lệnh) luôn chạy; phần mở / thoát Claude thật chỉ chạy khi đặt
// CLAUDEHOP_WINDOWS_INTEGRATION=1 và CLAUDEHOP_CLAUDE_DATA_DIR trỏ thư mục giả (scripts/windows/test.ps1),
// để Claude thật (thư mục dữ liệu mặc định) không bao giờ bị tắt hay mở.
@MainActor
final class WindowsClaudeAppTests: XCTestCase {
    func testProcessListContainsCurrentProcess() {
        let pid = GetCurrentProcessId()
        let entry = WindowsClaudeApp.processList().first { $0.0 == pid }
        XCTAssertNotNil(entry)
        XCTAssertTrue(entry?.1.lowercased().hasSuffix(".exe") ?? false)
    }

    func testImagePathAndCommandLineOfCurrentProcess() throws {
        let pid = GetCurrentProcessId()
        let image = try XCTUnwrap(WindowsClaudeApp.imagePath(of: pid))
        XCTAssertTrue(image.lowercased().hasSuffix(".exe"), image)
        let line = try XCTUnwrap(WindowsClaudeApp.commandLine(of: pid))
        let arguments = WindowsClaudeLayout.splitCommandLine(line)
        XCTAssertFalse(arguments.isEmpty)
        // argv[0] của chính test runner phải trỏ cùng exe (có thể là đường dẫn tương đối).
        XCTAssertTrue(arguments[0].lowercased().hasSuffix(".exe") || arguments[0].lowercased().contains("xctest"), line)
    }

    func testNativePathOfDataDirectory() {
        let path = nativePath(ClaudeDesktop.dataDirectory)
        XCTAssertFalse(path.contains("/"), path)
        // "C:\\…" (ổ đĩa) hoặc "\\\\server\\…", không phải "\\C:\\…".
        XCTAssertTrue(Array(path).dropFirst().first == ":" || path.hasPrefix("\\\\"), path)
    }

    // Không tìm thấy Claude nào dùng thư mục giả lúc bắt đầu (Claude thật, nếu đang chạy, bị bỏ qua).
    func testFakeDataDirectoryIgnoresRealClaude() throws {
        try requireFakeDataDirectory()
        XCTAssertFalse(WindowsClaudeApp().isRunning)
    }

    // Mở Claude Desktop trên thư mục giả, thấy nó chạy, thoát (nhẹ nhàng, không được thì buộc thoát).
    func testLaunchAndQuitAgainstFakeDataDirectory() async throws {
        try requireFakeDataDirectory()
        guard ProcessInfo.processInfo.environment["CLAUDEHOP_WINDOWS_INTEGRATION"] == "1" else {
            throw XCTSkip("set CLAUDEHOP_WINDOWS_INTEGRATION=1 to launch Claude Desktop")
        }
        let app = WindowsClaudeApp()
        try XCTSkipUnless(app.isInstalled, "Claude Desktop is not installed")
        print("installation: \(String(describing: app.installation))")
        XCTAssertFalse(app.isRunning)

        try await app.launch()
        let deadline = Date().addingTimeInterval(60)
        while !app.isRunning, Date() < deadline {
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTAssertTrue(app.isRunning, "Claude did not start with the fake data directory")
        let processes = app.processes()
        print("running: \(processes.map { "\($0.pid) main=\($0.isMain) \($0.imagePath)" })")
        XCTAssertTrue(processes.contains(where: \.isMain))
        // Đợi cửa sổ chính hiện ra rồi mới thử thoát nhẹ nhàng.
        try await Task.sleep(nanoseconds: 8_000_000_000)

        // Claude Desktop chỉ ẩn xuống khay khi nhận WM_CLOSE; quit() phải đóng hẳn được nó (end session).
        let start = Date()
        do {
            try await app.quit(timeout: 20)
            print("quit: Claude exited gracefully after \(Int(Date().timeIntervalSince(start)))s")
        } catch ClaudeDesktopError.quitTimedOut {
            XCTFail("Claude kept running after a graceful quit")
            try await app.forceQuit()
        }
        XCTAssertFalse(app.isRunning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: ClaudeDesktop.dataDirectory.path),
                      "Claude should have created the fake data directory")
    }

    private func requireFakeDataDirectory() throws {
        let override = ProcessInfo.processInfo.environment[ClaudeDesktop.dataDirectoryEnvironmentKey] ?? ""
        try XCTSkipIf(override.isEmpty, "CLAUDEHOP_CLAUDE_DATA_DIR must point to a fake directory")
        XCTAssertFalse(WindowsClaudeLayout.samePath(ClaudeDesktop.dataDirectory.path, ClaudeDesktop.defaultDataDirectory.path))
    }
}
#endif
