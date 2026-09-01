// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FitnessXP",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HevyKit", targets: ["HevyKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.0")
    ],
    targets: [
        .target(
            name: "HevyKit",
            dependencies: [
                .product(name: "AsyncHTTPClient", package: "async-http-client")
            ]
        ),
        .testTarget(name: "HevyKitTests", dependencies: ["HevyKit"])
    ]
)
