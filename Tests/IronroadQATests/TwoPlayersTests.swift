import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence
@testable import IronroadQA

/// Two made-up players on a whole test server, from the first tap to a queued
/// notification (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, step 8).
///
/// They sign in with notes from the stand-in for Apple and are let in with the
/// operator's own commands, as a friend will be. Everything else goes through the
/// routes the phone uses. The settings are read as `ironroad-qa-server` reads
/// them, but for one: that server queues no notifications, and this one does.
///
/// Gym sessions are left out. They come with each player's own Hevy key
/// (`pl-hevy-per-user`).
@Suite("Two players on the test server")
struct TwoPlayersTests {
    private static let address = "https://ironroad-dev.fly.dev"
    private static let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let day: TimeInterval = 86_400

    private struct NoAnswer: Error {}

    private struct Keys: Decodable {
        let accountTag, readKey, appWriteKey, notificationWriteKey: String
    }

    private struct Server: Sendable {
        let clock: QAClock
        let database: IronroadDatabase
        let path: String
        let client: any TestClientProtocol

        func ask(
            _ method: HTTPRequest.Method, _ uri: String, key: String?, body: Data? = nil
        ) async throws -> (status: HTTPResponse.Status, body: Data) {
            try await client.execute(uri: uri, method: method, headers: key.map { [.authorization: $0] } ?? [:],
                                     body: body.map { ByteBuffer(bytes: $0) }) { ($0.status, Data(buffer: $0.body)) }
        }

