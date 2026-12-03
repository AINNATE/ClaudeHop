import AppKit
import ClaudeHopCore
@preconcurrency import UserNotifications

// Kiểm tra và cài bản cập nhật, theo cách của VietTelex (github.com/ptrinh/VietTelex,
// App/Sources/Updater.swift): hỏi GitHub releases/latest, có bản mới thì báo (thông báo hệ thống
// + mục trên menu), chỉ tải và cài khi người dùng bấm "Cập nhật ngay".
//
// Khác VietTelex ở cách xác thực: ClaudeHop ký ad-hoc, không có Developer ID, nên mỗi bản release
// (GitHub Actions build, .github/workflows/release.yml) kèm chữ ký Ed25519 của gói
// (ClaudeHop-<version>-macos.zip.sig). Khoá bí mật là secret của repo, khoá công khai nhúng vào
// Info.plist (CHUpdatePublicKey) và BuildInfo. Bản tải về không khớp chữ ký thì không bao giờ được cài.
// Phần thuần (đọc release, so version, kiểm tra chữ ký) nằm trong ClaudeHopCore.SoftwareUpdate.
enum UpdateCheck {
    typealias Outcome = SoftwareUpdate.Outcome
    typealias Release = SoftwareUpdate.Release

    // MARK: Cấu hình (Info.plist)

    static var repository: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CHUpdateRepository") as? String,
              SoftwareUpdate.isValidRepository(value) else { return nil }
        return value
    }

    // Khoá công khai (32 byte) từ Info.plist do build-app.sh nhúng, không có thì lấy từ BuildInfo.
    static var publicKey: Data? {
        let text = Bundle.main.object(forInfoDictionaryKey: "CHUpdatePublicKey") as? String ?? BuildInfo.updatePublicKey
        return SoftwareUpdate.publicKey(fromBase64: text)
    }

    static func currentVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // MARK: Hỏi GitHub

    static func check(repository: String? = repository) async -> Outcome {
        guard let repository else { return .failed(L("Updates are not configured for this build.")) }
        return await SoftwareUpdate.check(repository: repository, currentVersion: currentVersion(), platform: .macOS)
    }

    static func parseRelease(_ data: Data, repository: String) -> Release? {
        SoftwareUpdate.parseRelease(data, repository: repository, platform: .macOS)
    }

    // nil = được cài; ngược lại là lý do từ chối. Bản tải về phải đúng app, đúng version đã hỏi
    // và mới hơn bản đang chạy (không hạ cấp, không cài lại cùng bản).
    static let bundleIdentifier = "io.github.xuanlinh91.claudehop"

    static func installRefusal(bundleIdentifier: String?, downloaded: String?, requested: String, running: String,
                               expectedBundleIdentifier: String = UpdateCheck.bundleIdentifier) -> String? {
        guard bundleIdentifier == expectedBundleIdentifier else {
            return "downloaded app has bundle identifier \(bundleIdentifier ?? "nil")"
        }
        guard let downloaded, SoftwareUpdate.isValidVersion(downloaded) else { return "downloaded app has no valid version" }
        guard downloaded == requested else { return "downloaded app is \(downloaded), expected \(requested)" }
        guard SoftwareUpdate.isNewer(downloaded, than: running) else { return "\(downloaded) is not newer than the running \(running)" }
        return nil
    }
}

// Trạng thái cập nhật lưu trong UserDefaults (tuỳ chọn của riêng máy này).
enum UpdatePreferences {
    private static var defaults: UserDefaults { .standard }

    static var autoCheck: Bool {
        get { defaults.object(forKey: "autoUpdateCheck") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoUpdateCheck") }
    }
    static var lastSuccessAt: TimeInterval {
        get { defaults.double(forKey: "lastUpdateCheckAt") }
        set { defaults.set(newValue, forKey: "lastUpdateCheckAt") }
    }
    static var lastAttemptAt: TimeInterval {
        get { defaults.double(forKey: "lastUpdateAttemptAt") }
        set { defaults.set(newValue, forKey: "lastUpdateAttemptAt") }
    }
    static var lastNotifiedVersion: String? {
        get { defaults.string(forKey: "lastNotifiedUpdateVersion") }
        set { defaults.set(newValue, forKey: "lastNotifiedUpdateVersion") }
    }
    // Bản mới đang chờ người dùng cài; hiện thành một mục trên menu chính.
    static var pendingVersion: String? {
        get {
            guard let value = defaults.string(forKey: "pendingUpdateVersion"), SoftwareUpdate.isValidVersion(value),
                  SoftwareUpdate.isNewer(value, than: UpdateCheck.currentVersion()) else { return nil }
            return value
        }
        set { defaults.set(newValue, forKey: "pendingUpdateVersion") }
    }
}

// Thông báo "có bản mới" bằng notification hệ thống: không chiếm focus, xếp hàng khi bật
// Không làm phiền. Bị từ chối quyền thì mục trên menu vẫn báo.
@MainActor
enum UpdateNotifier {
    private static var delegate: Delegate?

