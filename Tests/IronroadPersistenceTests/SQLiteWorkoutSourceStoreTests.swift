import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// Hevy switched off and on again, on a real store and the real composition: what
/// is in the Log stays, what finished while it was off stays out, and nothing is
/// paid twice.
struct SQLiteWorkoutSourceStoreTests {
    /// The day's clock, in minutes after 18:00. It is switched off at 18:05.
    private static let six = Date(timeIntervalSince1970: 1_798_000_000)
    private static func at(_ minutes: Double) -> Date { six.addingTimeInterval(minutes * 60) }
    private static let off = 5.0, on = 120.0

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = SQLiteWorkoutSourceStoreTests.six
        var now: Date { lock.withLock { value } }
        func set(_ minutes: Double) { lock.withLock { value = SQLiteWorkoutSourceStoreTests.at(minutes) } }
    }

    private actor Hevy {
        struct Unavailable: Error {}
        private var workouts: [String: HevyWorkout] = [:]
        private var events: [HevyWorkoutEvent] = []
        func keep(_ workout: HevyWorkout) { workouts[workout.id ?? ""] = workout }
        func workout(_ id: String) throws -> HevyWorkout {
            guard let workout = workouts[id] else { throw Unavailable() }
            return workout
        }
        func say(_ events: [HevyWorkoutEvent]) { self.events = events }
        func said() -> HevyPage<HevyWorkoutEvent> { HevyPage(page: 1, pageCount: 1, items: events) }
    }

    private struct World {
        let clock = Clock(), hevy = Hevy()
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let server: ServerComposition

        init() async throws {
            database = try IronroadDatabase.inMemory()
            try await database.writer.write { db in
                try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                               arguments: [UserID.owner.rawValue, String(repeating: "a", count: 64)])
            }
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { [clock] in clock.now }, projectionBodyMassResolver: { _, _, _ in 80 },
                refreshExerciseTemplates: {
                    [HevyExerciseTemplate(id: "press", title: "Press", type: "weight_reps", primaryMuscleGroup: .chest,
                                          secondaryMuscleGroups: [.triceps], isCustom: false)]
                })
            server = try await ServerComposition.build(
                stores: stores.stores,
                settings: ServerSettings(
                    webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, bodyMassKilograms: 80,
                    failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                    archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("sources-\(UUID().uuidString)"),
                    activityScoringEnabled: true),
                fetchWorkout: { [hevy] in try await hevy.workout($0) }, currentUser: SingleOwnerUserResolver(),
                fetchWorkoutEvents: { [hevy] _, _, _ in await hevy.said() },
                now: { [clock] in clock.now }, logger: Logger(label: "test.sources"))
        }

        func hevy(on: Bool, at minutes: Double) async throws {
            clock.set(minutes)
            _ = try await stores.workoutSources.setHevy(on: on, at: clock.now, for: .owner)
        }

        /// Hevy tells the server of a workout at this minute.
        func deliver(_ workout: HevyWorkout, at minutes: Double) async throws {
            clock.set(minutes)
            await hevy.keep(workout)
            _ = await server.ingest.receive(authorizationHeader: "hook", body: try JSONEncoder().encode(["workoutId": workout.id]))
            await server.runner.drain()
        }

        /// One pass of the server's own check for what changed in Hevy.
        func reconcile(_ events: [HevyWorkoutEvent], at minutes: Double) async throws {
            clock.set(minutes)
            await hevy.say(events)
            let service = try #require(server.services.compactMap { $0 as? WorkoutReconciliationService }.first)
            await service.runOnePass()
        }

        func count(_ table: String, _ workoutID: String? = nil) async throws -> Int {
            try await database.writer.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)" + (workoutID == nil ? "" : " WHERE workout_id = ?"),
                                 arguments: workoutID.map { [$0] } ?? []) ?? 0
            }
        }

        /// All that a workout pays or takes, to the last row.
        func paid() async throws -> [String: [String]] {
            try await database.writer.read { db in
                try Dictionary(uniqueKeysWithValues: [
                    "xp_award", "xp_event", "session_drop_roll", "session_drop", "recovery_energy_workout_debit",
                    "recovery_energy_xp_outcome", "workout_log", "workout_set", "workout_set_xp", "rolling_best",
                ].map { ($0, try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid").map(\.description)) })
            }
        }

        func signals() async throws -> [MonitoringSignalID: MonitoringSignalPayload] {
            let measured = try await stores.monitoring.measure(at: clock.now, for: .owner)
            let report = MonitoringEvaluator.evaluate(measurements: measured, thresholds: .default, now: clock.now)
            return Dictionary(uniqueKeysWithValues: report.signals.map { ($0.id, $0) })
        }
    }

    private static func lift(_ id: String, endedAt end: Double, updated: Double? = nil, kilograms: Double = 80) -> HevyWorkout {
        let stamp = { (minutes: Double) in ISO8601DateFormatter().string(from: at(minutes)) }
        let made = LoggedWorkoutAdapter.workout(submission(kilograms), startedAt: at(end - 60), endedAt: at(end))
        return HevyWorkout(id: id, title: "Evening workout", startTime: stamp(end - 60), endTime: stamp(end),
                           updatedAt: stamp(updated ?? end), exercises: made.exercises)
    }

    private static let submissionID = "3f2504e0-4f89-41d3-9a0c-0305e82c33aa"
    private static func submission(_ kilograms: Double, endedAt end: Double = 0) -> LoggedWorkoutSubmission {
        LoggedWorkoutSubmission(
            schemaVersion: 1, id: submissionID, routineID: nil, title: "Upper", startedAt: at(end - 60), endedAt: at(end), keepBoth: false,
            exercises: [.init(templateID: "press", title: "Press", supersetID: nil, sets: [
                LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: 8),
                LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: 7),
            ])])
    }

    private static func stamp(_ minutes: Double) -> String { ISO8601DateFormatter().string(from: at(minutes)) }

    @Test("One that finished before Hevy was switched off counts, however late it arrives")
    func lateButDoneBefore() async throws {
        let world = try await World()
        try await world.hevy(on: false, at: Self.off)
        try await world.deliver(Self.lift("before", endedAt: 0), at: 20)
        #expect(try await world.count("xp_award", "before") == 1)
        #expect(try await world.count("hevy_workout_left_out") == 0)

        // Hevy never said so itself, and the server's own check finds them.
        let missed = [Self.lift("missed", endedAt: 1, updated: 30), Self.lift("while-off", endedAt: 28, updated: 30)]
        for workout in missed { await world.hevy.keep(workout) }
        try await world.reconcile(missed.map { .updated($0) }, at: 31)
        #expect(try await world.count("workout_revision", "missed") == 1)
        #expect(try await world.count("workout_revision", "while-off") == 0)
    }

    @Test("One that finished while it was off pays nothing, is finished with, and stays out after Hevy is on again")
    func finishedWhileOff() async throws {
        let world = try await World()
        try await world.deliver(Self.lift("before", endedAt: 0), at: 1)
        let paid = try await world.paid()
        #expect(paid["xp_event"]?.isEmpty == false && paid["session_drop_roll"]?.isEmpty == false)
        try await world.hevy(on: false, at: Self.off)
        try await world.deliver(Self.lift("while-off", endedAt: 30), at: 31)
        #expect(try await world.paid() == paid)
        #expect(try await world.count("hevy_workout_left_out", "while-off") == 1)
        guard case .completed = try await world.stores.ingestLedger.status(workoutID: "while-off") else {
            Issue.record("it would be asked for again")
            return
        }

        try await world.hevy(on: true, at: Self.on)
        try await world.deliver(Self.lift("while-off", endedAt: 30), at: 125)
        try await world.reconcile([.updated(Self.lift("while-off", endedAt: 30, updated: 126))], at: 127)
        #expect(try await world.paid() == paid)
        #expect(try await world.count("workout_revision") == 0)
        #expect(try await world.signals()[.unscoredWorkouts]?.value == 0)

        try await world.deliver(Self.lift("after", endedAt: 150), at: 151)
        #expect(try await world.count("xp_award", "after") == 1)
    }

    @Test("What was already paid is neither lost nor paid again by switching off and on, however often it is delivered")
    func offAndOnChangesNothing() async throws {
        let world = try await World()
        let lift = Self.lift("before", endedAt: 0)
        try await world.deliver(lift, at: 1)
        let paid = try await world.paid()
        for round in 0..<3 {
            let start = Double(round) * 200
            try await world.hevy(on: false, at: start + Self.off)
            try await world.deliver(lift, at: start + 20)
            #expect(try await world.paid() == paid)
            try await world.hevy(on: true, at: start + Self.on)
            try await world.deliver(lift, at: start + 130)
            #expect(try await world.paid() == paid)
        }
        #expect(try await world.count("hevy_workout_left_out") == 0)
    }

    @Test("Tidying up Hevy while it is off moves nothing here, then or later, and a change made afterwards does")
    func tidyingUpHevy() async throws {
        let world = try await World()
        for id in ["gone", "edited"] { try await world.deliver(Self.lift(id, endedAt: id == "gone" ? 0 : 1), at: 2) }
        let paid = try await world.paid()
        try await world.hevy(on: false, at: Self.off)
        let edited = Self.lift("edited", endedAt: 1, updated: 40, kilograms: 20)
        await world.hevy.keep(edited)
        let tidied: [HevyWorkoutEvent] = [.deleted(id: "gone", deletedAt: Self.stamp(40)), .updated(edited), .deleted(id: "gone", deletedAt: nil)]
        try await world.reconcile(tidied, at: 45)
        #expect(try await world.paid() == paid)
        #expect(try await world.count("workout_revision") == 0)
        // The cursor went by them, so nothing waits to be applied; and reading
        // them again once Hevy is on makes no difference.
        #expect(try await world.stores.reconciliation.cursor(for: .owner)?.since == Self.at(39))
        try await world.hevy(on: true, at: Self.on)
        try await world.reconcile(Array(tidied.prefix(2)), at: 125)
        #expect(try await world.paid() == paid)

        let again = Self.lift("edited", endedAt: 1, updated: 130, kilograms: 40)
        await world.hevy.keep(again)
        try await world.reconcile([.updated(again)], at: 131)
        #expect(try await world.count("workout_revision") == 1)
        #expect(try await world.paid() != paid)
    }

    @Test("A lift logged here pays while Hevy is off")
    func ourOwn() async throws {
        let world = try await World()
        try await world.hevy(on: false, at: Self.off)
        world.clock.set(100)
        let sent = Self.submission(80, endedAt: 90)
        _ = try await world.stores.loggedWorkouts.record(sent, body: APIJSONCoding.encode(sent), receivedAt: world.clock.now, for: .owner)
        #expect(await world.server.ingest.submitLogged(workoutID: "ironroad-\(Self.submissionID)") == .scored)
        #expect(try await world.count("xp_award", "ironroad-\(Self.submissionID)") == 1)
    }

    @Test("The same choice twice is one change, a clock put back cannot rewrite it, and each player has their own")
    func theSwitch() async throws {
        let world = try await World()
        let sources = world.stores.workoutSources, friend = try UserID("friend")
        try await world.database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                           arguments: [String(repeating: "b", count: 64)])
        }
        let first = try await sources.setHevy(on: false, at: Self.at(5), for: .owner)
        #expect(try await sources.setHevy(on: false, at: Self.at(9), for: .owner) == first)
        #expect(try await world.count("hevy_source_change") == 1)
        #expect(try await sources.hevy(for: friend).isOn)
        let back = try await sources.setHevy(on: true, at: Self.at(-60), for: .owner)
        #expect(back.isOn && back.changedAt == Self.at(5) && back.wasOn(at: Self.at(-30)))
    }

    @Test("An export has when it was switched and what was left out, and an erase leaves neither")
    func exportedAndErased() async throws {
        let world = try await World()
        try await world.hevy(on: false, at: Self.off)
        try await world.deliver(Self.lift("while-off", endedAt: 30), at: 31)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sources-export-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let rows = try SQLiteAccountExport(database: world.database).write(for: .owner, to: file.path, at: Self.six).rowsByTable
        #expect(rows["hevy_source_change"] == 1 && rows["hevy_workout_left_out"] == 1)
        _ = try SQLiteAccountErasure(database: world.database).erase(.owner, includingOwner: true)
        for table in ["hevy_source_change", "hevy_workout_left_out"] { #expect(try await world.count(table) == 0) }
    }

    @Test("Hevy's silence is no alarm while it is off, nor for the first days after")
    func silence() async throws {
        let world = try await World(), day = 24 * 60.0
        try await world.deliver(Self.lift("before", endedAt: 0), at: 1)
        try await world.hevy(on: false, at: Self.off)
        world.clock.set(30 * day)
        #expect(try await world.signals()[.webhookSilence]?.status == .ok)
        #expect(try await world.signals()[.webhookSilence]?.note == "Hevy is switched off.")
        try await world.hevy(on: true, at: 30 * day)
        world.clock.set(32 * day)
        #expect(try await world.signals()[.webhookSilence]?.status == .ok)
        world.clock.set(36 * day)
        #expect(try await world.signals()[.webhookSilence]?.status == .warn)
    }

    @Test("The migration adds two empty tables and changes nothing that is there")
    func migration() async throws {
        let world = try await World()
        try await world.deliver(Self.lift("before", endedAt: 0), at: 1)
        let paid = try await world.paid()
        try await world.database.writer.write { db in
            try db.execute(sql: """
                DROP TABLE hevy_source_change; DROP TABLE hevy_workout_left_out;
                DELETE FROM grdb_migrations WHERE identifier = 'v98-workout-sources'
                """)
        }
        try IronroadDatabase.migrator.migrate(world.database.writer)
        #expect(try await world.paid() == paid)
        for table in ["hevy_source_change", "hevy_workout_left_out"] { #expect(try await world.count(table) == 0) }
    }
}
