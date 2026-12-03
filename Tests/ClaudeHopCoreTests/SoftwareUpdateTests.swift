import XCTest
@testable import ClaudeHopCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

final class SoftwareUpdateTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func releaseJSON(tag: String, assets: [String], body: String? = "## Mới\n- Sửa lỗi\n\nCo-Authored-By: Bot <bot@example.com>",
                             base: String = "https://github.com/owner/ClaudeHop/releases/download") -> Data {
        var object: [String: Any] = [
            "tag_name": tag,
            "html_url": "https://github.com/owner/ClaudeHop/releases/tag/\(tag)",
            "assets": assets.map { ["name": $0, "browser_download_url": "\(base)/\(tag)/\($0)"] },
        ]
        if let body { object["body"] = body }
        return try! JSONSerialization.data(withJSONObject: object)
    }

    private static let allPackages = [
        "ClaudeHop-1.2.0-macos.zip", "ClaudeHop-1.2.0-macos.zip.sig",
        "ClaudeHop-1.2.0-linux-x86_64.tar.gz", "ClaudeHop-1.2.0-linux-x86_64.tar.gz.sig",
        "ClaudeHop-1.2.0-windows-x64.zip", "ClaudeHop-1.2.0-windows-x64.zip.sig",
        "ClaudeHop-1.2.0.zip", "other.zip",
    ]

    // MARK: - Release

    func testPicksThePackageForEachPlatform() throws {
        let data = releaseJSON(tag: "v1.2.0", assets: Self.allPackages)
        for (platform, name) in [(SoftwareUpdate.Platform.macOS, "ClaudeHop-1.2.0-macos.zip"),
                                 (.linux, "ClaudeHop-1.2.0-linux-x86_64.tar.gz"),
                                 (.windows, "ClaudeHop-1.2.0-windows-x64.zip")] {
            let release = try XCTUnwrap(SoftwareUpdate.parseRelease(data, repository: "owner/ClaudeHop", platform: platform))
            XCTAssertEqual(release.version, "1.2.0")
            XCTAssertEqual(release.packageURL?.lastPathComponent, name)
            XCTAssertEqual(release.signatureURL?.lastPathComponent, name + ".sig")
            XCTAssertTrue(release.hasSignedPackage)
            // Dòng trailer của git bị bỏ khỏi ghi chú.
            XCTAssertEqual(release.notes, "## Mới\n- Sửa lỗi")
        }
        XCTAssertEqual(SoftwareUpdate.Platform.linux.packageName(version: "2.0"), "ClaudeHop-2.0-linux-x86_64.tar.gz")
    }

    func testNotesDropTerminalControlCharacters() {
        // ESC/CSI (C0 và C1), BEL, CR đơn lẻ có thể vẽ lại terminal trước câu hỏi [y/N] của `claudehop update`.
        let raw = "## New\u{1B}[2J\u{1B}]0;title\u{07}\r\n- Fix\u{9B}31m bug\rhidden\n\tindented\u{0}\n✅ ok"
        XCTAssertEqual(SoftwareUpdate.sanitizeNotes(raw), "## New[2J]0;title\n- Fix31m bughidden\n\tindented\n✅ ok")
        XCTAssertNil(SoftwareUpdate.sanitizeNotes("\u{1B}\u{07}\r\n\u{9B}"))
    }

    func testReleaseWithoutPackageOrSignatureCannotBeInstalled() throws {
        let unsigned = releaseJSON(tag: "v1.2.0", assets: ["ClaudeHop-1.2.0-windows-x64.zip"])
        let release = try XCTUnwrap(SoftwareUpdate.parseRelease(unsigned, repository: "owner/ClaudeHop", platform: .windows))
        XCTAssertNotNil(release.packageURL)
        XCTAssertFalse(release.hasSignedPackage)
        // Không có gói cho máy này (vd Linux arm64): vẫn báo bản mới, không cài được.
        let other = try XCTUnwrap(SoftwareUpdate.parseRelease(releaseJSON(tag: "v1.2.0", assets: Self.allPackages),
                                                              repository: "owner/ClaudeHop", platform: nil))
        XCTAssertNil(other.packageURL)
        XCTAssertFalse(other.hasSignedPackage)
    }

    func testRejectsInsecureLinksAndMaliciousVersions() throws {
        let http = releaseJSON(tag: "v1.2.0", assets: Self.allPackages, base: "http://example.com/dl")
        XCTAssertNil(try XCTUnwrap(SoftwareUpdate.parseRelease(http, repository: "owner/ClaudeHop", platform: .linux)).packageURL)
        // http chỉ được dùng cho feed test trên chính máy này.
        let loopback = releaseJSON(tag: "v1.2.0", assets: Self.allPackages, base: "http://127.0.0.1:8000")
        XCTAssertNil(try XCTUnwrap(SoftwareUpdate.parseRelease(loopback, repository: "owner/ClaudeHop", platform: .linux)).packageURL)
        XCTAssertNotNil(try XCTUnwrap(SoftwareUpdate.parseRelease(loopback, repository: "owner/ClaudeHop", platform: .linux,
                                                                  allowLoopbackHTTP: true)).packageURL)

        XCTAssertNil(SoftwareUpdate.parseRelease(releaseJSON(tag: "v9.0/../../x", assets: []), repository: "owner/ClaudeHop", platform: .linux))
        XCTAssertFalse(SoftwareUpdate.isValidVersion("1.2.3.4.5"))
        XCTAssertFalse(SoftwareUpdate.isValidVersion("1.٢"))
        XCTAssertFalse(SoftwareUpdate.isValidVersion("1.2.0-beta"))
        XCTAssertTrue(SoftwareUpdate.isValidVersion("1.10.0"))
        XCTAssertTrue(SoftwareUpdate.isValidRepository("AINNATE/ClaudeHop"))
        XCTAssertFalse(SoftwareUpdate.isValidRepository("../etc"))
        XCTAssertFalse(SoftwareUpdate.isValidRepository("owner/repo?x=1"))
        XCTAssertFalse(SoftwareUpdate.isValidRepository("owner/répo"))
    }

    func testFeedOverrideIsOnlyHTTPSOrLoopback() {
        XCTAssertEqual(SoftwareUpdate.latestReleaseURL(repository: "AINNATE/ClaudeHop", environment: [:])?.absoluteString,
                       "https://api.github.com/repos/AINNATE/ClaudeHop/releases/latest")
        XCTAssertNil(SoftwareUpdate.latestReleaseURL(repository: "bad repo", environment: [:]))
        let key = SoftwareUpdate.feedEnvironmentKey
        XCTAssertNotNil(SoftwareUpdate.latestReleaseURL(repository: "x/y", environment: [key: "http://127.0.0.1:8123/latest.json"]))
        XCTAssertNil(SoftwareUpdate.latestReleaseURL(repository: "x/y", environment: [key: "http://evil.example/latest.json"]))
        XCTAssertNil(SoftwareUpdate.latestReleaseURL(repository: "x/y", environment: [key: "file:///tmp/latest.json"]))
    }

    func testVersionOrdering() {
        XCTAssertTrue(SoftwareUpdate.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertTrue(SoftwareUpdate.isNewer("1.1.1", than: "1.1"))
        XCTAssertFalse(SoftwareUpdate.isNewer("1.1.0", than: "1.1"))
        XCTAssertFalse(SoftwareUpdate.isNewer("1.0.9", than: "1.1.0"))
    }

    func testAutoCheckSchedule() {
        let day = SoftwareUpdate.autoCheckInterval
        let now: TimeInterval = 10 * day
        XCTAssertTrue(SoftwareUpdate.shouldAutoCheck(now: now, lastSuccessAt: 0, lastAttemptAt: 0))
        XCTAssertFalse(SoftwareUpdate.shouldAutoCheck(now: now, lastSuccessAt: now - 3600, lastAttemptAt: now - 3600))
        // Lần trước lỗi: chờ đủ thời gian thử lại, không phải đủ một ngày.
        XCTAssertFalse(SoftwareUpdate.shouldAutoCheck(now: now, lastSuccessAt: now - 2 * day, lastAttemptAt: now - 3600))
        XCTAssertTrue(SoftwareUpdate.shouldAutoCheck(now: now, lastSuccessAt: now - 2 * day, lastAttemptAt: now - SoftwareUpdate.autoCheckRetryInterval))
        // Đồng hồ bị lùi: không bao giờ chặn mãi.
        XCTAssertTrue(SoftwareUpdate.shouldAutoCheck(now: now, lastSuccessAt: now + day, lastAttemptAt: now + day))
    }

    func testUpdateStateRecordsOnlyChecksThatReachedGitHub() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("claudehop-update-state-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var state = UpdateState.load(from: url)
        let now: TimeInterval = 1_000_000
        XCTAssertTrue(state.isDue(now: now))
        state.record(.failed("offline"), now: now)
        XCTAssertEqual(state.lastSuccessAt, 0)
        XCTAssertFalse(state.isDue(now: now + 3600))
        let retry = now + SoftwareUpdate.autoCheckRetryInterval
        XCTAssertTrue(state.isDue(now: retry))
        state.record(.upToDate("1.0"), now: retry)
        state.lastNotifiedVersion = "1.2.0"
        state.save(to: url)
        let loaded = UpdateState.load(from: url)
        XCTAssertEqual(loaded, state)
        XCTAssertFalse(loaded.isDue(now: retry + 3600))
        XCTAssertTrue(loaded.isDue(now: retry + SoftwareUpdate.autoCheckInterval))
        var off = loaded
        off.autoCheck = false
        XCTAssertFalse(off.isDue(now: 1e9))
    }

    // MARK: - Signatures

    func testSignatureMustMatchTheData() throws {
        let key = Curve25519.Signing.PrivateKey()
        let package = Data("package bytes".utf8)
        let signature = try key.signature(for: package)
        let publicKey = key.publicKey.rawRepresentation
        XCTAssertTrue(SoftwareUpdate.verifySignature(signature, of: package, publicKey: publicKey))
        XCTAssertFalse(SoftwareUpdate.verifySignature(signature, of: Data("tampered".utf8), publicKey: publicKey))
        XCTAssertFalse(SoftwareUpdate.verifySignature(signature, of: package, publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation))
        XCTAssertFalse(SoftwareUpdate.verifySignature(signature, of: package, publicKey: Data([1, 2, 3])))
        // Khoá công khai và file .sig ở dạng base64 (có thể kèm xuống dòng).
        XCTAssertEqual(SoftwareUpdate.publicKey(fromBase64: publicKey.base64EncodedString() + "\n"), publicKey)
        XCTAssertNil(SoftwareUpdate.publicKey(fromBase64: "not a key"))
        XCTAssertNil(SoftwareUpdate.publicKey(fromBase64: Data(repeating: 1, count: 31).base64EncodedString()))
        XCTAssertEqual(SoftwareUpdate.signature(fromFile: Data((signature.base64EncodedString() + "\n").utf8)), signature)
        XCTAssertNil(SoftwareUpdate.signature(fromFile: Data("AAAA".utf8)))
    }

    // Chữ ký do OpenSSL 3 tạo (`scripts/update-signing-key.sh sign`, chính là cách workflow release ký)
    // phải được code của app chấp nhận. Khoá dùng một lần, chỉ cho test này.
    func testOpenSSLSignatureVerifies() throws {
        let publicKey = try XCTUnwrap(SoftwareUpdate.publicKey(fromBase64: "XhwRG0Lq1Zk9rEg8f5YQxkBTWQSx61wMtfZ///GGxxM="))
        let message = Data("ClaudeHop update signature fixture\n".utf8)
        let sigFile = Data("Z5u9kynYnUe6ODcxe4PQi1FiLwk19nkW9tJmNJgJYE8WSX0L6o//gqdbwX6bpf90yfdd/Sqr3YLaOWPCgDy4BQ==\n".utf8)
        let signature = try XCTUnwrap(SoftwareUpdate.signature(fromFile: sigFile))
        XCTAssertTrue(SoftwareUpdate.verifySignature(signature, of: message, publicKey: publicKey))
        XCTAssertFalse(SoftwareUpdate.verifySignature(signature, of: Data("ClaudeHop update signature fixture".utf8), publicKey: publicKey))
    }

    // MARK: - BuildInfo

    // BuildInfo.swift do scripts/stamp-version.sh tạo: phải khớp Info.plist và khoá công khai trong repo.
    func testBuildInfoMatchesInfoPlistAndPublicKey() throws {
        let plistData = try Data(contentsOf: Self.repoRoot.appendingPathComponent("Resources/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any])
        XCTAssertEqual(BuildInfo.version, plist["CFBundleShortVersionString"] as? String,
                       "run scripts/stamp-version.sh after changing the version")
        XCTAssertEqual(BuildInfo.updateRepository, plist["CHUpdateRepository"] as? String)
        XCTAssertTrue(SoftwareUpdate.isValidVersion(BuildInfo.version))
        let keyFile = Self.repoRoot.appendingPathComponent("Resources/UpdatePublicKey.txt")
        let expected = ((try? String(contentsOf: keyFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(BuildInfo.updatePublicKey, expected, "run scripts/stamp-version.sh after changing the update key")
        if !expected.isEmpty { XCTAssertNotNil(SoftwareUpdate.publicKey(fromBase64: expected)) }
    }

    // MARK: - Installer (Linux layout; giải nén bằng tar của hệ thống)

    private var work: URL!
    private let signingKey = Curve25519.Signing.PrivateKey()

    override func setUpWithError() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent("claudehop-installer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: work)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func makeInstall(version: String = "1.0.0") throws -> UpdateInstaller {
        let directory = work.appendingPathComponent("lib/claudehop", isDirectory: true)
        try write("old cli", to: directory.appendingPathComponent("claudehop"))
        try write("old tray", to: directory.appendingPathComponent("claudehop-tray"))
        try write(version, to: directory.appendingPathComponent("version.txt"))
        return UpdateInstaller(installDirectory: directory, platform: .linux,
                               publicKey: signingKey.publicKey.rawRepresentation, runningVersion: version)
    }

    // Gói tar.gz như workflow release tạo: mọi file nằm trong thư mục ClaudeHop-<v>-linux-x86_64/.
    private func makePackage(version: String, files: [String: String]? = nil) throws -> (Data, Data) {
        let top = "ClaudeHop-\(version)-linux-x86_64"
        let source = work.appendingPathComponent("pkg-\(UUID().uuidString)", isDirectory: true)
        for (name, text) in files ?? ["claudehop": "new cli", "claudehop-tray": "new tray", "version.txt": version + "\n"] {
            try write(text, to: source.appendingPathComponent(top).appendingPathComponent(name))
        }
        let archive = work.appendingPathComponent("\(UUID().uuidString).tar.gz")
        let process = Process()
        #if os(Windows)
        process.executableURL = URL(fileURLWithPath: (ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows") + "\\System32\\tar.exe")
        #else
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        #endif
        process.arguments = ["-czf", archive.path, "-C", source.path, top]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let data = try Data(contentsOf: archive)
        let signature = try signingKey.signature(for: data)
        return (data, Data((signature.base64EncodedString() + "\n").utf8))
    }

    private func read(_ installer: UpdateInstaller, _ name: String) throws -> String {
        try String(contentsOf: installer.installDirectory.appendingPathComponent(name), encoding: .utf8)
    }

    func testInstallsSignedPackageAndReplacesTheInstallFolder() throws {
        let installer = try makeInstall()
        try installer.checkInstallable()
        let (package, signature) = try makePackage(version: "1.2.0")
        let staged = try installer.stage(package: package, signatureFile: signature, version: "1.2.0")
        XCTAssertEqual(try String(contentsOf: staged.appendingPathComponent("claudehop"), encoding: .utf8), "new cli")
        XCTAssertEqual(try read(installer, "claudehop"), "old cli", "staging must not touch the install folder")

        try installer.swap(staged: staged)
        XCTAssertEqual(try read(installer, "claudehop"), "new cli")
        XCTAssertEqual(try read(installer, "version.txt"), "1.2.0\n")
        let left = try FileManager.default.contentsOfDirectory(atPath: installer.installDirectory.deletingLastPathComponent().path)
        XCTAssertEqual(left, ["claudehop"], "staging, unpack and previous folders are cleaned up")
    }

    func testRefusesTamperedOrWrongPackages() throws {
        let installer = try makeInstall()
        let (package, signature) = try makePackage(version: "1.2.0")
        var tampered = package
        tampered[tampered.count / 2] ^= 0xFF
        XCTAssertThrowsError(try installer.stage(package: tampered, signatureFile: signature, version: "1.2.0")) {
            XCTAssertEqual($0 as? SoftwareUpdate.Failure, .badSignature)
        }
        // Gói được ký nhưng không phải bản đã hỏi, hoặc là bản cũ hơn, hoặc thiếu file chính.
        XCTAssertThrowsError(try installer.stage(package: package, signatureFile: signature, version: "1.3.0"))
        let old = try makeInstall(version: "1.2.0")
        XCTAssertThrowsError(try old.stage(package: package, signatureFile: signature, version: "1.2.0"))
        let (partial, partialSignature) = try makePackage(version: "1.2.0", files: ["claudehop": "x", "version.txt": "1.2.0"])
        XCTAssertThrowsError(try installer.stage(package: partial, signatureFile: partialSignature, version: "1.2.0"))
        XCTAssertEqual(try read(installer, "claudehop"), "old cli")
    }

    func testOnlyReleaseInstallsCanUpdateThemselves() throws {
        let installer = try makeInstall()
        let devBuild = work.appendingPathComponent(".build/release", isDirectory: true)
        try write("x", to: devBuild.appendingPathComponent("claudehop"))
        try write("x", to: devBuild.appendingPathComponent("claudehop-tray"))
        let dev = UpdateInstaller(installDirectory: devBuild, platform: .linux, publicKey: installer.publicKey, runningVersion: "1.0.0")
        XCTAssertThrowsError(try dev.checkInstallable()) {
            XCTAssertEqual($0 as? SoftwareUpdate.Failure, .notInstalled(devBuild.standardizedFileURL.path))
        }
        let empty = UpdateInstaller(installDirectory: work.appendingPathComponent("empty"), platform: .linux,
                                    publicKey: installer.publicKey, runningVersion: "1.0.0")
        XCTAssertThrowsError(try empty.checkInstallable())
    }
}