    static func post(version: String, onClick: @escaping @MainActor () -> Void) {
        let center = UNUserNotificationCenter.current()
        let handler = Delegate(onClick: onClick)
        delegate = handler
        center.delegate = handler
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = String(format: L("ClaudeHop %@ is available"), version)
            content.body = L("Click to see what's new and update.")
            center.add(UNNotificationRequest(identifier: "claudehop.update.\(version)", content: content, trigger: nil))
        }
    }

    private final class Delegate: NSObject, UNUserNotificationCenterDelegate {
        let onClick: @MainActor () -> Void
        init(onClick: @escaping @MainActor () -> Void) { self.onClick = onClick }

        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                    withCompletionHandler completionHandler: @escaping () -> Void) {
            let onClick = self.onClick
            DispatchQueue.main.async { MainActor.assumeIsolated { onClick() } }
            completionHandler()
        }
    }
}

enum SelfUpdaterError: LocalizedError {
    case notConfigured
    case missingAsset
    case badSignature
    case refused(String)
    case notWritable(String)
    case tool(String, Int32)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return L("This build has no update signing key, so updates must be installed by hand.")
        case .missingAsset: return L("The release has no ClaudeHop zip with a signature.")
        case .badSignature: return L("The downloaded update is not signed with ClaudeHop's key. It was not installed.")
        case .refused(let reason): return reason
        case .notWritable(let path): return String(format: L("ClaudeHop can't replace itself at %@. Move it to the Applications folder and try again."), path)
        case .tool(let path, let status): return "\(path) exit \(status)"
        }
    }
}

// Tải, xác thực và thay bundle đang chạy, rồi mở lại app mới.
enum SelfUpdater {
    static func install(_ release: UpdateCheck.Release) async throws {
        guard let key = UpdateCheck.publicKey else { throw SelfUpdaterError.notConfigured }
        guard let zipURL = release.packageURL, let signatureURL = release.signatureURL else { throw SelfUpdaterError.missingAsset }

        let current = Bundle.main.bundleURL
        let parent = current.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw SelfUpdaterError.notWritable(current.path)
        }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("claudehop-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let agent = "ClaudeHop/\(UpdateCheck.currentVersion())"
        let signatureFile = try await SoftwareUpdate.download(signatureURL, cap: SoftwareUpdate.signatureByteCap, userAgent: agent)
        guard let signature = SoftwareUpdate.signature(fromFile: signatureFile) else { throw SelfUpdaterError.badSignature }
        let zipData = try await SoftwareUpdate.download(zipURL, cap: SoftwareUpdate.packageByteCap, userAgent: agent)
        guard SoftwareUpdate.verifySignature(signature, of: zipData, publicKey: key) else { throw SelfUpdaterError.badSignature }

        let zip = work.appendingPathComponent("update.zip")
        try zipData.write(to: zip)
        try run("/usr/bin/ditto", ["-xk", zip.path, work.path])
        let newApp = work.appendingPathComponent("ClaudeHop.app", isDirectory: true)
        let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
        if let reason = UpdateCheck.installRefusal(
            bundleIdentifier: info?["CFBundleIdentifier"] as? String,
            downloaded: info?["CFBundleShortVersionString"] as? String,
            requested: release.version,
            running: UpdateCheck.currentVersion()
        ) {
            throw SelfUpdaterError.refused(reason)
        }
        // Chữ ký ad-hoc không chứng minh ai làm ra app (đã có Ed25519 lo), nhưng vẫn bảo đảm
        // bundle nguyên vẹn sau khi giải nén.
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        // Thay nguyên bundle một lần (không ditto đè lên bundle cũ, tránh sót file làm hỏng chữ ký).
        _ = try FileManager.default.replaceItemAt(current, withItemAt: newApp, backupItemName: "ClaudeHop.app.previous")
        try? FileManager.default.removeItem(at: parent.appendingPathComponent("ClaudeHop.app.previous"))
    }

    // Mở lại app sau khi process này thoát hẳn (một instance tại một thời điểm).
    @MainActor
    static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
                             "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
        try? process.run()
        NSApp.terminate(nil)
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw SelfUpdaterError.tool(path, process.terminationStatus) }
    }
}
