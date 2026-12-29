// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "Ironroad",
    platforms: [.macOS(.v14), .iOS(.v18), .watchOS(.v11)],
    products: [
        .library(name: "IronroadCore", targets: ["IronroadCore"]),
        .library(name: "HevyKit", targets: ["HevyKit"]),
        .library(name: "APNsKit", targets: ["APNsKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/kylebrowning/APNSwift.git", from: "7.0.0"),
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        // Checks Apple's signed note. Already in the graph through APNSwift;
        // 4.5.2 is the first release that refuses an RSA key under 2,048 bits
        // when it is given as plain numbers, which is how Apple publishes its own.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.5.2"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.0.0")
    ],
    targets: [
        // Shared between server and app. No dependencies, deliberately — this
        // is the maths that must never diverge between the two.
        .target(name: "IronroadCore", path: "game/sources/IronroadCore"),

        // The content pipeline: reads and writes the DataGrip-edited SQLite
        // file and generates the server/app's compiled built-in copy. Never
        // a dependency of ironroad-server (the server image ships only that
        // one binary) — only the offline tool below links it.
        .target(name: "IronroadContent", dependencies: ["IronroadCore", .product(name: "GRDB", package: "GRDB.swift")], path: "game/sources/IronroadContent"),
        .executableTarget(name: "ironroad-content", dependencies: ["IronroadContent"], path: "game/sources/ironroad-content"),

        // Offline experiments only. No production target depends on calibration.
        .target(name: "IronroadCalibration", dependencies: ["IronroadCore", "HevyKit"], path: "game/sources/IronroadCalibration",
                resources: [.copy("Resources/calibration-report.html")]),
        .executableTarget(name: "ironroad-calibrate", dependencies: ["IronroadCalibration"], path: "game/sources/ironroad-calibrate"),
        // Offline calibration report only (task T4 of the activity-scoring
        // Phase 1 plan): writes `ActivityCalibrationReport.render()` to a new
        // file. No production target depends on it either.
        .executableTarget(name: "ironroad-activity-calibrate", dependencies: ["IronroadCalibration"], path: "game/sources/ironroad-activity-calibrate"),
        // Offline too: writes `GearPacingReport.render()` to a new file.
        .executableTarget(name: "ironroad-gear-calibrate", dependencies: ["IronroadCalibration"], path: "game/sources/ironroad-gear-calibrate"),
        .testTarget(name: "IronroadCalibrationTests", dependencies: ["IronroadCalibration", "IronroadCore", "HevyKit"], path: "game/tests/IronroadCalibrationTests"),

        // Small dependency-free policies used by the Apple app's serialized
        // Energy refresh loop. The Xcode targets compile the same shared source
        // directly; this target exists so orchestration regressions run under
        // SwiftPM without requiring HealthKit or a simulator.
        .target(
            name: "IronroadAppOrchestration",
            dependencies: ["IronroadCore"],
            path: "app/sources/Shared/Orchestration"
        ),

        // Server only. The server holds the Hevy key so it never reaches the
        // device.
        .target(
            name: "HevyKit",
            dependencies: [
                "IronroadCore",
                .product(name: "AsyncHTTPClient", package: "async-http-client")
            ],
            path: "game/sources/HevyKit"
        ),
        // Server only. Webhook ingest.
        .target(
            name: "IronroadServer",
            dependencies: [
                "IronroadCore",
                "HevyKit",
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "CryptoExtras", package: "swift-crypto"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle")
            ],
            path: "game/sources/IronroadServer"
        ),

        // Server only. SQLite behind the store protocols, isolated in its own
        // target so changing persistence later touches one place.
        .target(
            name: "IronroadPersistence",
            dependencies: [
                "IronroadCore",
                "IronroadServer",
                "HevyKit",
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Logging", package: "swift-log")
            ],
            path: "game/sources/IronroadPersistence"
        ),

        // Server only. APNs transport and response classification stay behind
        // the repository-owned PushProvider boundary.
        .target(
            name: "APNsKit",
            dependencies: [
                "IronroadServer",
                .product(name: "APNS", package: "APNSwift"),
                .product(name: "APNSCore", package: "APNSwift"),
                .product(name: "Logging", package: "swift-log")
            ],
            path: "game/sources/APNsKit"
        ),

        // Server only. The one call to Apple that signing in needs, apart from
        // `HevyKit` because the test server may not name Hevy's address.
        .target(
            name: "AppleSignInKit",
            dependencies: [
                "IronroadServer",
                .product(name: "AsyncHTTPClient", package: "async-http-client")
            ],
            path: "game/sources/AppleSignInKit"
        ),

        // The deployable artifact. Deliberately thin: everything worth testing
        // lives in `IronroadServer`, so this only reads configuration from the
        // environment and starts the service.
        .executableTarget(
            name: "ironroad-server",
            dependencies: [
                "APNsKit",
                "AppleSignInKit",
                "IronroadCore",
                "IronroadServer",
                "IronroadPersistence",
                "HevyKit",
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle")
            ],
            path: "game/sources/ironroad-server"
        ),

        // QA only. The clock offset, fixture stash, /dev routes and the CLI's
        // grammar. A library so it can be unit-tested and so the server and
        // the CLI share one set of request and response types. Nothing in the
        // production dependency closure may depend on it.
        .target(
            name: "IronroadQA",
            dependencies: [
                "IronroadCore",
                "IronroadServer",
                "HevyKit",
                // For the stand-in that signs in made-up people.
                .product(name: "CryptoExtras", package: "swift-crypto"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log")
            ],
            path: "game/sources/IronroadQA"
        ),

        // QA only. Never named by the Dockerfile or CI's release build, so it
        // is never in the production image. Loopback and TLS only.
        .executableTarget(
            name: "ironroad-qa-server",
            dependencies: [
                "AppleSignInKit",
                "IronroadQA",
                "IronroadServer",
                "IronroadPersistence",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdTLS", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log")
            ],
            path: "game/sources/ironroad-qa-server"
        ),

        // QA only. Drives the QA server; the one command that touches Hevy
        // (`capture`) reads HEVY_API_KEY from the environment and never
        // writes it anywhere.
        .executableTarget(
            name: "ironroad-qa",
            dependencies: [
                "IronroadQA",
                "IronroadCore",
                "HevyKit",
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "HummingbirdTLS", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log"),
                // Only for `reset`'s exclusive-lock probe against qa.sqlite
                // (ResetCommand.swift's `attemptDatabaseProbe`) — a raw,
                // throwaway connection opened for one PRAGMA statement
                // (switch the journal mode away from WAL to test for a
                // holder; deliberately never switched back, since this
                // database is about to be deleted regardless — see
                // `attemptDatabaseProbe`'s own documentation), never through
                // `IronroadPersistence.IronroadDatabase`, which would run
                // migrations as a side effect of merely checking liveness.
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "game/sources/ironroad-qa"
        ),

        .testTarget(
            name: "IronroadCoreTests",
            // `CatalogueArtTests` reads the pictures with the content tool's scan.
            dependencies: ["IronroadCore", "IronroadContent"],
            path: "game/tests/IronroadCoreTests",
            // Read off disk by `PlayerTypographyScanTests`,
            // `HouseNumberCommaScanTests` and `PresentationScanTests` via
            // `#filePath`, not bundled.
            exclude: ["typography-allowlist.txt", "house-number-allowlist.txt", "presentation-allowlist.txt",
                      // A recorded rowing machine, read the same way by `MachineRecording`.
                      "Fixtures/machines",
                      // The run map's made-up routes, read by `MapRoutes` here and by the app's own tests.
                      "Fixtures/train-map",
                      // The bake's answers for the live traveller, read by `TravellerModels` in the app's own tests.
                      "Fixtures/avatar/live-traveller.json",
                      // What a Watch sends about gear, read by `WatchGearJourneyTests` and by the Watch app's own tests.
                      "Fixtures/watch-gear"],
            // Fixtures/ is a symlink to ../Fixtures: the fixture is shared
            // with the app's Xcode-based tests (Task 3), so it lives at the
            // repo-level game/tests/Fixtures/, not inside this target's own
            // directory; SwiftPM resource paths must resolve inside the
            // target, hence the symlink.
            resources: [.copy("Fixtures/avatar/golden-vectors.json")]
        ),
        .testTarget(
            name: "IronroadAppOrchestrationTests",
            dependencies: ["IronroadAppOrchestration", "IronroadCore"],
            path: "game/tests/IronroadAppOrchestrationTests"
        ),
        .testTarget(
            name: "IronroadContentTests",
            dependencies: ["IronroadContent", "IronroadCore"],
            path: "game/tests/IronroadContentTests",
            // Read off disk by `ItemCatalogFixtureTests` via `#filePath`, not bundled.
            exclude: ["Fixtures"]
        ),
        .testTarget(name: "HevyKitTests", dependencies: ["HevyKit"], path: "game/tests/HevyKitTests"),
        // Keeps the database tests quick on Linux. No product depends on it.
        .target(name: "QuietSQLite", path: "game/tests/QuietSQLite", linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(
            name: "IronroadPersistenceTests",
            dependencies: [
                "IronroadPersistence",
                "QuietSQLite",
                .product(name: "HummingbirdTesting", package: "hummingbird"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Logging", package: "swift-log")
            ],
            path: "game/tests/IronroadPersistenceTests"
        ),
        .testTarget(
            name: "IronroadServerTests",
            dependencies: [
                "IronroadServer",
                // Only `ShopRouteTests`' end-to-end overflow-guard test needs
                // the real `SQLiteShopStore`: a fake store cannot exercise the
                // quantity guard the fix actually lives behind
                // (`SQLiteShopStore.perform`), so that one test wires the
                // production store into the router over an in-memory database.
                "IronroadPersistence",
                // The sign-in tests make a key pair to stand in for Apple's.
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "CryptoExtras", package: "swift-crypto"),
                .product(name: "HummingbirdTesting", package: "hummingbird")
            ],
            path: "game/tests/IronroadServerTests"
        ),
        .testTarget(
            name: "IronroadQATests",
            dependencies: [
                "IronroadQA",
                "IronroadServer",
                "IronroadPersistence",
                "IronroadAppOrchestration",
                "HevyKit",
                .product(name: "HummingbirdTesting", package: "hummingbird"),
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "game/tests/IronroadQATests",
            // The committed fight fixture (`FightFixtureGoldenTests`) is
            // located at build time via `#filePath`, not read out of the
            // resource bundle SwiftPM would otherwise build for a `.copy`
            // declaration — declared here only so this directory is
            // recognised as intentional content rather than warned about as
            // "unhandled" on every build.
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "AppleSignInKitTests",
            dependencies: [
                "AppleSignInKit",
                .product(name: "HummingbirdTesting", package: "hummingbird")
            ],
            path: "game/tests/AppleSignInKitTests"
        ),
        .testTarget(
            name: "APNsKitTests",
            dependencies: [
                "APNsKit", "IronroadCore", "IronroadServer",
                // Needed to assert on the `APNSRequest` the transport itself
                // builds (`APNSwiftTransport.makeWireRequest`), not only on
                // the headers dictionary APNsKit happens to also carry —
                // that dictionary is not what production reads (review, 25
                // Sep, on the silent-push-priority blocker).
                .product(name: "APNS", package: "APNSwift"),
                .product(name: "APNSCore", package: "APNSwift")
            ],
            path: "game/tests/APNsKitTests"
        )
    ]
)
