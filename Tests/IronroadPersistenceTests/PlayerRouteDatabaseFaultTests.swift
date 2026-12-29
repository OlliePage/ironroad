import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// The whole server, over a database it can no longer read.
///
/// A phone will read 401 as "signed out" and 503 as "try later"
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 3), so a
/// fault must never look like a key that is no good. Which key opens which
/// route is `PlayerRouteAccessTests`'s business.
@Suite("Routes over a broken database")
struct PlayerRouteDatabaseFaultTests {
    private static let instant = Date(timeIntervalSince1970: 1_800_000_000)
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let operatorKey = "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42"

    @Test("Every route says try later to a key that opens it, never that the key is wrong")
    func aFaultIsNotTheCallersFault() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("route-fault-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try IronroadDatabase(path: directory.appendingPathComponent("server.sqlite").path)
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            now: { Self.instant }, projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true,
            mixingEnabled: true, refreshExerciseTemplates: { [] })
        let settings = ServerSettings(webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            webhookPath: "/webhooks/hevy", readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
            notificationWriteAPIKey: Self.notificationKey, operatorAPIKey: Self.operatorKey, bodyMassKilograms: 80,
            failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
            archiveDirectory: directory.appendingPathComponent("archive"), activityScoringEnabled: true)
        let router = try await ServerComposition.build(stores: set.stores, settings: settings,
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(),
            now: { Self.instant },
            xpForecast: XPForecastService(
                store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }),
                templates: set.exerciseTemplates, fetchLibrary: { _ in throw CancellationError() },
                connection: "test", configuredBodyMassKilograms: 80, now: { Self.instant }),
            xpForecastEnabled: true, trainParts: [.lift], mixingEnabled: true, logger: .init(label: "test.route-fault")).router
        try database.writer.close()

        let routes = router.routes.map { (method: $0.method, parts: $0.path.components.map(\.description)) }
        try await Application(router: router).test(.router) { client in
            for route in routes where !["health", "webhooks/hevy", "content"].contains(route.parts.joined(separator: "/")) {
                let uri = "/" + route.parts.map { $0.hasPrefix("{") ? "test-value" : $0 }.joined(separator: "/")
                var opened: [HTTPResponse.Status] = []
                for key in [Self.readKey, Self.writeKey, Self.notificationKey, Self.operatorKey] {
                    let status = try await client.execute(uri: uri, method: route.method, headers: [.authorization: key],
                        body: route.method == .get ? nil : ByteBuffer(string: "{}")).status
                    if status != .unauthorized { opened.append(status) }
                }
                #expect(!opened.isEmpty, "\(route.method) \(uri)")
                // A made-up address or an empty body may be refused before the
                // database is asked. A plain read has nothing else to find
                // fault with, except these three, which want a query.
                let isPlainRead = route.method == .get && !uri.contains("test-value")
                    && !["/forecast", "/forecast/exercise", "/outcomes"].contains(uri)
                // Whether an account may be deleted is known from the key alone.
                let expected: [HTTPResponse.Status] = uri == "/account" ? [.ok]
                    : isPlainRead ? [.serviceUnavailable] : [.serviceUnavailable, .badRequest, .notFound]
                #expect(opened.allSatisfy(expected.contains), "\(route.method) \(uri) said \(opened)")
            }
        }
    }
}
