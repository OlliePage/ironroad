import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Logging
import ServiceLifecycle
import Testing

@testable import IronroadPersistence

/// The whole server over its own database, with players who have signed in.
/// These take their keys from the store. `SignInRoutesTests` gets them by signing in.
///
/// A key is only ever handed to `#expect` as a yes or no.
@Suite("Players' own keys, through the whole server")
struct SignInServerTests {
    private static let sharedKeys: [(scope: AppAuthenticator.Scope, key: String)] = [
        (.read, "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"),
        (.appWrite, "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"),
        (.notificationWrite, "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3")
    ]
    private static let operatorKey = "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42"
    private static let day: TimeInterval = 86_400

    // MARK: A server

    private struct Route: Sendable, CustomStringConvertible {
        let method: HTTPRequest.Method
        let uri: String
        var description: String { "\(method) \(uri)" }
    }

    /// Moves only when a test moves it. It starts at 9:00 on 22 December 2026, in UTC.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = Date(timeIntervalSince1970: 1_797_930_000)
        var now: Date { lock.withLock { date } }
        func advance(by seconds: TimeInterval) { lock.withLock { date += seconds } }
    }

    private struct Server: Sendable {
        let clock: Clock
        let log: Log
        let database: IronroadDatabase
        let signIns: SQLiteSignInStore
        let path: String
        let runner: DetachedBackgroundRunner
        let dailyPass: AccountUpkeepService?
        let playerRoutes: [Route]
        /// In the order they start, so the first is the last to stop.
        let services: [any Service]

        /// Every use of a key has been written down by the time this returns.
        func status(_ client: some TestClientProtocol, _ route: Route, _ key: String?) async throws -> HTTPResponse.Status {
            let status = try await client.execute(uri: route.uri, method: route.method,
                headers: key.map { [.authorization: $0] } ?? [:],
                body: route.method == .get ? nil : ByteBuffer(string: "{}")).status
            await runner.drain()
            return status
        }
    }

    private func withServer(
        _ mode: SignInMode, sharedKeys: Bool = true,
        _ body: @escaping @Sendable (Server, any TestClientProtocol) async throws -> Void
    ) async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("server.sqlite").path
            let database = try IronroadDatabase(path: path)
            let (clock, log) = (Clock(), Log())
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.sharedKeys[0].key, at: clock.now)
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                               arguments: [String(repeating: "f", count: 64)])
            }
            let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
                now: { clock.now }, projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true,
                mixingEnabled: true, refreshExerciseTemplates: { [] })
            func key(_ index: Int) -> String? { sharedKeys ? Self.sharedKeys[index].key : nil }
            let settings = ServerSettings(webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
                webhookPath: "/webhooks/hevy", readAPIKey: key(0), appWriteAPIKey: key(1), notificationWriteAPIKey: key(2),
                operatorAPIKey: Self.operatorKey, signIn: mode, bodyMassKilograms: 80,
                failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                archiveDirectory: folder.appendingPathComponent("archive"), activityScoringEnabled: true)
            let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
                fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(),
                now: { clock.now },
                xpForecast: XPForecastService(
                    store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }),
                    templates: set.exerciseTemplates, fetchLibrary: { _ in throw CancellationError() },
                    connection: "test", configuredBodyMassKilograms: 80, now: { clock.now }),
                xpForecastEnabled: true, mixingEnabled: true, logger: log.logger)
            let notPlayers = ["health", "webhooks/hevy", "content", "health/report", "reconciliation", "operator/summary",
                              "auth/apple/challenge", "auth/apple/sign-in"]
            let routes = composition.router.routes
                .map { (method: $0.method, parts: $0.path.components.map(\.description)) }
                .filter { !notPlayers.contains($0.parts.joined(separator: "/")) }
                .map { Route(method: $0.method, uri: "/" + $0.parts.map { $0.hasPrefix("{") ? "test-value" : $0 }.joined(separator: "/")) }
            #expect(routes.count > 80)
            let server = Server(clock: clock, log: log, database: database, signIns: set.signIns, path: path,
                                runner: composition.runner, dailyPass: composition.services.compactMap { $0 as? AccountUpkeepService }.first,
                                playerRoutes: routes, services: composition.services)
            try await Application(router: composition.router).test(.router) { try await body(server, $0) }
        }
    }

    // MARK: Which key opens what

    @Test("A player's own key opens exactly the routes that the shared key of its kind opens")
    func sameRoutesAsTheSharedKeys() async throws {
        try await withServer(.owner) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            for route in server.playerRoutes {
                var opened: [[AppAuthenticator.Scope]] = [[], []]
                for (scope, key) in Self.sharedKeys where try await server.status(client, route, key) != .unauthorized {
                    opened[0].append(scope)
                }
                for (scope, key) in keys.byScope where try await server.status(client, route, key.text) != .unauthorized {
                    opened[1].append(scope)
                }
                #expect(opened[0].count == 1 && opened[0] == opened[1], "\(route) opened to \(opened)")
                #expect(try await server.status(client, route, nil) == .unauthorized, "\(route) with no key")
            }
        }
    }

    private enum Spent: CaseIterable { case signedOut, replaced, unused, yearOld, neverOurs }

    /// The phone takes 401 to mean that it has been signed out, which is what
    /// each of these is.
    @Test("A key that is spent gets 401 from every player's route, and so does a shared key once they are off",
          arguments: Spent.allCases)
    private func spentKeys(spent: Spent) async throws {
        try await withServer(.owner, sharedKeys: false) { server, client in
            var keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            let anyRoute = try #require(server.playerRoutes.first { $0.uri == "/skills" })
            #expect(try await server.status(client, anyRoute, keys.read.text) == .ok)
            switch spent {
            case .signedOut: try await server.signIns.end(for: .owner, because: .signedOut, at: server.clock.now)
            case .replaced: _ = try await server.signIns.begin(for: .owner, at: server.clock.now)
            case .unused: server.clock.advance(by: 180 * Self.day)
            case .yearOld:
                for _ in 0..<4 {
                    server.clock.advance(by: 73 * Self.day)
                    #expect(try await server.status(client, anyRoute, keys.read.text) == .ok)
                }
                server.clock.advance(by: 73 * Self.day)
            case .neverOurs: keys = SignInKeys()
            }
            for route in server.playerRoutes {
                for key in keys.byScope.map(\.key.text) + Self.sharedKeys.map(\.key) {
                    let status = try await server.status(client, route, key)
                    #expect(status == .unauthorized, "\(route)")
                }
            }
        }
    }

    @Test("With sign-in off every player's key is told to try later, and the shared keys go on working")
    func signInOff() async throws {
        try await withServer(.off) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            for route in server.playerRoutes {
                for (_, key) in keys.byScope {
                    #expect(try await server.status(client, route, key.text) == .serviceUnavailable, "\(route)")
                }
                var opened = 0
                for (_, key) in Self.sharedKeys where try await server.status(client, route, key) != .unauthorized { opened += 1 }
                #expect(opened == 1, "\(route)")
            }
        }
    }

    @Test("A database that cannot be read says try later to every player's key, never that it is wrong")
    func databaseFault() async throws {
        try await withServer(.owner, sharedKeys: false) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            try server.database.writer.close()
            for route in server.playerRoutes {
                for (_, key) in keys.byScope {
                    #expect(try await server.status(client, route, key.text) == .serviceUnavailable, "\(route)")
                }
                #expect(try await server.status(client, route, nil) == .unauthorized, "\(route) with no key")
            }
            #expect(server.log.lines.contains { $0.contains("Could not look up a player's key") })
            #expect(!server.log.holds(keys))
        }
    }

    @Test("Each player reads their own record")
    func ownRecord() async throws {
        try await withServer(.friends, sharedKeys: false) { server, client in
            try await server.database.writer.write { [now = server.clock.now] db in
                try bagAdjust(db, item: "lamp_lesser", by: 2, at: now, for: .owner)
            }
            for (user, lamps) in [(UserID.owner, true), (AccountDataFixture.friend, false)] {
                let keys = try await server.signIns.begin(for: user, at: server.clock.now)
                let body = try await client.execute(uri: "/bag", method: .get, headers: [.authorization: keys.read.text]) {
                    #expect($0.status == .ok)
                    return String(buffer: $0.body)
                }
                #expect(body.contains("lamp_lesser") == lamps, "\(user)")
            }
        }
    }

    @Test("A player's own key opens neither report. The operator's always does, and the shared read key while it is on",
          arguments: [true, false])
    func reports(sharedKeys: Bool) async throws {
        try await withServer(.owner, sharedKeys: sharedKeys) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            for uri in ["/health/report", "/reconciliation", "/operator/summary"] {
                let route = Route(method: .get, uri: uri)
                for (_, key) in keys.byScope {
                    #expect(try await server.status(client, route, key.text) == .unauthorized, "\(uri)")
                }
                if uri == "/operator/summary" {
                    // A valid key alone cannot tell us whether the production
                    // composition wired every write route.
                    struct Readiness: Decodable { let writeStoresReady: Bool }
                    let response = try await client.execute(uri: uri, method: .get,
                        headers: [.authorization: Self.operatorKey])
                    try #require(response.status == .ok)
                    let summary = try APIJSONCoding.decode(Readiness.self, from: Data(buffer: response.body))
                    #expect(summary.writeStoresReady)
                } else {
                    #expect(try await server.status(client, route, Self.operatorKey) != .unauthorized, "\(uri) for the operator")
                }
                let shared = try await server.status(client, route, Self.sharedKeys[0].key)
                #expect((shared != .unauthorized) == (sharedKeys && uri != "/operator/summary"), "\(uri) with the shared read key")
            }
        }
    }

    /// The count is saved as the server stops, which the first service does last.
    @Test("What a request costs the server is counted as the player's who made it")
    func usageIsEachPlayersOwn() async throws {
        try await withServer(.friends, sharedKeys: false) { server, client in
            let route = Route(method: .get, uri: "/bag")
            for (user, requests) in [(UserID.owner, 3), (AccountDataFixture.friend, 1)] {
                let keys = try await server.signIns.begin(for: user, at: server.clock.now)
                for _ in 0..<requests { #expect(try await server.status(client, route, keys.read.text) == .ok) }
            }
            #expect(try await server.status(client, route, SignInKeys().read.text) == .unauthorized)
            let recording = Task { try await server.services[0].run() }
            recording.cancel()
            try await recording.value
            let rows = try await server.database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT user_id, requests, sent_bytes > 0 AND cpu_seconds > 0 AS used, day FROM account_usage_day ORDER BY requests")
                    .map { "\($0["user_id"] as String) \($0["requests"] as Int) \($0["used"] as Bool) \($0["day"] as String)" }
            }
            #expect(rows == ["friend 1 true 2026-12-22", "owner 3 true 2026-12-22"])
        }
    }

    // MARK: Limits, and what is written down

    @Test("A player over the limit is told when to come back, and another player is not held up")
    func overTheLimit() async throws {
        try await withServer(.friends, sharedKeys: false) { server, client in
            let owners = try await server.signIns.begin(for: .owner, at: server.clock.now)
            let friends = try await server.signIns.begin(for: AccountDataFixture.friend, at: server.clock.now)
            let route = Route(method: .get, uri: "/bag")
            for _ in 0..<300 {
                guard try await server.status(client, route, friends.read.text) == .ok else {
                    Issue.record("refused before the limit")
                    return
                }
            }
            let retryAfter = try await client.execute(uri: "/bag", method: .get, headers: [.authorization: friends.read.text]) {
                #expect($0.status == .tooManyRequests)
                return $0.headers[.retryAfter]
            }
            #expect(retryAfter == "60")
            #expect(try await server.status(client, route, owners.read.text) == .ok)
        }
    }

    @Test("Awards for Health data stop at 30 a minute")
    func awardsLimit() async throws {
        try await withServer(.owner, sharedKeys: false) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            var answers: [HTTPResponse.Status: Int] = [:]
            for index in 0..<40 {
                let route = Route(method: .post, uri: index.isMultiple(of: 2) ? "/awards/derived" : "/activities/health")
                answers[try await server.status(client, route, keys.appWrite.text), default: 0] += 1
            }
            #expect(answers[.tooManyRequests] == 10)
        }
    }

    @Test("A key in use has its last use written down once a day, and so have the shared keys, on the owner's account")
    func usesAreWritten() async throws {
        try await withServer(.owner) { server, client in
            func written(_ sql: String) async throws -> Double? {
                try await server.database.writer.read { try Double.fetchOne($0, sql: sql) }
            }
            let start = server.clock.now.timeIntervalSince1970
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            let route = Route(method: .get, uri: "/bag")
            for hours in [0.0, 24, 25, 48] {
                server.clock.advance(by: hours * 3_600 - (server.clock.now.timeIntervalSince1970 - start))
                #expect(try await server.status(client, route, keys.read.text) == .ok)
                #expect(try await server.status(client, Route(method: .get, uri: "/reconciliation"), Self.sharedKeys[0].key) == .ok)
                let written = [try await written("SELECT last_used_at FROM sign_in"), try await written("SELECT shared_keys_used_at FROM account WHERE user_id = 'owner'")]
                #expect(written == Array(repeating: start + (hours > 24 ? 25 : 0) * 3_600, count: 2), "after \(hours) hours")
            }
            #expect(try await written("SELECT shared_keys_used_at FROM account WHERE user_id = 'friend'") == nil)
        }
    }

    /// `tools/scripts/grant_item.py` starts a second copy of the server's program,
    /// which may hold the one write slot.
    @Test("A last use that cannot be written, because another program is writing, fails no request")
    func writerBusy() async throws {
        try await withServer(.owner) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            server.clock.advance(by: 2 * Self.day)
            var configuration = Configuration()
            configuration.allowsUnsafeTransactions = true
            let other = try DatabaseQueue(path: server.path, configuration: configuration)
            try await other.writeWithoutTransaction { try $0.execute(sql: "BEGIN IMMEDIATE") }
            for key in [keys.read.text, Self.sharedKeys[0].key] {
                #expect(try await server.status(client, Route(method: .get, uri: "/bag"), key) == .ok)
            }
            #expect(server.log.lines.filter { $0.contains("database is locked") }.count == 2)
            #expect(!server.log.holds(keys))
            try await other.writeWithoutTransaction { try $0.execute(sql: "ROLLBACK") }
        }
    }

    @Test("The server runs the daily pass, on its own clock")
    func runsTheDailyPass() async throws {
        try await withServer(.off) { server, client in
            let keys = try await server.signIns.begin(for: .owner, at: server.clock.now)
            server.clock.advance(by: 180 * Self.day)
            let dailyPass = try #require(server.dailyPass)
            let running = Task { try await dailyPass.run() }
            defer { running.cancel() }
            var ended: String?
            for _ in 0..<10_000 where ended == nil {
                ended = try await server.database.writer.read { try String.fetchOne($0, sql: "SELECT ended_reason FROM sign_in") }
                try await Task.sleep(for: .milliseconds(1))
            }
            #expect(ended == "unused")
            #expect(!server.log.holds(keys))
        }
    }

    /// Keeps every line written, whatever the level.
    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var written: [String] = []

        var lines: [String] { lock.withLock { written } }
        var logger: Logger { Logger(label: "test.sign-in-server") { _ in Handler(log: self) } }

        /// Whether any of these keys, or its fingerprint, is in a line.
        func holds(_ keys: SignInKeys) -> Bool {
            let hidden = keys.byScope.flatMap { _, key in
                let fingerprint = PersonalKey.fingerprint(of: key.text)
                return [String(key.text.dropFirst(5)), fingerprint.map { String(format: "%02x", $0) }.joined(),
                        fingerprint.base64EncodedString()]
            }
            return lines.contains { line in hidden.contains { line.localizedCaseInsensitiveContains($0) } }
        }

        private struct Handler: LogHandler {
            let log: Log
            var metadata: Logger.Metadata = [:]
            var logLevel: Logger.Level = .trace

            subscript(metadataKey key: String) -> Logger.Metadata.Value? {
                get { metadata[key] }
                set { metadata[key] = newValue }
            }

            func log(event: LogEvent) {
                let error = event.error.map { " \($0)" } ?? ""
                log.lock.withLock { log.written.append("\(event.message) \(metadata) \(event.metadata ?? [:])\(error)") }
            }
        }
    }
}
