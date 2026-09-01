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
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0")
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
        .target(
            name: "FitnessXPServer",
            dependencies: [
                "FitnessXPCore",
                "HevyKit",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log")
            ]
        ),

        // The deployable artifact. Deliberately thin: everything worth testing
        // lives in `FitnessXPServer`, so this only reads configuration from the
        // environment and starts the service.
        .executableTarget(
            name: "fitness-xp-server",
            dependencies: [
                "FitnessXPServer",
                "HevyKit",
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log")
            ]
        ),

        .testTarget(name: "FitnessXPCoreTests", dependencies: ["FitnessXPCore"]),
        .testTarget(name: "HevyKitTests", dependencies: ["HevyKit"]),
        .testTarget(
            name: "FitnessXPServerTests",
            dependencies: [
                "FitnessXPServer",
                .product(name: "HummingbirdTesting", package: "hummingbird")
            ]
        )
    ]
)
