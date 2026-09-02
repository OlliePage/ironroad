// swift-tools-version: 6.1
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
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.0.0")
    ],
    targets: [
        // Shared between server and app. No dependencies, deliberately — this
        // is the maths that must never diverge between the two.
        .target(name: "FitnessXPCore"),

        // Small dependency-free policies used by the Apple app's serialized
        // Energy refresh loop. The Xcode targets compile the same shared source
        // directly; this target exists so orchestration regressions run under
        // SwiftPM without requiring HealthKit or a simulator.
        .target(
            name: "FitnessXPAppOrchestration",
            dependencies: ["FitnessXPCore"],
            path: "Apps/Shared/Orchestration"
        ),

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
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle")
            ]
        ),

        // Server only. SQLite behind the store protocols, isolated in its own
        // target so changing persistence later touches one place.
        .target(
            name: "FitnessXPPersistence",
            dependencies: [
                "FitnessXPCore",
                "FitnessXPServer",
                "HevyKit",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),

        // The deployable artifact. Deliberately thin: everything worth testing
        // lives in `FitnessXPServer`, so this only reads configuration from the
        // environment and starts the service.
        .executableTarget(
            name: "fitness-xp-server",
            dependencies: [
                "FitnessXPServer",
                "FitnessXPPersistence",
                "HevyKit",
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log")
            ]
        ),

        .testTarget(name: "FitnessXPCoreTests", dependencies: ["FitnessXPCore"]),
        .testTarget(
            name: "FitnessXPAppOrchestrationTests",
            dependencies: ["FitnessXPAppOrchestration", "FitnessXPCore"]
        ),
        .testTarget(name: "HevyKitTests", dependencies: ["HevyKit"]),
        .testTarget(
            name: "FitnessXPPersistenceTests",
            dependencies: [
                "FitnessXPPersistence",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "FitnessXPServerTests",
            dependencies: [
                "FitnessXPServer",
                .product(name: "HummingbirdTesting", package: "hummingbird")
            ]
        )
    ]
)
