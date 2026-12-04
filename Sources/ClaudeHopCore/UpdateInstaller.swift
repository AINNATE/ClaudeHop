import Foundation

// Cài gói release cho bản Linux và Windows (bản macOS thay cả ClaudeHop.app, xem SelfUpdater trong app).
// Thư mục cài là thư mục chứa binary đang chạy: Linux ~/.local/lib/claudehop, Windows
// %LOCALAPPDATA%\Programs\ClaudeHop. Các bước:
//   1. tải <gói>.sig và gói, kiểm tra chữ ký Ed25519 bằng khoá nhúng trong bản build;
//   2. giải nén (tar) vào <thư mục cài>.new cạnh thư mục cài (cùng ổ đĩa để đổi tên được);
//   3. kiểm tra gói: version.txt đúng bản đã hỏi và mới hơn bản đang chạy, đủ các file chính;
//   4. đổi thư mục: Linux làm ngay (đổi tên được khi binary đang chạy); Windows không đổi tên được thư
//      mục có exe đang chạy, nên một script PowerShell chờ tray/CLI thoát rồi mới đổi (WindowsUpdater).
public struct UpdateInstaller {
    public let installDirectory: URL
    public let platform: SoftwareUpdate.Platform
    public let publicKey: Data
    public let runningVersion: String

    public init(installDirectory: URL, platform: SoftwareUpdate.Platform, publicKey: Data, runningVersion: String) {
        self.installDirectory = installDirectory.standardizedFileURL
        self.platform = platform
        self.publicKey = publicKey
        self.runningVersion = runningVersion
    }

    // Bản build đang chạy, cài vào thư mục của chính nó. nil khi bản build không có khoá công khai
    // hoặc không có gói cho máy này.
    public static func forRunningBuild() -> UpdateInstaller? {
        guard let platform = SoftwareUpdate.Platform.current, platform != .macOS,
              let key = SoftwareUpdate.publicKey(fromBase64: BuildInfo.updatePublicKey),
              let directory = runningInstallDirectory()
        else { return nil }
        return UpdateInstaller(installDirectory: directory, platform: platform, publicKey: key, runningVersion: BuildInfo.version)
    }

    // Thư mục chứa binary đang chạy, đã giải symlink (~/.local/bin/claudehop → ~/.local/lib/claudehop).
    public static func runningInstallDirectory() -> URL? {
        guard let executable = Bundle.main.executableURL else { return nil }
        return executable.resolvingSymlinksInPath().deletingLastPathComponent()
    }

    public static func requiredFiles(for platform: SoftwareUpdate.Platform) -> [String] {
        switch platform {
        case .linux: return ["claudehop", "claudehop-tray"]
        case .windows: return ["claudehop.exe", "ClaudeHopTray.exe"]
        case .macOS: return ["ClaudeHop.app"]
        }
    }

    public static let versionFileName = "version.txt"

    var parent: URL { installDirectory.deletingLastPathComponent() }
    var stagedDirectory: URL { parent.appendingPathComponent(installDirectory.lastPathComponent + ".new", isDirectory: true) }
    var previousDirectory: URL { parent.appendingPathComponent(installDirectory.lastPathComponent + ".previous", isDirectory: true) }

    // Chỉ thay được bản cài từ gói release: không phải bản build trong .build/ của mã nguồn, có đủ
    // file chính, và ghi được vào thư mục cha (để đổi tên thư mục cài).
    public func checkInstallable() throws {
        let fm = FileManager.default
        let components = installDirectory.pathComponents
        guard !components.contains(".build"),
              Self.requiredFiles(for: platform).allSatisfy({ fm.fileExists(atPath: installDirectory.appendingPathComponent($0).path) })
        else { throw SoftwareUpdate.Failure.notInstalled(installDirectory.path) }
        guard fm.isWritableFile(atPath: parent.path), fm.isWritableFile(atPath: installDirectory.path) else {
            throw SoftwareUpdate.Failure.notWritable(installDirectory.path)
        }
    }

    // Tải, xác thực, giải nén và kiểm tra gói; trả về thư mục đã sẵn sàng để đổi vào chỗ thư mục cài.
    public func prepare(_ release: SoftwareUpdate.Release) async throws -> URL {
        try checkInstallable()
        guard let packageURL = release.packageURL, let signatureURL = release.signatureURL else {
            throw SoftwareUpdate.Failure.missingPackage
        }
        let agent = "ClaudeHop/\(runningVersion)"
        let signatureFile = try await SoftwareUpdate.download(signatureURL, cap: SoftwareUpdate.signatureByteCap, userAgent: agent)
        let package = try await SoftwareUpdate.download(packageURL, cap: SoftwareUpdate.packageByteCap, userAgent: agent)
        return try stage(package: package, signatureFile: signatureFile, version: release.version)
    }

    public func stage(package: Data, signatureFile: Data, version: String) throws -> URL {
        guard let signature = SoftwareUpdate.signature(fromFile: signatureFile),
              SoftwareUpdate.verifySignature(signature, of: package, publicKey: publicKey)
        else { throw SoftwareUpdate.Failure.badSignature }

        let fm = FileManager.default
        let unpack = parent.appendingPathComponent(installDirectory.lastPathComponent + ".unpack", isDirectory: true)
        for leftover in [unpack, stagedDirectory] where fm.fileExists(atPath: leftover.path) {
            try fm.removeItem(at: leftover)
        }
        try fm.createDirectory(at: unpack, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: unpack) }

