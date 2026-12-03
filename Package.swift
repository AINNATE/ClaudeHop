// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ClaudeHop",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClaudeHop",
            path: "Sources/ClaudeHop"
        ),
        .testTarget(
            name: "ClaudeHopTests",
            dependencies: ["ClaudeHop"],
            path: "Tests/ClaudeHopTests"
        ),
    ]
)
