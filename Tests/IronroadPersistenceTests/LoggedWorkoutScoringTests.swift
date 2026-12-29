import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// A lift logged here goes down the path Hevy's go down, on a real store and
/// the real composition, beside a Hevy that can send its own copy.
struct LoggedWorkoutScoringTests {
    /// 21:30 on an evening. The lift is 18:00 to 19:00.
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static func at(_ minutes: Double) -> Date { now.addingTimeInterval((minutes - 210) * 60) }
    private static let id = "3f2504e0-4f89-41d3-9a0c-0305e82c33aa"
    private static let ours = "ironroad-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"

    /// Hevy, as far as a server asks it anything.
    private actor Hevy {
        struct Unavailable: Error {}
        private var workouts: [String: HevyWorkout] = [:]
        private var failures = 0
        private var isHolding = false
        private var held: CheckedContinuation<Void, Never>?
        private(set) var asked: [String] = []

        func keep(_ workout: HevyWorkout) { workouts[workout.id ?? ""] = workout }
        func failTheNextTemplateRead() { failures = 1 }
        func workout(_ id: String) throws -> HevyWorkout {
            asked.append(id)
            guard let workout = workouts[id] else { throw Unavailable() }
            return workout
        }
        /// The next reads of the exercise list wait to be let go.
        func holdTemplateReads() { isHolding = true }
        func hasHeldOne() -> Bool { held != nil }
        func letGo() {
            isHolding = false
            held?.resume()
            held = nil
        }
        func templates() async throws -> [HevyExerciseTemplate] {
            if isHolding { await withCheckedContinuation { held = $0 } }
            if failures > 0 { failures -= 1; throw Unavailable() }
            return [
                HevyExerciseTemplate(id: "train-press", title: "Press", type: "weight_reps", primaryMuscleGroup: .chest,
                                     secondaryMuscleGroups: [.triceps], isCustom: false),
                HevyExerciseTemplate(id: "train-hold", title: "Hold", type: "duration", primaryMuscleGroup: .abdominals,
                                     secondaryMuscleGroups: [], isCustom: false),
                HevyExerciseTemplate(id: "AC1BB830", title: "Running", type: "distance_duration", primaryMuscleGroup: .cardio,
                                     secondaryMuscleGroups: [], isCustom: false),
                HevyExerciseTemplate(id: "train-dip", title: "Dip", type: "bodyweight_weighted", primaryMuscleGroup: .triceps,
                                     secondaryMuscleGroups: [], isCustom: false),
            ]
        }
    }

    private actor DevServer: DevForwarding {
        private(set) var forwarded: [String] = []
        func forward(workoutID: String) { forwarded.append(workoutID) }
    }

    private struct World {
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let hevy = Hevy()
        let logged: SQLiteLoggedWorkoutStore

