import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// A new database, filled with Ironroad's own list as the server fills it.
@Suite("The exercises without Hevy")
struct ExerciseLibraryWithoutHevyTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let bench = "79D0BB3A", newSled = "AC0A1BF3", oldSled = "7757171F"

    /// Hevy, as far as its exercise list goes. Nil stands for a refused key.
    private actor Hevy {
        private var list: [HevyExerciseTemplate]?
        private(set) var asked = 0
        init(_ list: [HevyExerciseTemplate]?) { self.list = list }
        func templates() throws -> [HevyExerciseTemplate] {
            asked += 1
            guard let list else { throw HevyError.unauthorised(status: 401) }
            return list
        }
    }

    private static func database() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "key", at: now)
        try await SQLiteExerciseTemplateCache.fill(database)
        return database
    }

    private static func offered(_ database: IronroadDatabase) async throws -> [String: TrainExerciseListing] {
        let known = try await SQLiteTrainExerciseStore(database: database).exercises(historyEnabled: true, for: .owner)
        return Dictionary(uniqueKeysWithValues: known.compactMap(TrainExerciseListing.init).map { ($0.id, $0) })
    }

    private static func template(_ id: String, _ title: String, _ main: HevyMuscleGroup) -> HevyExerciseTemplate {
        HevyExerciseTemplate(id: id, title: title, type: "weight_reps", primaryMuscleGroup: main, secondaryMuscleGroups: [], isCustom: false)
    }

    @Test("Every type and muscle in the list is one that scoring knows")
    func known() {
        #expect(ExerciseLibrary.templates.count == 452)
        for template in ExerciseLibrary.templates {
            #expect(HevyExerciseType(rawValue: template.type).entryKind != nil, "\(template.id ?? "")")
            for group in [template.primaryMuscleGroup].compactMap({ $0 }) + (template.secondaryMuscleGroups ?? []) {
                if case .unknown(let word) = group { Issue.record("\(template.id ?? ""): \(word)") }
            }
        }
    }

    @Test("An empty database knows all 452, and offers each name once")
    func empty() async throws {
        let database = try await Self.database()
        let saved = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM exercise_template WHERE is_custom = 0") }
        #expect(saved == 452)
        let list = try await Self.offered(database)
        #expect(list.count == 451 && list[Self.bench]?.title == "Bench Press (Barbell)")
        #expect(list[Self.newSled]?.mainSkills == [.quads] && list[Self.oldSled] == nil)

        let cache = SQLiteExerciseTemplateCache(database: database, refresh: nil)
        let read = try await cache.templates(forIDs: ExerciseLibrary.all.map(\.id) + ["never-heard-of"])
        #expect(read.count == 452 && read["never-heard-of"] == nil)
    }

    @Test("Whoever did the exercise that was replaced still has it")
    func replaced() async throws {
        let database = try await Self.database()
        _ = try await SQLiteLiftHistoryImportStore(database: database).acceptPage(
            [HistoricalWorkout(workoutID: "old", endedAt: Self.now, exercises: [
                HistoricalExercise(index: 0, title: "Sled Push", templateID: Self.oldSled,
                                   sets: [.init(index: 0, setType: "normal", weightKilograms: nil, repetitions: nil)])])],
            page: 1, pageCount: 1, cutoff: Self.now + 1, at: Self.now, for: .owner)
        let list = try await Self.offered(database)
        #expect(list[Self.oldSled]?.last?.at == Self.now && list[Self.newSled] != nil)
    }

    @Test("A Hevy that refuses the key is left alone for an hour, and asked again for one that was never saved")
    func refused() async throws {
        let hevy = Hevy(nil), clock = Clock(Self.now)
        let cache = SQLiteExerciseTemplateCache(database: try await Self.database(), now: { clock.now }, refresh: { try await hevy.templates() })
        for _ in 0..<3 { #expect(try await cache.templates(forIDs: [Self.bench]).count == 1) }
        #expect(await hevy.asked == 1)
        await #expect(throws: HevyError.self) { _ = try await cache.templates(forIDs: ["never-heard-of"]) }
        #expect(await hevy.asked == 2)
        clock.now += SQLiteExerciseTemplateCache.restAfterRefusal
        #expect(try await cache.templates(forIDs: [Self.bench]).count == 1)
        #expect(await hevy.asked == 3)
    }

    @Test("What Hevy says arrives, and the next start does not undo it")
    func hevyAnswers() async throws {
        let database = try await Self.database()
        let hevy = Hevy([Self.template(Self.bench, "Barbell Bench", .chest), Self.template("NEW00001", "Brand New Press", .chest)])
        let cache = SQLiteExerciseTemplateCache(database: database, refresh: { try await hevy.templates() })
        #expect(try await cache.templates(forIDs: [Self.bench])[Self.bench]?.title == "Barbell Bench")

        // A newer Ironroad, with other names for one Hevy sent and one it did not.
        try await SQLiteExerciseTemplateCache.fill(database, with: [
            Self.template(Self.bench, "Bench Press (Barbell)", .chest), Self.template(Self.newSled, "Sled Push (Heavy)", .fullBody)])
        let list = try await Self.offered(database)
        #expect(list[Self.bench]?.title == "Barbell Bench" && list["NEW00001"]?.title == "Brand New Press")
        #expect(list[Self.newSled]?.title == "Sled Push (Heavy)" && list.count == 452)
    }

    @Test("A lift is paid and is a record with no Hevy, and a list from Hevy later does not change its pay")
    func scoring() async throws {
        let database = try await Self.database()
        func stores(_ refresh: (@Sendable () async throws -> [HevyExerciseTemplate])?) -> SQLiteStoreSet {
            SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                           now: { Self.now }, projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: refresh)
        }
        func lift(_ id: String, daysAgo: Double, kilograms: Double) -> LoggedWorkoutSubmission {
            let start = Self.now - daysAgo * 86_400 - 7_200
            return LoggedWorkoutSubmission(
                schemaVersion: 1, id: id, routineID: nil, title: "Push", startedAt: start, endedAt: start + 3_600, keepBoth: false,
                exercises: [.init(templateID: Self.bench, title: "Bench Press (Barbell)", supersetID: nil,
                                  sets: [LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: 8)])])
        }
        /// What each workout has been paid, after a server on this database has taken `lift`.
        func paid(_ lift: LoggedWorkoutSubmission, _ stores: SQLiteStoreSet) async throws -> [String: Double] {
            let server = try await ServerComposition.build(
                stores: stores.stores,
                settings: ServerSettings(
                    webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, bodyMassKilograms: 80,
                    failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                    archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)"),
                    activityScoringEnabled: true),
                fetchWorkout: { _ in throw HevyError.unauthorised(status: 401) }, currentUser: SingleOwnerUserResolver(),
                now: { Self.now }, logger: Logger(label: "test.exercise-library"))
            let recorded = try await stores.loggedWorkouts.record(lift, body: APIJSONCoding.encode(lift), receivedAt: Self.now, for: .owner)
            #expect(recorded == .recorded)
            #expect(await server.ingest.submitLogged(workoutID: "ironroad-\(lift.id)") == .scored)
            return try await database.writer.read { db in
                let rows = try Row.fetchAll(db, sql: "SELECT workout_id, SUM(xp) AS xp FROM xp_event WHERE workout_id IS NOT NULL GROUP BY workout_id")
                return Dictionary(uniqueKeysWithValues: rows.map { ($0["workout_id"] as String, $0["xp"] as Double) })
            }
        }
        let first = "3f2504e0-4f89-41d3-9a0c-0305e82c33a1", second = "3f2504e0-4f89-41d3-9a0c-0305e82c33a2", third = "3f2504e0-4f89-41d3-9a0c-0305e82c33a3"

        let alone = stores(nil)
        _ = try await paid(lift(first, daysAgo: 6, kilograms: 80), alone)
        let before = try await paid(lift(second, daysAgo: 3, kilograms: 90), alone)
        #expect(before.count == 2 && before.values.allSatisfy { $0 > 0 })
        let marks = try await alone.liftRecords.recordMarks(templateIDs: [Self.bench], historyEnabled: true, for: .owner)
        #expect(marks[Self.bench]?.heaviestKilograms == 90)
        #expect(try await alone.liftRecords.newBests(workoutIDs: ["ironroad-\(second)"], historyEnabled: true, for: .owner).count == 1)

        // Hevy answers, and calls the bench press a lift for the biceps.
        let hevy = Hevy([Self.template(Self.bench, "Barbell Bench", .biceps)])
        let after = try await paid(lift(third, daysAgo: 0, kilograms: 90), stores { try await hevy.templates() })
        #expect(await hevy.asked > 0)
        #expect(try await Self.offered(database)[Self.bench]?.title == "Barbell Bench")
        #expect(after.count == 3 && before.allSatisfy { after[$0.key] == $0.value })
    }

    /// A key that ran out must not take the records away with it.
    @Test("Records stand while Hevy refuses the key, unless a first count was cut short")
    func recordsWhileRefused() async throws {
        let database = try await Self.database()
        let importer = SQLiteLiftHistoryImportStore(database: database), records = SQLiteLiftRecordsStore(database: database)
        func workout(_ id: String, _ kilograms: Double) throws -> HistoricalWorkout {
            try HistoricalWorkout(workoutID: id, endedAt: Self.now, exercises: [
                HistoricalExercise(index: 0, title: "Bench", templateID: Self.bench,
                                   sets: [.init(index: 0, setType: "normal", weightKilograms: kilograms, repetitions: 5)])])
        }
        func heaviest() async throws -> Double? {
            try await records.recordMarks(templateIDs: [Self.bench], historyEnabled: true, for: .owner)[Self.bench]?.heaviestKilograms
        }
        _ = try await importer.acceptPage([workout("a", 80)], page: 1, pageCount: 2, cutoff: Self.now + 1, at: Self.now, for: .owner)
        try await importer.recordFailure("unauthorised", at: Self.now, for: .owner)
        #expect(try await heaviest() == nil, "the second page may hold a heavier one")

        _ = try await importer.acceptPage([workout("b", 100)], page: 2, pageCount: 2, cutoff: Self.now + 1, at: Self.now, for: .owner)
        try await importer.complete(at: Self.now, for: .owner)
        #expect(try await heaviest() == 100)
        try await importer.beginRescan(at: Self.now + 604_800, for: .owner)
        #expect(try await heaviest() == nil, "Hevy is being read again")
        try await importer.recordFailure("unauthorised", at: Self.now + 604_801, for: .owner)
        #expect(try await heaviest() == 100)
        try await importer.recordFailure("source_unavailable", at: Self.now + 604_802, for: .owner)
        #expect(try await heaviest() == nil)
    }
}

private final class Clock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}
