import Foundation

// Ngôn ngữ giao diện do người dùng chọn trong app (Settings ▸ Language), không theo ngôn ngữ hệ thống.
// Chỉ dùng Foundation để bản Linux/Windows dùng chung: bản dịch đọc thẳng từ
// `<lang>.lproj/Localizable.strings` (key là bản tiếng Anh) bằng parser riêng, không qua
// NSLocalizedString/Bundle vốn luôn chọn theo ngôn ngữ của hệ điều hành.

public enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case vietnamese = "vi"

    public static let `default`: AppLanguage = .english

    // Tên hiển thị bằng chính ngôn ngữ đó, không dịch, để ai cũng nhận ra ngôn ngữ của mình.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .vietnamese: return "Tiếng Việt"
        }
    }
}

// NSObject: NotificationCenter của swift-corelibs-foundation (Linux/Windows) chỉ lọc observer theo
// `object:` khi object là NSObject, nên observer đăng ký với `object: Localization.shared` sẽ không
// nhận được thông báo nếu đây là class Swift thuần.
public final class Localization: NSObject, @unchecked Sendable {
    public static let shared = Localization()

    // Gửi sau khi đổi ngôn ngữ để giao diện đang mở vẽ lại chữ (object là Localization vừa đổi).
    public static let languageDidChangeNotification = Notification.Name("ClaudeHopLanguageDidChange")
    public static let languageKey = "appLanguage"
    // Thư mục chứa các `<lang>.lproj`, dùng cho bản Linux/Windows và khi chạy từ `swift run`.
    public static let resourcesEnvironmentKey = "CLAUDEHOP_RESOURCES_DIR"

    private let defaults: UserDefaults
    private let resourceDirectories: [URL]
    private let lock = NSLock()
    private var cachedLanguage: AppLanguage?
    private var tables: [AppLanguage: [String: String]] = [:]

    public init(defaults: UserDefaults = .standard, resourceDirectories: [URL]? = nil) {
        self.defaults = defaults
        self.resourceDirectories = resourceDirectories ?? Self.defaultResourceDirectories()
        super.init()
    }

    // Lưu theo từng máy (UserDefaults), mặc định English bất kể ngôn ngữ hệ thống.
    public var language: AppLanguage {
        get {
            lock.lock(); defer { lock.unlock() }
            if let cachedLanguage { return cachedLanguage }
            let stored = defaults.string(forKey: Self.languageKey).flatMap(AppLanguage.init(rawValue:))
            let language = stored ?? .default
            cachedLanguage = language
            return language
        }
        set {
            lock.lock()
            let changed = cachedLanguage != newValue
                || defaults.string(forKey: Self.languageKey) != newValue.rawValue
            defaults.set(newValue.rawValue, forKey: Self.languageKey)
            cachedLanguage = newValue
            lock.unlock()
            if changed {
                NotificationCenter.default.post(name: Self.languageDidChangeNotification, object: self)
            }
        }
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
