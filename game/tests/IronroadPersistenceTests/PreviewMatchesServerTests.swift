import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// The XP the phone shows for a workout beside the XP the server pays for the
/// same one, sent as the phone sends it. The figures are the server's, the sets
/// are logged one by one, and the comparison is with the result the player is
/// shown, never with the XP rows alone, which leave out Energy and muscle memory.
struct PreviewMatchesServerTests {
    /// Tuesday 26 January 2027, 19:00 UTC, when the workout ends. It is an hour long.
    private static let end = Date(timeIntervalSince1970: 1_800_990_000)
    private static let run = "AC1BB830"
    private static let stretching = "EC2510CD"

    private static let templates = [
        ("press", "weight_reps", HevyMuscleGroup.chest, false), ("squat", "weight_reps", .quadriceps, false),
        ("dip", "bodyweight_weighted", .triceps, false), ("chin", "bodyweight_assisted", .lats, false),
        ("plank", "duration", .abdominals, false), (run, "distance_duration", .cardio, false), (stretching, "duration", .abdominals, false), ("own", "bodyweight_weighted", .chest, true),
    ].map { HevyExerciseTemplate(id: $0.0, title: $0.0, type: $0.1, primaryMuscleGroup: $0.2, secondaryMuscleGroups: [], isCustom: $0.3) }