        init() throws {
            database = try IronroadDatabase.inMemory()
            try database.writer.write { db in
                try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                               arguments: [UserID.owner.rawValue, String(repeating: "a", count: 64)])
            }
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { LoggedWorkoutScoringTests.now }, projectionBodyMassResolver: { _, _, _ in 80 },
                refreshExerciseTemplates: { [hevy] in try await hevy.templates() })
            logged = stores.loggedWorkouts
        }

        /// A server started on this database.
        func start() async throws -> ServerComposition {
            try await ServerComposition.build(
                stores: stores.stores,
                settings: ServerSettings(
                    webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, bodyMassKilograms: 80,
                    failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                    archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("train-\(UUID().uuidString)"),
                    activityScoringEnabled: true),
                fetchWorkout: { [hevy] in try await hevy.workout($0) }, currentUser: SingleOwnerUserResolver(),
                now: { LoggedWorkoutScoringTests.now }, logger: Logger(label: "test.train-log"))
        }

        /// Keeps a lift as the route does.
        func keep(_ submission: LoggedWorkoutSubmission) async throws {
            let recorded = try await logged.record(submission, body: APIJSONCoding.encode(submission), receivedAt: now, for: .owner)
            #expect(recorded == .recorded)
        }

        /// Hevy tells the server about a workout, and the server finishes with it.
        func webhook(_ workout: HevyWorkout, to server: ServerComposition) async throws {
            await hevy.keep(workout)
            let body = try JSONEncoder().encode(["workoutId": workout.id])
            _ = await server.ingest.receive(authorizationHeader: "hook", body: body)
            await server.runner.drain()
        }

        /// One pass over what Hevy says has changed, applying what it finds.
        func reconcile(_ events: [HevyWorkoutEvent], on server: ServerComposition) async {
            let processor = server.scoringProcessor
            await WorkoutReconciliationService(
                store: stores.reconciliation, user: .owner,
                fetchEvents: { _, _, _ in HevyPage(page: 1, pageCount: 1, items: events) },
                applyRevision: { revision, at in
                    if revision.kind == .edited {
                        _ = try await processor.reingest(
                            workoutID: revision.workoutID, causeKey: revision.causeKey, at: at)
                    } else if revision.kind == .deleted {
                        _ = try await processor.markDeleted(
                            workoutID: revision.workoutID, causeKey: revision.causeKey, at: at)
                    }
                },
                interval: .seconds(60), now: { LoggedWorkoutScoringTests.now }).runOnePass()
        }

        func count(_ table: String, _ workoutID: String? = nil) async throws -> Int {
            try await database.writer.read { db in
                if let workoutID {
                    return try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table) WHERE workout_id = ?", arguments: [workoutID]) ?? 0
                }
                return try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
            }
        }

        func earned(_ workoutID: String) async throws -> Double {
            try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = ?", arguments: [workoutID]) ?? 0
            }
        }

        /// What the result screen says a workout was worth.
        func outcomeTotal(_ workoutID: String) async throws -> Double? {
            guard let result = try await stores.workoutOutcomes.resultID(ofWorkout: workoutID, for: .owner) else { return nil }
            return try await stores.workoutOutcomes.outcome(eventID: result, for: .owner)?.totalXP
        }

        func missing() async throws -> Int {
            try await stores.monitoring.measure(at: now, for: .owner).unscoredWorkouts
        }

        /// Hevy's copy was seen, finished with, paid nothing, and is not missed.
        func expectNotPaid(_ workoutID: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
            #expect(try await count("xp_award", workoutID) == 0, sourceLocation: sourceLocation)
            #expect(try await count("logged_workout_repeat", workoutID) == 1, sourceLocation: sourceLocation)
            guard case .completed = try await stores.ingestLedger.status(workoutID: workoutID) else {
                Issue.record("\(workoutID) is not finished with", sourceLocation: sourceLocation)
                return
            }
            let report = MonitoringEvaluator.evaluate(
                measurements: try await stores.monitoring.measure(at: now, for: .owner), thresholds: .default, now: now)
            // There is no phone here, so no Energy has ever been read.
            #expect(report.signals.filter { $0.status != .ok && $0.id != .energySnapshotStale }.map(\.id) == [], sourceLocation: sourceLocation)
        }
    }

    private static let sets = [LoggedSet(kind: "warmup", weightKilograms: 40, repetitions: 10),
                               LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8),
                               LoggedSet(kind: "failure", weightKilograms: 80, repetitions: 7)]

    private static func lift(_ start: Double = 0, _ end: Double = 60) -> LoggedWorkoutSubmission {
        LoggedWorkoutSubmission(
            schemaVersion: 1, id: id, routineID: nil, title: "Upper", startedAt: at(start), endedAt: at(end), keepBoth: false,
            exercises: [.init(templateID: "train-press", title: "Press", supersetID: nil, sets: sets),
                        .init(templateID: "train-dip", title: "Dip", supersetID: nil,
                              sets: [LoggedSet(kind: "normal", weightKilograms: 20, repetitions: 6)])])
    }

    /// The very same sets, as Hevy sends them.
    private static func hevys(_ id: String, _ start: Double?, _ end: Double, updated: Double? = nil) -> HevyWorkout {
        let made = LoggedWorkoutAdapter.workout(lift(), startedAt: at(0), endedAt: at(60))
        let stamp = { (minutes: Double) in ISO8601DateFormatter().string(from: at(minutes)) }
        return HevyWorkout(id: id, title: "Evening workout", startTime: start.map(stamp), endTime: stamp(end),
                           updatedAt: stamp(updated ?? end), exercises: made.exercises)
    }

    @Test("A lift logged here is paid what the same lift from Hevy is paid")
    func paysWhatHevyPays() async throws {
        let here = try World(), there = try World()
        let server = try await here.start()
        try await here.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        try await there.webhook(Self.hevys("hevy-1", 0, 60), to: there.start())

        let mine = try #require(try await here.outcomeTotal(Self.ours))
        let hevys = try #require(try await there.outcomeTotal("hevy-1"))
        #expect(mine > 0 && abs(mine - hevys) < 1e-6)
        #expect(await here.hevy.asked == [])
    }

    @Test("Sending it twice pays it once")
    func aRepeatIsNotPaidTwice() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        let tables = ["xp_award", "xp_event", "session_drop_roll", "recovery_energy_xp_outcome", "workout_log"]
        var paid: [[Int]] = []
        for _ in 0..<2 {
            #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
            var rows: [Int] = []
            for table in tables { rows.append(try await world.count(table)) }
            paid.append(rows)
        }
        #expect(paid[0][0] == 1 && !paid[0].contains(0))
        #expect(paid[1] == paid[0])
    }

    @Test("Hevy's copy, arriving later, is known and not paid", arguments: [0.0, nil])
    func hevysCopyAfter(start: Double?) async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        let copy = Self.hevys("hevy-1", start, 62)
        try await world.webhook(copy, to: server)
        await world.reconcile([.updated(copy)], on: server)
        try await world.expectNotPaid("hevy-1")
        #expect(try await world.count("workout_revision") == 0)
    }

    @Test("Saved while Hevy's copy is on its way through, it is paid once")
    func hevysCopyDuring() async throws {
        let world = try World()
        let server = try await world.start(), ingest = server.ingest, hevy = world.hevy
        // The copy is being scored, and waits for Hevy's exercise list.
        await hevy.keep(Self.hevys("hevy-1", 0, 60))
        await hevy.holdTemplateReads()
        let copy = Task { await ingest.submitDiscoveredWorkout(workoutID: "hevy-1") }
        while await !hevy.hasHeldOne() { try await Task.sleep(for: .milliseconds(2)) }
        try await world.keep(Self.lift())
        await hevy.letGo()
        _ = await copy.value
        await server.runner.drain()
        #expect(await ingest.submitLogged(workoutID: Self.ours) == .scored)
        #expect(try await world.count("xp_award") == 1)
        try await world.expectNotPaid("hevy-1")
    }

    @Test("The least and the most that is allowed can be scored, and read again", arguments: [
        LoggedSet(kind: "normal", weightKilograms: 1e-300, repetitions: 1, durationSeconds: LoggedWorkoutLimits.shortest, distanceMetres: 1e-300),
        LoggedSet(kind: "normal", weightKilograms: LoggedWorkoutLimits.kilograms, repetitions: LoggedWorkoutLimits.repetitions,
                  durationSeconds: LoggedWorkoutLimits.length, distanceMetres: LoggedWorkoutLimits.metres),
    ])
    func limits(_ set: LoggedSet) async throws {
        let world = try World()
        let server = try await world.start()
        let sets = Array(repeating: set, count: LoggedWorkoutLimits.setsPerExercise)
        let sent = LoggedWorkoutSubmission(
            schemaVersion: 1, id: Self.id, routineID: nil, title: "", startedAt: Self.at(60), endedAt: Self.at(60), keepBoth: false,
            exercises: ["train-press", "train-dip", "train-hold", "AC1BB830", "nobody-knows"].map {
                .init(templateID: $0, title: "", supersetID: nil, sets: sets)
            })
        try await world.keep(LoggedWorkouts.validate(sent, now: Self.now))
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        #expect(try await world.stores.ingestLedger.failures().map(\.error) == [])
        // What the Log shows, as the route writes it.
        _ = try JSONEncoder().encode(#require(try await world.stores.workoutHistory.workout(id: Self.ours, for: .owner)))
    }

    @Test("An export has the workout as it was sent, and an erase leaves neither it nor Hevy's copy")
    func exportedAndErased() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        try await world.webhook(Self.hevys("hevy-1", 0, 60), to: server)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("train-export-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let rows = try SQLiteAccountExport(database: world.database).write(for: .owner, to: file.path, at: Self.now).rowsByTable
        #expect(rows["logged_workout"] == 1 && rows["logged_workout_repeat"] == 1)
        #expect(try String(contentsOf: file, encoding: .utf8).contains(APIJSONCoding.encode(Self.lift()).base64EncodedString()))
        _ = try SQLiteAccountErasure(database: world.database).erase(.owner, includingOwner: true)
        for table in ["logged_workout", "logged_workout_repeat"] { #expect(try await world.count(table) == 0) }
    }

    @Test("A copy the feed named before the webhook did is not missed either")
    func namedBeforeItArrived() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        let copy = Self.hevys("hevy-1", 0, 62)
        await world.reconcile([.updated(copy)], on: server)
        #expect(try await world.missing() == 1)
        try await world.webhook(copy, to: server)
        try await world.expectNotPaid("hevy-1")
    }

    @Test("Deleted here means deleted: Hevy's copy does not bring it back")
    func hevysCopyAfterDelete() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        _ = try await server.scoringProcessor.markDeleted(workoutID: Self.ours, causeKey: "deleted-here", at: Self.now)
        try await world.webhook(Self.hevys("hevy-1", 0, 60), to: server)
        try await world.expectNotPaid("hevy-1")
    }

    @Test("Deleted for good, it is not paid again however it comes back: from the phone, or from Hevy hours later")
    func deletedForGood() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        let data = world.stores.playerData
        let asked = try await data.previewWorkout(Self.ours, at: Self.now, for: .owner)
        #expect(asked.title == "Upper" && asked.xpAfter < asked.xpBefore && asked.copies == [])
        _ = try await data.deleteWorkout(Self.ours, stamp: asked.stamp, at: Self.now, for: .owner)
        #expect(try await world.count("logged_workout") == 0)
        #expect(try await world.earned(Self.ours) == 0)

        // The phone never heard the first answer.
        let again = Self.lift()
        #expect(try await world.logged.record(again, body: APIJSONCoding.encode(again), receivedAt: Self.now, for: .owner) == .duplicate)
        #expect(try await world.count("logged_workout") == 0)

        let copy = Self.hevys("hevy-1", 0, 62)
        try await world.webhook(copy, to: server)
        await world.reconcile([.updated(copy)], on: server)
        #expect(try await world.count("xp_award", "hevy-1") == 0)
        #expect(try await world.count("hevy_workout_left_out", "hevy-1") == 1)
        #expect(try await world.count("workout_revision") == 0)
        #expect(try await world.missing() == 0)
        // Another workout in Hevy that evening is another workout.
        try await world.webhook(Self.hevys("hevy-2", 120, 180), to: server)
        #expect(try await world.earned("hevy-2") > 0)
    }

    @Test("Hevy's copy that was already known goes with it, and its later edit pays nothing")
    func deletedWithItsCopy() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        try await world.webhook(Self.hevys("hevy-1", 0, 60), to: server)
        let data = world.stores.playerData, asked = try await data.previewWorkout(Self.ours, at: Self.now, for: .owner)
        #expect(asked.copies == [.hevy], "the player is told that Hevy has one")
        _ = try await data.deleteWorkout(Self.ours, stamp: asked.stamp, at: Self.now, for: .owner)
        #expect(try await world.count("logged_workout_repeat") == 0)
        let edited = Self.hevys("hevy-1", 0, 60, updated: 300)
        await world.hevy.keep(edited)
        await world.reconcile([.updated(edited)], on: server)
        #expect(try await world.count("xp_award", "hevy-1") == 0)
        #expect(try await world.count("hevy_workout_left_out", "hevy-1") == 1)
        #expect(try await world.count("workout_revision") == 0)
    }

    @Test("One from Hevy is not paid again when Hevy sends it, changes it or lists it in its history")
    func hevysOwnDeleted() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.webhook(Self.hevys("hevy-1", 0, 60), to: server)
        #expect(try await world.earned("hevy-1") > 0)
        let data = world.stores.playerData, asked = try await data.previewWorkout("hevy-1", at: Self.now, for: .owner)
        _ = try await data.deleteWorkout("hevy-1", stamp: asked.stamp, at: Self.now, for: .owner)

        let edited = Self.hevys("hevy-1", 0, 60, updated: 300)
        try await world.webhook(edited, to: server)
        await world.reconcile([.updated(edited)], on: server)
        let state = try await world.stores.liftHistoryImport.acceptPage([HistoricalWorkout(edited)], page: 1, pageCount: 1, cutoff: Self.now,
                                                                        at: Self.now, for: .owner)
        #expect(state.workoutsCounted == 0)
        #expect(try await world.earned("hevy-1") == 0)
        #expect(try await world.count("workout_exercise", "hevy-1") == 0)
        #expect(try await world.missing() == 0)
    }

    @Test("A run logged in a lift is still Ironroad's once the lift is removed")
    func runOutlivesItsLift() async throws {
        let world = try World()
        let server = try await world.start()
        let run = LoggedWorkoutSubmission(
            schemaVersion: 1, id: Self.id, routineID: nil, title: "Upper", startedAt: Self.at(0), endedAt: Self.at(60), keepBoth: false,
            exercises: Self.lift().exercises + [.init(templateID: "AC1BB830", title: "Running", supersetID: nil,
                sets: [LoggedSet(kind: "normal", durationSeconds: 1_200, distanceMetres: 4_000)])])
        try await world.keep(run)
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        let history = world.stores.workoutHistory
        #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.badge) == ["ironroad"])

        #expect(try await history.removeWorkout(id: Self.ours, for: .owner))
        let left = try await history.recentWorkouts(limit: 10, for: .owner)
        #expect(left.map(\.id) == ["activity-hevy-\(Self.ours)-2"])
        #expect(left.map(\.badge) == ["ironroad"])
        #expect(try await history.workout(id: "activity-hevy-\(Self.ours)-2", for: .owner)?.badge == "ironroad")
    }

    @Test("An edit or a deletion of Hevy's copy pays nothing and takes nothing back")
    func hevysCopyEdited() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        let paid = try await world.earned(Self.ours)
        try await world.webhook(Self.hevys("hevy-1", 0, 60), to: server)
        let edited = Self.hevys("hevy-1", 0, 60, updated: 300)
        await world.hevy.keep(edited)
        await world.reconcile([.updated(edited), .deleted(id: "hevy-1", deletedAt: edited.updatedAt)], on: server)
        try await world.expectNotPaid("hevy-1")
        #expect(try await world.count("workout_revision") == 0)
        #expect(try await world.earned(Self.ours) == paid)
    }

    @Test("A later scan of Hevy's history does not count the copy as an old lift")
    func historyScanAfter() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        let copy = Self.hevys("hevy-1", 0, 60)
        try await world.webhook(copy, to: server)
        let state = try await world.stores.liftHistoryImport.acceptPage(
            [HistoricalWorkout(copy), HistoricalWorkout(Self.hevys("hevy-0", -3_000, -2_940))],
            page: 1, pageCount: 1, cutoff: Self.now, at: Self.now, for: .owner)
        #expect(state.workoutsCounted == 1)
        try await world.expectNotPaid("hevy-1")
    }

    @Test("A set or two tried here do not cost the workout logged in Hevy", arguments: [(1, true), (2, false)])
    func aSetTriedHere(sets: Int, isPaid: Bool) async throws {
        let world = try World()
        let server = try await world.start()
        let whole = Self.lift(20, 25)
        // Hevy's has four sets.
        try await world.keep(LoggedWorkoutSubmission(
            schemaVersion: 1, id: whole.id, routineID: nil, title: "Tried", startedAt: whole.startedAt, endedAt: whole.endedAt,
            keepBoth: false, exercises: [.init(templateID: "train-press", title: "Press", supersetID: nil, sets: Array(Self.sets.prefix(sets)))]))
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        try await world.webhook(Self.hevys("hevy-1", 0, 60), to: server)
        #expect(try await world.count("xp_award", "hevy-1") == (isPaid ? 1 : 0))
        #expect(try await world.count("logged_workout_repeat") == (isPaid ? 0 : 1))
    }

    @Test("A different lift the same evening is paid")
    func sameEveningElsewhere() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        try await world.webhook(Self.hevys("hevy-1", 120, 180), to: server)
        #expect(try await world.earned("hevy-1") > 0)
        #expect(try await world.count("logged_workout_repeat") == 0)
    }

    @Test("A lift that could not be scored at once is paid once by the retry")
    func failedThenRetried() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        await world.hevy.failTheNextTemplateRead()
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .pending)
        #expect(try await world.count("xp_award") == 0)
        #expect(try await server.ingest.retryFailedWorkouts() == [Self.ours])
        await server.runner.drain()
        #expect(try await world.count("xp_award") == 1)
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
    }

    @Test("A lift kept just before the server stopped is paid when it starts")
    func restart() async throws {
        let world = try World()
        try await world.keep(Self.lift())
        let server = try await world.start()
        await server.runner.drain()
        #expect(try await world.count("xp_award", Self.ours) == 1)
    }

    @Test("The practice server is not told of one, for it would ask Hevy")
    func notForwarded() async throws {
        let dev = DevServer()
        struct Scored: WorkoutProcessor { func process(workoutID: String) async throws {} }
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "hook"), ledger: InMemoryIngestLedger(), processor: Scored(),
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner(), dev: dev)
        #expect(await ingest.submitLogged(workoutID: Self.ours) == .scored)
        #expect(await dev.forwarded == [])
        _ = await ingest.submitDiscoveredWorkout(workoutID: "hevy-1")
        #expect(await dev.forwarded == ["hevy-1"])
    }

    @Test("One logged here does not make a silent Hevy look alive")
    func silentHevy() async throws {
        let world = try World()
        let server = try await world.start()
        try await world.keep(Self.lift())
        #expect(await server.ingest.submitLogged(workoutID: Self.ours) == .scored)
        #expect(try await world.stores.monitoring.measure(at: Self.now, for: .owner).lastIngestClaimAt == nil)
        #expect(try await world.stores.workoutImport.status(configured: true, for: .owner).lastSuccessfulImportAt == nil)
    }
}
