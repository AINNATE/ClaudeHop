import XCTest
@testable import ClaudeHop

// Phần thuần (đọc release, so version, chữ ký, lịch kiểm tra) được test trong
// ClaudeHopCoreTests/SoftwareUpdateTests; ở đây chỉ phần riêng của app macOS.
final class UpdaterTests: XCTestCase {
    private func releaseJSON(tag: String, assets: [String]) -> Data {
        let object: [String: Any] = [
            "tag_name": tag,
            "html_url": "https://github.com/owner/ClaudeHop/releases/tag/\(tag)",
            "body": "## Mới\n- Sửa lỗi",
            "assets": assets.map { ["name": $0, "browser_download_url": "https://github.com/owner/ClaudeHop/releases/download/\(tag)/\($0)"] },
        ]
        return try! JSONSerialization.data(withJSONObject: object)
    }

    func testPicksTheSignedMacPackage() throws {
        let data = releaseJSON(tag: "v1.2.0", assets: [
            "ClaudeHop-1.2.0-windows-x64.zip", "ClaudeHop-1.2.0-windows-x64.zip.sig",
            "ClaudeHop-1.2.0-macos.zip", "ClaudeHop-1.2.0-macos.zip.sig",
        ])
        let release = try XCTUnwrap(UpdateCheck.parseRelease(data, repository: "owner/ClaudeHop"))
        XCTAssertEqual(release.version, "1.2.0")
        XCTAssertEqual(release.packageURL?.lastPathComponent, "ClaudeHop-1.2.0-macos.zip")
        XCTAssertEqual(release.signatureURL?.lastPathComponent, "ClaudeHop-1.2.0-macos.zip.sig")
        XCTAssertEqual(release.notes, "## Mới\n- Sửa lỗi")
    }

    // Tên gói cũ (ClaudeHop-<v>.zip, build trên máy người phát hành) không còn được dùng.
    func testOldPackageNameIsNotInstalled() throws {
        let data = releaseJSON(tag: "v1.2.0", assets: ["ClaudeHop-1.2.0.zip", "ClaudeHop-1.2.0.zip.sig"])
        let release = try XCTUnwrap(UpdateCheck.parseRelease(data, repository: "owner/ClaudeHop"))
        XCTAssertFalse(release.hasSignedPackage)
    }

    func testInstallRefusesWrongAppOrDowngrade() {
        let id = UpdateCheck.bundleIdentifier
        XCTAssertNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: "1.2.0", requested: "1.2.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: "com.evil.app", downloaded: "1.2.0", requested: "1.2.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: "1.1.5", requested: "1.2.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: "1.1.0", requested: "1.1.0", running: "1.1.0"))
        XCTAssertNotNil(UpdateCheck.installRefusal(bundleIdentifier: id, downloaded: nil, requested: "1.2.0", running: "1.1.0"))
    }
}
