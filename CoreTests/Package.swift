// swift-tools-version: 6.0
// Test harness for KendoFruit's pure-Swift game logic.
// Sources/KendoCore is a symlink to ../KendoFruit/Core, so the app and the tests compile the same files.
import PackageDescription

let package = Package(
    name: "KendoCore",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "KendoCore", path: "Sources/KendoCore"),
        .testTarget(name: "KendoCoreTests", dependencies: ["KendoCore"], path: "Tests/KendoCoreTests"),
    ]
)
