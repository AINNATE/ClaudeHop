// swift-tools-version:5.10
import PackageDescription

// ClaudeHopCore: phần dùng chung, chỉ cần Foundation (macOS / Linux / Windows).
// ClaudeHop: app menu bar macOS (AppKit), chỉ khai báo khi build trên macOS.
// ClaudeHopWindows + ClaudeHopTray: bản Windows, chỉ khai báo khi build trên Windows.
//
// CryptoKit chỉ có trên nền tảng Apple: trên Linux/Windows core dùng swift-crypto (`import Crypto`).
// Dependency chỉ khai báo ngoài macOS để bản macOS không phải tải gói nào.

var dependencies: [Package.Dependency] = []
var coreDependencies: [Target.Dependency] = []
#if !os(macOS)
dependencies.append(.package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0"))
coreDependencies.append(.product(name: "Crypto", package: "swift-crypto"))
#endif

var products: [Product] = [
    .library(name: "ClaudeHopCore", targets: ["ClaudeHopCore"]),
]

var targets: [Target] = [
    .target(
        name: "ClaudeHopCore",
        dependencies: coreDependencies,
        path: "Sources/ClaudeHopCore"
    ),
    .testTarget(
        name: "ClaudeHopCoreTests",
        dependencies: ["ClaudeHopCore"],
        path: "Tests/ClaudeHopCoreTests"
    ),
]

// Windows: bộ điều khiển Claude Desktop (Win32) và app khay hệ thống ClaudeHopTray.exe.
// Tray chạy subsystem Windows (không mở cửa sổ console); main.swift định nghĩa `main` nên điểm vào
// là mainCRTStartup.
#if os(Windows)
products.append(.executable(name: "ClaudeHopTray", targets: ["ClaudeHopTray"]))
targets += [
    .target(
        name: "ClaudeHopWindows",
        dependencies: ["ClaudeHopCore"],
        path: "Sources/ClaudeHopWindows",
        linkerSettings: [.linkedLibrary("User32"), .linkedLibrary("Shell32")]
    ),
    .executableTarget(
        name: "ClaudeHopTray",
        dependencies: ["ClaudeHopCore", "ClaudeHopWindows"],
        path: "Sources/ClaudeHopTray",
        linkerSettings: [
            .linkedLibrary("User32"), .linkedLibrary("Shell32"), .linkedLibrary("Gdi32"),
            .linkedLibrary("Advapi32"), .linkedLibrary("Ole32"),
            .unsafeFlags(["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"]),
        ]
    ),
    .testTarget(
        name: "ClaudeHopWindowsTests",
        dependencies: ["ClaudeHopCore", "ClaudeHopWindows"],
        path: "Tests/ClaudeHopWindowsTests"
    ),
]
#endif

#if os(macOS)
products.append(.executable(name: "ClaudeHop", targets: ["ClaudeHop"]))
targets += [
    .executableTarget(
        name: "ClaudeHop",
        dependencies: ["ClaudeHopCore"],
        path: "Sources/ClaudeHop"
    ),
    .testTarget(
        name: "ClaudeHopTests",
        dependencies: ["ClaudeHop"],
        path: "Tests/ClaudeHopTests"
    ),
]
#endif

let package = Package(
    name: "ClaudeHop",
    platforms: [.macOS(.v13)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
