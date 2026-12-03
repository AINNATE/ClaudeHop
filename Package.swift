// swift-tools-version:5.10
import PackageDescription

// ClaudeHopCore: phần dùng chung, chỉ cần Foundation (macOS / Linux / Windows).
// ClaudeHopCLI + ClaudeHopCommand: CLI `claudehop` dùng chung cho mọi nền tảng (lớp nền trên Linux/Windows).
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
// Trên macOS (ổ đĩa không phân biệt hoa thường) file `claudehop` trùng với app `ClaudeHop`, nên CLI
// mang tên `claudehop-cli`; trên Linux/Windows là `claudehop`.
#if os(macOS)
products.append(.executable(name: "claudehop-cli", targets: ["ClaudeHopCommand"]))
#else
products.append(.executable(name: "claudehop", targets: ["ClaudeHopCommand"]))
#endif

// CLI trên Windows thoát/mở Claude qua WindowsClaudeApp (target ClaudeHopWindows, chỉ có trên Windows).
var cliDependencies: [Target.Dependency] = ["ClaudeHopCore"]
#if os(Windows)
cliDependencies.append("ClaudeHopWindows")
#endif

var targets: [Target] = [
    .target(
        name: "ClaudeHopCore",
        dependencies: coreDependencies,
        path: "Sources/ClaudeHopCore"
    ),
    .target(
        name: "ClaudeHopCLI",
        dependencies: cliDependencies,
        path: "Sources/ClaudeHopCLI"
    ),
    .executableTarget(
        name: "ClaudeHopCommand",
        dependencies: ["ClaudeHopCLI"],
        path: "Sources/ClaudeHopCommand"
    ),
    .testTarget(
        name: "ClaudeHopCoreTests",
        // Test ký gói bằng Ed25519: swift-crypto ngoài macOS, như core.
        dependencies: ["ClaudeHopCore", "ClaudeHopCLI"] + coreDependencies,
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
