import Foundation

// Phần thuần của việc nhận ra process Claude Desktop trên Linux (LinuxClaudeApp đọc /proc rồi hỏi ở
// đây), tách khỏi file chỉ build trên Linux để test được trên mọi nền tảng.
//
// Process bị nhận nhầm sẽ bị SIGTERM rồi (nếu người dùng đồng ý buộc tắt) SIGKILL, nên chỉ khớp chỗ
// thật sự cho biết chương trình đang chạy: đường dẫn exe, argv[0], và argv[1] chỉ khi argv[0] là
// Electron (electron <app.asar>) hoặc một shell chạy script launcher (bash /usr/bin/claude-desktop).
// Một trình soạn thảo / lệnh build mở file có chữ "claude-desktop" trong đường dẫn không bị tính.
public enum LinuxClaudeLayout {
    public static let processMarkers = ["claude-desktop", "claude.appimage", ".mount_claude"]
    // Tên script launcher (so cả tên file, không phân biệt hoa thường).
    public static let launcherScriptNames: Set<String> = ["claude-desktop", "claude.appimage", "claude-desktop.appimage"]
    static let shells: Set<String> = ["sh", "bash", "dash", "zsh"]

    // `pattern`: CLAUDEHOP_CLAUDE_PROCESS (test), khớp chuỗi con trong exe, argv[0], argv[1] như trước.
    public static func isClaudeDesktop(arguments: [String], executable: String, pattern: String? = nil) -> Bool {
        if let pattern, !pattern.isEmpty {
            return ([executable] + arguments.prefix(2)).contains { $0.contains(pattern) }
        }
        let program = [executable] + arguments.prefix(1)
        if program.contains(where: containsMarker) { return true }
        guard arguments.count >= 2 else { return false }
        let hosts = program.map { basename($0).lowercased() }.filter { !$0.isEmpty }
        let script = arguments[1]
        if hosts.contains(where: { $0.hasPrefix("electron") }) {
            return containsMarker(script)
        }
        if hosts.contains(where: shells.contains) {
            return launcherScriptNames.contains(basename(script).lowercased())
        }
        return false
    }

    // Chromium ghi đè dòng lệnh của process con (zygote, GPU, renderer, utility) thành MỘT chuỗi nối bằng
    // dấu cách trong /proc/<pid>/cmdline, vd "/usr/lib/claude-desktop/claude-desktop --type=gpu-process …".
    // Không tách lại thì "--type=" không được nhận ra, mọi process con bị coi là Claude chính và bị SIGTERM
    // cùng lúc: GPU process chết giữa lúc thoát, Claude cứ khởi động lại nó và treo, không bao giờ thoát.
    // Chỉ tách ở " --" để đường dẫn có dấu cách (vd "/home/me/My Apps/Claude.AppImage") vẫn nguyên.
    public static func splitRewrittenCommandLine(_ arguments: [String]) -> [String] {
        guard arguments.count == 1, arguments[0].contains(" --") else { return arguments }
        let parts = arguments[0].components(separatedBy: " --")
        return [parts[0]] + parts.dropFirst().map { "--" + $0.trimmingCharacters(in: .whitespaces) }
    }

    // Process chính (browser process) của Electron: process con nào cũng có --type=.
    public static func isMainProcess(arguments: [String]) -> Bool {
        !arguments.contains { $0.hasPrefix("--type=") }
    }

    // Giá trị --user-data-dir=<dir> hoặc "--user-data-dir <dir>", nếu có.
    public static func userDataDirectory(arguments: [String]) -> String? {
        let key = "--user-data-dir"
        for (index, argument) in arguments.enumerated() {
            if argument.hasPrefix(key + "=") { return String(argument.dropFirst(key.count + 1)) }
            if argument == key { return index + 1 < arguments.count ? arguments[index + 1] : "" }
        }
        return nil
    }

    // Process dùng đúng thư mục dữ liệu ClaudeHop đang quản lý: không có --user-data-dir nghĩa là thư
    // mục mặc định.
    public static func usesDataDirectory(arguments: [String], dataDirectory: String, defaultDataDirectory: String) -> Bool {
        guard let used = userDataDirectory(arguments: arguments) else {
            return standardized(defaultDataDirectory) == standardized(dataDirectory)
        }
        guard !used.isEmpty else { return false }
        return standardized((used as NSString).expandingTildeInPath) == standardized(dataDirectory)
    }

    private static func containsMarker(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return processMarkers.contains { lowered.contains($0) }
    }

    private static func basename(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? ""
    }

    private static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    }
}
