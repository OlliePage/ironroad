import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// A workout with an exercise the player made, on a real store and the real
/// composition. That the phone shows what is paid is `PreviewMatchesServerTests`'s
/// business.
struct OwnExerciseScoringTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)

    /// Hevy's list of exercises, and how often it was read.
    private actor Hevy {
        struct Down: Error {}
        private let known: [HevyExerciseTemplate]?
        private(set) var reads = 0
        init(_ known: [HevyExerciseTemplate]?) { self.known = known }
        func templates() throws -> [HevyExerciseTemplate] {
            reads += 1
            guard let known else { throw Down() }
            return known
        }
    }

    private struct World {
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let server: ServerComposition
        let hevy: Hevy

        /// `known` nil is a Hevy that does not answer.
        init(hevy known: [HevyExerciseTemplate]? = nil) async throws {
            let hevy = Hevy(known)
            self.hevy = hevy
            database = try IronroadDatabase.inMemory()
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: OwnExerciseScoringTests.now)
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { OwnExerciseScoringTests.now }, projectionBodyMassResolver: { _, _, _ in 80 },
                refreshExerciseTemplates: { try await hevy.templates() })
            server = try await ServerComposition.build(
                stores: stores.stores,
                settings: ServerSettings(
                    webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, bodyMassKilograms: 80,
                    failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
                    archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)"),
                    activityScoringEnabled: true),
                fetchWorkout: { _ in throw Hevy.Down() }, currentUser: SingleOwnerUserResolver(),
                now: { OwnExerciseScoringTests.now }, logger: Logger(label: "test.own-exercise"))
        }

        func save(_ exercise: OwnExercise) async throws {
            #expect(try await stores.ownExercises.save(exercise, at: OwnExerciseScoringTests.now, for: .owner) == .saved(exercise))
        }

        /// Three sets of one exercise, saved as the app saves them.
        func log(_ templateID: String, _ set: LoggedSet = lift, hoursAgo: Double = 1) async throws -> (id: String, state: LoggedWorkoutReceipt.State) {
            let end = OwnExerciseScoringTests.now.addingTimeInterval(-hoursAgo * 3_600)
            let sent = LoggedWorkoutSubmission(
                schemaVersion: 1, id: UUID().uuidString.lowercased(), routineID: nil, title: "Upper", startedAt: end.addingTimeInterval(-3_600),
                endedAt: end, keepBoth: false, exercises: [.init(templateID: templateID, title: "It", supersetID: nil, sets: [set, set, set])])
            #expect(try await stores.loggedWorkouts.record(sent, body: APIJSONCoding.encode(sent), receivedAt: end, for: .owner) == .recorded)
            let id = LoggedWorkouts.workoutID(for: sent.id)
            return (id, await server.ingest.submitLogged(workoutID: id))
        }

        func xp(_ workoutID: String) async throws -> [Skill: Double] {
            try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT skill, SUM(xp) AS xp FROM xp_event WHERE workout_id = ? GROUP BY skill", arguments: [workoutID])
                    .reduce(into: [:]) { $0[Skill(rawValue: $1["skill"])!] = $1["xp"] }
            }
        }

        func count(_ table: String) async throws -> Int {
            try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
        }
    }

    private static let lift = LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8)

    @Test("It pays what one of Hevy's own with the same muscles pays", arguments: [
        (.weightAndRepetitions, "weight_reps", lift), (.repetitions, "reps_only", LoggedSet(kind: "normal", repetitions: 12)),
        (.time, "duration", LoggedSet(kind: "normal", durationSeconds: 45)),
    ] as [(OwnExercise.Counted, String, LoggedSet)])
    func paysWhatItSays(counted: OwnExercise.Counted, type: String, set: LoggedSet) async throws {
        let mine = OwnExercise(name: "Dragon flag", main: .core, others: [.back, .biceps], counted: counted)
        let here = try await World(), there = try await World(hevy: [HevyExerciseTemplate(
            id: "no-row", title: "It", type: type, primaryMuscleGroup: .abdominals, secondaryMuscleGroups: [.lats, .biceps], isCustom: false)])
        try await here.save(mine)
        let own = try await here.log(mine.id, set), hevys = try await there.log("no-row", set)
        #expect(own.state == .scored && hevys.state == .scored)
        let paid = try await here.xp(own.id), expected = try await there.xp(hevys.id)
        #expect(paid.keys.sorted { $0.rawValue < $1.rawValue } == [.back, .biceps, .core])
        for (skill, xp) in expected { #expect(abs((paid[skill] ?? 0) - xp) < 0.001, "\(skill)") }
        let core = try #require(paid[.core])
        #expect(core > 0 && abs(paid[.back]! / core - 0.33) < 0.001 && abs(paid[.biceps]! / core - 0.33) < 0.001)
        // Hevy is down here, and nobody noticed.
        #expect(await here.hevy.reads == 0)
    }

    @Test("While it cannot be found the workout waits whole, and is then paid once")
    func unknownOwnExerciseWaits() async throws {
        let world = try await World()
        let mine = OwnExercise(name: "Dragon flag", main: .core, counted: .weightAndRepetitions)
        #expect(try await world.log(mine.id).state == .pending)
        for table in ["xp_award", "xp_event", "recovery_energy_workout_debit"] { #expect(try await world.count(table) == 0, "\(table)") }
        try await world.save(mine)
        #expect(try await world.server.ingest.retryFailedWorkouts().count == 1)
        await world.server.runner.drain()
        #expect(try await world.server.ingest.retryFailedWorkouts().isEmpty)
        #expect(try await world.count("xp_award") == 1)
        #expect(await world.hevy.reads == 0)
    }

    @Test("Other muscles are for the workouts still to come")
    func changedMusclesLeaveThePast() async throws {
        let world = try await World()
        var mine = OwnExercise(name: "Dragon flag", main: .core, counted: .weightAndRepetitions)
        try await world.save(mine)
        let first = try await world.log(mine.id, hoursAgo: 50).id, before = try await world.xp(first)
        #expect(Array(before.keys) == [.core])
        mine.main = .back
        try await world.save(mine)
        let report = try await world.stores.projection.reattributeLifting(operationID: "again", now: Self.now, dryRun: false, for: .owner)
        #expect(report.exercisesChanged == 0 && report.templatesMissing == [])
        _ = try await world.stores.projection.rescore(toScoringVersion: ScoringVersion.v9.id, operationID: "rescore", now: Self.now, for: .owner)
        #expect(try await world.xp(first).keys.elementsEqual([.core]))
        let next = try await world.log(mine.id).id
        #expect(try await Array(world.xp(next).keys) == [.back])
    }

    @Test("A workout done with one since removed is paid like any other")
    func removedSince() async throws {
        let world = try await World()
        let mine = OwnExercise(name: "Dragon flag", main: .core, counted: .weightAndRepetitions)
        try await world.save(mine)
        #expect(try await world.stores.ownExercises.remove(id: mine.id, at: Self.now, for: .owner))
        let done = try await world.log(mine.id)
        #expect(done.state == .scored)
        #expect(try await world.xp(done.id)[.core] ?? 0 > 0)
    }

    /// The collection log, the diaries and the strength standards read Hevy's
    /// list, where it is not, whatever the player calls it.
    @Test("Called what Hevy calls the bench, it has records of its own and counts for none of the bench's rewards")
    func consumers() async throws {
        let world = try await World(), instant = Self.now
        let mine = OwnExercise(name: "Bench Press (Barbell)", main: .chest, counted: .weightAndRepetitions)
        try await world.save(mine)
        let first = try await world.log(mine.id, hoursAgo: 50).id
        let second = try await world.log(mine.id, LoggedSet(kind: "normal", weightKilograms: 100, repetitions: 5)).id

        let lifts = world.stores.liftHistoryImport
        _ = try await lifts.acceptPage([], page: 1, pageCount: 1, cutoff: instant, at: instant, for: .owner)
        try await lifts.complete(at: instant, for: .owner)
        let bests = try await world.stores.liftRecords.newBests(workoutIDs: [first, second], historyEnabled: true, for: .owner)
        #expect(bests[second]?.isEmpty == false)
        #expect(try await world.stores.liftRecords.skillLifts(.chest, historyEnabled: true, for: .owner).lifts.map(\.sessions) == [2])
        #expect(try await world.stores.liftRecords.skillLifts(.chest, historyEnabled: true, for: UserID("friend")).lifts.isEmpty)

        let log = try await SQLiteCollectionLogStore(database: world.database).collectionLog(for: .owner)
        #expect(log.filled == 0 && log.total == 0)
        let bodyMass = SQLiteBodyMassProvider(database: world.database, configured: { _, _, _ in 80 })
        #expect(try await SQLiteStrengthStandardsStore(database: world.database, bodyMass: bodyMass)
            .strengthStandards(for: .owner).standards.allSatisfy { !$0.achieved && $0.qualifyingLift == nil })
        let diary = SQLiteDiaryStore(database: world.database, bodyMass: bodyMass, source: DiaryCatalogueSource(
            version: 1, catalogue: try DiaryCatalogue(document: ContentDocument(
                diaries: [DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell")],
                movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench press")],
                tasks: [DiaryTaskRow(id: "test.easy.bench", diaryID: "test", tier: "easy", position: 1,
                                     text: "Log a working set of the bench.", checkKind: "log_lift", movement: "bench")],
                rewards: []))), enabled: true)
        #expect(try await diary.diaries(at: instant, for: .owner).diaries.flatMap(\.tiers).flatMap(\.tasks).allSatisfy { !$0.isComplete })
    }
}
