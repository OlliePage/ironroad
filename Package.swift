// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FitnessXP",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FitnessXPCore", targets: ["FitnessXPCore"]),
        .library(name: "HevyKit", targets: ["HevyKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.0")
    ],
    targets: [
        // Shared between server and app. No dependencies, deliberately — this
        // is the maths that must never diverge between the two.
        .target(name: "FitnessXPCore"),

        // Server only. The server holds the Hevy key so it never reaches the
        // device.
        .target(
            name: "HevyKit",
            dependencies: [
                "FitnessXPCore",
                .product(name: "AsyncHTTPClient", package: "async-http-client")
            ]
        ),
        // Server only. Webhook ingest.
        .target(name: "FitnessXPServer", dependencies: ["FitnessXPCore", "HevyKit"]),

        .testTarget(name: "FitnessXPCoreTests", dependencies: ["FitnessXPCore"]),
        .testTarget(name: "HevyKitTests", dependencies: ["HevyKit"]),
        .testTarget(name: "FitnessXPServerTests", dependencies: ["FitnessXPServer"])
    ]
)
