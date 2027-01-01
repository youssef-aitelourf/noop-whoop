// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NoopCore",
    defaultLocalization: "fr",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "NoopCore", targets: ["NoopCore"]),
    ],
    targets: [
        .target(name: "NoopCore", resources: [.process("Resources")]),
        .testTarget(name: "NoopCoreTests", dependencies: ["NoopCore"], resources: [.copy("Fixtures")]),
    ]
)
