// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "swift-universe",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SwiftUniverseCore", targets: ["SwiftUniverseCore"]),
        .executable(name: "swift-universe", targets: ["SwiftUniverseCLI"])
    ],
    targets: [
        .target(name: "SwiftUniverseCore"),
        .executableTarget(name: "SwiftUniverseCLI", dependencies: ["SwiftUniverseCore"])
    ]
)
