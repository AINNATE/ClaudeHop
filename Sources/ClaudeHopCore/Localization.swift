import Foundation

// Ngôn ngữ giao diện: theo hệ thống (mặc định) hoặc do người dùng chọn riêng trong app
// (Settings ▸ Language). Chỉ dùng Foundation để bản Linux/Windows dùng chung: bản dịch đọc thẳng từ
// `<lang>.lproj/Localizable.strings` (key là bản tiếng Anh) bằng parser riêng, không qua
// NSLocalizedString/Bundle.

public enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case vietnamese = "vi"

    // Dùng khi hệ thống không có ngôn ngữ nào app hỗ trợ.
    public static let `default`: AppLanguage = .english

    // Tên hiển thị bằng chính ngôn ngữ đó, không dịch, để ai cũng nhận ra ngôn ngữ của mình.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .vietnamese: return "Tiếng Việt"
        }
    }

    // "vi-VN", "vi_VN.UTF-8", "zh-Hans-CN" → so theo phần mã ngôn ngữ đầu tiên.
    public init?(languageCode code: String) {
        let base = code.split(whereSeparator: { "-_.@".contains($0) }).first.map { $0.lowercased() } ?? ""
        self.init(rawValue: base)
    }
}

// Lựa chọn lưu trong UserDefaults (key `appLanguage`): "system" hoặc mã ngôn ngữ. Chưa lưu gì thì là
// `.system`; giá trị "en"/"vi" từ bản trước (chỉ có khi người dùng đã tự chọn) được giữ nguyên.
public enum LanguagePreference: Equatable, Sendable {
    case system
    case fixed(AppLanguage)

    public static let allCases: [LanguagePreference] = [.system] + AppLanguage.allCases.map(LanguagePreference.fixed)

    public static let systemRawValue = "system"

    public init(rawValue: String?) {
        if let rawValue, let language = AppLanguage(rawValue: rawValue) {
            self = .fixed(language)
        } else {
            self = .system
        }
    }

    public var rawValue: String {
        switch self {
        case .system: return Self.systemRawValue
        case .fixed(let language): return language.rawValue
        }
    }

    // Ngôn ngữ thật sự dùng: ngôn ngữ đã chọn, hoặc ngôn ngữ đầu tiên trong danh sách ưu tiên của
    // hệ thống mà app hỗ trợ, không có thì English.
    public func resolve(systemLanguages: [String]) -> AppLanguage {
        switch self {
        case .fixed(let language):
            return language
        case .system:
            return systemLanguages.lazy.compactMap(AppLanguage.init(languageCode:)).first ?? .default
        }
    }
}

// NSObject: NotificationCenter của swift-corelibs-foundation (Linux/Windows) chỉ lọc observer theo
// `object:` khi object là NSObject, nên observer đăng ký với `object: Localization.shared` sẽ không
// nhận được thông báo nếu đây là class Swift thuần.
public final class Localization: NSObject, @unchecked Sendable {
    public static let shared = Localization(defaults: sharedDefaults)

    // Nơi lưu lựa chọn ngôn ngữ. Trên Windows, UserDefaults.standard của swift-corelibs là một file
    // riêng cho từng exe (%LOCALAPPDATA%\<tên exe>.plist), nên tray và CLI dùng chung suite "ClaudeHop"
    // (%LOCALAPPDATA%\ClaudeHop.plist) để CLI theo lựa chọn trong tray. Ở đó không tự ghi ra đĩa khi
    // thoát: bên đổi lựa chọn phải gọi synchronize().
    public static let sharedDefaults: UserDefaults = {
        #if os(Windows)
        return UserDefaults(suiteName: "ClaudeHop") ?? .standard
        #else
        return .standard
        #endif
    }()

    // Gửi sau khi đổi lựa chọn ngôn ngữ để giao diện đang mở vẽ lại chữ (object là Localization vừa đổi).
    public static let languageDidChangeNotification = Notification.Name("ClaudeHopLanguageDidChange")
    public static let languageKey = "appLanguage"
    // Thư mục chứa các `<lang>.lproj`, dùng cho bản Linux/Windows và khi chạy từ `swift run`.
    public static let resourcesEnvironmentKey = "CLAUDEHOP_RESOURCES_DIR"

