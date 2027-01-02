import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadAppOrchestration
import IronroadCore
import IronroadServer
import Logging
import ServiceLifecycle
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
/// Hevy's workouts are left out. They come with each player's own Hevy key
/// (`pl-hevy-per-user`). A lift logged in Ironroad is anybody's (`bothLift`).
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
        let services: [any Service]
        /// Drained, it has done what the server does after it has answered.
        let runner: DetachedBackgroundRunner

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

        /// The phone's own code (`SignInExchange`), against this server.
        var phone: SignInExchange {
            SignInExchange(address: TwoPlayersTests.address, device: .iPhone) { path, body, key in
                let answer = try await ask(.post, path, key: key, body: body)
                return (answer.status.code, answer.body)
            }
        }

        /// What Apple's sheet gives the phone for one challenge.
        func note(for challenge: SignInExchange.Challenge, as subject: String) async throws -> String {
            let asked = try JSONEncoder().encode(QAAppleNoteRequest(subject: subject, nonce: phone.appleNonce(for: challenge)))
            return try JSONDecoder().decode(QAAppleNotePayload.self,
                from: await ask(.post, "/dev/apple/note", key: TwoPlayersTests.secret, body: asked).body).identityToken
        }

        /// One tap on Sign in with Apple, in the phone's own code.
        func signInOnThePhone(as subject: String) async throws -> SignInAnswer {
            let challenge = try await phone.challenge()
            return try await phone.signIn(challenge, identityToken: note(for: challenge, as: subject))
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

    /// With `clockStands`, the server's time is moved by the test alone, so two
    /// answers that are far apart can be the same to the last figure.
    private func withServer(
        changing changes: [String: String] = [:], clockStands: Bool = false, _ body: @escaping @Sendable (Server) async throws -> Void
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
        let stands = clockStands ? Date() : nil
        let clock = try QAClock(stateFile: configuration.clockStateFile, wallClock: { stands ?? Date() })
        let database = try IronroadDatabase(path: configuration.databasePath)
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: configuration.ownersReadKey, at: clock.now())
        let stash = FixtureStash(directory: configuration.stashDirectory)
        let logger = Logger(label: "test.two-players") { _ in SwiftLogNoOpLogHandler() }
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy, now: clock.now,
            deliveryCreationEnabled: true, projectionBodyMassResolver: { _, _, user in configuration.bodyMassKilograms(for: user) },
            diariesEnabled: configuration.diariesEnabled, refreshExerciseTemplates: stash.refreshExerciseTemplates)
        let standIn = try StandInApple()
        let composition = try await ServerComposition.build(stores: set.stores,
            settings: configuration.serverSettings(for: .owner, energyXPDeadlinePolicy: .default),
            fetchWorkout: stash.fetchWorkout, currentUser: SingleOwnerUserResolver(), now: clock.now,
            xpForecast: XPForecastService(
                store: SQLiteXPForecastStore(database: database, bodyMassResolver: set.bodyMassProvider.resolver),
                templates: set.exerciseTemplates, fetchLibrary: stash.routineLibrary, connection: "qa",
                configuredBodyMassKilograms: configuration.bodyMassKilograms, now: clock.now, playerTemplates: set.stores.playerTemplates),
            xpForecastEnabled: configuration.xpForecastEnabled, trainParts: configuration.trainParts,
            fetchAppleKeys: standIn.transport(beside: { _ in throw NoAnswer() }, logger: logger), logger: logger)
        QADevRoutes.mount(on: composition.router, clock: clock, stash: stash, ingestLedger: set.ingestLedger,
            energyXPTimeouts: set.workoutEnergyXP, sweepBatchLimit: 1,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret), standInApple: standIn, logger: logger)
        let runner = composition.runner, services = composition.services
        try await Application(router: composition.router).test(.router) { client in
            try await body(Server(clock: clock, database: database, path: configuration.databasePath, client: client,
                                  services: services, runner: runner))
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

    /// The phone's own code (`SignInExchange`), so that the two ends cannot
    /// come to disagree about what is sent and what comes back.
    @Test("The phone's own code waits, is let in, and signs out")
    func phoneSignsIn() async throws {
        try await withServer { server in
            guard case .waiting(let words) = try await server.signInOnThePhone(as: "test.sam") else { Issue.record("Not asked to wait"); return }
            #expect(words.count == 2)
            #expect(try server.operate("account-admit", "--words", words.joined(separator: "-"), "--label", "Sam").exitCode == 0)
            guard case .signedIn(let keys) = try await server.signInOnThePhone(as: "test.sam") else { Issue.record("Not let in"); return }
            #expect(try await server.ask(.get, "/bag", key: keys.readKey).status == .ok)

            let owed = OwedSignOut(address: Self.address, appWriteKey: keys.appWriteKey, reason: .player)
            #expect(await server.phone.signOut(owed))
            #expect(try await server.ask(.get, "/bag", key: keys.readKey).status == .unauthorized)
            #expect(await server.phone.signOut(owed), "a second try is over too")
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
        try await withServer(clockStands: true) { server in
            // Join at 00:25 UTC so the half-hour run crosses midnight.
            let today = (server.clock.now().timeIntervalSince1970 / Self.day).rounded(.down)
            _ = try server.clock.set(to: Date(timeIntervalSince1970: (today + 40) * Self.day + 25 * 60))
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
                try await play(player, beside: other.id, on: server)
            }
            try await readBack(players, on: server)
            try await notifications(players, on: server)
            try await sameRun(players, on: server)
            try await weights(players, on: server)
            try await aSecondPlayersRunIsPriced(players, on: server)
        }
    }

    /// The owner's run, from the friend, as happens when one phone signs in as
    /// both. The phone sends again after a 503, and never after a 409.
    private func sameRun(_ players: [Player], on server: Server) async throws {
        let (start, end) = try await server.database.writer.read { db -> (Double, Double) in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT window_start, window_end FROM activity_record WHERE user_id = 'owner'"))
            return (row["window_start"], row["window_end"])
        }
        let run = HealthActivitySubmission(submissionID: "health-\(players[0].run)", workoutUUID: players[0].run, sourceRevision: 1,
            activity: .running, startedAt: Date(timeIntervalSince1970: start),
            endedAt: Date(timeIntervalSince1970: end), activeSeconds: 1_800, distanceMetres: players[0].metres,
            averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        let before = try players.map { try server.rows(of: $0.id) }
        let answer = try await server.ask(.post, "/activities/health", key: players[1].keys.appWriteKey, body: APIJSONCoding.encode(run))
        #expect(answer.status == .conflict, "\(String(decoding: answer.body, as: UTF8.self))")
        #expect(try players.map { try server.rows(of: $0.id) } == before)
    }

    /// A second player's run is theirs to record, so it is priced while it goes
    /// by their own totals and weight, and raced against nobody else's runs.
    private func aSecondPlayersRunIsPriced(_ players: [Player], on server: Server) async throws {
        func read<Answer: Decodable>(_ uri: String, for player: Player, as answer: Answer.Type) async throws -> Answer {
            let said = try await server.ask(.get, uri, key: player.keys.readKey)
            #expect(said.status == .ok, "\(uri) for \(player.name): \(String(decoding: said.body, as: UTF8.self))")
            return try APIJSONCoding.decode(answer, from: said.body)
        }
        let owner = try await read("/train/figures", for: players[0], as: TrainFiguresPayload.self)
        let friend = try await read("/train/figures", for: players[1], as: TrainFiguresPayload.self)
        #expect(owner.player.bodyMassKilograms == 80 && friend.player.bodyMassKilograms == 64 && friend.exercises.isEmpty)
        // In the same half-hour the owner ran 5 km and the friend 3.
        let earned: [Double] = [owner, friend].map { figures in figures.player.totalsBefore.map(\.earned).reduce(0, +) }
        #expect(earned[1] > 0 && earned[0] > earned[1], "\(earned)")

        let start = server.clock.now(), now = start.addingTimeInterval(600)
        var run = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: start,
                          distanceSource: .gps, figures: friend.player)
        run.reach(2_000, at: now)
        let shown = RunPreview.read(run, at: now)
        guard case .figures(let priced) = shown else { Issue.record("Not priced: \(shown)"); return }
        #expect(priced.total > 0)

        for player in players {
            let runs = try await read("/activities/history?kind=running", for: player, as: RunHistoryPayload.self)
            #expect(runs.items.map(\.recordID) == ["health-\(player.run)"], "\(player.name)")
            // The privacy policy does not mention the years before Ironroad, so only the owner is asked for them.
            let book = try await read("/diaries", for: player, as: DiariesPayload.self)
            #expect(book.wantsOlderOutings == (player.id == "owner" ? true : nil), "\(player.name)")
        }
    }

    // MARK: Lifting

    /// The last is one that the owner made up in Hevy.
    private static let exercises = Data("""
        [{"id": "press", "title": "Press", "type": "weight_reps", "primary_muscle_group": "chest", \
        "secondary_muscle_groups": ["triceps"], "is_custom": false}, \
        {"id": "dip", "title": "Dip", "type": "bodyweight_weighted", "primary_muscle_group": "triceps", \
        "secondary_muscle_groups": [], "is_custom": false}, \
        {"id": "made-up", "title": "Ollie's own", "type": "weight_reps", "primary_muscle_group": "chest", \
        "secondary_muscle_groups": [], "is_custom": true}]
        """.utf8)

    /// An hour that has just ended.
    private func lift(_ id: String, _ kilograms: Double, on server: Server) throws -> Data {
        let end = Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down))
        return try APIJSONCoding.encode(LoggedWorkoutSubmission(
            schemaVersion: 1, id: id, routineID: nil, title: "Push", startedAt: end.addingTimeInterval(-3_600), endedAt: end, keepBoth: false,
            exercises: [.init(templateID: "press", title: "Press", supersetID: nil,
                              sets: [LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: 8)]),
                        .init(templateID: "dip", title: "Dip", supersetID: nil,
                              sets: [LoggedSet(kind: "normal", weightKilograms: 10, repetitions: 6)])]))
    }

    private func weighIn(_ id: String, _ kilograms: Double, key: String, on server: Server) async throws {
        let reading = BodyMassReadingRequest(readingID: "mass-\(id)", kilograms: kilograms,
            measuredAt: Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down) - 60), source: .manual)
        #expect(try await server.ask(.post, "/body-mass", key: key, body: APIJSONCoding.encode(reading)).status == .ok)
    }

    /// What a lift paid, and the weight it was scored by.
    private struct Paid: Sendable {
        let kilograms, xp: Double
    }

    /// By player. Each has logged one lift at most.
    private func paid(on server: Server) async throws -> [String: Paid] {
        try await server.database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT user_id, json_extract(input_json, '$.bodyMassAtIngestKilograms') AS kilograms, (
                    SELECT SUM(xp) FROM xp_event
                    WHERE xp_event.user_id = scored.user_id AND xp_event.workout_id = scored.workout_id AND kind = 'earned') AS xp
                FROM workout_scoring_input AS scored
                """).reduce(into: [String: Paid]()) { $0[$1["user_id"]] = Paid(kilograms: $1["kilograms"], xp: $1["xp"] ?? 0) }
        }
    }

    @Test("Two players each log a lift, are paid by what they weigh themselves, and see only their own")
    func bothLift() async throws {
        try await withServer(changing: ["WORKOUT_XP_FINALIZATION_POLICY": "immediateNeutral"]) { server in
            #expect(try await server.ask(.put, "/dev/hevy/exercise-templates", key: Self.secret, body: Self.exercises).status == .ok)
            let owner = try await server.join(as: "test.ollie") { ["account-link", "--words", $0, "--user", "owner"] }
            let friend = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            let friendID = try #require(try await server.database.writer.read {
                try String.fetchOne($0, sql: "SELECT user_id FROM account WHERE label = 'Sam'")
            })
            let (owners, friends) = ("55555555-0000-4000-8000-000000000001", "66666666-0000-4000-8000-000000000001")
            func read<Answer: Decodable>(_ uri: String, _ keys: Keys, as answer: Answer.Type) async throws -> Answer {
                let said = try await server.ask(.get, uri, key: keys.readKey)
                #expect(said.status == .ok, "\(uri): \(String(decoding: said.body, as: UTF8.self))")
                return try APIJSONCoding.decode(answer, from: said.body)
            }
            func send(_ lift: Data, _ keys: Keys) async throws -> LoggedWorkoutReceipt {
                let said = try await server.ask(.post, "/train/workouts", key: keys.appWriteKey, body: lift)
                #expect(said.status == .ok, "\(String(decoding: said.body, as: UTF8.self))")
                return try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: said.body)
            }

            // TRAIN is the same for both, and one with no Hevy starts from the ready-made routines.
            for keys in [owner, friend] {
                #expect(try await read("/train", keys, as: TrainHomePayload.self).parts
                    == TrainParts([.lift, .run, .watch, .watchRun, .machines, .stretch]))
            }
            #expect(try await read("/train", friend, as: TrainHomePayload.self).routines.map(\.routineID) == StarterRoutines.all.map(\.id))
            #expect(try await server.ask(.get, "/train/routines/starter-push", key: friend.readKey).status == .ok)

            // The owner's 80 kg is in the server's settings.
            try await weighIn(friends, 64, key: friend.appWriteKey, on: server)
            let (ownersLift, friendsLift) = (try lift(owners, 60, on: server), try lift(friends, 50, on: server))
            #expect(try await send(ownersLift, owner).state == .scored)
            let before = try server.rows(of: "owner")
            let receipt = try await send(friendsLift, friend)
            #expect(receipt.state == .scored && !receipt.duplicate && receipt.workoutID == "ironroad-\(friends)")
            #expect(try server.rows(of: "owner") == before, "a friend's lift reached the owner's rows")
            let paid = try await paid(on: server)
            #expect(paid.count == 2 && paid["owner"]?.kilograms == 80 && paid[friendID]?.kilograms == 64, "\(paid)")
            #expect(paid.values.allSatisfy { $0.xp > 0 }, "\(paid)")

            for (keys, mine, theirs, kilograms) in [(owner, owners, friends, 60.0), (friend, friends, owners, 50)] {
                let log = String(decoding: try await server.ask(.get, "/workouts", key: keys.readKey).body, as: UTF8.self)
                #expect(log.contains(mine) && !log.contains(theirs))
                #expect(try await server.ask(.get, "/workouts/ironroad-\(mine)", key: keys.readKey).status == .ok)
                for uri in ["/workouts/ironroad-\(theirs)", "/train/past/workout:ironroad-\(theirs)"] {
                    #expect(try await server.ask(.get, uri, key: keys.readKey).status == .notFound, "\(uri)")
                }
                let press = try await read("/train/figures?ids=press", keys, as: TrainFiguresPayload.self).exercises.first
                #expect(press?.lastSets.compactMap(\.weightKilograms) == [kilograms], "a last time that is somebody else's")
            }
            // What the owner made up in Hevy has a name that nobody else is told.
            for (keys, title) in [(owner, "Ollie's own"), (friend, "made-up")] {
                #expect(try await read("/train/figures?ids=made-up", keys, as: TrainFiguresPayload.self).exercises.map(\.title) == [title])
            }
            let list = String(decoding: try await server.ask(.get, "/train/exercises", key: friend.readKey).body, as: UTF8.self)
            #expect(list.contains("Press") && !list.contains("Ollie's own"))

            // Sent again it is the same lift, and the owner's is not the friend's to send.
            let after = try ["owner", friendID].map { try server.rows(of: $0) }
            let again = try await send(friendsLift, friend)
            #expect(again.duplicate && again.state == .scored)
            #expect(try await server.ask(.post, "/train/workouts", key: friend.appWriteKey, body: ownersLift).status == .conflict)
            #expect(try ["owner", friendID].map { try server.rows(of: $0) } == after)
        }
    }

    /// The owner's weight is never used for them (`BODY_MASS_KG`).
    @Test("A player who has not said what they weigh keeps their lift, and is paid for it once they have")
    func weighsInLater() async throws {
        // The same reading is sent twice, and its time is part of it.
        try await withServer(changing: ["WORKOUT_XP_FINALIZATION_POLICY": "immediateNeutral"], clockStands: true) { server in
            #expect(try await server.ask(.put, "/dev/hevy/exercise-templates", key: Self.secret, body: Self.exercises).status == .ok)
            let friend = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            let id = "66666666-0000-4000-8000-000000000001", sent = try lift(id, 50, on: server)
            func send() async throws -> LoggedWorkoutReceipt {
                let said = try await server.ask(.post, "/train/workouts", key: friend.appWriteKey, body: sent)
                return try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: said.body)
            }
            func log() async throws -> WorkoutListPayload {
                try JSONDecoder().decode(WorkoutListPayload.self, from: await server.ask(.get, "/workouts", key: friend.readKey).body)
            }
            // The app is told what is missing, when it is sent and in the Log.
            let kept = try await send(), before = try await log()
            #expect(kept.state == .pending && kept.needsWeight == true)
            #expect(before.workouts.isEmpty && before.waiting?.map(\.id) == ["ironroad-\(id)"])
            #expect(try await paid(on: server).isEmpty)

            // The weight pays it by itself, and once.
            try await weighIn(id, 64, key: friend.appWriteKey, on: server)
            let after = try await log(), xp = try await paid(on: server).values.map(\.xp)
            #expect(after.workouts.map(\.id) == ["ironroad-\(id)"] && after.waiting == nil)
            #expect(try await paid(on: server).values.map(\.kilograms) == [64])
            try await weighIn(id, 64, key: friend.appWriteKey, on: server)
            let again = try await send()
            #expect(again.state == .scored && again.duplicate && again.needsWeight == nil)
            #expect(try await paid(on: server).values.map(\.xp) == xp && xp.count == 1)
        }
    }

    /// Who is let in is the owner's to say, and it is the only gate there is.
    @Test("Somebody still on the waiting list is given no key, and can log nothing")
    func theWaitingListLiftsNothing() async throws {
        try await withServer { server in
            let answer = try await server.signIn(as: "test.sam"), told = String(decoding: answer.body, as: UTF8.self)
            #expect(answer.status == .accepted && !told.contains("Key"), "\(told)")
            let sent = try lift("66666666-0000-4000-8000-000000000001", 50, on: server)
            for (method, uri) in [(HTTPRequest.Method.get, "/train"), (.get, "/train/exercises"), (.post, "/train/workouts")] {
                #expect(try await server.ask(method, uri, key: nil, body: method == .post ? sent : nil).status == .unauthorized, "\(uri)")
            }
            let kept = try await server.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM logged_workout") }
            #expect(kept == 0)
        }
    }

    /// `IRONROAD_TRAIN_PARTS` is the way back.
    @Test("Lifting is switched on and off for everybody alike")
    func liftingForEverybodyOrNobody() async throws {
        for (parts, isOn) in [("lift,watch", true), ("run", false)] {
            try await withServer(changing: ["IRONROAD_TRAIN_PARTS": parts]) { server in
                // With the exercise there either way, only the switch can say no.
                #expect(try await server.ask(.put, "/dev/hevy/exercise-templates", key: Self.secret, body: Self.exercises).status == .ok)
                let owner = try await server.join(as: "test.ollie") { ["account-link", "--words", $0, "--user", "owner"] }
                let friend = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
                for keys in [owner, friend] {
                    #expect(try await server.ask(.get, "/train/figures?ids=press", key: keys.readKey).status == (isOn ? .ok : .serviceUnavailable))
                }
            }
        }
    }

    /// A phone sends a workout again whenever it did not hear the answer. A run
    /// is in Apple Health as well, and the app reads it there like any other.
    @Test("A lift and a run saved in Train and sent twice, and then Health's copies of the run, are each paid once")
    func aReplayedSavePaysOnce() async throws {
        try await withServer(changing: ["WORKOUT_XP_FINALIZATION_POLICY": "immediateNeutral"]) { server in
            let owner = try await server.join(as: "test.ollie") { ["account-link", "--words", $0, "--user", "owner"] }
            let press = """
                [{"id": "press", "title": "Press", "type": "weight_reps", "primary_muscle_group": "chest", \
                "secondary_muscle_groups": ["triceps"], "is_custom": false}]
                """
            #expect(try await server.ask(.put, "/dev/hevy/exercise-templates", key: Self.secret, body: Data(press.utf8)).status == .ok)

            let now = Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down))
            let id = "33333333-0000-4000-8000-000000000001", start = now.addingTimeInterval(-10_800)
            /// The run under an ID, as Ironroad measured it or as Health tells it.
            func run(_ id: String, late: Double = 0, active: Double = 1_800, metres: Double = 5_000) throws -> Data {
                try APIJSONCoding.encode(HealthActivitySubmission(
                    submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
                    startedAt: start.addingTimeInterval(late), endedAt: start.addingTimeInterval(1_800 + late), activeSeconds: active,
                    distanceMetres: metres, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6))
            }
            let track = try APIJSONCoding.encode(ActivityTrackSubmission(
                recordID: "health-\(id)", runID: id, activity: .running, startedAt: start, endedAt: start.addingTimeInterval(1_800),
                activeSeconds: 1_800, distanceMetres: 5_000, isIndoor: false, distanceSource: .gps,
                metres: (1...180).map { Double($0) * 5_000 / 180 }))
            let lift = try APIJSONCoding.encode(LoggedWorkoutSubmission(
                schemaVersion: 1, id: "33333333-0000-4000-8000-000000000002", routineID: nil, title: "Push",
                startedAt: now.addingTimeInterval(-3_600), endedAt: now, keepBoth: false,
                exercises: [.init(templateID: "press", title: "Press", supersetID: nil,
                                  sets: [LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8)])]))

            func send(_ what: String, _ uri: String, _ body: Data, isNew: Bool) async throws {
                let before = try server.rows(of: "owner")
                let answer = try await server.ask(.post, uri, key: owner.appWriteKey, body: body)
                #expect((200..<300).contains(answer.status.code), "\(what): \(String(decoding: answer.body, as: UTF8.self))")
                let after = try server.rows(of: "owner"), changed = before.keys.filter { before[$0] != after[$0] }.sorted()
                #expect(changed.isEmpty != isNew, "\(what) changed \(changed)")
            }
            try await send("the run", "/activities/health", run(id), isNew: true)
            try await send("its track", "/activities/track", track, isNew: true)
            try await send("the lift", "/train/workouts", lift, isNew: true)
            try await send("the run again", "/activities/health", run(id), isNew: false)
            try await send("its track again", "/activities/track", track, isNew: false)
            try await send("the lift again", "/train/workouts", lift, isNew: false)
            try await send("Health's copy", "/activities/health", run(id, active: 1_795, metres: 4_985), isNew: false)
            // Apple does not promise that a Watch and an iPhone know it by one ID.
            try await send("Health's copy under another ID", "/activities/health",
                           run("44444444-0000-4000-8000-000000000001", late: 1, metres: 5_010), isNew: false)

            let paid = try await server.database.writer.read { db in
                try Double.fetchAll(db, sql: "SELECT SUM(xp) FROM xp_event WHERE user_id = 'owner' AND kind = 'earned' GROUP BY workout_id")
            }
            #expect(paid.count == 2 && paid.allSatisfy { $0 > 0 }, "\(paid)")
        }
    }

    /// `BODY_MASS_KG` is the owner's own weight.
    private func weights(_ players: [Player], on server: Server) async throws {
        func weight(of player: Player) async throws -> (HTTPResponse.Status, Double?) {
            let answer = try await server.ask(.get, "/body-mass", key: player.keys.readKey)
            return (answer.status, try? APIJSONCoding.decode(BodyMassStatePayload.self, from: answer.body).averageKilograms)
        }
        #expect(try await weight(of: players[0]) == (.ok, 80))
        #expect(try await weight(of: players[1]) == (.notFound, nil))
        let reading = BodyMassReadingRequest(readingID: "mass-\(players[1].run)", kilograms: 64,
            measuredAt: Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down) - 60), source: .manual)
        let answer = try await server.ask(.post, "/body-mass", key: players[1].keys.appWriteKey, body: APIJSONCoding.encode(reading))
        #expect(answer.status == .ok, "\(String(decoding: answer.body, as: UTF8.self))")
        #expect(try await weight(of: players[1]) == (.ok, 64))
        #expect(try await weight(of: players[0]) == (.ok, 80))
    }

    /// Somebody let in while the server is running is on its rounds at once.
    @Test("What the server does by the clock, it does for everyone")
    func timedWork() async throws {
        try await withServer { server in
            let now = server.clock.now()
            let weekends = SQLiteBonusWeekendStore(database: server.database)
            try await weekends.configure(enabled: true, at: now, seed: 42)
            _ = try await weekends.live(at: now.addingTimeInterval(366 * Self.day)) // so that next year's are settled too
            let weekend = try #require(try await server.database.writer.read {
                try Double.fetchOne($0, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE starts_at > ?",
                                    arguments: [now.timeIntervalSince1970])
            })
            _ = try server.clock.advance(by: weekend + 600 - now.timeIntervalSince1970)
            _ = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            let service = try #require(server.services.first { $0 is BonusWeekendService })
            let running = Task { try await service.run() }
            defer { running.cancel() }
            var told = 0
            let began = ContinuousClock.now
            for _ in 0..<1_000 where told < 2 {
                try await Task.sleep(for: .milliseconds(50))
                told = try await server.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM bonus_weekend_notice") } ?? 0
            }
            #expect(told == 2)
            // A round is a minute long, so this was the first.
            #expect(ContinuousClock.now - began < .seconds(60))
        }
    }

    @Test("A phone that passes to another player takes none of the first one's notices with it")
    func phoneChangesHands() async throws {
        try await withServer { server in
            let owner = try await server.join(as: "test.ollie") { ["account-link", "--words", $0, "--user", "owner"] }
            let phone = "33333333-0000-4000-8000-000000000001"
            func register(_ key: String) async throws -> HTTPResponse.Status {
                try await server.ask(.put, "/devices/\(phone)/push", key: key, body: JSONSerialization.data(withJSONObject: [
                    "schemaVersion": 1, "platform": "ios", "environment": "sandbox", "token": String(repeating: "3c", count: 32),
                    "expectedRevision": NSNull(), "appVersion": "0.1.0"] as [String: Any])).status
            }
            #expect(try await register(owner.notificationWriteKey) == .ok)
            #expect(try await server.ask(.post, "/auth/sign-out", key: owner.appWriteKey,
                                         body: Data(#"{"schemaVersion":1,"reason":"player"}"#.utf8)).status == .noContent)
            func registrations() throws -> [String] {
                try server.database.writer.read { db in
                    try Row.fetchAll(db, sql: """
                        SELECT account.label, enabled, disabled_reason FROM device_push_registration JOIN account USING (user_id)
                        """).map { "\($0["label"] as String? ?? "owner") \($0["enabled"] as Bool) \($0["disabled_reason"] as String? ?? "-")" }
                }
            }
            #expect(try registrations() == ["owner false signed_out"])
            let friend = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            #expect(try await register(friend.notificationWriteKey) == .ok)
            #expect(try registrations() == ["Sam true -"])
        }
    }

    // MARK: One iPhone, two players, and one account deleted

    /// The whole of it, through the routes and in the phone's own code: the owner
    /// plays and signs out, a friend signs in on the same iPhone, plays and
    /// deletes their account, and the owner signs in again.
    @Test("Two players share an iPhone, one deletes their account, and the other has the same history, levels, bag and plans to the last figure")
    func deletesAccount() async throws {
        try await withServer(changing: ["WORKOUT_XP_FINALIZATION_POLICY": "immediateNeutral"], clockStands: true) { server in
            // Nothing says who made one up, so the erase takes "made-up" too: the
            // owner has it in a plan and has never done it.
            let list = """
                [{"id": "press", "title": "Press", "type": "weight_reps", "primary_muscle_group": "chest", \
                "secondary_muscle_groups": ["triceps"], "is_custom": false}, \
                {"id": "made-up", "title": "Ollie's own", "type": "weight_reps", "primary_muscle_group": "lats", \
                "secondary_muscle_groups": ["biceps"], "is_custom": true}]
                """
            #expect(try await server.ask(.put, "/dev/hevy/exercise-templates", key: Self.secret, body: Data(list.utf8)).status == .ok)
            let iPhone = "44444444-0000-4000-8000-000000000001", token = String(repeating: "4d", count: 32)
            let now = Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down))
            let tomorrow = now.addingTimeInterval(Self.day)
            func give(_ user: String) throws {
                _ = try SQLiteOperatorItemGrantStore(databasePath: server.path).grant(
                    item: "lamp_lesser", quantity: 3, operationID: "two-players", at: server.clock.now(), for: UserID(user))
            }
            func plan(_ request: XPForecastPlanCreateRequest, _ keys: Keys) async throws {
                let answer = try await server.ask(.post, "/forecast/plans", key: keys.appWriteKey, body: APIJSONCoding.encode(request))
                #expect(answer.status == .created, "\(String(decoding: answer.body, as: UTF8.self))")
            }
            func delete(_ keys: Keys, signingInAs subject: String) async throws -> Bool {
                let challenge = try await server.phone.challenge()
                return try await server.phone.deleteAccount(challenge, identityToken: server.note(for: challenge, as: subject),
                                                            authorizationCode: nil, appWriteKey: keys.appWriteKey)
            }
            func mayDelete(_ keys: Keys) async throws -> Bool {
                let answer = try await server.ask(.get, "/account", key: keys.readKey)
                return SignInExchange.canBeDeleted((answer.status.code, answer.body))
            }

            // The owner plays, and signs out.
            let owner = try await server.join(as: "test.ollie") { ["account-link", "--words", $0, "--user", "owner"] }
            let atFirst = try await figures(owner.readKey, on: server)
            try give("owner")
            try await play(Player(name: "the owner", id: "owner", keys: owner, run: "44444444-0000-4000-8000-000000000002",
                                  phone: iPhone, token: token, metres: 5_000, balance: 41), beside: "nobody", on: server)
            let lift = LoggedWorkoutSubmission(
                schemaVersion: 1, id: "44444444-0000-4000-8000-000000000003", routineID: nil, title: "Push",
                startedAt: now.addingTimeInterval(-10_800), endedAt: now.addingTimeInterval(-7_200), keepBoth: false,
                exercises: [.init(templateID: "press", title: "Press", supersetID: nil,
                                  sets: [LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8)])])
            #expect(try await server.ask(.post, "/train/workouts", key: owner.appWriteKey, body: APIJSONCoding.encode(lift)).status == .ok)
            for templateID in ["press", "made-up"] {
                try await plan(XPForecastPlanCreateRequest(templateID: templateID, plannedAt: tomorrow, timeZone: "UTC"), owner)
            }
            let run = PlannedExercisePayload(kind: .init(activity: .running, isIndoor: false), target: .metres(5_000))
            try await plan(XPForecastPlanCreateRequest(exercise: run, plannedAt: tomorrow, timeZone: "UTC"), owner)
            await server.runner.drain()
            let before = try await figures(owner.readKey, on: server)
            for uri in ["/workouts", "/skills", "/skills/chest/ledger", "/bag", "/forecast/plans"] {
                #expect(before[uri] != atFirst[uri], "\(uri) says nothing of what the owner did")
            }
            #expect(before.keys.filter { $0.hasPrefix("/workouts/") }.count == 2 && before.keys.filter { $0.hasPrefix("/forecast/plans/") }.count == 3)
            #expect(try await !mayDelete(owner))
            await #expect(throws: SignInProblem.ownerStays) { try await delete(owner, signingInAs: "test.ollie") }
            #expect(await server.phone.signOut(OwedSignOut(address: Self.address, appWriteKey: owner.appWriteKey, reason: .player)))
            await server.runner.drain()
            let kept = try server.rows(of: "owner")

            // A friend signs in on the same iPhone, and plays.
            let friend = try await server.join(as: "test.sam") { ["account-admit", "--words", $0, "--label", "Sam"] }
            let friendID = try #require(try await server.database.writer.read {
                try String.fetchOne($0, sql: "SELECT user_id FROM account WHERE label = 'Sam'")
            })
            try give(friendID)
            // An iPhone has one registration for notices, and it is the new
            // player's now. What was still to be sent to it for the owner goes.
            let passing = Set(SQLiteNotificationEventKind.allCases.map(\.deliveryTable) + ["device_push_registration"])
            try await play(Player(name: "the friend", id: friendID, keys: friend, run: "55555555-0000-4000-8000-000000000001",
                                  phone: iPhone, token: token, metres: 3_000, balance: 73), beside: "owner", passing: passing, on: server)
            try await plan(XPForecastPlanCreateRequest(exercise: run, plannedAt: tomorrow, timeZone: "UTC"), friend)

            // The friend deletes their account.
            #expect(try await mayDelete(friend))
            await #expect(throws: SignInProblem.notTheirAccount) { try await delete(friend, signingInAs: "test.ollie") }
            #expect(try await server.ask(.get, "/bag", key: friend.readKey).status == .ok)
            // This server has no key to ask Apple with, and says so.
            #expect(try await !delete(friend, signingInAs: "test.sam"))
            #expect(try await server.ask(.get, "/bag", key: friend.readKey).status == .unauthorized)
            #expect(try await !delete(friend, signingInAs: "test.sam"), "the phone takes a second try to mean that it is done")
            await server.runner.drain()
            // The pass a day later, which takes the account's own row as well.
            _ = try await SQLiteAccountDeletionStore(database: server.database).eraseRequested(at: server.clock.now().addingTimeInterval(2 * Self.day))
            #expect(try server.rows(of: friendID).filter { !$0.value.isEmpty }.keys.sorted() == [])
            let left = try server.rows(of: "owner")
            #expect(kept.keys.filter { kept[$0] != left[$0] && !passing.contains($0) } == [])

            // The owner signs in on it again.
            guard case .signedIn(let again) = try await server.signInOnThePhone(as: "test.ollie") else { Issue.record("Not let in"); return }
            #expect(again.accountTag == owner.accountTag)
            let after = try await figures(again.readKey, on: server)
            #expect(after.keys.sorted() == before.keys.sorted())
            for (uri, told) in before.sorted(by: { $0.key < $1.key }) { #expect(after[uri] == told, "\(uri)") }

            // Whoever deleted their account is a stranger again, and waits like one.
            guard case .waiting = try await server.signInOnThePhone(as: "test.sam") else { Issue.record("Let in without the owner's word"); return }
        }
    }

    /// What the phone is told of a player's history, levels, bag and plans, by
    /// address: each workout's own page, each skill's and each plan's as well.
    private func figures(_ key: String, on server: Server) async throws -> [String: String] {
        var asking = ["/workouts", "/skills", "/bag", "/equipment", "/forecast/plans", "/train"]
            + Skill.allCases.map { "/skills/\($0.rawValue)/ledger" }
        var told: [String: String] = [:]
        while let uri = asking.popLast() {
            let answer = try await server.ask(.get, uri, key: key)
            #expect(answer.status == .ok, "\(uri): \(String(decoding: answer.body, as: UTF8.self))")
            let page = try JSONSerialization.jsonObject(with: answer.body, options: .fragmentsAllowed)
            told[uri] = Self.spelled(page)
            func ids(_ list: String) -> [String] {
                ((page as? [String: Any])?[list] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            }
            if uri == "/workouts" { asking += ids("workouts").map { "/workouts/\($0)" } }
            if uri == "/forecast/plans" { asking += ids("plans").map { "/forecast/plans/\($0)/routine?timeZone=UTC" } }
        }
        return told
    }

    /// Swift orders a dictionary afresh each time, so a list goes by what is in
    /// it, and a number by twelve figures: the last of sixteen is the order that
    /// a sum was added in.
    private static func spelled(_ value: Any) -> String {
        switch value {
        case let object as [String: Any]: "{\(object.map { "\($0.key): \(spelled($0.value))" }.sorted().joined(separator: ", "))}"
        case let list as [Any]: "[\(list.map(spelled).sorted().joined(separator: ", "))]"
        case let number as NSNumber: String(format: "%.12g", number.doubleValue)
        default: "\(value)"
        }
    }

    /// Sends what a phone sends, one thing at a time, and after each looks for a
    /// change in every row the other player has, but for what passes to this one.
    private func play(_ player: Player, beside other: String, passing: Set<String> = [], on server: Server) async throws {
        let now = Date(timeIntervalSince1970: server.clock.now().timeIntervalSince1970.rounded(.down))
        // Health counts a run by the UTC day it ends, even if it started the day before.
        let run = HealthActivitySubmission(submissionID: "health-\(player.run)", workoutUUID: player.run, sourceRevision: 1,
            activity: .running, startedAt: now.addingTimeInterval(-1_800), endedAt: now,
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
            let (mine, theirs) = (try server.rows(of: player.id), try server.rows(of: other))
            let answer = try await server.ask(method, uri, key: key, body: body)
            #expect(answer.status == .ok, "\(what) from \(player.name): \(String(decoding: answer.body, as: UTF8.self))")
            let after = try server.rows(of: other)
            #expect(theirs.keys.filter { theirs[$0] != after[$0] && !passing.contains($0) } == [], "\(what) from \(player.name) reached the other's rows")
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
