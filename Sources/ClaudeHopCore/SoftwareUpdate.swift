import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Phần thuần của việc cập nhật, dùng chung cho app macOS, CLI và tray Linux/Windows: hỏi GitHub
// releases/latest, chọn gói đúng nền tảng, kiểm tra chữ ký Ed25519 và lịch tự kiểm tra.
//
// Mỗi bản release (do GitHub Actions build, .github/workflows/release.yml) có ba gói, mỗi gói kèm
// chữ ký <gói>.sig (base64 của chữ ký Ed25519 64 byte):
//   ClaudeHop-<v>-macos.zip            ClaudeHop.app (ký ad-hoc)
//   ClaudeHop-<v>-linux-x86_64.tar.gz  claudehop, claudehop-tray, bản dịch, icon, install.sh
//   ClaudeHop-<v>-windows-x64.zip      ClaudeHopTray.exe, claudehop.exe, runtime Swift, install.ps1
// Khoá công khai nhúng vào bản build (BuildInfo.updatePublicKey, Info.plist CHUpdatePublicKey trên
// macOS). Bản tải về không khớp chữ ký thì không bao giờ được cài.
public enum SoftwareUpdate {
    public enum Platform: String, CaseIterable, Sendable {
        case macOS = "macos"
        case linux = "linux-x86_64"
        case windows = "windows-x64"

        // nil khi không có gói cho máy này (vd Linux arm64): vẫn báo bản mới nhưng không tự cài.
        public static var current: Platform? {
            #if os(macOS)
            return .macOS
            #elseif os(Windows) && arch(x86_64)
            return .windows
            #elseif os(Linux) && arch(x86_64)
            return .linux
            #else
            return nil
            #endif
        }

        public func packageName(version: String) -> String {
            "ClaudeHop-\(version)-\(rawValue)." + (self == .linux ? "tar.gz" : "zip")
        }
    }

    public struct Release: Equatable, Sendable {
        public let version: String
        public let notes: String?
        public let pageURL: URL
        public let packageURL: URL?
        public let signatureURL: URL?

        public init(version: String, notes: String?, pageURL: URL, packageURL: URL?, signatureURL: URL?) {
            self.version = version
            self.notes = notes
            self.pageURL = pageURL
            self.packageURL = packageURL
            self.signatureURL = signatureURL
        }

        // Có gói cho nền tảng này kèm chữ ký (còn cần khoá công khai trong bản build mới cài được).
        public var hasSignedPackage: Bool { packageURL != nil && signatureURL != nil }
    }

    public enum Outcome: Equatable, Sendable {
        case upToDate(String)
        case update(Release)
        case failed(String)
    }

    public enum Failure: LocalizedError, Equatable {
        case notConfigured
        case missingPackage
        case badSignature
        case refused(String)
        case notWritable(String)
        case notInstalled(String)
        case tool(String, Int32)

        public var errorDescription: String? {
            switch self {
            case .notConfigured: return L("This build has no update signing key, so updates must be installed by hand.")
            case .missingPackage: return L("The release has no signed ClaudeHop package for this computer.")
            case .badSignature: return L("The downloaded update is not signed with ClaudeHop's key. It was not installed.")
            case .refused(let reason): return reason
            case .notWritable(let path): return String(format: L("ClaudeHop can't replace its files in %@."), path)
            case .notInstalled(let path):
                return String(format: L("This copy of ClaudeHop (%@) was not installed from a release package, so it can't update itself."), path)
            case .tool(let path, let status): return "\(path) exit \(status)"
            }
        }
    }

    // MARK: Cấu hình

    // Chỉ để test: trỏ việc hỏi "bản mới nhất" sang URL khác (https, hoặc http trên máy này). Chữ ký
    // vẫn phải khớp khoá nhúng trong bản build, nên biến này không cho cài được gói lạ.
    public static let feedEnvironmentKey = "CLAUDEHOP_UPDATE_URL"

    public static func latestReleaseURL(repository: String,
                                        environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        if let override = environment[feedEnvironmentKey], !override.isEmpty {
            guard let url = URL(string: override), isAllowedURL(url, allowLoopbackHTTP: true) else { return nil }
            return url
        }
        guard isValidRepository(repository) else { return nil }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")
    }

    // https; http chỉ khi trỏ vào chính máy này (feed test).
    static func isAllowedURL(_ url: URL, allowLoopbackHTTP: Bool) -> Bool {
        switch url.scheme?.lowercased() {
        case "https": return url.host != nil
        case "http": return allowLoopbackHTTP && ["127.0.0.1", "localhost", "::1", "[::1]"].contains(url.host ?? "")
        default: return false
        }
    }

    // MARK: Lịch tự kiểm tra

    // Ứng dụng thanh menu / khay chạy suốt, nên kiểm tra mỗi ngày một lần; lỗi mạng thì thử lại sau
    // 6 giờ. Chỉ lần kiểm tra tới được GitHub mới tính là "đã kiểm tra".
    public static let autoCheckInterval: TimeInterval = 24 * 3600
    public static let autoCheckRetryInterval: TimeInterval = 6 * 3600

