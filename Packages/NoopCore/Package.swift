// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NoopCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "NoopCore", targets: ["NoopCore"]),
    ],
    targets: [
        .target(name: "NoopCore"),
        .testTarget(name: "NoopCoreTests", dependencies: ["NoopCore"]),
    ]
)
