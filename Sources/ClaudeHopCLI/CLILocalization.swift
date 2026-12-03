import ClaudeHopCore

// Chuỗi hiển thị của CLI dùng chung bảng dịch với core (Resources/<lang>.lproj/Localizable.strings).
func L(_ key: String) -> String {
    localizedString(key)
}
