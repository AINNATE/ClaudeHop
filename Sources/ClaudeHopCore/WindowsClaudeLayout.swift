import Foundation

// Claude Desktop trên Windows có hai kiểu cài:
// - Squirrel (bộ cài .exe cũ): %LOCALAPPDATA%\AnthropicClaude\claude.exe (stub) và
//   %LOCALAPPDATA%\AnthropicClaude\app-<version>\claude.exe; dữ liệu ở %APPDATA%\Claude.
// - MSIX (Microsoft Store / bộ cài mới): C:\Program Files\WindowsApps\Claude_<ver>_x64__<publisher>\…;
//   %APPDATA% bị ảo hoá nên dữ liệu thường nằm ở
//   %LOCALAPPDATA%\Packages\Claude_<publisher>\LocalCache\Roaming\Claude.
//
// Phần này chỉ dùng Foundation và không gọi Win32, để chạy test được trên mọi nền tảng.
// Mọi đường dẫn là chuỗi kiểu Windows (dấu "\" hoặc "/" đều được).
public enum WindowsClaudeLayout {
    public static let executableName = "claude.exe"
    public static let squirrelFolderName = "AnthropicClaude"

    // MARK: - Squirrel

    public static func squirrelRoot(localAppData: URL) -> URL {
        localAppData.appendingPathComponent(squirrelFolderName, isDirectory: true)
    }

    // claude.exe trong thư mục app-<version> mới nhất; không có thì dùng stub ở gốc (stub tự chọn
    // bản mới nhất nhưng không chắc chuyển tiếp tham số dòng lệnh).
    public static func squirrelExecutable(root: URL, fileManager: FileManager = .default) -> URL? {
        let entries = (try? fileManager.contentsOfDirectory(atPath: root.path)) ?? []
        let versions = entries.compactMap { name -> (String, URL)? in
            guard name.lowercased().hasPrefix("app-") else { return nil }
            let exe = root.appendingPathComponent(name, isDirectory: true).appendingPathComponent(executableName)
            guard fileManager.fileExists(atPath: exe.path) else { return nil }
            return (String(name.dropFirst(4)), exe)
        }
        if let newest = versions.max(by: { compareVersions($0.0, $1.0) == .orderedAscending }) {
            return newest.1
        }
        let stub = root.appendingPathComponent(executableName)
        return fileManager.fileExists(atPath: stub.path) ? stub : nil
    }

