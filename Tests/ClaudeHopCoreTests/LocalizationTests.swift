import XCTest
@testable import ClaudeHopCore

final class LocalizationTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let resourcesDirectory = repoRoot.appendingPathComponent("Resources", isDirectory: true)
    private static let sourcesDirectory = repoRoot.appendingPathComponent("Sources", isDirectory: true)

    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ClaudeHopLocalizationTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeLocalization() -> Localization {
        Localization(defaults: defaults, resourceDirectories: [Self.resourcesDirectory])
    }

    // MARK: - Choosing the language

    func testDefaultsToEnglishWhenNothingIsStored() {
        let localization = makeLocalization()
        XCTAssertEqual(localization.language, .english)
        XCTAssertEqual(localization.string("Cancel"), "Cancel")
    }

    func testChoosingVietnameseTranslatesAndPersists() {
        let localization = makeLocalization()
        localization.language = .vietnamese
        XCTAssertEqual(localization.string("Cancel"), "Huỷ")
        XCTAssertEqual(defaults.string(forKey: Localization.languageKey), "vi")

        // Lần mở app sau đọc lại lựa chọn đã lưu.
        let reopened = makeLocalization()
        XCTAssertEqual(reopened.language, .vietnamese)
        XCTAssertEqual(reopened.string("Language"), "Ngôn ngữ")
    }

    func testSwitchingBackToEnglishAppliesImmediately() {
        let localization = makeLocalization()
        localization.language = .vietnamese
        XCTAssertEqual(localization.string("Settings"), "Cài đặt")
        localization.language = .english
        XCTAssertEqual(localization.string("Settings"), "Settings")
        XCTAssertEqual(defaults.string(forKey: Localization.languageKey), "en")
    }

    func testChangingLanguagePostsNotificationOnlyWhenItChanges() {
        let localization = makeLocalization()
        var posts = 0
        let observer = NotificationCenter.default.addObserver(
            forName: Localization.languageDidChangeNotification, object: localization, queue: nil
        ) { _ in posts += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        localization.language = .vietnamese
        localization.language = .vietnamese
        localization.language = .english
        XCTAssertEqual(posts, 2)
    }

    func testUnknownStoredLanguageFallsBackToEnglish() {
        defaults.set("fr", forKey: Localization.languageKey)
        XCTAssertEqual(makeLocalization().language, .english)
    }

    func testMissingTranslationOrTableFallsBackToEnglishKey() {
        let localization = makeLocalization()
        localization.language = .vietnamese
        XCTAssertEqual(localization.string("Not a real key"), "Not a real key")

        let noResources = Localization(defaults: defaults, resourceDirectories: [])
        XCTAssertEqual(noResources.string("Cancel"), "Cancel")
    }

    func testLocaleFollowsChosenLanguage() {
        let localization = makeLocalization()
        XCTAssertEqual(localization.locale.language.languageCode?.identifier, "en")
        localization.language = .vietnamese
        XCTAssertEqual(localization.locale.language.languageCode?.identifier, "vi")
    }

    // MARK: - .strings parser

    func testParserHandlesCommentsAndEscapes() {
        let text = """
        /* header comment */
        // line comment
        "Plain" = "Thường";
        "Quote \\"%@\\"?" = "Trích \\"%@\\"?";
        "Multi\\nline" /* inline */ = "Nhiều\\tdòng\\\\";
        "Unicode \\U00E9" = "\\u00E9";
        """
        let table = Localization.parseStrings(text)
        XCTAssertEqual(table["Plain"], "Thường")
        XCTAssertEqual(table["Quote \"%@\"?"], "Trích \"%@\"?")
        XCTAssertEqual(table["Multi\nline"], "Nhiều\tdòng\\")
        XCTAssertEqual(table["Unicode é"], "é")
        XCTAssertEqual(table.count, 4)
    }

    // MARK: - Translation coverage

    // Mọi L("…") trong Sources đều phải có bản tiếng Việt, và file dịch không có key thừa.
    func testEveryLocalizedKeyHasVietnameseTranslationAndNoStrayKeys() throws {
        let used = try Self.keysUsedInSources()
        XCTAssertFalse(used.isEmpty, "no L(\"…\") calls found under \(Self.sourcesDirectory.path)")
        let table = try Self.vietnameseTable()

        let missing = used.subtracting(table.keys).sorted()
        XCTAssertEqual(missing, [], "keys without a Vietnamese translation in vi.lproj/Localizable.strings")
        let stray = Set(table.keys).subtracting(used).sorted()
        XCTAssertEqual(stray, [], "keys in vi.lproj/Localizable.strings that no L(\"…\") call uses")
    }

    // Bản dịch phải giữ đúng các placeholder (%@, %d…) theo thứ tự, nếu không String(format:) sẽ hỏng.
    func testTranslationsKeepFormatSpecifiers() throws {
        let pattern = try NSRegularExpression(pattern: "%(?:\\d+\\$)?[-+ #0]*\\d*(?:\\.\\d+)?(?:l|ll|h|hh|q|z|t|j|L)?[@dDiuUxXoOfeEgGcCsSpaAF%]")
        func specifiers(_ text: String) -> [String] {
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .map { (text as NSString).substring(with: $0.range) }
        }
        for (key, value) in try Self.vietnameseTable() {
            XCTAssertEqual(specifiers(value), specifiers(key), "format specifiers differ for \"\(key)\"")
        }
    }

    private static func vietnameseTable() throws -> [String: String] {
        let url = resourcesDirectory.appendingPathComponent("vi.lproj/Localizable.strings")
        let text = try String(contentsOf: url, encoding: .utf8)
        let table = Localization.parseStrings(text)
        // Parser dừng ở dòng hỏng: số dòng có dạng `"…" = "…";` phải khớp số key đọc được.
        let entryLines = text.split(separator: "\n").filter { $0.hasPrefix("\"") }.count
        XCTAssertEqual(table.count, entryLines, "vi.lproj/Localizable.strings has a malformed or duplicate entry")
        return table
    }

    private static func keysUsedInSources() throws -> Set<String> {
        let literal = try NSRegularExpression(pattern: #"\bL\("((?:[^"\\]|\\.)*)"\)"#)
        // L( không theo sau bởi literal: bỏ qua phần khai báo `func L(_ key`, lời gọi chuyển tiếp `L(key)`
        // và chữ `L()` trong comment.
        let nonLiteral = try NSRegularExpression(pattern: #"\bL\((?!"|_ key|key\)|\))"#)
        var keys = Set<String>()
        let files = FileManager.default.enumerator(at: sourcesDirectory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            let matches = literal.matches(in: text, range: range)
            // L() với đối số không phải literal thì không kiểm tra được bản dịch.
            XCTAssertEqual(nonLiteral.numberOfMatches(in: text, range: range), 0,
                           "\(file.lastPathComponent) calls L() with a non-literal argument")
            for match in matches {
                keys.insert(Localization.unescape((text as NSString).substring(with: match.range(at: 1))))
            }
        }
        return keys
    }
}
