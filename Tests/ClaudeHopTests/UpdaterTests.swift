import CryptoKit
import XCTest
@testable import ClaudeHop

final class UpdaterTests: XCTestCase {
    private func releaseJSON(tag: String, assets: [String], body: String? = "## Mới\n- Sửa lỗi\n\nCo-Authored-By: Bot <bot@example.com>") -> Data {
        var object: [String: Any] = [
            "tag_name": tag,
            "html_url": "https://github.com/owner/ClaudeHop/releases/tag/\(tag)",
            "assets": assets.map { ["name": $0, "browser_download_url": "https://github.com/owner/ClaudeHop/releases/download/\(tag)/\($0)"] },
        ]
        if let body { object["body"] = body }
        return try! JSONSerialization.data(withJSONObject: object)
    }

    func testParsesReleaseAndPicksSignedZip() throws {
        let data = releaseJSON(tag: "v1.2.0", assets: ["ClaudeHop-1.2.0.zip", "ClaudeHop-1.2.0.zip.sig", "other.zip"])
        let release = try XCTUnwrap(UpdateCheck.parseRelease(data, repository: "owner/ClaudeHop"))
        XCTAssertEqual(release.version, "1.2.0")
        XCTAssertEqual(release.zipURL?.lastPathComponent, "ClaudeHop-1.2.0.zip")
        XCTAssertEqual(release.signatureURL?.lastPathComponent, "ClaudeHop-1.2.0.zip.sig")
        // Dòng trailer của git bị bỏ khỏi ghi chú.
        XCTAssertEqual(release.notes, "## Mới\n- Sửa lỗi")
    }

    func testReleaseWithoutSignatureCannotBeInstalled() throws {
        let data = releaseJSON(tag: "v1.2.0", assets: ["ClaudeHop-1.2.0.zip"])
        let release = try XCTUnwrap(UpdateCheck.parseRelease(data, repository: "owner/ClaudeHop"))
        XCTAssertNotNil(release.zipURL)
        XCTAssertNil(release.signatureURL)
    }

    func testRejectsMaliciousVersionsAndRepositories() {
        XCTAssertNil(UpdateCheck.parseRelease(releaseJSON(tag: "v9.0/../../x", assets: []), repository: "owner/ClaudeHop"))
        XCTAssertFalse(UpdateCheck.isValidVersion("1.2.3.4.5"))
        XCTAssertFalse(UpdateCheck.isValidVersion("1.٢"))
        XCTAssertTrue(UpdateCheck.isValidVersion("1.10.0"))
        XCTAssertTrue(UpdateCheck.isValidRepository("xuanlinh91/ClaudeHop"))
        XCTAssertFalse(UpdateCheck.isValidRepository("../etc"))
        XCTAssertFalse(UpdateCheck.isValidRepository("owner/repo?x=1"))
    }

    func testVersionOrdering() {
        XCTAssertTrue(UpdateCheck.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertTrue(UpdateCheck.isNewer("1.1.1", than: "1.1"))
        XCTAssertFalse(UpdateCheck.isNewer("1.1.0", than: "1.1"))
        XCTAssertFalse(UpdateCheck.isNewer("1.0.9", than: "1.1.0"))
    }

    func testSignatureMustMatchTheZip() throws {
        let key = Curve25519.Signing.PrivateKey()
        let zip = Data("zip bytes".utf8)
        let signature = try key.signature(for: zip)
        XCTAssertTrue(UpdateCheck.verifySignature(signature, of: zip, with: key.publicKey))
        XCTAssertFalse(UpdateCheck.verifySignature(signature, of: Data("tampered".utf8), with: key.publicKey))
        XCTAssertFalse(UpdateCheck.verifySignature(signature, of: zip, with: Curve25519.Signing.PrivateKey().publicKey))
        // Khoá công khai đọc từ Info.plist ở dạng base64.
        let encoded = key.publicKey.rawRepresentation.base64EncodedString()
        XCTAssertEqual(UpdateCheck.publicKey(fromBase64: encoded + "\n")?.rawRepresentation, key.publicKey.rawRepresentation)
        XCTAssertNil(UpdateCheck.publicKey(fromBase64: "not a key"))
    }

    func testInstallRefusesWrongAppOrDowngrade() {
        let id = UpdateCheck.bundleIdentifier
        XCTAssertNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: "1.2.0", requested: "1.2.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: "com.evil.app", downloaded: "1.2.0", requested: "1.2.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: "1.1.5", requested: "1.2.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: "1.1.0", requested: "1.1.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: nil, requested: "1.2.0", running: "1.1.0"))
    }

    func testAutoCheckSchedule() {
        let day = UpdateCheck.autoCheckInterval
        let now: TimeInterval = 10 * day
        XCTAssertTrue(UpdateCheck.shouldAutoCheck(now: now, lastSuccessAt: 0, lastAttemptAt: 0))
        XCTAssertFalse(UpdateCheck.shouldAutoCheck(now: now, lastSuccessAt: now - 3600, lastAttemptAt: now - 3600))
        // Lần trước lỗi: chờ đủ thời gian thử lại, không phải đủ một ngày.
        XCTAssertFalse(UpdateCheck.shouldAutoCheck(now: now, lastSuccessAt: now - 2 * day, lastAttemptAt: now - 3600))
        XCTAssertTrue(UpdateCheck.shouldAutoCheck(now: now, lastSuccessAt: now - 2 * day, lastAttemptAt: now - UpdateCheck.autoCheckRetryInterval))
        // Đồng hồ bị lùi: không bao giờ chặn mãi.
        XCTAssertTrue(UpdateCheck.shouldAutoCheck(now: now, lastSuccessAt: now + day, lastAttemptAt: now + day))
    }
}
