import AppKit
import CryptoKit
@preconcurrency import UserNotifications

// Kiểm tra và cài bản cập nhật, theo cách của VietTelex (github.com/ptrinh/VietTelex,
// App/Sources/Updater.swift): hỏi GitHub releases/latest, có bản mới thì báo (thông báo hệ thống
// + mục trên menu), chỉ tải và cài khi người dùng bấm "Cập nhật ngay".
//
// Khác VietTelex ở cách xác thực: ClaudeHop ký ad-hoc, không có Developer ID, nên mỗi bản
// release kèm chữ ký Ed25519 của file zip (ClaudeHop-<version>.zip.sig). Khoá bí mật nằm trong
// Keychain của người phát hành (scripts/release.sh), khoá công khai nhúng vào Info.plist
// (CHUpdatePublicKey). Bản tải về không khớp chữ ký thì không bao giờ được cài.
enum UpdateCheck {
    enum Outcome: Equatable {
        case upToDate(String)
        case update(Release)
        case failed(String)
    }

    struct Release: Equatable {
        let version: String
        let notes: String?
        let pageURL: URL
        let zipURL: URL?
        let signatureURL: URL?
    }

    // MARK: Cấu hình (Info.plist)

    static var repository: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CHUpdateRepository") as? String,
              isValidRepository(value) else { return nil }
        return value
    }

    static var publicKey: Curve25519.Signing.PublicKey? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "CHUpdatePublicKey") as? String else { return nil }
        return publicKey(fromBase64: text)
    }

    static func publicKey(fromBase64 text: String) -> Curve25519.Signing.PublicKey? {
        guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: data)
    }

    static func currentVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // MARK: Lịch tự kiểm tra

    // Ứng dụng thanh menu chạy suốt, nên kiểm tra mỗi ngày một lần; lỗi mạng thì thử lại sau 6 giờ.
    // Chỉ lần kiểm tra tới được GitHub mới tính là "đã kiểm tra" (bài học issue #120 của VietTelex).
    static let autoCheckInterval: TimeInterval = 24 * 3600
    static let autoCheckRetryInterval: TimeInterval = 6 * 3600

    static func shouldAutoCheck(now: TimeInterval, lastSuccessAt: TimeInterval, lastAttemptAt: TimeInterval) -> Bool {
        func due(_ last: TimeInterval, _ every: TimeInterval) -> Bool { last > now || now - last >= every }
        return due(lastSuccessAt, autoCheckInterval) && due(lastAttemptAt, autoCheckRetryInterval)
    }

    // MARK: Hỏi GitHub

    static func check(repository: String? = repository) async -> Outcome {
        guard let repository,
              let api = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")
        else { return .failed(L("Updates are not configured for this build.")) }
        var request = URLRequest(url: api, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ClaudeHop/\(currentVersion())", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard code == 200 else { return .failed("HTTP \(code)") }
            guard data.count <= responseByteCap,
                  let release = parseRelease(data, repository: repository)
            else { return .failed(L("Unexpected response from GitHub.")) }
            return isNewer(release.version, than: currentVersion()) ? .update(release) : .upToDate(currentVersion())
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static let responseByteCap = 1 << 20

    // Đọc JSON của GitHub release: tag "v1.2.3", asset ClaudeHop-1.2.3.zip và .zip.sig.
    static func parseRelease(_ data: Data, repository: String) -> Release? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isValidVersion(version) else { return nil }
        var assets: [String: URL] = [:]
        for asset in object["assets"] as? [[String: Any]] ?? [] {
            guard let name = asset["name"] as? String,
                  let link = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
                  link.scheme == "https"
            else { continue }
            assets[name] = link
        }
        let zipName = "ClaudeHop-\(version).zip"
        let page = (object["html_url"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
            ?? URL(string: "https://github.com/\(repository)/releases/tag/v\(version)")!
        return Release(
            version: version,
            notes: sanitizeNotes(object["body"] as? String),
            pageURL: page,
            zipURL: assets[zipName],
            signatureURL: assets[zipName + ".sig"]
        )
    }

    // MARK: Kiểm tra dữ liệu từ xa

    // Chuỗi version từ xa sẽ được ghép vào URL và tên file: chỉ chấp nhận 1–4 nhóm chữ số.
    static func isValidVersion(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 32 else { return false }
        let groups = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(groups.count) else { return false }
        return groups.allSatisfy { group in
            !group.isEmpty && group.utf8.count <= 6 && group.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
        }
    }

    static func isValidRepository(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return parts.count == 2 && parts.allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && part.unicodeScalars.allSatisfy(allowed.contains)
        }
    }

    static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
        let a = parts(lhs), b = parts(rhs)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    static let notesCharacterCap = 1200

    // Bỏ dòng trailer của git (Co-Authored-By:...), gộp dòng trống, cắt độ dài cho vừa hộp thoại.
    static func sanitizeNotes(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var kept: [String] = []
        for line in raw.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let colon = trimmed.firstIndex(of: ":") {
                let token = trimmed[..<colon]
                if !token.isEmpty, token.allSatisfy({ $0.isLetter || $0 == "-" }), token.lowercased().hasSuffix("-by") { continue }
            }
            if trimmed.isEmpty, kept.last?.isEmpty ?? true { continue }
            kept.append(trimmed.isEmpty ? "" : String(line))
        }
        while kept.last?.isEmpty ?? false { kept.removeLast() }
        guard !kept.isEmpty else { return nil }
        let joined = kept.joined(separator: "\n")
        return joined.count > notesCharacterCap ? String(joined.prefix(notesCharacterCap)) + "…" : joined
    }

    static func verifySignature(_ signature: Data, of data: Data, with key: Curve25519.Signing.PublicKey) -> Bool {
        key.isValidSignature(signature, for: data)
    }

    // nil = được cài; ngược lại là lý do từ chối. Bản tải về phải đúng app, đúng version đã hỏi
    // và mới hơn bản đang chạy (không hạ cấp, không cài lại cùng bản).
    static let bundleIdentifier = "io.github.xuanlinh91.claudehop"

    static func installRefusal(bundleIdentifier: String?, downloaded: String?, requested: String, running: String,
                               expectedBundleIdentifier: String = UpdateCheck.bundleIdentifier) -> String? {
        guard bundleIdentifier == expectedBundleIdentifier else {
            return "downloaded app has bundle identifier \(bundleIdentifier ?? "nil")"
        }
        guard let downloaded, isValidVersion(downloaded) else { return "downloaded app has no valid version" }
        guard downloaded == requested else { return "downloaded app is \(downloaded), expected \(requested)" }
        guard isNewer(downloaded, than: running) else { return "\(downloaded) is not newer than the running \(running)" }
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
            guard let value = defaults.string(forKey: "pendingUpdateVersion"), UpdateCheck.isValidVersion(value),
                  UpdateCheck.isNewer(value, than: UpdateCheck.currentVersion()) else { return nil }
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
    static let zipByteCap = 100 << 20

    static func install(_ release: UpdateCheck.Release) async throws {
        guard let key = UpdateCheck.publicKey else { throw SelfUpdaterError.notConfigured }
        guard let zipURL = release.zipURL, let signatureURL = release.signatureURL else { throw SelfUpdaterError.missingAsset }

        let current = Bundle.main.bundleURL
        let parent = current.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw SelfUpdaterError.notWritable(current.path)
        }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("claudehop-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let signatureText = try await download(signatureURL, cap: 4096)
        guard let signature = Data(base64Encoded: String(decoding: signatureText, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw SelfUpdaterError.badSignature
        }
        let zipData = try await download(zipURL, cap: zipByteCap)
        guard UpdateCheck.verifySignature(signature, of: zipData, with: key) else { throw SelfUpdaterError.badSignature }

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

    private static func download(_ url: URL, cap: Int) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("ClaudeHop/\(UpdateCheck.currentVersion())", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard code == 200 else { throw SelfUpdaterError.refused("HTTP \(code)") }
        if response.expectedContentLength > cap { throw SelfUpdaterError.refused("download too large") }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count > cap { throw SelfUpdaterError.refused("download too large") }
        }
        return data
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