    // So version kiểu "1.2.10" > "1.2.9"; phần không phải số so như chuỗi.
    public static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = lhs.split(whereSeparator: { $0 == "." || $0 == "-" })
        let right = rhs.split(whereSeparator: { $0 == "." || $0 == "-" })
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? String(left[index]) : "0"
            let b = index < right.count ? String(right[index]) : "0"
            if let x = Int(a), let y = Int(b) {
                if x != y { return x < y ? .orderedAscending : .orderedDescending }
            } else if a != b {
                return a < b ? .orderedAscending : .orderedDescending
            }
        }
        return .orderedSame
    }

    // MARK: - MSIX

    // Tên package family của Claude: "Claude_<publisherId>" (hoặc "<Vendor>.Claude_<publisherId>").
    public static func isClaudePackageFamily(_ name: String) -> Bool {
        let parts = name.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty else { return false }
        let packageName = parts[0].lowercased()
        return packageName == "claude" || packageName.hasSuffix(".claude") || packageName == "anthropicclaude"
    }

    // Thư mục %LOCALAPPDATA%\Packages\<family> của Claude (mỗi bản cài MSIX một thư mục).
    public static func packageDirectories(localAppData: URL, fileManager: FileManager = .default) -> [URL] {
        let packages = localAppData.appendingPathComponent("Packages", isDirectory: true)
        let entries = (try? fileManager.contentsOfDirectory(atPath: packages.path)) ?? []
        return entries.filter(isClaudePackageFamily).sorted().map {
            packages.appendingPathComponent($0, isDirectory: true)
        }
    }

    public static func packagedDataDirectory(package: URL) -> URL {
        package.appendingPathComponent("LocalCache", isDirectory: true)
            .appendingPathComponent("Roaming", isDirectory: true)
            .appendingPathComponent("Claude", isDirectory: true)
    }

    // Id của <Application> trong AppxManifest.xml (để mở qua shell:AppsFolder\<family>!<id>).
    public static func applicationID(fromManifest xml: String) -> String? {
        guard let range = xml.range(of: "<Application ") else { return nil }
        let rest = xml[range.upperBound...]
        guard let close = rest.firstIndex(of: ">") else { return nil }
        let attributes = rest[..<close]
        guard let idRange = attributes.range(of: "Id=\"") else { return nil }
        let value = attributes[idRange.upperBound...]
        guard let end = value.firstIndex(of: "\"") else { return nil }
        let id = String(value[..<end])
        return id.isEmpty ? nil : id
    }

    // "C:\Program Files\WindowsApps\Claude_1.0.0.0_x64__abc\app\claude.exe" → "Claude_abc".
    public static func packageFamily(fromImagePath path: String) -> String? {
        let components = normalizedComponents(path)
        guard let index = components.firstIndex(of: "windowsapps"), index + 1 < components.count else { return nil }
        let original = path.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init)
        guard index + 1 < original.count else { return nil }
        let fullName = original[index + 1]
        // PackageFullName = <Name>_<Version>_<Arch>_<ResourceId>_<PublisherId>
        let parts = fullName.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == 5 else { return nil }
        let family = "\(parts[0])_\(parts[4])"
        return isClaudePackageFamily(family) ? family : nil
    }

    // MARK: - Data directory

    // Thư mục dữ liệu mặc định của Claude: %APPDATA%\Claude nếu có dữ liệu ở đó, không thì thư mục
    // của bản MSIX (LocalCache\Roaming\Claude) có config.json, cuối cùng vẫn là %APPDATA%\Claude.
    public static func dataDirectory(appData: URL, localAppData: URL?, fileManager: FileManager = .default) -> URL {
        let roaming = appData.appendingPathComponent("Claude", isDirectory: true)
        func hasConfig(_ url: URL) -> Bool {
            fileManager.fileExists(atPath: url.appendingPathComponent("config.json").path)
        }
        if hasConfig(roaming) { return roaming }
        guard let localAppData else { return roaming }
        let packaged = packageDirectories(localAppData: localAppData, fileManager: fileManager).map(packagedDataDirectory)
        if let withConfig = packaged.first(where: hasConfig) { return withConfig }
        if !fileManager.fileExists(atPath: roaming.path),
           let existing = packaged.first(where: { fileManager.fileExists(atPath: $0.path) }) {
            return existing
        }
        return roaming
    }

    // MARK: - Processes

    // Ảnh exe là Claude Desktop (không phải claude.exe của Claude Code, thường ở ~\.local\bin).
    public static func isClaudeDesktopImage(_ path: String) -> Bool {
        let components = normalizedComponents(path)
        guard components.last == executableName else { return false }
        if components.contains(squirrelFolderName.lowercased()) { return true }
        return packageFamily(fromImagePath: path) != nil
    }

    // Process chính của Electron không có --type=… (renderer, gpu-process, utility… đều có).
    public static func isMainProcess(arguments: [String]) -> Bool {
        !arguments.dropFirst().contains { $0.hasPrefix("--type=") }
    }

    // Giá trị --user-data-dir=… (hoặc "--user-data-dir <dir>") trong dòng lệnh, nếu có.
    public static func userDataDirectory(arguments: [String]) -> String? {
        let key = "--user-data-dir"
        for (index, argument) in arguments.enumerated() {
            if argument.hasPrefix(key + "=") { return String(argument.dropFirst(key.count + 1)) }
            if argument == key, index + 1 < arguments.count { return arguments[index + 1] }
        }
        return nil
    }

    // Process dùng đúng thư mục dữ liệu ClaudeHop đang quản lý: không có --user-data-dir nghĩa là
    // thư mục mặc định; có thì so đường dẫn (không phân biệt hoa thường, bỏ "\" cuối).
    public static func usesDataDirectory(arguments: [String], dataDirectory: String, defaultDataDirectory: String) -> Bool {
        let used = userDataDirectory(arguments: arguments) ?? defaultDataDirectory
        return samePath(used, dataDirectory)
    }

    public static func samePath(_ lhs: String, _ rhs: String) -> Bool {
        normalizedComponents(lhs) == normalizedComponents(rhs)
    }

    // Tách dòng lệnh theo đúng quy tắc của CommandLineToArgvW / CRT của MSVC:
    // 2n "\" + '"' → n "\" và mở/đóng ngoặc; 2n+1 "\" + '"' → n "\" và '"' thật; "\" không đứng trước '"'
    // giữ nguyên; '""' trong ngoặc → '"'. Tham số đầu (đường dẫn exe) chỉ xét ngoặc, không xét "\".
    public static func splitCommandLine(_ line: String) -> [String] {
        let chars = Array(line)
        var arguments: [String] = []
        var index = 0

        // argv[0]
        var first = ""
        if index < chars.count, chars[index] == "\"" {
            index += 1
            while index < chars.count, chars[index] != "\"" { first.append(chars[index]); index += 1 }
            if index < chars.count { index += 1 }
        } else {
            while index < chars.count, chars[index] != " ", chars[index] != "\t" { first.append(chars[index]); index += 1 }
        }
        if !chars.isEmpty { arguments.append(first) }

        while true {
            while index < chars.count, chars[index] == " " || chars[index] == "\t" { index += 1 }
            guard index < chars.count else { break }
            var current = ""
            var inQuotes = false
            while index < chars.count {
                let ch = chars[index]
                if (ch == " " || ch == "\t") && !inQuotes { break }
                if ch == "\\" {
                    var slashes = 0
                    while index < chars.count, chars[index] == "\\" { slashes += 1; index += 1 }
                    if index < chars.count, chars[index] == "\"" {
                        current += String(repeating: "\\", count: slashes / 2)
                        if slashes % 2 == 1 {
                            current.append("\"")
                            index += 1
                        }
                    } else {
                        current += String(repeating: "\\", count: slashes)
                    }
                    continue
                }
                if ch == "\"" {
                    if inQuotes, index + 1 < chars.count, chars[index + 1] == "\"" {
                        current.append("\"")
                        index += 2
                        continue
                    }
                    inQuotes.toggle()
                    index += 1
                    continue
                }
                current.append(ch)
                index += 1
            }
            arguments.append(current)
        }
        return arguments
    }

    // Ghép một tham số để truyền qua dòng lệnh Windows (ngược với splitCommandLine).
    public static func quoteArgument(_ argument: String) -> String {
        guard argument.isEmpty || argument.contains(where: { $0 == " " || $0 == "\t" || $0 == "\"" }) else {
            return argument
        }
        var result = "\""
        var slashes = 0
        for ch in argument {
            if ch == "\\" {
                slashes += 1
                continue
            }
            if ch == "\"" {
                result += String(repeating: "\\", count: slashes * 2 + 1) + "\""
            } else {
                result += String(repeating: "\\", count: slashes) + String(ch)
            }
            slashes = 0
        }
        result += String(repeating: "\\", count: slashes * 2) + "\""
        return result
    }

    // "/C:/dir/file" hoặc "C:/dir/file" → "C:\\dir\\file" (Foundation trên Windows có thể trả dấu "/").
    public static func nativePath(_ path: String) -> String {
        var result = path.replacingOccurrences(of: "/", with: "\\")
        let chars = Array(result)
        if chars.count > 2, chars[0] == "\\", chars[2] == ":", chars[1].isLetter {
            result.removeFirst()
        }
        return result
    }

    // Các thành phần đường dẫn đã chữ thường, bỏ "\\?\", "." và phần rỗng.
    static func normalizedComponents(_ path: String) -> [String] {
        var text = path
        if text.hasPrefix("\\\\?\\") { text = String(text.dropFirst(4)) }
        return text.lowercased()
            .split(whereSeparator: { $0 == "\\" || $0 == "/" })
            .map(String.init)
            .filter { $0 != "." && !$0.isEmpty }
    }
}