    public static func shouldAutoCheck(now: TimeInterval, lastSuccessAt: TimeInterval, lastAttemptAt: TimeInterval) -> Bool {
        func due(_ last: TimeInterval, _ every: TimeInterval) -> Bool { last > now || now - last >= every }
        return due(lastSuccessAt, autoCheckInterval) && due(lastAttemptAt, autoCheckRetryInterval)
    }

    // MARK: Hỏi GitHub

    public static let responseByteCap = 1 << 20
    public static let signatureByteCap = 4096
    public static let packageByteCap = 200 << 20

    public static func check(repository: String, currentVersion: String,
                             platform: Platform? = Platform.current) async -> Outcome {
        guard let api = latestReleaseURL(repository: repository) else {
            return .failed(L("Updates are not configured for this build."))
        }
        let loopback = api.scheme?.lowercased() == "http"
        var request = URLRequest(url: api, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ClaudeHop/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard code == 200 else { return .failed("HTTP \(code)") }
            guard data.count <= responseByteCap,
                  let release = parseRelease(data, repository: repository, platform: platform, allowLoopbackHTTP: loopback)
            else { return .failed(L("Unexpected response from GitHub.")) }
            return isNewer(release.version, than: currentVersion) ? .update(release) : .upToDate(currentVersion)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // Đọc JSON của GitHub release: tag "v1.2.3", asset ClaudeHop-1.2.3-<nền tảng>.<đuôi> và .sig.
    public static func parseRelease(_ data: Data, repository: String, platform: Platform?,
                                    allowLoopbackHTTP: Bool = false) -> Release? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String
        else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isValidVersion(version) else { return nil }
        var assets: [String: URL] = [:]
        for asset in object["assets"] as? [[String: Any]] ?? [] {
            guard let name = asset["name"] as? String,
                  let link = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
                  isAllowedURL(link, allowLoopbackHTTP: allowLoopbackHTTP)
            else { continue }
            assets[name] = link
        }
        let packageName = platform?.packageName(version: version)
        let fallbackPage = URL(string: "https://github.com/\(isValidRepository(repository) ? repository : "AINNATE/ClaudeHop")/releases/tag/v\(version)")!
        let page = (object["html_url"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
            ?? fallbackPage
        return Release(
            version: version,
            notes: sanitizeNotes(object["body"] as? String),
            pageURL: page,
            packageURL: packageName.flatMap { assets[$0] },
            signatureURL: packageName.flatMap { assets[$0 + ".sig"] }
        )
    }

    // MARK: Kiểm tra dữ liệu từ xa

    // Chuỗi version từ xa sẽ được ghép vào URL và tên file: chỉ chấp nhận 1–4 nhóm chữ số.
    public static func isValidVersion(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 32 else { return false }
        let groups = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(groups.count) else { return false }
        return groups.allSatisfy { group in
            !group.isEmpty && group.utf8.count <= 6 && group.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
        }
    }

    public static func isValidRepository(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return parts.count == 2 && parts.allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && part.unicodeScalars.allSatisfy { $0.isASCII && allowed.contains($0) }
        }
    }

    public static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
        let a = parts(lhs), b = parts(rhs)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    public static let notesCharacterCap = 1200

    // Bỏ ký tự điều khiển (ESC, BEL, CR, C1...: `claudehop update` in ghi chú thẳng ra terminal, ngay trước câu hỏi
    // cài đặt), bỏ dòng trailer của git (Co-Authored-By:...), gộp dòng trống, cắt độ dài cho vừa hộp thoại.
    public static func sanitizeNotes(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let printable = String(String.UnicodeScalarView(
            raw.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars.filter { scalar in
                scalar == "\n" || scalar == "\t" || scalar.properties.generalCategory != .control
            }
        ))
        var kept: [String] = []
        for line in printable.split(separator: "\n", omittingEmptySubsequences: false) {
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

    // MARK: Chữ ký

    // Khoá công khai Ed25519 dạng base64 của 32 byte thô (Resources/UpdatePublicKey.txt).
    public static func publicKey(fromBase64 text: String) -> Data? {
        guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              (try? Curve25519.Signing.PublicKey(rawRepresentation: data)) != nil
        else { return nil }
        return data
    }

    // Nội dung file .sig: base64 của chữ ký 64 byte (có thể kèm xuống dòng).
    public static func signature(fromFile data: Data) -> Data? {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let signature = Data(base64Encoded: text), signature.count == 64 else { return nil }
        return signature
    }

    public static func verifySignature(_ signature: Data, of data: Data, publicKey: Data) -> Bool {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else { return false }
        return key.isValidSignature(signature, for: data)
    }

    // MARK: Tải về

    public static func download(_ url: URL, cap: Int, userAgent: String) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard code == 200 else { throw Failure.refused("HTTP \(code)") }
        guard data.count <= cap else { throw Failure.refused("download too large") }
        return data
    }
}