        /// What the operator types, against the same file as the running server.
        func operate(_ arguments: String...) throws -> AccountCommandRunner.Answer {
            try #require(AccountCommandRunner.run(ServerCommandLine.parse(arguments), program: "ironroad-qa-server",
                                                  databasePath: path, at: clock.now()))
        }

        /// One tap on Sign in with Apple, as the phone does it.
        func signIn(as subject: String, to address: String = TwoPlayersTests.address) async throws
            -> (status: HTTPResponse.Status, body: Data) {
            struct Challenge: Decodable { let nonce, ticket: String }
            let challenge = try JSONDecoder().decode(Challenge.self, from: await ask(.post, "/auth/apple/challenge", key: nil).body)
            let nonce = IronroadCore.SHA256.hexDigest(Array("\(address)\n\(challenge.nonce)".utf8))
            let asked = try JSONEncoder().encode(QAAppleNoteRequest(subject: subject, nonce: nonce))
            let note = try JSONDecoder().decode(QAAppleNotePayload.self,
                from: await ask(.post, "/dev/apple/note", key: TwoPlayersTests.secret, body: asked).body)
            return try await ask(.post, "/auth/apple/sign-in", key: nil, body: JSONSerialization.data(withJSONObject: [
                "schemaVersion": 1, "ticket": challenge.ticket, "identityToken": note.identityToken]))
        }

        /// Signs in, is let in by the operator, and signs in again.
        func join(as subject: String, letIn: (String) -> [String]) async throws -> Keys {
            struct Waiting: Decodable { let words: [String] }
            let first = try await signIn(as: subject)
            try #require(first.status == .accepted)
            let words = try JSONDecoder().decode(Waiting.self, from: first.body).words.joined(separator: "-")
            let answer = try #require(AccountCommandRunner.run(ServerCommandLine.parse(letIn(words)),
                program: "ironroad-qa-server", databasePath: path, at: clock.now()))
            try #require(answer.exitCode == 0, "\(answer.text)")
            let second = try await signIn(as: subject)
            try #require(second.status == .ok)
            return try JSONDecoder().decode(Keys.self, from: second.body)
        }

        /// Every row that belongs to a player, in every table that has an owner.
        func rows(of user: String) throws -> [String: [String]] {
            try database.writer.read { db in
                try Dictionary(uniqueKeysWithValues: AccountTableManifest.accountTables.map { table in
                    (table, try Row.fetchAll(db, sql: "SELECT * FROM \(table) WHERE user_id = ? ORDER BY rowid", arguments: [user])
                        .map(\.debugDescription))
                })
            }
        }
    }

    private func withServer(
        changing changes: [String: String] = [:], _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("two-players-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = try QAServerConfiguration.fromEnvironment([
            "HEVY_WEBHOOK_SECRET": Self.secret, "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-2b7e94f1a6c8d05e3f9b17a4c2e60d8b", "BODY_MASS_KG": "80",
            "QA_DATA_DIR": folder.path, "QA_TLS_TERMINATED_BY_PROXY": "1",
            "IRONROAD_SIGN_IN": "friends", "IRONROAD_PUBLIC_URL": Self.address
        ].merging(changes) { $1 })
        let clock = try QAClock(stateFile: configuration.clockStateFile)
        let database = try IronroadDatabase(path: configuration.databasePath)
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: configuration.ownersReadKey, at: clock.now())
        let stash = FixtureStash(directory: configuration.stashDirectory)
        let logger = Logger(label: "test.two-players") { _ in SwiftLogNoOpLogHandler() }
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default, now: clock.now,
            deliveryCreationEnabled: true, projectionBodyMassResolver: { _, _, _ in 80 },
            diariesEnabled: configuration.diariesEnabled, refreshExerciseTemplates: stash.refreshExerciseTemplates)
        let standIn = try StandInApple()
        let composition = try await ServerComposition.build(stores: set.stores,
            settings: configuration.serverSettings(for: .owner, energyXPDeadlinePolicy: .default),
            fetchWorkout: stash.fetchWorkout, currentUser: SingleOwnerUserResolver(), now: clock.now,
            fetchAppleKeys: standIn.transport(beside: { _ in throw NoAnswer() }, logger: logger), logger: logger)
        QADevRoutes.mount(on: composition.router, clock: clock, stash: stash, ingestLedger: set.ingestLedger,
            energyXPTimeouts: set.workoutEnergyXP, sweepBatchLimit: 1,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret), standInApple: standIn, logger: logger)
        let runner = composition.runner
        try await Application(router: composition.router).test(.router) { client in
            try await body(Server(clock: clock, database: database, path: configuration.databasePath, client: client))
            await runner.drain()
        }
    }

    // MARK: Signing in

    /// The clock is moved on first. A note lasts ten minutes of real time, so if
    /// it were held against the test server's clock nobody could sign in.
    @Test("With the clock weeks ahead, a stranger waits, is let in, and is let in as themselves again")
    func signingIn() async throws {
        try await withServer { server in
            _ = try server.clock.advance(by: 40 * Self.day)
            let sam = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            #expect(try server.operate("account-list").text.contains("Sam"))
            let again = try JSONDecoder().decode(Keys.self, from: await server.signIn(as: "test.sam").body)
            #expect(again.accountTag == sam.accountTag)
            #expect(try await server.ask(.get, "/bag", key: sam.readKey).status == .unauthorized, "a new sign-in ends the old one")
            #expect(try await server.ask(.get, "/bag", key: again.readKey).status == .ok)
            #expect(try server.operate("account-sign-out", "--all").exitCode == 0)
            #expect(try await server.ask(.get, "/bag", key: again.readKey).status == .unauthorized)
        }
    }

    @Test("A note made out to the live server is refused, and nobody gets in while sign-in is off")
    func refusals() async throws {
        try await withServer { server in
            let status = try await server.signIn(as: "test.sam", to: "https://ironroad.fly.dev").status
            #expect(status == .unauthorized)
        }
        try await withServer(changing: ["IRONROAD_SIGN_IN": "off"]) { server in
            let status = try await server.ask(.post, "/auth/apple/challenge", key: nil).status
            #expect(status == .serviceUnavailable)
        }
    }

    // MARK: Playing

    private struct Player: Sendable {
        let name: String
        let id: String
        let keys: Keys
        let run, phone: String
        let token: String
        let metres: Double
        let balance: Int
    }

    @Test("Nothing one player does changes what is the other's, or is shown to them")
    func nothingCrosses() async throws {
        try await withServer { server in
            _ = try server.clock.advance(by: 40 * Self.day)
            let owner = try await server.join(as: "test.ollie") { ["account-link", "--words", $0, "--user", "owner"] }
            let friend = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            let friendID = try #require(try await server.database.writer.read {
                try String.fetchOne($0, sql: "SELECT user_id FROM account WHERE label = 'Sam'")
            })
            let players = [
                Player(name: "the owner", id: "owner", keys: owner, run: "11111111-0000-4000-8000-000000000001",
                       phone: "11111111-0000-4000-8000-000000000002", token: String(repeating: "1a", count: 32),
                       metres: 5_000, balance: 41),
                Player(name: "the friend", id: friendID, keys: friend, run: "22222222-0000-4000-8000-000000000001",
                       phone: "22222222-0000-4000-8000-000000000002", token: String(repeating: "2b", count: 32),
                       metres: 3_000, balance: 73)
            ]
            // The same lamps for both, so only the player tells them apart.
            for player in players {
                _ = try SQLiteOperatorItemGrantStore(databasePath: server.path).grant(
                    item: "lamp_lesser", quantity: 3, operationID: "two-players", at: server.clock.now(), for: UserID(player.id))
            }

            for (player, other) in [(players[0], players[1]), (players[1], players[0])] {
                try await play(player, other, on: server)
            }
            try await readBack(players, on: server)
            try await notifications(players, on: server)
        }
    }

    /// Sends what a phone sends, one thing at a time, and after each looks for a
    /// change in every row the other player has.
    private func play(_ player: Player, _ other: Player, on server: Server) async throws {
        let now = Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down))
        let run = HealthActivitySubmission(submissionID: "health-\(player.run)", workoutUUID: player.run, sourceRevision: 1,
            activity: .running, startedAt: now.addingTimeInterval(-3_600), endedAt: now.addingTimeInterval(-1_800),
            activeSeconds: 1_800, distanceMetres: player.metres, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        // The two phones happen to have used the same id for their ledger.
        let energy = RecoveryEnergySnapshotUploadPayload(snapshotID: player.run, storeInstanceID: "phone", ledgerRevision: 1,
            balance: player.balance, asOf: now, workoutCursor: 0, passiveAnchor: now.addingTimeInterval(-Self.day))
        let lamp = LampSpendRequest(requestID: "lamp-\(player.run)", itemID: "lamp_lesser", skill: .chest, quantity: player.id == "owner" ? 1 : 2)
        let registration = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "platform": "ios",
            "environment": "sandbox", "token": player.token, "expectedRevision": NSNull(), "appVersion": "0.1.0"] as [String: Any])
        let (write, notify) = (player.keys.appWriteKey, player.keys.notificationWriteKey)
        for (what, method, uri, key, body) in [
            ("a phone", HTTPRequest.Method.put, "/devices/\(player.phone)/push", notify, registration),
            ("a run", .post, "/activities/health", write, try APIJSONCoding.encode(run)),
            ("an Energy reading", .put, "/energy/snapshots/\(player.run)", write, try APIJSONCoding.encode(energy)),
            ("a lamp", .post, "/bag/lamps/spend", write, try APIJSONCoding.encode(lamp))
        ] {
            let (mine, theirs) = (try server.rows(of: player.id), try server.rows(of: other.id))
            let answer = try await server.ask(method, uri, key: key, body: body)
            #expect(answer.status == .ok, "\(what) from \(player.name): \(String(decoding: answer.body, as: UTF8.self))")
            let after = try server.rows(of: other.id)
            #expect(theirs.keys.filter { theirs[$0] != after[$0] } == [], "\(what) from \(player.name) reached the other's rows")
            #expect(try server.rows(of: player.id) != mine, "\(what) from \(player.name) was not kept")
        }
    }

    private func readBack(_ players: [Player], on server: Server) async throws {
        for (player, other) in [(players[0], players[1]), (players[1], players[0])] {
            func read(_ uri: String) async throws -> String {
                let answer = try await server.ask(.get, uri, key: player.keys.readKey)
                #expect(answer.status == .ok, "\(uri) for \(player.name)")
                return String(decoding: answer.body, as: UTF8.self)
            }
            let workouts = try await read("/workouts")
            #expect(workouts.contains(player.run) && !workouts.contains(other.run))
            #expect(try await server.ask(.get, "/workouts/activity-health-\(player.run)", key: player.keys.readKey).status == .ok)
            #expect(try await server.ask(.get, "/workouts/activity-health-\(other.run)", key: player.keys.readKey).status == .notFound)

            let outcomes = try await read("/outcomes?state=unseen&limit=50")
            #expect(outcomes.contains(player.run) && !outcomes.contains(other.run))
            for (event, its) in try events(on: server) {
                let status = try await server.ask(.get, "/outcomes/\(event)", key: player.keys.readKey).status
                #expect((status == .ok) == (its == player.id), "\(event)")
            }
            // One of three lamps is gone from one bag, and two from the other.
            let bag = try await server.ask(.get, "/bag", key: player.keys.readKey).body
            let lamps = try APIJSONCoding.decode(BagPayload.self, from: bag).stacks.first(where: { $0.itemID == "lamp_lesser" })?.quantity
            #expect(lamps == (player.id == "owner" ? 2 : 1), "\(player.name) has \(lamps ?? 0): \(String(decoding: bag, as: UTF8.self).prefix(400))")

            #expect(try await server.ask(.get, "/devices/\(player.phone)/push?platform=ios", key: player.keys.notificationWriteKey).status == .ok)
            #expect(try await server.ask(.get, "/devices/\(other.phone)/push?platform=ios", key: player.keys.notificationWriteKey).status == .notFound)
        }
        let skills = try await [server.ask(.get, "/skills", key: players[0].keys.readKey).body,
                                server.ask(.get, "/skills", key: players[1].keys.readKey).body]
        #expect(skills[0] != skills[1])
        let balances = try await server.database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT user_id, balance FROM recovery_energy_snapshot").map { ($0["user_id"] as String, $0["balance"] as Int) }
        }
        #expect(Dictionary(uniqueKeysWithValues: balances) == [players[0].id: 41, players[1].id: 73])
    }

    private func events(on server: Server) throws -> [(event: String, user: String)] {
        let events = try server.database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT event_id, user_id FROM game_event").map { ($0["event_id"] as String, $0["user_id"] as String) }
        }
        #expect(Set(events.map(\.1)).count == 2)
        return events
    }

    /// Each one waiting to go names its player's own phone, and tells of
    /// something that player did.
    private func notifications(_ players: [Player], on server: Server) async throws {
        let queued = try await server.database.writer.read { db in
            try ["push_delivery", "level_up_push_delivery"].flatMap { table in
                try Row.fetchAll(db, sql: """
                    SELECT \(table).user_id, installation_id, game_event.user_id AS event_of
                    FROM \(table) JOIN game_event USING (event_id)
                    """).map { [$0["user_id"], $0["installation_id"], $0["event_of"]] as [String] }
            }
        }
        #expect(Set(queued) == Set(players.map { [$0.id, $0.phone, $0.id] }))
    }
}