        let archive = unpack.appendingPathComponent(platform.packageName(version: version))
        try package.write(to: archive)
        let contents = unpack.appendingPathComponent("contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try Self.extract(archive, into: contents)

        // Gói có thể bọc mọi thứ trong một thư mục (ClaudeHop-<v>-linux-x86_64/…).
        var root = contents
        let entries = try fm.contentsOfDirectory(atPath: contents.path)
        if !fm.fileExists(atPath: contents.appendingPathComponent(Self.versionFileName).path), entries.count == 1 {
            root = contents.appendingPathComponent(entries[0], isDirectory: true)
        }
        if let reason = refusal(forPackageAt: root, requested: version) {
            throw SoftwareUpdate.Failure.refused(reason)
        }
        try fm.moveItem(at: root, to: stagedDirectory)
        return stagedDirectory
    }

    // nil = được cài; ngược lại là lý do từ chối. Gói phải đúng bản đã hỏi, mới hơn bản đang chạy (không
    // hạ cấp, không cài lại cùng bản) và có đủ file chính.
    func refusal(forPackageAt root: URL, requested: String) -> String? {
        let fm = FileManager.default
        let versionURL = root.appendingPathComponent(Self.versionFileName)
        let downloaded = (try? String(contentsOf: versionURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let downloaded, SoftwareUpdate.isValidVersion(downloaded) else { return "the package has no valid version" }
        guard downloaded == requested else { return "the package is \(downloaded), expected \(requested)" }
        guard SoftwareUpdate.isNewer(downloaded, than: runningVersion) else {
            return "\(downloaded) is not newer than the running \(runningVersion)"
        }
        for file in Self.requiredFiles(for: platform) where !fm.fileExists(atPath: root.appendingPathComponent(file).path) {
            return "the package has no \(file)"
        }
        return nil
    }

    // Đổi thư mục cài sang bản mới (Linux; trên Windows WindowsUpdater làm việc này sau khi exe thoát).
    // Lỗi giữa chừng thì trả bản cũ về chỗ cũ.
    public func swap(staged: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: previousDirectory.path) { try fm.removeItem(at: previousDirectory) }
        try fm.moveItem(at: installDirectory, to: previousDirectory)
        do {
            try fm.moveItem(at: staged, to: installDirectory)
        } catch {
            try? fm.moveItem(at: previousDirectory, to: installDirectory)
            throw error
        }
        try? fm.removeItem(at: previousDirectory)
    }

    // tar của hệ thống: GNU tar (Linux, .tar.gz), bsdtar (macOS; Windows 10+ có sẵn tar.exe đọc được .zip).
    static func extract(_ archive: URL, into directory: URL) throws {
        let tar: String
        #if os(Windows)
        tar = (ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows") + "\\System32\\tar.exe"
        #else
        tar = FileManager.default.isExecutableFile(atPath: "/usr/bin/tar") ? "/usr/bin/tar" : "/bin/tar"
        #endif
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tar)
        #if os(Windows)
        // Foundation có thể trả "/C:/…"; tar.exe cần đường dẫn kiểu Windows.
        process.arguments = ["-xf", WindowsClaudeLayout.nativePath(archive.path), "-C", WindowsClaudeLayout.nativePath(directory.path)]
        #else
        process.arguments = ["-xf", archive.path, "-C", directory.path]
        #endif
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw SoftwareUpdate.Failure.tool(tar, process.terminationStatus) }
    }
}

// Lịch tự kiểm tra cập nhật của tray (Windows, Linux) và `claudehop update --check --if-due`, lưu trong
// thư mục dữ liệu của ClaudeHop (update-state.json) để CLI và tray dùng chung.
public struct UpdateState: Codable, Equatable {
    public var autoCheck = true
    public var lastSuccessAt: TimeInterval = 0
    public var lastAttemptAt: TimeInterval = 0
    public var lastNotifiedVersion: String?

    public init() {}

    public static func url(in directory: URL = PlatformPaths.claudeHopData) -> URL {
        directory.appendingPathComponent("update-state.json")
    }

    public static func load(from url: URL = UpdateState.url()) -> UpdateState {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(UpdateState.self, from: data)
        else { return UpdateState() }
        return state
    }

    public func save(to url: URL = UpdateState.url()) {
        // Cùng thư mục với đăng nhập đã lưu (ProfileStore): nếu file này được ghi trước thì thư mục
        // vẫn phải chỉ chủ đọc được.
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: url, options: .atomic) }
    }

    public func isDue(now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        autoCheck && SoftwareUpdate.shouldAutoCheck(now: now, lastSuccessAt: lastSuccessAt, lastAttemptAt: lastAttemptAt)
    }

    // Ghi nhận một lần kiểm tra: chỉ lần tới được GitHub mới tính là thành công.
    public mutating func record(_ outcome: SoftwareUpdate.Outcome, now: TimeInterval = Date().timeIntervalSince1970) {
        lastAttemptAt = now
        if case .failed = outcome { return }
        lastSuccessAt = now
    }
}