    private let defaults: UserDefaults
    private let resourceDirectories: [URL]
    private let systemLanguages: @Sendable () -> [String]
    private let lock = NSLock()
    private var cachedPreference: LanguagePreference?
    private var cachedLanguage: AppLanguage?
    private var tables: [AppLanguage: [String: String]] = [:]

    // `systemLanguages`: danh sách mã ngôn ngữ ưu tiên của hệ thống (test truyền danh sách giả).
    public init(defaults: UserDefaults = .standard, resourceDirectories: [URL]? = nil,
                systemLanguages: @escaping @Sendable () -> [String] = Localization.systemLanguages) {
        self.defaults = defaults
        self.resourceDirectories = resourceDirectories ?? Self.defaultResourceDirectories()
        self.systemLanguages = systemLanguages
        super.init()
    }

    // Danh sách ngôn ngữ ưu tiên của hệ điều hành, theo từng nền tảng.
    public static func systemLanguages() -> [String] {
        #if canImport(Darwin)
        return Locale.preferredLanguages
        #elseif os(Windows)
        // Windows thường không đặt LANG: nối thêm ngôn ngữ giao diện của người dùng
        // (GetUserDefaultUILanguage, EnvironmentLocalization.systemLanguages() của bản Windows).
        return EnvironmentLocalization.preferredLanguages() + EnvironmentLocalization.systemLanguages()
        #else
        // corelibs Foundation bỏ qua LANG (Locale.preferredLanguages luôn là "en"): tự đọc
        // LANGUAGE, rồi LC_ALL/LC_MESSAGES/LANG như gettext.
        return EnvironmentLocalization.preferredLanguages()
        #endif
    }

    // Lựa chọn của người dùng, lưu theo từng máy (UserDefaults); mặc định theo hệ thống.
    public var preference: LanguagePreference {
        get {
            lock.lock(); defer { lock.unlock() }
            return storedPreference()
        }
        set {
            lock.lock()
            let changed = storedPreference() != newValue
                || defaults.string(forKey: Self.languageKey) != newValue.rawValue
            defaults.set(newValue.rawValue, forKey: Self.languageKey)
            cachedPreference = newValue
            cachedLanguage = nil
            lock.unlock()
            if changed {
                NotificationCenter.default.post(name: Self.languageDidChangeNotification, object: self)
            }
        }
    }

    // Ngôn ngữ đang hiển thị (đã quy lựa chọn "theo hệ thống" ra ngôn ngữ cụ thể).
    public var language: AppLanguage {
        lock.lock(); defer { lock.unlock() }
        if let cachedLanguage { return cachedLanguage }
        let language = storedPreference().resolve(systemLanguages: systemLanguages())
        cachedLanguage = language
        return language
    }

    // Gọi khi đang giữ lock.
    private func storedPreference() -> LanguagePreference {
        if let cachedPreference { return cachedPreference }
        let preference = LanguagePreference(rawValue: defaults.string(forKey: Self.languageKey))
        cachedPreference = preference
        return preference
    }

    // Locale cho định dạng ngày giờ khớp ngôn ngữ đã chọn, giữ vùng (region) của hệ thống.
    public var locale: Locale {
        var identifier = language.rawValue
        if let region = Locale.current.region?.identifier { identifier += "_" + region }
        return Locale(identifier: identifier)
    }

    public func string(_ key: String) -> String {
        string(key, in: language)
    }

    // Thiếu bản dịch thì trả về chính key (bản tiếng Anh).
    public func string(_ key: String, in language: AppLanguage) -> String {
        guard language != .english else { return key }
        return table(for: language)[key] ?? key
    }

