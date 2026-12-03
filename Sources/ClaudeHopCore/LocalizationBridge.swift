import Foundation
#if os(Windows)
import WinSDK
#endif

// L() trong Localization.swift là internal của ClaudeHopCore; app và CLI gọi chuỗi dịch qua đây.
// Ngôn ngữ (theo hệ thống hoặc do người dùng chọn) do Localization quyết trên mọi nền tảng; trên
// Linux/Windows nó lấy ngôn ngữ hệ thống từ EnvironmentLocalization bên dưới.
public func localizedString(_ key: String) -> String {
    L(key)
}

// Ngôn ngữ hệ thống trên Linux/Windows cho Localization.systemLanguages(): swift-corelibs Foundation
// không lấy ngôn ngữ từ LANG/LANGUAGE (Locale.preferredLanguages luôn là "en"), nên tự đọc biến môi
// trường kiểu POSIX, và trên Windows thêm ngôn ngữ hiển thị của người dùng.
public enum EnvironmentLocalization {
    // Ngôn ngữ giao diện của hệ điều hành khi không có biến môi trường kiểu POSIX. Windows không đặt
    // LANG: dùng ngôn ngữ hiển thị của người dùng (GetUserDefaultUILanguage → "vi-VN" → "vi").
    public static func systemLanguages() -> [String] {
        #if os(Windows)
        let language = GetUserDefaultUILanguage()
        var buffer = [WCHAR](repeating: 0, count: 85) // LOCALE_NAME_MAX_LENGTH
        let length = LCIDToLocaleName(DWORD(language), &buffer, Int32(buffer.count), 0)
        guard length > 1 else { return [] }
        let name = String(decoding: buffer[0..<Int(length - 1)], as: UTF16.self)
        return preferredLanguages(["LANG": name])
        #else
        return []
        #endif
    }

    // Mã ngôn ngữ theo thứ tự ưu tiên của gettext: LANGUAGE (danh sách "vi:en"), LC_ALL, LC_MESSAGES, LANG.
    public static func preferredLanguages(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        var codes: [String] = []
        if let list = environment["LANGUAGE"], !list.isEmpty {
            codes += list.split(separator: ":").map(String.init)
        }
        for name in ["LC_ALL", "LC_MESSAGES", "LANG"] {
            if let value = environment[name], !value.isEmpty {
                codes.append(value)
                break
            }
        }
        // "vi_VN.UTF-8@euro" → "vi"
        var seen = Set<String>()
        return codes.compactMap { code -> String? in
            let base = code.split(whereSeparator: { "_.@-".contains($0) }).first.map { String($0).lowercased() } ?? ""
            guard !base.isEmpty, base != "c", base != "posix" else { return nil }
            return seen.insert(base).inserted ? base : nil
        }
    }
}
