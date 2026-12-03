// swift-tools-version:5.10
import PackageDescription

// ClaudeHopCore: phần dùng chung, chỉ cần Foundation (macOS / Linux / Windows).
// ClaudeHop: app menu bar macOS (AppKit), chỉ khai báo khi build trên macOS.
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