    public func table(for language: AppLanguage) -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let table = tables[language] { return table }
        let table = Self.loadTable(language: language, from: resourceDirectories)
        tables[language] = table
        return table
    }

    // MARK: - Loading

    private static func loadTable(language: AppLanguage, from directories: [URL]) -> [String: String] {
        for directory in directories {
            let url = directory
                .appendingPathComponent(language.rawValue + ".lproj", isDirectory: true)
                .appendingPathComponent("Localizable.strings")
            guard let data = try? Data(contentsOf: url) else { continue }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? ""
            return parseStrings(text)
        }
        return [:]
    }

    private static func defaultResourceDirectories() -> [URL] {
        var directories: [URL] = []
        if let override = ProcessInfo.processInfo.environment[resourcesEnvironmentKey], !override.isEmpty {
            directories.append(URL(fileURLWithPath: override, isDirectory: true))
        }
        // macOS: ClaudeHop.app/Contents/Resources.
        if let resources = Bundle.main.resourceURL { directories.append(resources) }
        // Linux/Windows: cạnh file chạy hoặc trong thư mục Resources cạnh nó.
        let executableDirectory = URL(fileURLWithPath: CommandLine.arguments.first ?? "")
            .resolvingSymlinksInPath().deletingLastPathComponent()
        directories.append(executableDirectory)
        directories.append(executableDirectory.appendingPathComponent("Resources", isDirectory: true))
        return directories
    }

    // Parser cho định dạng .strings: `"key" = "value";`, comment `/* */` và `//`,
    // escape \" \\ \n \t \r \0 và \Uxxxx / \uxxxx. Dòng hỏng thì bỏ qua phần còn lại.
    public static func parseStrings(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var scanner = StringsScanner(Array(text.unicodeScalars))
        while true {
            scanner.skipWhitespaceAndComments()
            guard !scanner.isAtEnd else { break }
            guard let key = scanner.quotedString() else { break }
            scanner.skipWhitespaceAndComments()
            guard scanner.consume("=") else { break }
            scanner.skipWhitespaceAndComments()
            guard let value = scanner.quotedString() else { break }
            scanner.skipWhitespaceAndComments()
            guard scanner.consume(";") else { break }
            result[key] = value
        }
        return result
    }

    // Giải escape của literal (dùng chung cho .strings và test quét chuỗi trong mã Swift).
    public static func unescape(_ body: String) -> String {
        var scanner = StringsScanner(Array(("\"" + body + "\"").unicodeScalars))
        return scanner.quotedString() ?? body
    }
}

private struct StringsScanner {
    private let scalars: [Unicode.Scalar]
    private var index = 0

    init(_ scalars: [Unicode.Scalar]) { self.scalars = scalars }

    var isAtEnd: Bool { index >= scalars.count }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        index + offset < scalars.count ? scalars[index + offset] : nil
    }

    mutating func consume(_ character: Unicode.Scalar) -> Bool {
        guard peek() == character else { return false }
        index += 1
        return true
    }

    mutating func skipWhitespaceAndComments() {
        while let scalar = peek() {
            if scalar.properties.isWhitespace || scalar == "\u{FEFF}" {
                index += 1
            } else if scalar == "/", peek(1) == "*" {
                index += 2
                while !isAtEnd, !(peek() == "*" && peek(1) == "/") { index += 1 }
                index = min(index + 2, scalars.count)
            } else if scalar == "/", peek(1) == "/" {
                while let next = peek(), next != "\n" { index += 1 }
            } else {
                return
            }
        }
    }

    mutating func quotedString() -> String? {
        guard consume("\"") else { return nil }
        var result = String.UnicodeScalarView()
        while let scalar = peek() {
            index += 1
            switch scalar {
            case "\"":
                return String(result)
            case "\\":
                guard let escaped = peek() else { return nil }
                index += 1
                switch escaped {
                case "n": result.append("\n")
                case "t": result.append("\t")
                case "r": result.append("\r")
                case "0": result.append("\0")
                case "U", "u":
                    var hex = ""
                    while hex.count < 4, let digit = peek(), digit.properties.isASCIIHexDigit {
                        hex.unicodeScalars.append(digit)
                        index += 1
                    }
                    if let value = UInt32(hex, radix: 16), let decoded = Unicode.Scalar(value) {
                        result.append(decoded)
                    }
                default: result.append(escaped)
                }
            default:
                result.append(scalar)
            }
        }
        return nil
    }
}

// Chuỗi hiển thị theo ngôn ngữ đang chọn; key là bản tiếng Anh. Phần public (AppLanguage,
// Localization) để app/CLI/tray gọi được khi file này nằm trong module ClaudeHopCore.
func L(_ key: String) -> String {
    Localization.shared.string(key)
}
