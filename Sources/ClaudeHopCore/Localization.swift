import Foundation

// Chuỗi hiển thị lấy từ Resources/<lang>.lproj/Localizable.strings (key là bản tiếng Anh).
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}