    /// What the server takes for now.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = PreviewMatchesServerTests.end
        var now: Date { lock.withLock { date } }
        func set(_ date: Date) { lock.withLock { self.date = date } }
    }

    private typealias Exercise = (id: String, sets: [LoggedSet])

    private static func set(_ kilograms: Double?, _ repetitions: Int = 8, _ kind: String = "normal") -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions)
    }

    private static func lap(_ metres: Double, _ seconds: Double) -> LoggedSet {
        LoggedSet(kind: "normal", durationSeconds: seconds, distanceMetres: metres)
    }

    /// The owner's server as it runs live: outfits, mixing, activities and Energy.
    private struct World {
        let database: IronroadDatabase
        let stores: SQLiteStoreSet
        let server: ServerComposition
        let train: TrainService
        let clock = Clock()

        init() async throws {
            let clock = clock
            database = try IronroadDatabase.inMemory()
            try await database.writer.write { db in
                try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                               arguments: [UserID.owner.rawValue, String(repeating: "a", count: 64)])
            }
            stores = SQLiteStoreSet(
                database: database, user: .owner, energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .energyEvidence,
                now: { clock.now }, projectionBodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true, outfits: .live,
                refreshExerciseTemplates: { PreviewMatchesServerTests.templates })
            server = try await ServerComposition.build(
                stores: stores.stores,
                settings: ServerSettings(
                    webhookSecret: "hook", webhookPath: "/webhooks/hevy", readAPIKey: nil, appWriteAPIKey: nil, bodyMassKilograms: 80,
                    failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .energyEvidence,
                    archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString)"),
                    activityScoringEnabled: true),
                fetchWorkout: { _ in throw NeverAsked() }, currentUser: SingleOwnerUserResolver(), now: { clock.now },
                mixingEnabled: true, outfits: .live, logger: Logger(label: "test.preview"))
            train = TrainService(
                forecasts: XPForecastService(
                    store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }, mixingEnabled: true),
                    templates: stores.exerciseTemplates, fetchLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) },
                    connection: "test", configuredBodyMassKilograms: 80, outfits: .live, now: { clock.now },
                    bonusWeekends: stores.bonusWeekends, playerTemplates: stores.stores.playerTemplates),
                workouts: stores.loggedWorkouts, history: stores.workoutHistory, templates: stores.stores.playerTemplates,
                parts: [.lift], now: { clock.now })
        }

        struct NeverAsked: Error {}

        /// Does a workout on the phone, takes the phone's figures, saves it and
        /// gives both.
        @discardableResult
        func log(_ exercises: [Exercise], ending end: Date = PreviewMatchesServerTests.end, minutes: Double = 60,
                 energy: RecoveryEnergyXPTier? = nil) async throws
            -> (shown: LiveWorkoutScorer.Reading, paid: WorkoutOutcomePayload, activityXP: Double, figures: TrainFiguresPayload) {
            clock.set(end)
            let started = end.addingTimeInterval(-minutes * 60)
            let figures = try await train.figures(ids: exercises.map(\.id), startedAt: started, at: end, energy: energy, for: .owner)
            var workout = LiveWorkout(TrainStartPayload(
                schemaVersion: 1, routineID: "routine", title: "Workout",
                exercises: exercises.map { .init(templateID: $0.id, title: $0.id, notes: nil, supersetID: nil, restSeconds: nil, targets: $0.sets) },
                figures: figures, lastXP: nil), id: UUID(), at: started)
            for (index, set) in exercises.flatMap(\.sets).enumerated() {
                let entry: LiveWorkout.Entry = if set.distanceMetres != nil {
                    .distance(metres: set.distanceMetres, seconds: set.durationSeconds!)
                } else if let seconds = set.durationSeconds { .hold(seconds: seconds) } else { .repetitions(set.repetitions!) }
                try workout.log(entry, at: end.addingTimeInterval(Double(index) - 60))
            }
            #expect(workout.current == nil)
            let shown = try #require(LiveWorkoutScorer(figures)).read(workout, at: end, isFinishing: true)
            let sent = try LoggedWorkouts.validate(#require(workout.submission(finishedAt: end, keepBoth: false)), now: end)
            let id = LoggedWorkouts.workoutID(for: sent.id)
            #expect(try await stores.loggedWorkouts.record(sent, body: APIJSONCoding.encode(sent), receivedAt: end, for: .owner) == .recorded)
            #expect(await server.ingest.submitLogged(workoutID: id) == .scored)
            let result = try #require(try await stores.workoutOutcomes.resultID(ofWorkout: id, for: .owner))
            let paid = try #require(try await stores.workoutOutcomes.outcome(eventID: result, for: .owner))
            let detail = try #require(try await stores.workoutHistory.workout(id: id, for: .owner))
            return (shown, paid, (detail.activities ?? []).flatMap(\.credited).reduce(0) { $0 + $1.xp }, figures)
        }

        /// Logs a workout and expects the phone's figure to be what is paid.
        @discardableResult
        func expectMatch(_ exercises: [Exercise], ending end: Date = PreviewMatchesServerTests.end, minutes: Double = 60,
                         energy: RecoveryEnergyXPTier? = nil, sourceLocation: SourceLocation = #_sourceLocation) async throws
            -> (shown: LiveWorkoutScorer.Reading, paid: WorkoutOutcomePayload, activityXP: Double, figures: TrainFiguresPayload) {
            let done = try await log(exercises, ending: end, minutes: minutes, energy: energy)
            let lifted = done.shown.total - done.shown.distanceXP
            #expect(lifted > 0 && abs(lifted - done.paid.totalXP) < 0.01, "\(lifted) shown, \(done.paid.totalXP) paid", sourceLocation: sourceLocation)
            #expect(abs(done.shown.distanceXP - done.activityXP) < 0.01, "\(done.shown.distanceXP) shown, \(done.activityXP) paid",
                    sourceLocation: sourceLocation)
            let bySkill = Dictionary(uniqueKeysWithValues: done.paid.skillAwards.map { ($0.skill, $0.xpAwarded) })
            if done.activityXP == 0 {
                for skill in Skill.allCases {
                    #expect(abs((done.shown.xpBySkill[skill] ?? 0) - (bySkill[skill] ?? 0)) < 0.01, "\(skill)", sourceLocation: sourceLocation)
                }
            }
            return done
        }
    }

    private static func days(_ count: Double) -> Date { end.addingTimeInterval(count * 86_400) }

    /// What the player had done before, so that every lift has a best.
    private static let before: [Exercise] = [
        ("press", Array(repeating: set(80), count: 4)), ("squat", Array(repeating: set(100), count: 3)), ("dip", [set(10)]),
        ("chin", [set(30)]), ("plank", [LoggedSet(kind: "normal", durationSeconds: 60)]),
    ]

    private static func practised() async throws -> World {
        let world = try await World()
        try await world.log(before, ending: days(-3))
        return world
    }

    private static let press: Exercise = ("press", [set(40, 10, "warmup"), set(80), set(85, 6), set(80, 10, "failure"), set(60, 12, "dropset")])

    // MARK: Lifts

    @Test("Plain lifts")
    func plain() async throws {
        let done = try await Self.practised().expectMatch([Self.press, ("squat", [Self.set(100), Self.set(105, 5)])])
        #expect(done.shown.sums.isEmpty && done.shown.rows.count == 7)
    }

    @Test("The same exercise twice, with warm-ups in both")
    func twice() async throws {
        let sets = [Self.set(40, 10, "warmup"), Self.set(50, 8, "warmup"), Self.set(80)]
        try await Self.practised().expectMatch([("press", sets), ("squat", [Self.set(100)]), ("press", sets)])
    }

    @Test("Weight added to the body, weight taken off it, and a hold")
    func bodyLifts() async throws {
        let hold = LoggedSet(kind: "normal", durationSeconds: 50)
        for exercise: Exercise in [("dip", [Self.set(10), Self.set(nil, 12)]), ("chin", [Self.set(20), Self.set(30)]), ("plank", [hold, hold])] {
            let done = try await Self.practised().expectMatch([exercise])
            #expect(done.shown.rows.values.allSatisfy { $0 != .waiting })
        }
    }

    @Test("Lifts done for the first time, one of them twice")
    func firstTime() async throws {
        let done = try await World().expectMatch([("press", [Self.set(60, 5), Self.set(40, 10)]), ("squat", [Self.set(100)]), ("press", [Self.set(70)])])
        #expect(done.shown.sums.count == 3 && done.shown.rows.values.allSatisfy { $0 == .waiting })
    }

    @Test("What waits is what the server leaves out")
    func leftOut() async throws {
        let done = try await Self.practised().expectMatch([Self.press, ("own", [Self.set(nil)]), ("nobody-knows", [Self.set(40)])])
        #expect(done.shown.rows.values.count { $0 == .waiting } == 2)
    }

    @Test("Exercises the player made, however they are counted, beside one of Hevy's")
    func ownExercises() async throws {
        let world = try await Self.practised()
        let sets: [OwnExercise.Counted: LoggedSet] = [.weightAndRepetitions: Self.set(60), .repetitions: Self.set(nil, 12),
                                                      .time: LoggedSet(kind: "normal", durationSeconds: 45)]
        var exercises = [Self.press]
        for (counted, set) in sets {
            let own = OwnExercise(name: "Mine", main: .core, others: [.back, .biceps], counted: counted)
            #expect(try await world.stores.ownExercises.save(own, at: Self.days(-1), for: .owner) == .saved(own))
            exercises.append((own.id, [set, set, set]))
        }
        try await world.expectMatch(exercises)
    }

    // MARK: Whatever multiplies them

    @Test("An outfit")
    func outfit() async throws {
        let world = try await Self.practised()
        // Levels enough to wear it, in a skill this workout does not train.
        try await SQLiteSkillXPStore(database: world.database).append(
            workoutID: "grant", xpBySkill: [.back: Double(LevelCurve.xp(forLevel: 50))], kind: .granted, occurredAt: Self.days(-1), for: .owner)
        try await world.database.writer.write { db in
            for piece in OutfitLadder.live.pieces(in: .mid) {
                try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES ('owner', ?, 1, ?, 0)",
                               arguments: [piece.id.rawValue, piece.slot?.rawValue])
            }
        }
        #expect(try await !world.expectMatch([Self.press]).figures.exercises[0].modifiers.isEmpty)
    }

    @Test("Energy at three quarters")
    func energy() async throws {
        let world = try await Self.practised(), started = Self.end.addingTimeInterval(-3_600)
        let snapshot = RecoveryEnergySnapshotUploadPayload(
            snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone", ledgerRevision: 7, balance: 22,
            asOf: started.addingTimeInterval(-1), workoutCursor: 1, passiveAnchor: started.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: world.database).store(
            snapshot, body: JSONEncoder().encode(snapshot), receivedAt: started, for: .owner)
        let done = try await world.expectMatch([Self.press, (Self.run, [Self.lap(1_000, 300)])], energy: .lowEnergy)
        #expect(done.paid.energyXP.multiplierNumerator == 3 && done.paid.energyXP.multiplierDenominator == 4)
    }

    @Test("A waiting drink, which a run does not get")
    func drink() async throws {
        let world = try await Self.practised()
        try await world.database.writer.write { try bagAdjust($0, item: "creatine_shake", by: 1, at: Self.end, for: .owner) }
        _ = try await SQLiteItemDrinkStore(database: world.database)
            .drink(ItemDrinkRequest(requestID: UUID().uuidString, itemID: "creatine_shake"), at: Self.days(-1), for: .owner)
        #expect(try await world.expectMatch([Self.press, (Self.run, [Self.lap(1_000, 300)])]).figures.player.drinkMultiplier == 1.1)
    }

    @Test("A comeback")
    func comeback() async throws {
        let world = try await World()
        try await SQLiteComebackStore(database: world.database).configure(enabled: true, at: Self.days(-100))
        try await world.log(Self.before, ending: Self.days(-9))
        let done = try await world.expectMatch([Self.press, (Self.run, [Self.lap(1_000, 300)])])
        #expect(done.figures.player.comebackMultiplier == 2)
    }

    @Test("A bonus weekend that begins, and one that ends, during the workout", arguments: [true, false])
    func weekend(begins: Bool) async throws {
        let world = try await World()
        try await world.stores.bonusWeekends.configure(enabled: true, at: Self.days(-3), seed: 42)
        let starts: Double = try #require(try await world.database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE starts_at > ?",
                                arguments: [Self.end.timeIntervalSince1970])
        })
        let edge = begins ? Date(timeIntervalSince1970: starts) : BonusWeekend(startsAt: Date(timeIntervalSince1970: starts)).endsAt
        try await world.log(Self.before, ending: edge.addingTimeInterval(-5 * 86_400))
        let done = try await world.expectMatch([Self.press, (Self.run, [Self.lap(1_000, 300)])], ending: edge.addingTimeInterval(1_800))
        #expect(done.figures.player.trainingMultiplier == BonusWeekend.multiplier)
    }

    @Test("Muscle memory after half a year away")
    func muscleMemory() async throws {
        let world = try await World()
        for week in 0..<4 { try await world.log(Self.before, ending: Self.days(Double(week) * 3 - 200)) }
        let done = try await world.expectMatch([Self.press, ("squat", [Self.set(100)])])
        #expect(done.paid.skillAwards.contains { ($0.muscleMemoryBonusXP ?? 0) > 1 })
    }

    // MARK: Runs beside lifts

    /// The run and the squats train the same muscles of somebody new, so each
    /// moves a level the other is paid by.
    @Test("Lifts beside runs, which the server pays first", arguments: [true, false])
    func besideRuns(isNew: Bool) async throws {
        let world = isNew ? try await World() : try await Self.practised()
        let done = try await world.expectMatch([
            ("squat", Array(repeating: Self.set(100), count: 3)), (Self.run, [Self.lap(400, 90), Self.lap(400, 91), Self.lap(400, 92)]),
            Self.press, (Self.run, [Self.lap(5_000, 1_500)]),
        ])
        #expect(done.activityXP > 100 && (done.shown.xpBySkill[.quads] ?? 0) > 0)
    }

    /// The server takes them by their place in the workout, read as text: the
    /// eleventh exercise ("10") before the third ("2").
    @Test("Two runs in a workout of more than ten exercises")
    func besideTenExercises() async throws {
        let lifts: [Exercise] = Array(repeating: ("squat", [Self.set(60, 5)]), count: 8)
        let done = try await World().expectMatch(
            [Self.press, ("squat", [Self.set(100)]), (Self.run, [Self.lap(400, 90)])] + lifts.dropLast() + [(Self.run, [Self.lap(5_000, 1_500)])])
        #expect(done.activityXP > 100)
    }

    /// The day's stretching pays in full for an hour and by half for the next
    /// half hour, whichever workouts it was in. Two in one workout end together,
    /// so neither counts against the other.
    @Test("Stretching a second time in one day")
    func stretchingTwiceInADay() async throws {
        let world = try await Self.practised()
        let hour: Exercise = (Self.stretching, [LoggedSet(kind: "normal", durationSeconds: 3_600)])
        try await world.log([Self.press, hour], ending: Self.end.addingTimeInterval(-3 * 3_600))
        let done = try await world.expectMatch([Self.press, hour, Self.press, hour])
        #expect(done.activityXP > 100)
    }
}
