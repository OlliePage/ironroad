import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// The lifts of anybody but the server's own player, on a real store and the
/// real composition. `TwoPlayersTests` sends them through the routes.
@Suite("Everybody else's lifts")
struct OthersLiftsTests {
    /// 21:30 on an evening. A lift is 18:00 to 19:00.
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let friend = AccountDataFixture.friend
    private struct NoHevy: Error {}

    /// What a workout paid, and the weight it was scored by.
    private struct Paid: Sendable {
        let xp, kilograms: Double
    }

    private struct World {
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let ownersKilograms: Double

        /// The owner's weight is in the settings, and nobody else's is.
        init(ownersKilograms: Double = 80) throws {
            database = try IronroadDatabase.inMemory()
            self.ownersKilograms = ownersKilograms
            try database.writer.write { db in
                for (user, tag) in zip(AccountDataFixture.users, ["a", "b"]) {
                    try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user.rawValue, String(repeating: tag, count: 64)])
                    // As letting somebody in does (`SQLiteAccountCommands.admit`): no lift is scored without them.
                    try provisionDefaultNotificationPreferences(for: user, at: OthersLiftsTests.now, in: db)
                }
            }
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { OthersLiftsTests.now }, projectionBodyMassResolver: { _, _, user in user == .owner ? ownersKilograms : nil },
                refreshExerciseTemplates: {
                    [HevyExerciseTemplate(id: "press", title: "Press", type: "weight_reps", primaryMuscleGroup: .chest,
                                          secondaryMuscleGroups: [.triceps], isCustom: false),
                     HevyExerciseTemplate(id: "dip", title: "Dip", type: "bodyweight_weighted", primaryMuscleGroup: .triceps,
                                          secondaryMuscleGroups: [], isCustom: false)]
                })
        }

        /// A server started on this database.
        func start() async throws -> ServerComposition {
            try await ServerComposition.build(
                stores: stores.stores,
                settings: ServerSettings(
                    webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil,
                    bodyMassKilograms: ownersKilograms, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                    archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("others-\(UUID().uuidString)"),
                    activityScoringEnabled: true),
                fetchWorkout: { _ in throw NoHevy() }, currentUser: SingleOwnerUserResolver(),
                now: { OthersLiftsTests.now }, logger: Logger(label: "test.others-lifts") { _ in SwiftLogNoOpLogHandler() })
        }

        /// Keeps a lift as the route does, and tells the ID it is scored under.
        func keep(_ n: Int, for user: UserID) async throws -> String {
            let id = AccountDataFixture.uuid(n, of: user)
            let lift = LoggedWorkoutSubmission(
                schemaVersion: 1, id: id, routineID: nil, title: "Upper", startedAt: now.addingTimeInterval(-12_600),
                endedAt: now.addingTimeInterval(-9_000), keepBoth: false, exercises: [
                    .init(templateID: "press", title: "Press", supersetID: nil,
                          sets: Array(repeating: LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8), count: 3)),
                    .init(templateID: "dip", title: "Dip", supersetID: nil,
                          sets: [LoggedSet(kind: "normal", weightKilograms: 20, repetitions: 6)])
                ])
            let kept = try await stores.loggedWorkouts.record(lift, body: APIJSONCoding.encode(lift), receivedAt: now, for: user)
            #expect(kept == .recorded)
            return LoggedWorkouts.idPrefix + id
        }

        func weigh(_ user: UserID, kilograms: Double) async throws {
            _ = try await stores.bodyMass.record(
                BodyMassReadingRequest(readingID: "mass-\(AccountDataFixture.uuid(40, of: user))", kilograms: kilograms,
                                       measuredAt: now.addingTimeInterval(-60), source: .manual), receivedAt: now, for: user)
        }

        /// Nil until it is scored.
        func paid(_ workoutID: String, for user: UserID) async throws -> Paid? {
            try await database.writer.read { db in
                try Row.fetchOne(db, sql: """
                    SELECT json_extract(input_json, '$.bodyMassAtIngestKilograms') AS kilograms, (
                        SELECT SUM(xp) FROM xp_event WHERE user_id = :user AND workout_id = :workout AND kind = 'earned') AS xp
                    FROM workout_scoring_input WHERE user_id = :user AND workout_id = :workout
                    """, arguments: ["user": user.rawValue, "workout": workoutID])
                    .map { Paid(xp: $0["xp"] ?? 0, kilograms: $0["kilograms"]) }
            }
        }

        func rows(of user: UserID) throws -> [String: [String]] { try AccountDataFixture.rows(of: user, in: database) }
    }

    @Test("A friend's lift is paid what anybody of their weight is paid, and changes nothing of the owner's")
    func ownWeight() async throws {
        let world = try World(), server = try await world.start()
        let owners = try await world.keep(1, for: .owner)
        #expect(await server.ingest.submitLogged(workoutID: owners) == .scored)
        let before = try world.rows(of: .owner)

        try await world.weigh(Self.friend, kilograms: 64)
        let theirs = try await world.keep(1, for: Self.friend)
        let queue = try #require(await server.othersLifts?.queue(for: Self.friend))
        #expect(await queue.ingest.submitLogged(workoutID: theirs) == .scored)
        await server.runner.drain()
        #expect(AccountDataFixture.differences(before, try world.rows(of: .owner)) == [])

        // Somebody of that weight, on a server with nobody else.
        let alone = try World(ownersKilograms: 64), only = try await alone.start()
        let same = try await alone.keep(1, for: .owner)
        #expect(await only.ingest.submitLogged(workoutID: same) == .scored)
        let friend = try #require(try await world.paid(theirs, for: Self.friend))
        let twin = try #require(try await alone.paid(same, for: .owner))
        let owner = try #require(try await world.paid(owners, for: .owner))
        #expect(friend.kilograms == 64 && owner.kilograms == 80)
        #expect(friend.xp > 0 && abs(friend.xp - twin.xp) < 1e-6 && abs(friend.xp - owner.xp) > 1e-6, "\(friend) \(twin) \(owner)")
    }

    @Test("The owner is paid the same whether or not a friend lifts beside them")
    func ownersFigures() async throws {
        func owners(besideAFriend: Bool) async throws -> [String] {
            let world = try World(), server = try await world.start()
            if besideAFriend {
                try await world.weigh(Self.friend, kilograms: 64)
                let theirs = try await world.keep(1, for: Self.friend)
                #expect(await server.othersLifts?.queue(for: Self.friend)?.ingest.submitLogged(workoutID: theirs) == .scored)
            }
            let mine = try await world.keep(1, for: .owner)
            #expect(await server.ingest.submitLogged(workoutID: mine) == .scored)
            await server.runner.drain()
            return try await world.database.writer.read { db in
                try String.fetchAll(db, sql: """
                    SELECT printf('%s %.6f', skill, xp) FROM xp_event WHERE user_id = 'owner'
                    UNION ALL SELECT printf('%s %.6f', exercise_id, peak) FROM rolling_best WHERE user_id = 'owner'
                    UNION ALL SELECT printf('%.3f', json_extract(input_json, '$.bodyMassAtIngestKilograms')) FROM workout_scoring_input
                        WHERE user_id = 'owner' ORDER BY 1
                    """)
            }
        }
        let (alone, beside) = (try await owners(besideAFriend: false), try await owners(besideAFriend: true))
        #expect(alone.count > 3 && alone == beside)
    }

    @Test("A friend who has not said what they weigh keeps the lift, and is paid once when they do")
    func noWeightYet() async throws {
        let world = try World(), server = try await world.start(), lifts = try #require(server.othersLifts)
        let theirs = try await world.keep(1, for: Self.friend)
        #expect(await lifts.queue(for: Self.friend)?.ingest.submitLogged(workoutID: theirs) == .pending)
        #expect(try await lifts.retry() == [], "It waits, and has not failed")
        #expect(try await world.paid(theirs, for: Self.friend) == nil)
        #expect(try await world.stores.monitoring.measure(at: Self.now, for: Self.friend).failedIngests == 0)

        // It says what is missing, and stands in their Log meanwhile.
        #expect(await lifts.queue(for: Self.friend)?.ingest.waitsForWeight(workoutID: theirs) == true)
        #expect(try await world.stores.loggedWorkouts.waitingForWeight(for: Self.friend) == [WaitingWorkoutPayload(
            id: theirs, title: "Upper", startedAt: Self.now.addingTimeInterval(-12_600), endedAt: Self.now.addingTimeInterval(-9_000), setCount: 4)])
        #expect(try await world.stores.loggedWorkouts.waitingForWeight(for: .owner) == [])

        try await world.weigh(Self.friend, kilograms: 64)
        await lifts.weightGiven(by: Self.friend)
        #expect(try await world.paid(theirs, for: Self.friend)?.kilograms == 64)
        #expect(await lifts.queue(for: Self.friend)?.ingest.waitsForWeight(workoutID: theirs) == false)
        #expect(try await world.stores.loggedWorkouts.waitingForWeight(for: Self.friend) == [])
        let after = try world.rows(of: Self.friend)
        // A second weight, the next round and the same lift sent again pay nothing more.
        await lifts.weightGiven(by: Self.friend)
        #expect(try await lifts.retry() == [])
        #expect(await lifts.queue(for: Self.friend)?.ingest.submitLogged(workoutID: theirs) == .scored)
        #expect(AccountDataFixture.differences(after, try world.rows(of: Self.friend)) == [])
    }

    @Test("The next retry pays a saved lift whose first claim failed, for each player without restarting")
    func unclaimedAfterSave() async throws {
        let world = try World(), server = try await world.start()
        let lifts = try #require(server.othersLifts)
        let queue = try #require(await lifts.queue(for: Self.friend))
        try await world.weigh(Self.friend, kilograms: 64)
        let owners = try await world.keep(1, for: .owner)
        let theirs = try await world.keep(1, for: Self.friend)

        // Saving succeeded, then the first claim failed before it could leave a row to retry.
        try await world.database.writer.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER reject_claim BEFORE INSERT ON ingest
                BEGIN SELECT RAISE(ABORT, 'first claim failed'); END
                """)
        }
        #expect(await server.ingest.submitLogged(workoutID: owners) == .pending)
        #expect(await queue.ingest.submitLogged(workoutID: theirs) == .pending)
        try await world.database.writer.write { db in try db.execute(sql: "DROP TRIGGER reject_claim") }
        #expect(try await world.stores.loggedWorkouts.unclaimed(for: .owner) == [owners])
        #expect(try await world.stores.loggedWorkouts.unclaimed(for: Self.friend) == [theirs])

        #expect(try await server.ingest.retryFailedWorkouts() == [owners])
        #expect(try await world.paid(owners, for: .owner)?.kilograms == 80)
        #expect(try await world.paid(theirs, for: Self.friend) == nil)
        #expect(try await lifts.retry() == [theirs])
        #expect(try await world.paid(theirs, for: Self.friend)?.kilograms == 64)

        #expect(try await server.ingest.retryFailedWorkouts() == [])
        #expect(try await lifts.retry() == [])
        #expect(await server.ingest.submitLogged(workoutID: owners) == .scored)
        #expect(await queue.ingest.submitLogged(workoutID: theirs) == .scored)
        let awards = try await world.database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award WHERE kind = 'earned' AND workout_id IN (?, ?)",
                             arguments: [owners, theirs])
        }
        #expect(awards == 2)
    }

    /// One kept and not begun, and one that was being scored.
    @Test("A friend's lifts that a stopped server left are paid when it starts")
    func restart() async throws {
        let world = try World()
        try await world.weigh(Self.friend, kilograms: 64)
        let kept = try await world.keep(1, for: Self.friend)
        let ledger = SQLiteIngestLedger(database: world.database, now: { Self.now }, user: Self.friend)
        let begun = "ironroad-\(AccountDataFixture.uuid(2, of: Self.friend))"
        let lift = LoggedWorkoutSubmission(
            schemaVersion: 1, id: AccountDataFixture.uuid(2, of: Self.friend), routineID: nil, title: "Later",
            startedAt: Self.now.addingTimeInterval(-7_200), endedAt: Self.now.addingTimeInterval(-3_600), keepBoth: false,
            exercises: [.init(templateID: "press", title: "Press", supersetID: nil,
                              sets: [LoggedSet(kind: "normal", weightKilograms: 62.5, repetitions: 8)])])
        _ = try await world.stores.loggedWorkouts.record(lift, body: APIJSONCoding.encode(lift), receivedAt: Self.now, for: Self.friend)
        #expect(try await ledger.claim(workoutID: begun, staleAfter: 0))
        // Hevy's own, which another queue would look after.
        #expect(try await ledger.claim(workoutID: "hevy-1", staleAfter: 0))

        let server = try await world.start()
        await server.runner.drain()
        for workoutID in [kept, begun] { #expect(try await world.paid(workoutID, for: Self.friend)?.xp ?? 0 > 0, "\(workoutID)") }
        #expect(try await ledger.recoverableWorkoutIDs() == ["hevy-1"])
        #expect(try await server.othersLifts?.retry() == [])
    }

    /// The first friend's ledger cannot be read, and the second's lift is tried again all the same.
    @Test("One player's fault does not stop another's lift from being tried again, or the server from starting")
    func onesFault() async throws {
        struct Broken: Error {}
        /// A ledger that answers nobody, for the first of the two.
        struct Ledger: IngestLedger {
            func claim(workoutID: String, staleAfter: TimeInterval) async throws -> Bool { throw Broken() }
            func markCompleted(workoutID: String) async throws { throw Broken() }
            func markFailed(workoutID: String, error: String) async throws { throw Broken() }
            func recoverableWorkoutIDs() async throws -> [String] { throw Broken() }
            func claimFailedWorkoutIDs() async throws -> [String] { throw Broken() }
            func status(workoutID: String) async throws -> IngestStatus? { throw Broken() }
        }
        let good = InMemoryIngestLedger(), second = try UserID("second"), stores = try World().stores
        for workoutID in ["ironroad-1", "hevy-1"] {
            #expect(await good.claim(workoutID: workoutID, staleAfter: 60))
            await good.markFailed(workoutID: workoutID, error: "no weight")
        }
        let lifts = OthersLifts(servers: .owner, everybody: EveryPlayer(.owner, open: { [.owner, Self.friend, second] }), workouts: nil,
                                runner: ImmediateBackgroundRunner(), logger: Logger(label: "test.others-lifts") { _ in SwiftLogNoOpLogHandler() }) { user in
            Self.queue(user == second ? good : Ledger(), stores)
        }
        #expect(try await lifts.retry() == ["ironroad-1"])
        #expect(await good.recoverableWorkoutIDs() == ["hevy-1"])
        try await lifts.recover()
    }

    @Test("Each player has one queue, and the server's own player has none here")
    func oneQueueEach() async throws {
        let made = Made(), other = try UserID("another"), stores = try World().stores
        let lifts = OthersLifts(servers: .owner, everybody: EveryPlayer(.owner), workouts: nil, runner: ImmediateBackgroundRunner(),
                                logger: Logger(label: "test.others-lifts")) { user in
            made.note(user)
            return Self.queue(InMemoryIngestLedger(), stores)
        }
        for user in [Self.friend, other, Self.friend, .owner] { _ = await lifts.queue(for: user) }
        #expect(made.all == [Self.friend, other])
        #expect(await lifts.queue(for: .owner)?.ingest == nil)
    }

    private static func queue(_ ledger: any IngestLedger, _ stores: SQLiteStoreSet) -> HevyScoring {
        HevyScoring(
            processor: ScoringWorkoutProcessor(
                fetchWorkout: { _ in throw NoHevy() }, templates: stores.exerciseTemplates, scoreStore: stores.workoutScores,
                configuration: BodyweightConfiguration(bodyMassKilograms: 80)),
            ingest: WebhookIngestService(
                authenticator: WebhookAuthenticator(expectedHeader: "hook"), ledger: ledger, processor: Idle(),
                archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner()),
            runner: DetachedBackgroundRunner())
    }

    private struct Idle: WorkoutProcessor { func process(workoutID: String) async throws {} }

    private final class Made: @unchecked Sendable {
        private let lock = NSLock()
        private var users: [UserID] = []
        var all: [UserID] { lock.withLock { users } }
        func note(_ user: UserID) { lock.withLock { users.append(user) } }
    }
}
