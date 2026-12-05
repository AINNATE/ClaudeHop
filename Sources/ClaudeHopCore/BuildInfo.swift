// Tạo bởi scripts/stamp-version.sh: đừng sửa tay. BuildInfoTests kiểm tra file này khớp với
// Resources/Info.plist và Resources/UpdatePublicKey.txt.
public enum BuildInfo {
    public static let version = "1.1.1"
    // Repository GitHub chứa các bản release (Info.plist CHUpdateRepository).
    public static let updateRepository = "AINNATE/ClaudeHop"
    // Khoá công khai Ed25519 (base64 của 32 byte) xác thực bản cập nhật; rỗng = không tự cài được.
    public static let updatePublicKey = "dzEIMCLkV/WeOclOpakZoaB8F2aIJEybTtZVTbnySyw="
}
