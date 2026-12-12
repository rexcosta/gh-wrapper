// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "gh-wrapper",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CommandRunning", targets: ["CommandRunning"]),
        .library(name: "GHWrapper", targets: ["GHWrapper"]),
        .library(name: "GitWrapper", targets: ["GitWrapper"]),
    ],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(name: "CommandRunning", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")]),
        .target(name: "GHWrapper", dependencies: ["CommandRunning"]),
        .target(name: "GitWrapper", dependencies: ["CommandRunning"]),
        .testTarget(name: "CommandRunningTests", dependencies: ["CommandRunning"]),
        .testTarget(name: "GHWrapperTests", dependencies: ["GHWrapper"], resources: [.copy("Fixtures")]),
        .testTarget(name: "GitWrapperTests", dependencies: ["GitWrapper", "CommandRunning"]),
    ]
)
