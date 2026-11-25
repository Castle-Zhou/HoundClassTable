// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HoundClassTable",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "HoundCore"
        ),
        .executableTarget(
            name: "HoundClassTable",
            dependencies: ["HoundCore"],
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "houndctl",
            dependencies: ["HoundCore"]
        ),
        .testTarget(
            name: "HoundCoreTests",
            dependencies: ["HoundCore"]
        ),
    ]
)
