// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HoundClassTable",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "HoundCore"
        ),
        .target(
            name: "HoundWeb",
            dependencies: ["HoundCore"]
        ),
        .executableTarget(
            name: "HoundClassTable",
            dependencies: ["HoundCore", "HoundWeb"],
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
        .testTarget(
            name: "HoundWebTests",
            dependencies: ["HoundWeb", "HoundCore"]
        ),
    ]
)
