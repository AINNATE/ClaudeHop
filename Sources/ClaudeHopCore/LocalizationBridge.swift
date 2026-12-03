import Foundation

// L() trong Localization.swift là internal của ClaudeHopCore; app và CLI gọi chuỗi dịch qua đây.
// Ngôn ngữ (theo hệ thống hoặc do người dùng chọn) do Localization quyết trên mọi nền tảng; trên
// Linux/Windows nó lấy ngôn ngữ hệ thống từ EnvironmentLocalization bên dưới.
public func localizedString(_ key: String) -> String {
    L(key)
}

// Trên Linux/Windows, Foundation (swift-corelibs) tìm thấy <lang>.lproj cạnh binary nhưng không lấy
// ngôn ngữ từ LANG/LANGUAGE (Locale.preferredLanguages luôn là "en"), nên NSLocalizedString luôn trả
// bản tiếng Anh. Ở đây tự chọn ngôn ngữ theo biến môi trường kiểu POSIX rồi đọc bảng dịch đó.
// Lưu ý: Bundle.developmentLocalization làm crash corelibs Foundation, đừng gọi.
public enum EnvironmentLocalization {
    public static let table: [String: String] = load(languages: preferredLanguages())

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

    static func load(languages: [String], bundle: Bundle = .main) -> [String: String] {
        for language in languages {
            // Tiếng Anh là ngôn ngữ của key: không cần bảng.
            if language == "en" { return [:] }
            guard let path = bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language),
                  let data = FileManager.default.contents(atPath: path),
                  let table = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: String]
            else { continue }
            return table
        }
        return [:]
    }
}
