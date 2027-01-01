import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

private let now = ISO8601DateFormatter().date(from: "2026-10-07T08:00:00Z")! // Wednesday, 09:00 London
private let london = "Europe/London"
private func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }
private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private let benchTemplate = HevyExerciseTemplate(
    id: "BENCH", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
    secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false)
private let squatTemplate = HevyExerciseTemplate(
    id: "SQUAT", title: "Squat (Barbell)", type: "weight_reps", primaryMuscleGroup: .quadriceps,
    secondaryMuscleGroups: [.glutes], isCustom: false)
/// Hevy's own swimming template, so a swim logged in a workout founds an activity.
private let swimTemplate = HevyExerciseTemplate(
    id: "B60A678F", title: "Swimming", type: "distance_duration", primaryMuscleGroup: .cardio,
    secondaryMuscleGroups: [], isCustom: false)
private let stretchTemplate = HevyExerciseTemplate(
    id: "527DA061", title: "Stretching", type: "duration", primaryMuscleGroup: .fullBody,
    secondaryMuscleGroups: [], isCustom: false)
/// Hevy's two runs, which are two exercises here.
private let runTemplate = HevyExerciseTemplate(
    id: "AC1BB830", title: "Running", type: "distance_duration", primaryMuscleGroup: .cardio,
    secondaryMuscleGroups: [], isCustom: false)
private let treadmillTemplate = HevyExerciseTemplate(
    id: "243710DE", title: "Treadmill", type: "distance_duration", primaryMuscleGroup: .cardio,
    secondaryMuscleGroups: [], isCustom: false)
private let yogaTemplate = HevyExerciseTemplate(
    id: "8C9D2928", title: "Yoga", type: "duration", primaryMuscleGroup: .fullBody, secondaryMuscleGroups: [], isCustom: false)
private let pilatesTemplate = HevyExerciseTemplate(
    id: "EC2510CD", title: "Pilates", type: "duration", primaryMuscleGroup: .fullBody, secondaryMuscleGroups: [], isCustom: false)
/// A player's own exercise, which the scorer never pays.
private let customTemplate = HevyExerciseTemplate(
    id: "CUSTOM", title: "My Own Flow", type: "weight_reps", primaryMuscleGroup: .chest,
    secondaryMuscleGroups: [], isCustom: true)
private let templateValues = ["BENCH": benchTemplate, "SQUAT": squatTemplate, "B60A678F": swimTemplate,
                              "527DA061": stretchTemplate, "CUSTOM": customTemplate,
                              "AC1BB830": runTemplate, "243710DE": treadmillTemplate,
                              "8C9D2928": yogaTemplate, "EC2510CD": pilatesTemplate]

private struct FixedTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        templateValues.filter { ids.contains($0.key) }
    }
}

private actor CountedTemplates: ExerciseTemplateProviding {
    private(set) var reads = 0

    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        reads += 1
        return try await FixedTemplates().templates(forIDs: ids)
    }
}

/// A clock the test sets. With a `step` it moves on after every reading, as
/// a real one does between two readings in one request.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    private let step: TimeInterval

    init(_ value: Date, step: TimeInterval = 0) {
        self.value = value
        self.step = step
    }

    func set(_ date: Date) { lock.withLock { value = date } }
    func read() -> Date {
        lock.withLock {
            let reading = value
            value = reading.addingTimeInterval(step)
            return reading
        }
    }
}

/// A library source the test can change between refreshes.
private actor LibrarySource {
    var routines: [HevyRoutine]
    var failure: HevyError?
    var reads = 0

    init(routines: [HevyRoutine]) { self.routines = routines }
    func set(_ routines: [HevyRoutine]) { self.routines = routines }
    func fail(_ error: HevyError?) { failure = error }
    func read(at date: Date) throws -> HevyRoutineLibrary {
        reads += 1
        if let failure { throw failure }
        return HevyRoutineLibrary(routines: routines, folders: [.init(id: 1, index: 0, title: "Push Pull Legs")], fetchedAt: date)
    }
}

private func routine(_ id: String, title: String, template: String, weight: Double, revision: String = "2026-10-01T18:00:00Z",
                     folder: Int? = 1) -> HevyRoutine {
    HevyRoutine(id: id, title: title, folderID: folder, updatedAt: revision, exercises: [
        .init(index: 0, title: templateValues[template]?.title, exerciseTemplateID: template, restSeconds: 120,
              sets: (0..<4).map { .init(index: Double($0), type: .normal, weightKg: weight, reps: nil, repRange: .init(start: 8, end: 10)) })
    ])
}

private func workout(_ id: String, template: String, weight: Double, at date: Date, reps: Double = 8) -> HevyWorkout {
    let formatter = ISO8601DateFormatter()
    return HevyWorkout(id: id, title: id, startTime: formatter.string(from: date.addingTimeInterval(-3600)),
                       endTime: formatter.string(from: date), exercises: [
        HevyExercise(title: templateValues[template]?.title, exerciseTemplateID: template,
                     sets: (0..<4).map { _ in HevySet(type: .normal, weightKg: weight, reps: reps) })
    ])
}

private func score(_ database: IronroadDatabase, _ workout: HevyWorkout, at date: Date, version: ScoringVersion = .current,
                   mixing: Bool = false) async throws {
    try await processor(database, workout, at: date, version: version, mixing: mixing).process(workoutID: workout.id!)
}

private func processor(_ database: IronroadDatabase, _ workout: HevyWorkout, at date: Date,
                       version: ScoringVersion = .current, mixing: Bool = false) -> ScoringWorkoutProcessor {
    ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: FixedTemplates(),
        scoreStore: SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
            now: { date }, user: .owner, mixingEnabled: mixing, pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version,
        dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
    )
}

/// Three weeks of push and leg sessions up to Monday 5 October, or up to the
/// Monday that many weeks after it.
private func seededDatabase(weeksLater: Double = 0) async throws -> IronroadDatabase {
    let database = try IronroadDatabase.inMemory()
    // A new database pays Kinetics only from the real day it was made.
    try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
    for week in 0..<3 {
        let monday = days(weeksLater * 7 - 2 - Double(2 - week) * 7)
        try await score(database, workout("bench-\(week)", template: "BENCH", weight: 75 + Double(week) * 2.5, at: monday), at: monday)
        let tuesday = monday.addingTimeInterval(86_400)
        if week < 2 {
            try await score(database, workout("squat-\(week)", template: "SQUAT", weight: 100 + Double(week) * 5, at: tuesday), at: tuesday)
        }
    }
    return database
}

/// One bonus weekend, and nothing outside it, as the real store answers.
private struct OneBonusWeekend: BonusWeekendStore {
    let weekend: BonusWeekend
    func live(at date: Date) async throws -> BonusWeekend? { weekend.contains(date) ? weekend : nil }
    func recordStart(at date: Date, for user: UserID) async throws {}
}

/// There is one Hevy account and one configured weight, both the owner's.
@Suite("The planner for a second player")
struct XPForecastSecondPlayerTests {
    private let friend = try! UserID("friend")

    @Test("They are not given the owner's routines, and asking reads nothing from Hevy")
    func routinesStayTheOwners() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        func refresh(for user: UserID) async throws -> XPForecastRoutineLibraryPayload {
            try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: user)
        }
        #expect(try await refresh(for: .owner).problem == nil)
        let theirs = try await refresh(for: friend)
        #expect(theirs.problem == nil, "they have no Hevy, so nothing failed")
        #expect(!String(decoding: try APIJSONCoding.encode(theirs), as: UTF8.self).contains("Push A"))
        #expect(await source.reads == 1)
        #expect(try await database.writer.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM xp_forecast_library WHERE user_id = 'friend'")
        } == 0)
    }

    @Test("They cannot plan an exercise that the owner made up in Hevy, which would tell them its name")
    func madeUpExercisesStayTheOwners() async throws {
        struct Custom: ExerciseTemplateProviding {
            func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
                Dictionary(uniqueKeysWithValues: ids.map {
                    ($0, HevyExerciseTemplate(id: $0, title: "Typed by the owner", type: "weight_reps", primaryMuscleGroup: .chest,
                                              secondaryMuscleGroups: [], isCustom: $0 == "UNMARKED" ? nil : $0 != "BENCH"))
                })
            }
        }
        let forecast = service(try IronroadDatabase.inMemory(), source: LibrarySource(routines: []), templates: Custom())
        func plan(_ id: String, for user: UserID) async throws {
            _ = try await forecast.createPlan(.init(templateID: id, plannedAt: days(1), timeZone: london), for: user)
        }
        for id in ["CUSTOM", "UNMARKED"] {
            try await plan(id, for: .owner)
            await #expect(throws: XPForecastServiceError.invalidRequest("templateID")) { try await plan(id, for: friend) }
        }
        try await plan("BENCH", for: friend)
        #expect(try await forecast.plans(timeZone: nil, for: friend).plans.count == 1)
    }

    @Test("Without a weight of their own their lifts wait for one, and the owner's is not used")
    func noWeight() async throws {
        let database = try IronroadDatabase.inMemory()
        let forecast = service(database, source: LibrarySource(routines: []), bodyMass: nil)
        #expect(try await forecast.planningContext(asOf: now, energy: nil, for: friend).bodyMass == nil)
        #expect(try await forecast.planningContext(asOf: now, energy: nil, for: .owner).bodyMass == 80)

        let bench = routine("push", title: "Push A", template: "BENCH", weight: 80)
        func planned(_ kilograms: Double?) -> XPForecast.PlannedSession {
            RoutinePlanAdapter.plannedSession(routine: bench, templates: templateValues, context: .init(
                sessionID: "s", plannedAt: now, version: .current, bodyMassKilograms: kilograms, energyMultiplier: 1,
                energyAssumption: .energyUnknown))
        }
        #expect(planned(80).coverage.estimatedExerciseCount == 1)
        let session = planned(nil)
        #expect(session.exercises.isEmpty && session.unweightedExercises.isEmpty)
        #expect(session.coverage.exerciseCount == 1 && session.coverage.estimatedExerciseCount == 0)
        #expect(session.coverage.notEstimated.map(\.reason) == [RoutinePlanAdapter.noBodyMass])
        // The planner itself still opens, plan and all.
        try await SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in nil }).insertPlan(XPForecastPlanRecord(
            id: "p", routineID: "push", folderTitle: nil, snapshot: bench, plannedAt: days(1), timeZone: london, overrides: [],
            createdAt: now, updatedAt: now), for: friend)
        let week = try await forecast.forecast(from: days(-2), to: days(5), timeZone: london, energy: nil, for: friend)
        #expect(String(decoding: try APIJSONCoding.encode(week), as: UTF8.self).contains(RoutinePlanAdapter.noBodyMass))
    }
}

private func service(_ database: IronroadDatabase, source: LibrarySource, connection: String = "conn-a", bodyMass: Double? = 80,
                     user: UserID = .owner, clock: TestClock = TestClock(now), version: ScoringVersion = .current,
                     outfits: OutfitLadder? = nil, bonusWeekends: (any BonusWeekendStore)? = nil,
                     mixing: Bool = false, templates: any ExerciseTemplateProviding = FixedTemplates(),
                     workouts: (any LoggedWorkoutStore)? = nil) -> XPForecastService {
    XPForecastService(
        store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in bodyMass }, mixingEnabled: mixing),
        templates: templates,
        fetchLibrary: { try await source.read(at: $0) },
        connection: connection, configuredBodyMassKilograms: 80, scoringVersion: version, outfits: outfits,
        now: { clock.read() }, bonusWeekends: bonusWeekends, workouts: workouts)
}

/// Drinks a creatine shake from the bag, as the phone does.
private func drinkAShake(_ database: IronroadDatabase) async throws {
    try await database.writer.write { try bagAdjust($0, item: "creatine_shake", by: 1, at: now, for: .owner) }
    let result = try await SQLiteItemDrinkStore(database: database)
        .drink(ItemDrinkRequest(requestID: UUID().uuidString, itemID: "creatine_shake"), at: now, for: .owner)
    guard case .drunk = result else { Issue.record("Drink refused: \(result)"); return }
}

/// Uses a Whetstone on Chest from the bag, as the phone does, and leaves `left` in it.
private func useAWhetstone(_ database: IronroadDatabase, leaving left: Double) async throws {
    let store = SQLiteWhetstoneStore(database: database)
    try await store.configure(enabled: true, at: now)
    try await database.writer.write { try bagAdjust($0, item: Whetstone.itemID, by: 1, at: now, for: .owner) }
    let request = WhetstoneUseRequest(requestID: "whetstone-" + UUID().uuidString.lowercased(), skill: .chest)
    let result = try await store.use(request, at: now, for: .owner)
    guard case .used = result else { Issue.record("Whetstone refused: \(result)"); return }
    try await database.writer.write {
        try $0.execute(sql: "UPDATE whetstone_use SET charge = 1000000, remaining = ?", arguments: [left])
    }
}

/// What one session was paid, muscle memory included.
private func creditedXP(_ id: String, _ database: IronroadDatabase) async throws -> Double {
    try await database.writer.read { db in
        try Double.fetchOne(db, sql: """
            SELECT COALESCE((SELECT SUM(xp) FROM xp_event WHERE workout_id = ? AND kind = 'earned'), 0)
                 + COALESCE((SELECT SUM(xp_bonus) FROM muscle_memory_event WHERE workout_id = ?), 0)
            """, arguments: [id, id])!
    }
}

/// Every table except the forecast's own, row for row.
private func everythingButForecast(_ database: IronroadDatabase) async throws -> [String: [String]] {
    try await database.writer.read { db in
        let tables = try String.fetchAll(db, sql: """
            SELECT name FROM sqlite_master WHERE type = 'table'
              AND name NOT LIKE 'xp_forecast_%' AND name NOT LIKE 'sqlite_%' AND name <> 'grdb_migrations'
            ORDER BY name
            """)
        var result: [String: [String]] = [:]
        for table in tables {
            result[table] = try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\" ORDER BY rowid").map(\.description)
        }
        return result
    }
}

@Suite("XP forecast service")
struct XPForecastServiceTests {

    @Test("Previous sets follow workout time rather than id or database scan order")
    func previousSetsUseChronology() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database, workout("a-recent", template: "BENCH", weight: 90, at: days(-1)), at: days(-1))
        // Insert older history later, with a lexically later id as well.
        try await score(database, workout("z-older", template: "BENCH", weight: 60, at: days(-5)), at: days(-5))
        let source = LibrarySource(routines: [routine("push", title: "Push", template: "BENCH", weight: 85)])
        let forecast = service(database, source: source)
        let estimate = try await forecast.planningContext(asOf: now, energy: .normal, for: .owner)
        #expect(estimate.previous.isEmpty)
        _ = try await forecast.refreshLibrary(plannedAt: days(1), weekStart: days(-2), weekEnd: days(5),
            timeZone: london, energy: .normal, for: .owner)
        let detail = try await forecast.routineDetail(routineID: "push", planID: nil, plannedAt: days(1),
            timeZone: london, energy: .normal, for: .owner)
        let previous = try #require(detail.session?.exercises.first?.previous)
        #expect(previous.occurredAt == days(-1))
        #expect(previous.sets.allSatisfy { $0.weightKilograms == 90 })

        _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)
        let week = try await forecast.forecast(from: days(-2), to: days(5), timeZone: london, energy: .normal, for: .owner)
        #expect(week.sessions.first?.exercises.first?.previous == previous)
    }

    @Test("Browsing, refreshing, forecasting and saving or removing plans change nothing but plans and the library cache")
    func noLedgerMutation() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80),
                                              routine("legs", title: "Legs A", template: "SQUAT", weight: 110)])
        let forecast = service(database, source: source)
        let before = try await everythingButForecast(database)
        #expect(before["xp_event"]?.isEmpty == false)

        _ = try await forecast.refreshLibrary(plannedAt: days(1), weekStart: days(-2), weekEnd: days(5),
                                              timeZone: london, energy: .normal, for: .owner)
        let plan = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)
        _ = try await forecast.createPlan(.init(routineID: "legs", plannedAt: days(2), timeZone: london), for: .owner)
        _ = try await forecast.updatePlan(id: plan.id, .init(plannedAt: days(3), timeZone: london,
            overrides: [.init(exerciseIndex: 0, setIndex: 1, weightKilograms: 82.5, repetitions: 9)], refreshSource: false), for: .owner)
        _ = try await forecast.forecast(from: days(-2), to: days(5), timeZone: london, energy: .lowEnergy, for: .owner)
        _ = try await forecast.routineDetail(routineID: nil, planID: plan.id, plannedAt: nil, timeZone: london, energy: nil, for: .owner)
        _ = try await forecast.library(plannedAt: days(4), weekStart: days(-2), weekEnd: days(5), timeZone: london,
                                       energy: nil, for: .owner)
        try await forecast.deletePlan(id: plan.id, for: .owner)

        #expect(try await everythingButForecast(database) == before)
    }

    @Test("A planned session credits what ingest credits for the same workout at the same instant")
    func parityWithIngest() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let plannedAt = days(1)
        _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: plannedAt, timeZone: london), for: .owner)
        let payload = try await forecast.forecast(from: days(-2), to: days(5), timeZone: london, energy: .normal, for: .owner)
        let session = try #require(payload.sessions.first)
        #expect(session.coverage.isComplete)
        #expect(session.assumptions.contains(XPForecast.Assumption.repRangeFromBottom.copy))

        // Now log the same sets for real (reps from the bottom of the range).
        let actual = workout("real-push", template: "BENCH", weight: 80, at: plannedAt, reps: 8)
        try await score(database, actual, at: plannedAt)
        let credited = try await database.writer.read { db in
            try Double.fetchOne(db, sql: """
                SELECT COALESCE((SELECT SUM(xp) FROM xp_event WHERE workout_id = 'real-push' AND kind = 'earned'), 0)
                     + COALESCE((SELECT SUM(xp_bonus) FROM muscle_memory_event WHERE workout_id = 'real-push'), 0)
                """)!
        }
        #expect(credited > 0)
        #expect(abs(session.xp - credited) < 1e-6)
        // The phone's what-if scorer agrees with the forecast too.
        let context = try #require(session.scoringContext)
        #expect(abs(try context.creditedXP().total - session.xp) < 1e-6)
    }

    @Test("Under v8 a plan far past the best is capped as the logged workout is, and the phone's what-if agrees")
    func cappedParityWithIngest() async throws {
        let database = try await seededDatabase()
        // The best is 80 kg for 8, which predicts 46 repetitions at 40 kg.
        let source = LibrarySource(routines: [HevyRoutine(id: "long", title: "Long sets", folderID: 1, updatedAt: "r1", exercises: [
            .init(index: 0, title: benchTemplate.title, exerciseTemplateID: "BENCH",
                  sets: (0..<4).map { .init(index: Double($0), type: .normal, weightKg: 40, reps: 200) })
        ])])
        let plannedAt = days(1)
        func planned(under version: ScoringVersion) async throws -> XPForecastSessionPayload {
            let forecast = service(database, source: source, version: version)
            _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
            return try #require(try await forecast.routineDetail(routineID: "long", planID: nil, plannedAt: plannedAt,
                                                                 timeZone: london, energy: .normal, for: .owner).session)
        }
        let uncapped = try await planned(under: .v7), session = try await planned(under: .v8)
        #expect(session.xp < uncapped.xp / 7)
        let context = try #require(session.whatIfContext)
        #expect(context.scoringVersion == 8)
        #expect(abs(try context.creditedXP().total - session.xp) < 1e-6)

        try await score(database, workout("real-long", template: "BENCH", weight: 40, at: plannedAt, reps: 200), at: plannedAt, version: .v8)
        #expect(abs(try await creditedXP("real-long", database) - session.xp) < 1e-6)
    }

    @Test("With a shake drunk, the next lifting session forecasts the tenth it will pay, and the one after does not")
    func drinkParityWithIngest() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let mixing = service(database, source: source, mixing: true), switchedOff = service(database, source: source)
        _ = try await mixing.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let planned = [days(1), days(3)]
        for date in planned { _ = try await mixing.createPlan(.init(routineID: "push", plannedAt: date, timeZone: london), for: .owner) }
        func sessions(_ forecast: XPForecastService) async throws -> [XPForecastSessionPayload] {
            try await forecast.forecast(from: days(-2), to: days(12), timeZone: london, energy: .normal, for: .owner).sessions
        }
        let normal = try await sessions(mixing)
        #expect(!String(decoding: try APIJSONCoding.encode(normal), as: UTF8.self).contains("drink"))
        try await drinkAShake(database)
        // Switched off, no workout spends the shake, so the plan must not count it.
        #expect(try await sessions(switchedOff) == normal)
        let boosted = try await sessions(mixing)
        try #require(normal.count == 2 && boosted.count == 2)
        #expect(abs(boosted[0].xp - normal[0].xp * 1.1) < 1e-6)
        #expect(boosted.map(\.scoringContext?.drinkMultiplier) == [1.1, nil])
        #expect(abs(try #require(boosted[0].whatIfContext).creditedXP().total - boosted[0].xp) < 1e-6)
        let line = XPForecast.Assumption.waitingShake.copy
        #expect(boosted.map(\.assumptions) == [normal[0].assumptions + [line], normal[1].assumptions])

        for (index, date) in planned.enumerated() {
            try await score(database, workout("real-\(index)", template: "BENCH", weight: 80, at: date, reps: 8), at: date, mixing: true)
            #expect(abs(try await creditedXP("real-\(index)", database) - boosted[index].xp) < 1e-6, "session \(index)")
        }
        // Spent, so nothing planned after it is boosted.
        #expect(try await mixing.forecast(from: days(3), to: days(12), timeZone: london, energy: .normal, for: .owner)
            .sessions.allSatisfy { $0.scoringContext?.drinkMultiplier == nil })
    }

    @Test("A plan counts what a Whetstone at work will add, and so does the day once it is done")
    func whetstoneParityWithIngest() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let planned = [days(1), days(3)]
        for date in planned { _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: date, timeZone: london), for: .owner) }
        func fortnight(_ forecast: XPForecastService) async throws -> XPForecastPayload {
            try await forecast.forecast(from: days(-2), to: days(12), timeZone: london, energy: .normal, for: .owner)
        }
        let normal = try await fortnight(forecast).sessions
        let chest = try #require(normal.first?.skills.first { $0.skill == Skill.chest.rawValue }?.xp)
        // Enough for the first session and part of the second.
        try await useAWhetstone(database, leaving: chest * 1.5)
        let paid = try await fortnight(forecast).sessions
        try #require(normal.count == 2 && paid.count == 2)
        #expect(abs(paid[0].xp - normal[0].xp - chest) < 1e-6)
        #expect(paid[0].assumptions == normal[0].assumptions + [Whetstone.forecastMessage(chest)])
        #expect(paid[0].exercises == normal[0].exercises && paid[0].kineticsForged == normal[0].kineticsForged)

        for (index, date) in planned.enumerated() {
            let id = "real-\(index)"
            try await score(database, workout(id, template: "BENCH", weight: 80, at: date, reps: 8), at: date)
            let added = try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE kind = 'granted' AND workout_id LIKE ?",
                                    arguments: ["whetstone:%:\(id)"]) ?? 0
            }
            let credited = try await creditedXP(id, database)
            #expect(added > 0 && abs(paid[index].xp - credited - added) < 1e-6, "session \(index)")
        }
        let done = try await fortnight(service(database, source: source, clock: TestClock(days(4)))).actualDays.suffix(2)
        try #require(done.count == 2)
        for (day, session) in zip(done, paid) { #expect(abs(day.xp - session.xp) < 1e-6) }
    }

    @Test("With the comeback bonus on, the first session back forecasts the double it will pay, and the next does not")
    func comebackParityWithIngest() async throws {
        let database = try await seededDatabase()
        let bonus = SQLiteComebackStore(database: database)
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        // The last session ended two days ago.
        let planned = [days(8), days(10)]
        for date in planned { _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: date, timeZone: london), for: .owner) }
        func sessions() async throws -> [XPForecastSessionPayload] {
            try await forecast.forecast(from: days(-2), to: days(12), timeZone: london, energy: .normal, for: .owner).sessions
        }
        let normal = try await sessions()
        try await bonus.configure(enabled: false, at: days(-1))
        #expect(try await sessions() == normal)
        #expect(!String(decoding: try APIJSONCoding.encode(normal), as: UTF8.self).contains("comeback"))
        try await bonus.configure(enabled: true, at: days(-1))
        let back = try await sessions()
        try #require(normal.count == 2 && back.count == 2)
        #expect(abs(back[0].xp - normal[0].xp * 2) < 1e-6)
        #expect(back.map(\.scoringContext?.comebackMultiplier) == [2, nil])
        // The doubled one says so, and nothing else about either has changed.
        let line = XPForecast.Assumption.comebackBonus.copy
        #expect(back.map(\.assumptions) == [normal[0].assumptions + [line], normal[1].assumptions])
        #expect(!normal.flatMap(\.assumptions).contains(line))

        for (index, date) in planned.enumerated() {
            try await score(database, workout("real-\(index)", template: "BENCH", weight: 80, at: date, reps: 8), at: date)
            let credited = try await creditedXP("real-\(index)", database)
            #expect(abs(back[index].xp - credited) < 1e-6, "Session \(index)")
            #expect(abs(try #require(back[index].scoringContext).creditedXP().total - credited) < 1e-6, "Session \(index)")
        }
    }

    @Test("A comeback already paid is not forecast again when its workout is moved, but waits again when its recording is deleted",
          arguments: [true, false])
    func comebackForecastAfterADeletionOrAMove(deleted: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteComebackStore(database: database).configure(enabled: true, at: days(-60))
        try await score(database, workout("before", template: "BENCH", weight: 75, at: days(-20)), at: days(-20))
        if deleted {
            // A Watch recording takes the double, then leaves the Adventure Log.
            let uuid = HealthSessionTestSupport.uuid(1).uuidString.lowercased(), end = days(-2)
            let run = HealthActivitySubmission(submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .running,
                startedAt: end.addingTimeInterval(-1800), endedAt: end, activeSeconds: 1800, distanceMetres: 5000, averageWatts: nil,
                method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: ScoringVersion.current.id)
            _ = try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 }, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
                .record(run, record: try HealthActivities.validate(run, now: end), receivedAt: end, for: .owner)
            #expect(try await SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { days(-1) })
                .removeWorkout(id: "activity-health-\(uuid)", for: .owner))
        } else {
            // A gym workout takes it, then has its date corrected.
            try await score(database, workout("back", template: "BENCH", weight: 75, at: days(-2)), at: days(-2))
            _ = try await processor(database, workout("back", template: "BENCH", weight: 75, at: days(-19)), at: days(-1))
                .reingest(workoutID: "back", causeKey: "edit", at: days(-1))
        }
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        // Three days after the session that took the double: a return only when
        // that one is gone, and a forecast doubles no more than one. Otherwise
        // the return waits for a gap of its own, four weeks after that double.
        let planned = (deleted ? [1, 4] : [1, 10, 27]).map(days)
        for date in planned { _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: date, timeZone: london), for: .owner) }
        let sessions = try await forecast.forecast(from: days(-2), to: days(28), timeZone: london, energy: .normal, for: .owner).sessions
        #expect(sessions.map(\.scoringContext?.comebackMultiplier) == (deleted ? [2, nil] : [nil, nil, 2]))

        for (index, date) in planned.enumerated() {
            try await score(database, workout("real-\(index)", template: "BENCH", weight: 80, at: date, reps: 8), at: date)
            let credited = try await creditedXP("real-\(index)", database)
            #expect(abs(sessions[index].xp - credited) < 1e-6, "Session \(index)")
        }
    }

    @Test("Low Energy and the week's done days: actuals only for days already done")
    func actualsAndEnergy() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)
        let normal = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .normal, for: .owner)
        let low = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .lowEnergy, for: .owner)
        #expect(abs(low.sessions[0].xp - normal.sessions[0].xp * 0.75) < 1e-6)
        // Monday 5 October's real bench session is a done day, with its title.
        let monday = try #require(normal.actualDays.first)
        #expect(monday.day == "2026-10-05")
        #expect(monday.titles == ["bench-2"])
        #expect(monday.xp > 0)
        #expect(normal.periodStart.totalLevel <= normal.now.totalLevel)
        #expect(normal.levelsByEnd >= normal.levelsSoFar)
        // Unknown Energy is labelled, not silently neutral.
        let unknown = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: nil, for: .owner)
        #expect(unknown.assumptions.contains(XPForecast.Assumption.energyUnknown.copy))
    }

    @Test("A missed day is said to be missed and the forecast moves with it")
    func missedPlan() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("legs", title: "Legs A", template: "SQUAT", weight: 115)])
        let early = service(database, source: source)
        _ = try await early.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        _ = try await early.createPlan(.init(routineID: "legs", plannedAt: days(0.2), timeZone: london), for: .owner)
        let planned = try await early.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: nil, for: .owner)
        #expect(planned.sessions.count == 1 && planned.endedPlans == nil)
        let later = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: FixedTemplates(),
            fetchLibrary: { try await source.read(at: $0) }, connection: "conn-a", configuredBodyMassKilograms: 80,
            now: { days(1) })
        let missed = try await later.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: nil, for: .owner)
        #expect(missed.sessions.isEmpty)
        #expect(missed.plan.end == missed.rest.end)
        #expect(missed.actualDays.allSatisfy { $0.day != "2026-10-07" })
        #expect(missed.endedPlans?.map { [$0.title, $0.day, "\($0.isDone)"] } == [["Legs A", "2026-10-07", "false"]])
    }

    @Test("A week that has ended keeps which of its plans were done on their day")
    func endedWeek() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("legs", title: "Legs A", template: "SQUAT", weight: 115)])
        let early = service(database, source: source)
        _ = try await early.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        for day in [0.2, 1.2, 2.2, 5.2] { // Wednesday, Thursday, Friday, and Monday of the week after
            _ = try await early.createPlan(.init(routineID: "legs", plannedAt: days(day), timeZone: london), for: .owner)
        }
        // Thursday's was done. Saturday's workout came a day too late for Friday's.
        for day in [1.3, 3.2] {
            try await score(database, workout("done-\(day)", template: "SQUAT", weight: 115, at: days(day)), at: days(day))
        }
        let later = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: FixedTemplates(),
            fetchLibrary: { try await source.read(at: $0) }, connection: "conn-a", configuredBodyMassKilograms: 80,
            now: { days(20) })
        let (monday, sunday) = (instant("2026-10-04T23:00:00Z"), instant("2026-10-11T23:00:00Z"))
        let ended = try #require(try await later.forecast(from: monday, to: sunday, timeZone: london, energy: nil, for: .owner).endedPlans)
        #expect(ended.map(\.day) == ["2026-10-07", "2026-10-08", "2026-10-09"])
        #expect(ended.map(\.isDone) == [false, true, false])

        // One that says which plan it was from is that plan's, though midnight came before its end.
        let calendar = XPForecastCalendar(timeZone: try #require(TimeZone(identifier: london)))
        func done(_ plan: Int, endedAt: String) async throws -> [Bool] {
            let session = XPForecastPastSession(id: "workout:late", title: "Legs A", occurredAt: instant(endedAt),
                                                content: .workout(routine("done", title: "Legs A", template: "SQUAT", weight: 115)),
                                                planID: ended[plan].planID)
            return try await later.endedPlans(from: monday, to: sunday, after: [session], at: days(20), calendar: calendar, for: .owner)
                .map(\.isDone)
        }
        #expect(try await done(2, endedAt: "2026-10-09T23:30:00Z") == [false, false, true])
        // Wednesday's, ended on Thursday, is not Thursday's as well.
        #expect(try await done(0, endedAt: "2026-10-07T23:30:00Z") == [true, false, false])
    }

    @Test("A failed refresh keeps the last complete library and names the problem")
    func refreshFailure() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        await source.fail(.unauthorised(status: 403))
        let never = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        #expect(never.fetchedAt == nil)
        #expect(never.problem == .unauthorised)
        #expect(never.folders.isEmpty)
        await source.fail(nil)
        let fresh = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        #expect(fresh.fetchedAt == now)
        #expect(fresh.folders.first?.routines.map(\.id) == ["push"])
        await source.fail(.rateLimited(retryAfter: 30))
        let throttled = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        #expect(throttled.problem == .throttled)
        #expect(throttled.folders == fresh.folders)
        #expect(throttled.fetchedAt == now)
    }

    @Test("Another Hevy connection never sees the cached library, and another user never sees plans")
    func isolation() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let first = service(database, source: source)
        _ = try await first.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        _ = try await first.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)

        let reconnected = service(database, source: source, connection: "conn-b")
        let library = try await reconnected.library(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        #expect(library.fetchedAt == nil && library.folders.isEmpty)
        await #expect(throws: XPForecastServiceError.libraryUnavailable(nil)) {
            try await reconnected.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)
        }

        let stranger = try UserID("someone-else")
        #expect(try await first.plans(timeZone: nil, for: stranger).plans.isEmpty)
        let theirs = try await first.library(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: stranger)
        #expect(theirs.folders.isEmpty)
        let mine = try await first.plans(timeZone: nil, for: .owner).plans
        await #expect(throws: XPForecastServiceError.planNotFound) {
            try await first.deletePlan(id: mine[0].id, for: stranger)
        }
        #expect(try await first.plans(timeZone: nil, for: .owner).plans.count == 1)
    }

    @Test("A saved plan keeps its copy through a Hevy edit or deletion, and Update refreshes it deliberately")
    func provenance() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let plan = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)
        #expect(plan.source == .current)
        #expect(plan.day == "2026-10-08")

        await source.set([routine("push", title: "Push A", template: "BENCH", weight: 85, revision: "2026-10-06T18:00:00Z")])
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let edited = try await forecast.plans(timeZone: nil, for: .owner).plans[0]
        #expect(edited.source == .newerAvailable)
        let stale = try await forecast.routineDetail(routineID: nil, planID: plan.id, plannedAt: nil, timeZone: london, energy: nil, for: .owner)
        #expect(stale.exercises[0].sets[0].weightKilograms == 80)
        #expect(stale.source == .newerAvailable)
        #expect(stale.exercises[0].sets[0].repetitions == 8)
        #expect(stale.exercises[0].sets[0].repRangeEnd == 10)
        #expect(stale.session != nil)

        let updated = try await forecast.updatePlan(id: plan.id, .init(plannedAt: days(1), timeZone: london, overrides: [],
                                                                        refreshSource: true), for: .owner)
        #expect(updated.source == .current)
        #expect(updated.sourceRevision == "2026-10-06T18:00:00Z")

        await source.set([])
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        #expect(try await forecast.plans(timeZone: nil, for: .owner).plans[0].source == .deleted)
        let stillPlanned = try await forecast.forecast(from: days(-2), to: days(5), timeZone: london, energy: nil, for: .owner)
        #expect(stillPlanned.sessions.count == 1)
    }

    @Test("A set added after a Reset is the one the next visit changes")
    func addedSetIsFoundAgain() async throws {
        let forecast = service(try await seededDatabase(), source: LibrarySource(routines: [
            routine("push", title: "Push A", template: "BENCH", weight: 80)
        ]))
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let id = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner).id
        func planned() async throws -> (exercise: XPForecastExercisePayload, sets: [XPForecastSetEdit.SetInput]) {
            let week = try await forecast.forecast(from: days(-2), to: days(5), timeZone: london, energy: nil, for: .owner)
            let session = try #require(week.sessions.first)
            return (try #require(session.exercises.first), try #require(session.scoringContext?.exercises.first).sets)
        }
        func visit(_ change: (inout XPForecastSetEdit) -> Void) async throws {
            let before = try await planned()
            var edit = XPForecastSetEdit(before.exercise, sets: before.sets)
            change(&edit)
            let saved = try #require(try await forecast.plans(timeZone: nil, for: .owner).plans.first)
            _ = try await forecast.updatePlan(id: id, .init(plannedAt: days(1), timeZone: london, overrides: edit.applied(to: saved.overrides),
                                                            refreshSource: false), for: .owner)
        }
        try await visit { $0.sets.append(.init(weightKilograms: 50, repetitions: 12, kind: "normal")) }
        try await visit {
            $0.reset()
            $0.sets.append(.init(weightKilograms: 50, repetitions: 12, kind: "normal"))
        }
        try await visit { $0.sets[4] = .init(weightKilograms: 50, repetitions: 10, kind: "normal") }
        #expect(try await planned().sets.map(\.repetitions) == [8, 8, 8, 8, 10])
    }

    /// A change is saved under the numbers of its exercise and its set.
    @Test("Update takes an exercise's changes along with it, and drops them when its sets no longer line up")
    func updateKeepsChangesWithTheirSets() async throws {
        let source = LibrarySource(routines: [])
        let forecast = service(try await seededDatabase(), source: source)
        func exercise(_ template: String, _ types: [HevySetType] = [.normal, .normal], weight: Double = 80) -> HevyRoutineExercise {
            .init(title: templateValues[template]?.title, exerciseTemplateID: template,
                  sets: types.enumerated().map { .init(index: Double($0), type: $1, weightKg: weight, reps: 8) })
        }
        func change(_ exercise: Int, _ set: Int, _ kilograms: Double) -> XPForecastOverridePayload {
            .init(exerciseIndex: exercise, setIndex: set, weightKilograms: kilograms, repetitions: 8, kind: "normal")
        }
        func updated(_ changes: [XPForecastOverridePayload], from old: [HevyRoutineExercise],
                     to new: [HevyRoutineExercise]) async throws -> [XPForecastOverridePayload] {
            func read(_ exercises: [HevyRoutineExercise], revision: String) async throws {
                await source.set([HevyRoutine(id: "upper", title: "Upper", folderID: 1, updatedAt: revision, exercises: exercises)])
                _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil,
                                                      for: .owner)
            }
            try await read(old, revision: "2026-10-01T18:00:00Z")
            let id = try await forecast.createPlan(.init(routineID: "upper", plannedAt: days(1), timeZone: london), for: .owner).id
            // Both name the sets by the places the phone knows them by.
            func send(refreshSource: Bool) async throws -> [XPForecastOverridePayload] {
                try await forecast.updatePlan(id: id, .init(plannedAt: days(1), timeZone: london, overrides: changes,
                                                            refreshSource: refreshSource), for: .owner).overrides
            }
            _ = try await send(refreshSource: false)
            try await read(new, revision: "2026-10-06T18:00:00Z")
            let once = try await send(refreshSource: true)
            #expect(try await send(refreshSource: true) == once, "Pressed again, as its answer was lost")
            return once
        }
        let bench = exercise("BENCH"), squat = exercise("SQUAT")

        // The squat goes first and gets heavier. A set added to the plan goes along.
        let moved = try await updated([change(0, 0, 82.5), change(0, 2, 60), change(1, 1, 90)], from: [bench, squat],
                                      to: [exercise("SQUAT", weight: 85), bench])
        #expect(moved == [change(1, 0, 82.5), change(1, 2, 60), change(0, 1, 90)])
        // The second bench press is still the second.
        let twice = try await updated([change(0, 0, 82.5), change(2, 1, 70)], from: [bench, squat, bench], to: [squat, bench, bench])
        #expect(twice == [change(1, 0, 82.5), change(2, 1, 70)])

        let others: [[HevySetType]] = [[.warmup, .normal, .normal], [.normal, .normal, .normal], [.normal], [.warmup, .normal]]
        for types in others {
            let left = try await updated([change(0, 1, 82.5), change(1, 1, 90)], from: [bench, squat], to: [exercise("BENCH", types), squat])
            #expect(left == [change(1, 1, 90)], "\(types)")
        }
        let gone = try await updated([change(0, 1, 82.5), change(1, 1, 90)], from: [bench, squat], to: [squat])
        #expect(gone == [change(0, 1, 90)])
    }

    /// While a routine names an exercise that is no longer in Hevy's list, each
    /// read fetches the whole list again.
    @Test("A forecast reads its exercises once, changed or not")
    func exercisesReadOnce() async throws {
        let templates = CountedTemplates()
        let forecast = service(try await seededDatabase(), source: LibrarySource(routines: [
            routine("push", title: "Push A", template: "BENCH", weight: 80)]), templates: templates)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let id = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner).id
        _ = try await forecast.updatePlan(id: id, .init(plannedAt: days(1), timeZone: london, overrides: [
            .init(exerciseIndex: 0, setIndex: 0, weightKilograms: 82.5, repetitions: 8, kind: "normal")], refreshSource: false), for: .owner)
        let before = await templates.reads
        let bench = try #require(try await forecast.forecast(from: now, to: days(3), timeZone: london, energy: .normal, for: .owner)
            .sessions.first?.exercises.first)
        #expect(bench.sets.first?.weightKilograms == 82.5 && bench.routineSets?.first?.weightKilograms == 80)
        #expect(await templates.reads - before == 1)
    }

    @Test("A forecast has the routine's own sets beside those of an exercise that the plan changes, and of no other")
    func routineSetsForReset() async throws {
        let fixture = try await TodayFixture()
        let id = try await fixture.plan("both", at: "2026-10-08T17:00:00Z")
        func changed(_ set: Int, _ kilograms: Double, _ repetitions: Double = 8) -> XPForecastOverridePayload {
            .init(exerciseIndex: 0, setIndex: set, weightKilograms: kilograms, repetitions: repetitions, kind: "normal")
        }
        func exercises() async throws -> [XPForecastExercisePayload] {
            try #require(try await fixture.week(at: "2026-10-07T09:00:00Z").sessions.first).exercises
        }
        #expect(try await exercises().allSatisfy { $0.routineSets == nil })

        _ = try await fixture.forecasts.updatePlan(id: id, .init(
            plannedAt: instant("2026-10-08T17:00:00Z"), timeZone: london, overrides: [changed(0, 82.5), changed(4, 50, 12)],
            refreshSource: false), for: .owner)
        let after = try await exercises()
        let bench = try #require(after.first { $0.exerciseID == "BENCH" })
        #expect(bench.sets.map(\.weightKilograms) == [82.5, 80, 80, 80, 50])
        #expect(bench.routineSets == Array(repeating: .init(weightKilograms: 80, repetitions: 8, kind: "normal"), count: 4))
        #expect(after.first { $0.exerciseID == "SQUAT" }?.routineSets == nil)
    }

    @Test("Past days cannot be planned; a plan keeps its instant and zone across the clocks changing")
    func scheduling() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        await #expect(throws: XPForecastServiceError.invalidRequest("plannedAt")) {
            try await forecast.createPlan(.init(routineID: "push", plannedAt: days(-1), timeZone: london), for: .owner)
        }
        await #expect(throws: XPForecastServiceError.invalidRequest("timeZone")) {
            try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: "Mars/Olympus"), for: .owner)
        }
        // Earlier today still counts as today.
        _ = try await forecast.createPlan(.init(routineID: "push", plannedAt: now.addingTimeInterval(-3600), timeZone: london), for: .owner)
        // 18:00 on Monday 26 October is 18:00 GMT, the day after BST ends.
        let iso = ISO8601DateFormatter()
        let plan = try await forecast.createPlan(.init(routineID: "push", plannedAt: iso.date(from: "2026-10-24T17:00:00Z")!,
                                                       timeZone: london), for: .owner)
        #expect(plan.day == "2026-10-24")
        let moved = try await forecast.updatePlan(id: plan.id, .init(plannedAt: iso.date(from: "2026-10-26T18:00:00Z")!,
                                                                      timeZone: london, overrides: [], refreshSource: false), for: .owner)
        #expect(moved.day == "2026-10-26")
        #expect(moved.plannedAt == iso.date(from: "2026-10-26T18:00:00Z")!)
        await #expect(throws: XPForecastServiceError.invalidRequest("overrides")) {
            try await forecast.updatePlan(id: plan.id, .init(plannedAt: moved.plannedAt, timeZone: london,
                overrides: [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: -5, repetitions: nil)], refreshSource: false), for: .owner)
        }
        // Plans survive a restart: a fresh service over the same database reads them back.
        let restarted = service(database, source: source)
        #expect(try await restarted.plans(timeZone: nil, for: .owner).plans.map(\.id).contains(plan.id))
    }

    @Test("The picker estimates each routine on the chosen day beside the saved plan")
    func pickerEstimates() async throws {
        let database = try await seededDatabase()
        let custom = HevyRoutine(id: "custom", title: "Mobility flow", folderID: nil, updatedAt: "x", exercises: [
            .init(index: 0, title: "Hold", exerciseTemplateID: "UNKNOWN", sets: [.init(index: 0, type: .normal, durationSeconds: 60)])
        ])
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80), custom])
        let forecast = service(database, source: source)
        let library = try await forecast.refreshLibrary(plannedAt: days(1), weekStart: days(-2.4), weekEnd: days(4.6),
                                                        timeZone: london, energy: nil, for: .owner)
        #expect(library.folders.map(\.title) == ["Push Pull Legs", HevyRoutineLibrary.unfolderedTitle])
        let push = try #require(library.folders[0].routines.first)
        #expect((push.estimate?.xp ?? 0) > 0)
        #expect(push.estimate?.coverage.isComplete == true)
        #expect(push.estimate?.topSkill == "chest")
        let mobility = try #require(library.folders[1].routines.first)
        #expect(mobility.estimate?.coverage.isComplete == false)
        #expect(mobility.estimate?.xp == 0)
        #expect((library.weekXP ?? 0) > 0)
    }
}

/// A Health swim as the phone sends it, recorded through the production store.
@discardableResult
private func recordHealthSwim(_ database: IronroadDatabase, uuid: String, endingAt end: Date, activeSeconds: Double = 1_800,
                              distanceMetres: Double? = 1_500, heartRateBaseXP: Double? = nil,
                              as activity: ActivityType = .swimming, outfits: OutfitLadder? = nil, planID: String? = nil) async throws -> ActivityRecord {
    let submission = HealthActivitySubmission(
        submissionID: "health-" + uuid, workoutUUID: uuid, sourceRevision: 1, activity: activity,
        startedAt: end.addingTimeInterval(-max(2_100, activeSeconds)), endedAt: end, activeSeconds: activeSeconds,
        distanceMetres: distanceMetres, averageWatts: nil,
        method: heartRateBaseXP != nil ? .heartRateFallback : activity.isFlexibility ? .flexibilityMinutes : .performanceDistance,
        heartRateBaseXP: heartRateBaseXP, formulaVersion: ScoringVersion.current.id)
    var record = try HealthActivities.validate(submission, now: end.addingTimeInterval(60))
    record.planID = planID
    let store = SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                          dropRoll: { 0.999 }, pilotDropRoll: { 0.999 }, outfits: outfits)
    _ = try await store.record(submission, record: record, receivedAt: end.addingTimeInterval(60), for: .owner)
    return record
}

private func titled(_ id: String, _ title: String, template: String, weight: Double, at date: Date, reps: Double = 8) -> HevyWorkout {
    let base = workout(id, template: template, weight: weight, at: date, reps: reps)
    return HevyWorkout(id: id, title: title, startTime: base.startTime, endTime: base.endTime, exercises: base.exercises)
}

@Suite("XP forecast past sessions")
struct XPForecastPastSessionTests {

    @Test("A recorded Health swim is listed, plans onto a future day and forecasts what the scorer gives its evidence")
    func healthSwim() async throws {
        let database = try await seededDatabase()
        let record = try await recordHealthSwim(database, uuid: "11111111-2222-4333-8444-555555555555", endingAt: days(-4))
        let forecast = service(database, source: LibrarySource(routines: []))
        let list = try await forecast.pastSessions(plannedAt: days(1), weekStart: days(-2.4), weekEnd: days(4.6),
                                                   timeZone: london, energy: .normal, for: .owner)
        #expect(list.days == 90)
        let swim = try #require(list.sessions.first { $0.source == .activity })
        #expect(swim.title == "Swimming")
        #expect(swim.distanceMetres == 1_500 && swim.activeSeconds == 1_800)
        #expect(swim.occurredAt == days(-4))
        #expect((swim.estimate?.xp ?? 0) > 0)
        #expect(swim.estimate?.coverage.isComplete == true)

        let plan = try await forecast.createPlan(.init(pastSessionID: swim.id, plannedAt: days(1), timeZone: london), for: .owner)
        #expect(plan.kind == .pastSession)
        #expect(plan.sourceDate == days(-4))
        #expect(plan.routineTitle == "Swimming")
        #expect(plan.routineID == swim.id)
        let week = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .normal, for: .owner)
        let session = try #require(week.sessions.first { $0.planID == plan.id })
        let expected = try ActivityScoring.score(record.evidence(), version: .current)
        #expect(session.activities.count == 1)
        // Base XP by skill, before Power and Energy, exactly as the scorer splits it.
        let base = Dictionary(uniqueKeysWithValues: session.activities[0].skills.map { (Skill(rawValue: $0.skill)!, $0.xp) })
        #expect(base == expected.skillShares)
        #expect(expected.baseXP > 0)
        #expect(session.xp > 0)
        #expect(!session.assumptions.contains { $0.contains("heart-rate") })
    }

    @Test("A swim scored by heart rate repeats that effort and says so, with its date")
    func heartRateSwim() async throws {
        let database = try await seededDatabase()
        let record = try await recordHealthSwim(database, uuid: "21111111-2222-4333-8444-555555555555", endingAt: days(-3),
                                                distanceMetres: nil, heartRateBaseXP: 90)
        let forecast = service(database, source: LibrarySource(routines: []))
        let list = try await forecast.pastSessions(plannedAt: days(1), weekStart: nil, weekEnd: nil,
                                                   timeZone: london, energy: .normal, for: .owner)
        let swim = try #require(list.sessions.first { $0.source == .activity })
        #expect((swim.estimate?.xp ?? 0) > 0)
        let plan = try await forecast.createPlan(.init(pastSessionID: swim.id, plannedAt: days(1), timeZone: london), for: .owner)
        let week = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .normal, for: .owner)
        let session = try #require(week.sessions.first { $0.planID == plan.id })
        #expect(session.assumptions.contains("Repeats the heart-rate effort of your session on Sun 4 Oct."))
        let expected = try ActivityScoring.score(record.evidence(), version: .current)
        #expect(expected.method == .heartRateFallback && expected.baseXP == 90)
        let base = Dictionary(uniqueKeysWithValues: session.activities[0].skills.map { (Skill(rawValue: $0.skill)!, $0.xp) })
        #expect(base == expected.skillShares)
    }

    @Test("A repeated Health swim is forecast at what it will pay, wherever it is shown: by the phone's version, or by 9 with outfits on",
          arguments: [false, true])
    func healthSwimUnderV8(outfitsOn: Bool) async throws {
        let outfits: OutfitLadder? = outfitsOn ? .live : nil
        let database = try IronroadDatabase.inMemory()
        // Every lifting skill but back at level 50, under v1, which has no
        // level bonus: a swim the server's version graded would take the
        // neglect bonus on back, and one the phone's grades does not.
        let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        for (index, skill) in Skill.lifting.filter({ $0 != .back }).enumerated() {
            let at = days(-10).addingTimeInterval(Double(index) * 3_600)
            _ = try await awards.record(
                DerivedAwardRequest(awardID: "derived-past-\(skill.rawValue)", source: "healthkit.workout.endurance", skill: skill,
                                    xp: Double(LevelCurve.xp(forLevel: 50)), occurredAt: at, formulaVersion: 1),
                source: try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance")), receivedAt: at,
                scoringVersion: 1, for: .owner)
        }
        try await recordHealthSwim(database, uuid: "81111111-2222-4333-8444-555555555555", endingAt: days(-4), outfits: outfits)
        let totals = Dictionary(uniqueKeysWithValues: try await SQLiteSkillXPStore(database: database).totals(for: .owner).map { ($0.skill, $0) })
        #expect(NeglectBonus.isNeglected(.back, totals: totals, liftingAverage: NeglectBonus.liftingAverage(totals: totals), rules: .default))

        let forecast = service(database, source: LibrarySource(routines: []), version: .v8, outfits: outfits)
        let list = try await forecast.pastSessions(plannedAt: days(1), weekStart: days(-2.4), weekEnd: days(4.6),
                                                   timeZone: london, energy: .normal, for: .owner)
        let swim = try #require(list.sessions.first { $0.source == .activity })
        let preview = try await forecast.routineDetail(routineID: nil, planID: nil, pastSessionID: swim.id, plannedAt: days(1),
                                                       timeZone: london, energy: .normal, for: .owner)
        let plan = try await forecast.createPlan(.init(pastSessionID: swim.id, plannedAt: days(1), timeZone: london), for: .owner)
        let week = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .normal, for: .owner)
        let shown = [swim.estimate?.xp, preview.session?.xp, week.sessions.first { $0.planID == plan.id }?.xp]

        let again = try await recordHealthSwim(database, uuid: "91111111-2222-4333-8444-555555555555", endingAt: days(1), outfits: outfits)
        let paid = try await creditedXP(ActivityAwards.activityID(foundingRecordID: again.recordID), database)
        #expect(paid > 0)
        for xp in shown { #expect(abs((xp ?? 0) - paid) < 1e-6, "\(String(describing: xp)) against \(paid)") }
    }

    @Test("A past workout forecasts the same as an identical routine")
    func workoutMatchesRoutine() async throws {
        let database = try await seededDatabase()
        try await score(database, titled("pw-1", "Push A", template: "BENCH", weight: 80, at: days(-1)), at: days(-1))
        let identical = HevyRoutine(id: "push", title: "Push A", folderID: 1, updatedAt: "r1", exercises: [
            .init(index: 0, title: benchTemplate.title, exerciseTemplateID: "BENCH",
                  sets: (0..<4).map { .init(index: Double($0), type: .normal, weightKg: 80, reps: 8) })
        ])
        let forecast = service(database, source: LibrarySource(routines: [identical]))
        let library = try await forecast.refreshLibrary(plannedAt: days(1), weekStart: days(-2.4), weekEnd: days(4.6),
                                                        timeZone: london, energy: .normal, for: .owner)
        let list = try await forecast.pastSessions(plannedAt: days(1), weekStart: days(-2.4), weekEnd: days(4.6),
                                                   timeZone: london, energy: .normal, for: .owner)
        let past = try #require(list.sessions.first { $0.title == "Push A" })
        #expect(past.source == .workout && past.exerciseCount == 1)
        let routineXP = try #require(library.folders.first?.routines.first?.estimate?.xp)
        #expect(routineXP > 0)
        #expect(past.estimate?.xp == routineXP)
        // The picker's › before anything is planned.
        let preview = try await forecast.routineDetail(routineID: nil, planID: nil, pastSessionID: past.id, plannedAt: days(1),
                                                       timeZone: london, energy: .normal, for: .owner)
        #expect(preview.session?.xp == routineXP)

        let plan = try await forecast.createPlan(.init(pastSessionID: past.id, plannedAt: days(1), timeZone: london), for: .owner)
        let detail = try await forecast.routineDetail(routineID: nil, planID: plan.id, plannedAt: nil, timeZone: london,
                                                      energy: .normal, for: .owner)
        #expect(detail.exercises.first?.sets.count == 4)
        #expect(detail.session?.xp == routineXP)
        let plans = try await forecast.plans(timeZone: nil, for: .owner).plans
        #expect(plans.first?.source == .current)
        await #expect(throws: XPForecastServiceError.invalidRequest("refreshSource")) {
            try await forecast.updatePlan(id: plan.id, .init(plannedAt: days(2), timeZone: london, overrides: [], refreshSource: true),
                                          for: .owner)
        }
    }

    @Test("Only the latest of each distinct session in the last 90 days, and a swim inside a workout only as that workout")
    func whichSessions() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database, titled("old-push", "Push A", template: "BENCH", weight: 70, at: days(-10)), at: days(-10))
        try await score(database, titled("new-push", "Push A", template: "BENCH", weight: 75, at: days(-3)), at: days(-3))
        try await score(database, titled("ancient", "Legs", template: "SQUAT", weight: 100, at: days(-95)), at: days(-95))
        // A workout whose swim founds an activity of its own.
        let formatter = ISO8601DateFormatter()
        let poolDay = days(-2)
        let pool = HevyWorkout(id: "pool", title: "Pool and press", startTime: formatter.string(from: poolDay.addingTimeInterval(-3_600)),
                               endTime: formatter.string(from: poolDay), exercises: [
            HevyExercise(title: "Swimming", exerciseTemplateID: "B60A678F",
                         sets: [HevySet(type: .normal, distanceMeters: 1_000, durationSeconds: 1_500)]),
            HevyExercise(title: benchTemplate.title, exerciseTemplateID: "BENCH",
                         sets: [HevySet(type: .normal, weightKg: 60, reps: 10)])
        ])
        try await score(database, pool, at: poolDay)
        // The watch recorded the same swim: it joins the workout's activity, not a session of its own.
        try await recordHealthSwim(database, uuid: "71111111-2222-4333-8444-555555555555", endingAt: poolDay,
                                   activeSeconds: 1_500, distanceMetres: 1_000)
        let linked = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT link_state FROM activity_record WHERE record_id = ?",
                                arguments: ["health-71111111-2222-4333-8444-555555555555"])
        }
        #expect(linked == "linked" || linked == "pending")
        try await recordHealthSwim(database, uuid: "31111111-2222-4333-8444-555555555555", endingAt: days(-6))
        try await recordHealthSwim(database, uuid: "41111111-2222-4333-8444-555555555555", endingAt: days(-5), distanceMetres: 1_200)
        try await recordHealthSwim(database, uuid: "51111111-2222-4333-8444-555555555555", endingAt: days(-100))

        let forecast = service(database, source: LibrarySource(routines: []))
        let list = try await forecast.pastSessions(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london,
                                                   energy: nil, for: .owner)
        #expect(list.sessions.map(\.title) == ["Pool and press", "Push A", "Swimming"])
        #expect(list.sessions.map(\.id) == ["workout:pool", "workout:new-push",
                                            "activity:" + ActivityAwards.activityID(foundingRecordID: "health-41111111-2222-4333-8444-555555555555")])
        #expect(list.sessions[2].distanceMetres == 1_200)
        #expect(list.sessions.allSatisfy { $0.estimate == nil })
        // Older than the window, or not a listed session at all: refused.
        await #expect(throws: XPForecastServiceError.pastSessionNotFound) {
            try await forecast.createPlan(.init(pastSessionID: "workout:ancient", plannedAt: days(1), timeZone: london), for: .owner)
        }
    }

    @Test("A player's workouts are read with every skill they pay, a routine once however often it was done")
    func holdingWorkouts() async throws {
        let database = try await seededDatabase()
        try await recordHealthSwim(database, uuid: "61111111-2222-4333-8444-555555555555", endingAt: days(-40))
        try await score(database, titled("done-push", "Push A", template: "BENCH", weight: 80, at: days(-3)), at: days(-3))
        // Named for the upper body, and it squats: the name decides nothing.
        let source = LibrarySource(routines: [routine("push", title: "push a ", template: "BENCH", weight: 60),
                                              routine("squat", title: "Upper body", template: "SQUAT", weight: 80),
                                              routine("mine", title: "My flow", template: "CUSTOM", weight: 20)])
        let forecast = service(database, source: source)
        #expect(!(try await forecast.holdingWorkouts(for: .owner)).contains { $0.id.hasPrefix("routine:") })
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let workouts = try await forecast.holdingWorkouts(for: .owner)
        #expect(workouts.first { $0.id == "routine:push" }?.skills == [.chest, .shoulders, .triceps])
        #expect(workouts.first { $0.id == "routine:push" }?.lastDoneAt == days(-3))
        #expect(workouts.filter { $0.title.lowercased().hasPrefix("push a") }.count == 1)
        #expect(workouts.last?.id == "routine:squat" && workouts.last?.skills == [.quads, .glutes] && workouts.last?.lastDoneAt == nil)
        #expect(!workouts.contains { $0.title == "My flow" })
        #expect(workouts.first { $0.title == "Swimming" }?.skills.contains(.endurance) == true)
        // 30 minutes of swimming pays Endurance, so it does not hold Conditioning.
        #expect(workouts.first { $0.title == "Swimming" }?.skills.contains(.conditioning) == false)
    }

    @Test("For a day, each workout says the levels it would bring, as its own page does, and what is planned is listed apart")
    func holdingForADay() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 100),
                                              routine("squat", title: "Legs A", template: "SQUAT", weight: 140)])
        let forecast = service(database, source: source)
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let legs = try await forecast.createPlan(.init(routineID: "squat", plannedAt: days(2), timeZone: london), for: .owner)

        let answer = try await forecast.holding(plannedAt: days(1), timeZone: london, energy: .normal, for: .owner)
        let push = try #require(answer.workouts.first { $0.id == "routine:push" })
        let page = try await forecast.routineDetail(routineID: "push", planID: nil, plannedAt: days(1), timeZone: london, energy: .normal, for: .owner)
        #expect(push.templateID == "BENCH")
        #expect(push.levelUps?.isEmpty == false && push.levelUps == page.session?.levelUps)
        #expect(answer.planned?.map(\.id) == [legs.id])
        #expect(answer.planned?.first?.workout.id == "routine:squat")
        #expect(answer.planned?.first?.workout.skills == [.quads, .glutes])
        let planned = try await forecast.routineDetail(routineID: nil, planID: legs.id, plannedAt: nil, timeZone: london, energy: .normal, for: .owner)
        #expect(answer.planned?.first?.workout.levelUps == planned.session?.levelUps && planned.session?.levelUps.isEmpty == false)
        // An older app names no day.
        let plain = try await forecast.holding(plannedAt: nil, timeZone: "UTC", energy: nil, for: .owner)
        #expect(plain.planned == nil && plain.workouts.allSatisfy { $0.levelUps == nil })
    }

    @Test("Listing and planning a past session change nothing but plans")
    func noLedgerMutation() async throws {
        let database = try await seededDatabase()
        try await recordHealthSwim(database, uuid: "61111111-2222-4333-8444-555555555555", endingAt: days(-4))
        let forecast = service(database, source: LibrarySource(routines: []))
        let before = try await everythingButForecast(database)
        let list = try await forecast.pastSessions(plannedAt: days(1), weekStart: days(-2.4), weekEnd: days(4.6),
                                                   timeZone: london, energy: .normal, for: .owner)
        for session in list.sessions {
            let plan = try await forecast.createPlan(.init(pastSessionID: session.id, plannedAt: days(1), timeZone: london), for: .owner)
            _ = try await forecast.routineDetail(routineID: nil, planID: plan.id, plannedAt: nil, timeZone: london, energy: .normal, for: .owner)
            _ = try await forecast.updatePlan(id: plan.id, .init(plannedAt: days(2), timeZone: london, overrides: [], refreshSource: false),
                                              for: .owner)
        }
        _ = try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .normal, for: .owner)
        #expect(list.sessions.count >= 2)
        #expect(try await everythingButForecast(database) == before)
    }

    @Test("A plan saved before past sessions still loads as a routine plan")
    func oldRowsDecode() throws {
        let old = #"{"id":"p1","routineID":"push","folderTitle":null,"snapshot":{"id":"push","title":"Push A"},"plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London","overrides":[],"createdAt":"2026-10-04T12:00:00Z","updatedAt":"2026-10-04T12:00:00Z"}"#
        let record = try APIJSONCoding.decode(XPForecastPlanRecord.self, from: Data(old.utf8))
        #expect(record.kind == .routine && record.pastSession == nil)
        let payload = #"{"id":"p1","routineID":"push","routineTitle":"Push A","folderTitle":null,"sourceRevision":null,"plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London","day":"2026-10-08","overrides":[],"source":"current","createdAt":"2026-10-04T12:00:00Z","updatedAt":"2026-10-04T12:00:00Z"}"#
        let plan = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: Data(payload.utf8))
        #expect(plan.kind == .routine && plan.sourceDate == nil)
        let request = try APIJSONCoding.decode(XPForecastPlanCreateRequest.self,
            from: Data(#"{"routineID":"push","plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London"}"#.utf8))
        #expect(request.routineID == "push" && request.pastSessionID == nil)
        // A past-session request carries no routineID key, so an older server refuses it rather than misreading it.
        let encoded = try APIJSONCoding.encode(XPForecastPlanCreateRequest(pastSessionID: "activity:x", plannedAt: days(1), timeZone: london))
        let keys = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any]).keys
        #expect(Set(keys) == ["pastSessionID", "plannedAt", "timeZone"])
    }
}

/// The service over the three seeded weeks, with a clock the test sets. It
/// starts on Wednesday 7 October at 09:00 in London, an hour ahead of UTC.
private struct TodayFixture {
    let database: IronroadDatabase
    let clock = TestClock(now)
    let forecasts: XPForecastService

    /// Starts from three weeks of lifting, or from the history given.
    init(_ history: IronroadDatabase? = nil, routines others: [HevyRoutine] = [], bonusWeekends: (any BonusWeekendStore)? = nil,
         mixing: Bool = false) async throws {
        if let history { database = history } else { database = try await seededDatabase() }
        let both = HevyRoutine(id: "both", title: "Bench and squat", folderID: 1, updatedAt: "r1", exercises:
            [("BENCH", 80.0), ("SQUAT", 115.0)].enumerated().map { index, exercise in
                .init(index: Double(index), title: templateValues[exercise.0]?.title, exerciseTemplateID: exercise.0,
                      sets: (0..<4).map { .init(index: Double($0), type: .normal, weightKg: exercise.1, reps: 8) })
            })
        forecasts = service(database, source: LibrarySource(routines: [
            routine("push", title: "Push A", template: "BENCH", weight: 80),
            routine("heavy", title: "Heavy push", template: "BENCH", weight: 100),
            routine("legs", title: "Legs A", template: "SQUAT", weight: 115), both
        ] + others), clock: clock, bonusWeekends: bonusWeekends, mixing: mixing)
        _ = try await forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil,
                                               for: .owner)
    }

    /// Saves a plan as the clock now stands, and returns its id.
    func plan(_ routineID: String = "push", at time: String) async throws -> String {
        try await forecasts.createPlan(.init(routineID: routineID, plannedAt: instant(time), timeZone: london), for: .owner).id
    }

    func finishWorkout(_ id: String, title: String = "Gym", template: String = "SQUAT", endingAt time: String) async throws {
        try await score(database, titled(id, title, template: template, weight: 100, at: instant(time)), at: instant(time))
    }

    /// One logged in Ironroad, which says what it was done from.
    func finishHere(plan planID: String? = nil, routine routineID: String? = nil, endingAt time: String) async throws {
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: now)
        let end = instant(time), set = LoggedSet(kind: "normal", weightKilograms: 100, repetitions: 8)
        let sent = LoggedWorkoutSubmission(
            schemaVersion: 1, id: UUID().uuidString.lowercased(), routineID: routineID, title: "Gym", startedAt: end.addingTimeInterval(-3_600),
            endedAt: end, keepBoth: false, exercises: [.init(templateID: "SQUAT", title: "Squat", supersetID: nil, sets: [set, set])], planID: planID)
        #expect(try await SQLiteLoggedWorkoutStore(database: database)
            .record(sent, body: APIJSONCoding.encode(sent), receivedAt: end, for: .owner) == .recorded)
        try await score(database, LoggedWorkoutAdapter.workout(sent, startedAt: sent.startedAt, endedAt: end), at: end)
    }

    /// The plans of the week still ahead at `time`, in their order.
    func ahead(at time: String) async throws -> [String] { try await week(at: time).sessions.map(\.planID) }

    /// The week from Monday 5 October, or from the Monday given, as Home asks
    /// for it at `time`.
    func week(at time: String, from: String = "2026-10-04T23:00:00Z", to: String = "2026-10-11T23:00:00Z") async throws -> XPForecastPayload {
        clock.set(instant(time))
        return try await forecasts.forecast(from: instant(from), to: instant(to), timeZone: london, energy: .normal, for: .owner)
    }

    /// The local day the forecast says the next Power milestone is reached.
    func milestoneDay(at time: String, from: String = "2026-10-04T23:00:00Z", to: String = "2026-10-11T23:00:00Z") async throws -> String {
        let reached = try #require(try await week(at: time, from: from, to: to).milestone?.reachedAt)
        return XPForecastService.dayString(reached, zone: try #require(TimeZone(identifier: london)))
    }

    /// What the picker shows at `time` for Thursday evening: the week's XP,
    /// then a routine, a past session and a routine's detail, to a thousandth.
    func pickerFigures(at time: String) async throws -> [Double] {
        clock.set(instant(time))
        let thursday = instant("2026-10-08T17:00:00Z")
        let from = instant("2026-10-04T23:00:00Z")
        let to = instant("2026-10-11T23:00:00Z")
        let library = try await forecasts.library(plannedAt: thursday, weekStart: from, weekEnd: to, timeZone: london,
                                                  energy: .normal, for: .owner)
        let past = try await forecasts.pastSessions(plannedAt: thursday, weekStart: from, weekEnd: to, timeZone: london,
                                                    energy: .normal, for: .owner)
        let detail = try await forecasts.routineDetail(routineID: "push", planID: nil, plannedAt: thursday, timeZone: london,
                                                       energy: .normal, for: .owner)
        let push = library.folders.flatMap(\.routines).first { $0.id == "push" }
        let bench = past.sessions.first { $0.id == "workout:bench-2" }
        let figures = [try #require(library.weekXP), try #require(push?.estimate?.xp),
                       try #require(bench?.estimate?.xp), try #require(detail.session?.xp)]
        return figures.map { ($0 * 1_000).rounded() / 1_000 }
    }

    /// What the picker reads for a session at `time`: its rows, and the pages
    /// that a routine's and a past workout's rows open.
    func picker(for time: String, from: String, to: String) async throws -> Picker {
        let day = instant(time), from = instant(from), to = instant(to)
        return Picker(
            library: try await forecasts.library(plannedAt: day, weekStart: from, weekEnd: to, timeZone: london, energy: .normal, for: .owner),
            past: try await forecasts.pastSessions(plannedAt: day, weekStart: from, weekEnd: to, timeZone: london, energy: .normal, for: .owner),
            pages: [
                try await forecasts.routineDetail(routineID: "push", planID: nil, plannedAt: day, timeZone: london, energy: .normal, for: .owner),
                try await forecasts.routineDetail(routineID: nil, planID: nil, pastSessionID: "workout:bench-2", plannedAt: day,
                                                  timeZone: london, energy: .normal, for: .owner)
            ])
    }

    struct Picker: Encodable {
        let library: XPForecastRoutineLibraryPayload
        let past: XPForecastPastSessionListPayload
        let pages: [XPForecastRoutineDetailPayload]
    }
}

/// Planning for next week with the comeback bonus on: the last session of
/// `seededDatabase` ended on Monday 5 October, so the first one is a return.
@Suite("XP forecast: the picker and the comeback bonus")
struct XPForecastPickerComebackTests {
    private static let monday = "2026-10-11T23:00:00Z", sunday = "2026-10-18T23:00:00Z"
    private static let tuesday = "2026-10-13T17:00:00Z", thursday = "2026-10-15T17:00:00Z"
    private static let line = XPForecast.Assumption.comebackBonus.copy

    /// Nil leaves the bonus as a new database has it: never set up.
    private func fixture(bonus: Bool?) async throws -> TodayFixture {
        let fixture = try await TodayFixture()
        if let bonus { try await SQLiteComebackStore(database: fixture.database).configure(enabled: bonus, at: days(-1)) }
        return fixture
    }

    private func picker(_ fixture: TodayFixture) async throws -> TodayFixture.Picker {
        try await fixture.picker(for: Self.thursday, from: Self.monday, to: Self.sunday)
    }

    private func sessions(_ fixture: TodayFixture) async throws -> [XPForecastSessionPayload] {
        try await fixture.week(at: "2026-10-07T08:00:00Z", from: Self.monday, to: Self.sunday).sessions
    }

    /// As the app receives them, with room for the last digit of a figure.
    private func same<Value: Encodable>(_ first: Value, _ second: Value) throws -> Bool {
        func sent(_ value: Value) throws -> Any { try JSONSerialization.jsonObject(with: APIJSONCoding.encode(value)) }
        return matches(try sent(first), try sent(second))
    }

    /// Any row could be the session that ends the gap, and two can be ticked at
    /// once, so each shows its own XP and leaves the double to the saved plan.
    @Test("Every routine, past session and page in the picker shows what it would with the bonus off")
    func thePickerShowsEachSessionsOwnXP() async throws {
        let off = try await fixture(bonus: false), on = try await fixture(bonus: true)
        let plain = try await picker(off)
        let figures = plain.library.folders.flatMap(\.routines).map(\.estimate?.xp) + plain.past.sessions.map(\.estimate?.xp)
        #expect(plain.library.folders.flatMap(\.routines).count == 4 && plain.past.sessions.count > 1)
        #expect(figures.allSatisfy { ($0 ?? 0) > 0 } && plain.pages.allSatisfy { ($0.session?.xp ?? 0) > 0 })
        #expect(try same(try await picker(on), plain))

        // Beside a session already saved for Tuesday, which takes the double.
        _ = try await off.plan("legs", at: Self.tuesday)
        let planID = try await on.plan("legs", at: Self.tuesday)
        let plainBeside = try await picker(off), beside = try await picker(on)
        #expect(try same(beside.library.folders, plainBeside.library.folders))
        #expect(try same(beside.past, plainBeside.past))
        #expect(try same(beside.pages, plainBeside.pages))

        // The week still holds that double, and so does the saved session's own page.
        let own = try #require(try await sessions(off).first).xp
        #expect(abs(try #require(beside.library.weekXP) - (try #require(plainBeside.library.weekXP) + own)) < 1e-6)
        let page = try #require(try await on.forecasts.routineDetail(routineID: nil, planID: planID, plannedAt: nil, timeZone: london,
                                                                     energy: .normal, for: .owner).session)
        #expect(abs(page.xp - own * 2) < 1e-6)
        #expect(page.scoringContext?.comebackMultiplier == 2)
        #expect(page.assumptions.contains(Self.line))
    }

    @Test("Two sessions ticked together are doubled once when they are saved, and the doubled one says so")
    func twoTickedSessionsAreDoubledOnce() async throws {
        let off = try await fixture(bonus: false), on = try await fixture(bonus: true)
        for fixture in [off, on] {
            // The app saves every ticked session at the same time of day, one after the other.
            for (place, routine) in ["push", "legs"].enumerated() {
                fixture.clock.set(now.addingTimeInterval(Double(place) - 60))
                _ = try await fixture.plan(routine, at: Self.thursday)
            }
        }
        let plain = try await sessions(off), planned = try await sessions(on)
        #expect(plain.map(\.scoringContext?.comebackMultiplier) == [nil, nil])
        #expect(planned.map(\.scoringContext?.comebackMultiplier) == [2, nil])
        #expect(planned.map { $0.assumptions.contains(Self.line) } == [true, false])
        // Plan ids are random. The one saved first comes first, and is the one doubled.
        #expect(plain.map(\.title) == ["Push A", "Legs A"] && planned.map(\.title) == ["Push A", "Legs A"])
        for (session, factor) in zip(planned, [2.0, 1.0]) {
            let own = try #require(plain.first { $0.title == session.title }).xp
            #expect(abs(session.xp - own * factor) < 1e-6, "\(session.title)")
        }
    }

    /// The same rule as for the bonus: a shake is spent once, so a row leaves it to the saved plan.
    @Test("A waiting shake is left out of the picker's rows too, and counted once in the week")
    func thePickerLeavesAWaitingShakeOut() async throws {
        let plainFixture = try await TodayFixture(mixing: true), shaken = try await TodayFixture(mixing: true)
        try await drinkAShake(shaken.database)
        #expect(try same(try await picker(shaken), try await picker(plainFixture)))
        _ = try await plainFixture.plan("legs", at: Self.tuesday)
        let planID = try await shaken.plan("legs", at: Self.tuesday)
        let plain = try await picker(plainFixture), beside = try await picker(shaken)
        #expect(try same(beside.library.folders, plain.library.folders))
        #expect(try same(beside.past, plain.past) && same(beside.pages, plain.pages))
        let own = try #require(try await sessions(plainFixture).first).xp
        #expect(abs(try #require(beside.library.weekXP) - (try #require(plain.library.weekXP) + own * 0.1)) < 1e-6)
        let page = try #require(try await shaken.forecasts.routineDetail(routineID: nil, planID: planID, plannedAt: nil, timeZone: london,
                                                                         energy: .normal, for: .owner).session)
        #expect(abs(page.xp - own * 1.1) < 1e-6)
        #expect(page.assumptions.contains(XPForecast.Assumption.waitingShake.copy))
    }

    @Test("Switched off, the picker sends what it sends when the bonus has never been set up")
    func switchedOffNothingChanges() async throws {
        let off = try await fixture(bonus: false), never = try await fixture(bonus: nil)
        for planned in [false, true] {
            if planned { for fixture in [off, never] { _ = try await fixture.plan("legs", at: Self.tuesday) } }
            let sent = try await picker(off)
            #expect(try same(sent, try await picker(never)), "planned: \(planned)")
            #expect(!String(decoding: try APIJSONCoding.encode(sent), as: UTF8.self).lowercased().contains("comeback"))
        }
    }
}

@Suite("XP forecast: what is still ahead today")
struct XPForecastDayRuleTests {

    @Test("A week that has ended still loads when the clock moves between two readings")
    func endedWeekLoads() async throws {
        let forecasts = service(try await seededDatabase(), source: LibrarySource(routines: []),
                                clock: TestClock(now, step: 0.001))
        let week = try await forecasts.forecast(from: instant("2026-09-27T23:00:00Z"), to: instant("2026-10-04T23:00:00Z"),
                                                timeZone: london, energy: .normal, for: .owner)
        #expect(week.actualDays.map(\.day) == ["2026-09-28", "2026-09-29"])
        #expect(week.sessions.isEmpty)
    }

    @Test("Each estimate is worked out at one reading of the clock")
    func estimatesUseOneReading() async throws {
        let clock = TestClock(now, step: 0.001)
        let forecasts = service(try await seededDatabase(), source: LibrarySource(routines: [
            routine("push", title: "Push A", template: "BENCH", weight: 80)
        ]), clock: clock)
        _ = try await forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil,
                                               for: .owner)
        // Each asks about the very instant of the request's first reading.
        clock.set(now)
        let detail = try await forecasts.routineDetail(routineID: nil, planID: nil, pastSessionID: "workout:bench-2",
                                                       plannedAt: now, timeZone: london, energy: .normal, for: .owner)
        #expect(detail.session != nil)
        clock.set(now)
        let past = try await forecasts.pastSessions(plannedAt: now, weekStart: nil, weekEnd: nil, timeZone: london,
                                                    energy: .normal, for: .owner)
        #expect(past.sessions.first?.estimate != nil)
        clock.set(now)
        let library = try await forecasts.library(plannedAt: now, weekStart: nil, weekEnd: nil, timeZone: london,
                                                  energy: .normal, for: .owner)
        #expect(library.folders.first?.routines.first?.estimate != nil)
    }

    @Test("A session planned for today stays ahead until the local day ends, not until its time passes")
    func aheadUntilMidnight() async throws {
        let fixture = try await TodayFixture()
        let plan = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        let afternoon = try await fixture.week(at: "2026-10-07T16:00:00Z")
        #expect(afternoon.sessions.map(\.planID) == [plan])
        #expect(afternoon.plan.end.totalLevel > afternoon.rest.end.totalLevel)
        // 20:00, then a minute to midnight in London.
        for time in ["2026-10-07T19:00:00Z", "2026-10-07T22:59:00Z"] {
            let week = try await fixture.week(at: time)
            #expect(week.sessions.map(\.planID) == [plan], "at \(time)")
            #expect(week.sessions.map(\.day) == ["2026-10-07"], "at \(time)")
            #expect(week.plan.end.totalLevel == afternoon.plan.end.totalLevel, "at \(time)")
        }
        // Half past midnight in London, still 7 October in UTC: missed.
        let thursday = try await fixture.week(at: "2026-10-07T23:30:00Z")
        #expect(thursday.sessions.isEmpty)
    }

    @Test("A session kept for this evening never counts in a week that has ended")
    func keptOutOfLastWeek() async throws {
        let fixture = try await TodayFixture()
        _ = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        fixture.clock.set(instant("2026-10-07T19:00:00Z"))
        let lastWeek = try await fixture.forecasts.forecast(
            from: instant("2026-09-27T23:00:00Z"), to: instant("2026-10-04T23:00:00Z"), timeZone: london, energy: .normal,
            for: .owner)
        #expect(lastWeek.sessions.isEmpty)
        #expect(lastWeek.plan.xpEarned == 0)
        #expect(lastWeek.plan.end == lastWeek.rest.end)
    }

    @Test("A gym workout finished today settles the first of today's plans, and no other day's")
    func workoutSettlesToday() async throws {
        let fixture = try await TodayFixture()
        let morning = try await fixture.plan(at: "2026-10-07T09:00:00Z")
        let evening = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        let tomorrow = try await fixture.plan("legs", at: "2026-10-08T17:00:00Z")
        let before = try await fixture.week(at: "2026-10-07T10:30:00Z")
        #expect(Set(before.sessions.map(\.planID)) == [morning, evening, tomorrow])
        try await fixture.finishWorkout("gym", endingAt: "2026-10-07T11:00:00Z")
        let after = try await fixture.week(at: "2026-10-07T12:00:00Z")
        #expect(after.sessions.map(\.planID) == [evening, tomorrow])
        #expect(after.actualDays.map(\.day) == ["2026-10-05", "2026-10-07"])
    }

    @Test("Each workout settles one plan, the day's first, and a second workout the next")
    func eachFinishSettlesOne() async throws {
        let fixture = try await TodayFixture()
        // Added in the other order, and two for the same time in the order they were added.
        let evening = try await fixture.plan("legs", at: "2026-10-07T17:00:00Z")
        fixture.clock.set(now.addingTimeInterval(1))
        let later = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        let morning = try await fixture.plan(at: "2026-10-07T09:00:00Z")
        try await fixture.finishWorkout("one", endingAt: "2026-10-07T11:00:00Z")
        #expect(try await Set(fixture.ahead(at: "2026-10-07T12:00:00Z")) == [evening, later], "\(morning) is done")
        try await fixture.finishWorkout("two", endingAt: "2026-10-07T18:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T18:30:00Z") == [later])
        try await fixture.finishWorkout("three", endingAt: "2026-10-07T19:00:00Z")
        try await fixture.finishWorkout("four", endingAt: "2026-10-07T20:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T20:30:00Z").isEmpty)
    }

    @Test("A workout settles the plan it was started from, though another comes first")
    func theOneItWasStartedFrom() async throws {
        let fixture = try await TodayFixture()
        let push = try await fixture.plan(at: "2026-10-07T09:00:00Z"), legs = try await fixture.plan("legs", at: "2026-10-07T17:00:00Z")
        // Its routine says one and its plan the other: the plan is what was meant.
        try await fixture.finishHere(plan: legs, routine: "push", endingAt: "2026-10-07T11:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T12:00:00Z") == [push])
        // A plan that has gone, or was settled already, leaves it as any other workout.
        try await fixture.finishHere(plan: legs, endingAt: "2026-10-07T13:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T14:00:00Z").isEmpty)
    }

    @Test("With no plan to go by, it settles one of the routine it was done from")
    func elseTheSameRoutine() async throws {
        let fixture = try await TodayFixture()
        let push = try await fixture.plan(at: "2026-10-07T09:00:00Z")
        _ = try await fixture.plan("legs", at: "2026-10-07T17:00:00Z")
        try await fixture.finishHere(routine: "legs", endingAt: "2026-10-07T11:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T12:00:00Z") == [push])
        // One the day has no plan of settles the first there is.
        try await fixture.finishHere(routine: "heavy", endingAt: "2026-10-07T13:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T14:00:00Z").isEmpty)
    }

    @Test("A routine changed since it was planned is still the same routine")
    func theSameRoutineUnderANewID() {
        func plan(_ id: String, _ routineID: String, hour: Double) -> XPForecastPlanRecord {
            let at = instant("2026-10-07T00:00:00Z").addingTimeInterval(hour * 3_600)
            return XPForecastPlanRecord(id: id, routineID: routineID, folderTitle: nil, snapshot: HevyRoutine(id: routineID, title: routineID),
                                        plannedAt: at, timeZone: london, overrides: [], createdAt: now, updatedAt: now)
        }
        let done = XPForecastPastSession(id: "workout:a", title: "Legs", occurredAt: instant("2026-10-07T11:00:00Z"),
                                         content: .workout(HevyRoutine(id: "workout:a")), routineID: "ir-legs")
        let plans = [plan("a", "push", hour: 9), plan("b", "legs", hour: 17)]
        #expect(XPForecastService.waiting(plans, after: [done], standing: ["legs": "ir-legs", "ir-legs": "ir-legs"]).map(\.id) == ["a"])
        #expect(XPForecastService.waiting(plans, after: [done]).map(\.id) == ["b"])
        #expect(XPForecastService.waiting(plans.reversed(), after: []).map(\.id) == ["b", "a"])
    }

    @Test("The page of a plan already done is worked out beside the one still waiting")
    func leavingOneOutChangesNoOther() async throws {
        let fixture = try await TodayFixture()
        let morning = try await fixture.plan(at: "2026-10-07T09:00:00Z")
        let evening = try await fixture.plan("heavy", at: "2026-10-07T17:00:00Z")
        try await fixture.finishWorkout("gym", endingAt: "2026-10-07T11:00:00Z")
        func page() async throws -> Double {
            fixture.clock.set(instant("2026-10-07T12:00:00Z"))
            let detail = try await fixture.forecasts.routineDetail(
                routineID: nil, planID: morning, plannedAt: instant("2026-10-07T21:00:00Z"), timeZone: london, energy: .normal, for: .owner)
            return try #require(detail.session?.xp)
        }
        let calendar = XPForecastCalendar(timeZone: try #require(TimeZone(identifier: london)))
        let others = try await fixture.forecasts.stillAhead(leavingOut: morning, at: instant("2026-10-07T12:00:00Z"), calendar: calendar, for: .owner)
        #expect(others.map(\.plan.id) == [evening])
        #expect(try await fixture.forecasts.stillAhead(leavingOut: evening, at: instant("2026-10-07T12:00:00Z"), calendar: calendar, for: .owner).isEmpty)
        // The heavy bench of the evening comes first, so the page's own bench is worth less after it.
        let beside = try await page()
        try await fixture.forecasts.deletePlan(id: evening, for: .owner)
        #expect(try await page() != beside)
    }

    @Test("A run from Health settles the planned run and no lift, however many wait")
    func aRunLeavesTheLift() async throws {
        let fixture = try await TodayFixture()
        func run(_ uuid: String, endingAt time: String) async throws -> ActivityRecord {
            try await recordHealthSwim(fixture.database, uuid: uuid, endingAt: instant(time), as: .running)
        }
        let saturday = try await run("81111111-2222-4333-8444-555555555555", endingAt: "2026-10-03T10:00:00Z")
        let lifts = [try await fixture.plan(at: "2026-10-07T09:00:00Z"), try await fixture.plan("legs", at: "2026-10-07T10:00:00Z")]
        _ = try await fixture.forecasts.createPlan(
            .init(pastSessionID: "activity:" + ActivityAwards.activityID(foundingRecordID: saturday.recordID),
                  plannedAt: instant("2026-10-07T17:00:00Z"), timeZone: london), for: .owner)
        #expect(try await fixture.ahead(at: "2026-10-07T08:30:00Z").count == 3)
        for (uuid, time) in [("82222222-2222-4333-8444-555555555555", "2026-10-07T11:00:00Z"), ("83333333-2222-4333-8444-555555555555", "2026-10-07T13:00:00Z")] {
            _ = try await run(uuid, endingAt: time)
        }
        #expect(try await Set(fixture.ahead(at: "2026-10-07T14:00:00Z")) == Set(lifts))
    }

    @Test("Local midnight decides which day's plans a workout settles", arguments: [
        // Wednesday 23:30 in London: Thursday's plan is still ahead.
        ("2026-10-07T22:30:00Z", true),
        // Thursday 00:30 in London, still Wednesday in UTC.
        ("2026-10-07T23:30:00Z", false)
    ])
    func midnightDecides(workoutEnd: String, thursdayIsAhead: Bool) async throws {
        let fixture = try await TodayFixture()
        let thursday = try await fixture.plan(at: "2026-10-08T17:00:00Z")
        try await fixture.finishWorkout("late", endingAt: workoutEnd)
        let week = try await fixture.week(at: "2026-10-07T23:40:00Z")
        #expect(week.sessions.map(\.planID) == (thursdayIsAhead ? [thursday] : []))
    }

    @Test("Last night's plan, finished after midnight, leaves today's plans ahead")
    func finishedAfterMidnight() async throws {
        let fixture = try await TodayFixture()
        let wednesday = try await fixture.plan("legs", at: "2026-10-07T21:00:00Z")
        let thursday = try await fixture.plan("legs", at: "2026-10-08T17:00:00Z")
        // Thursday 00:30 in London.
        try await fixture.finishHere(plan: wednesday, routine: "legs", endingAt: "2026-10-07T23:30:00Z")
        #expect(try await fixture.ahead(at: "2026-10-07T23:40:00Z") == [thursday])
        try await fixture.finishHere(plan: thursday, routine: "legs", endingAt: "2026-10-08T18:00:00Z")
        #expect(try await fixture.ahead(at: "2026-10-08T18:10:00Z").isEmpty)
    }

    @Test("So does last night's run, also where Health's own copy came first. An app that names no plan ticks off the day it ended on",
          arguments: ["named", "Health's copy first", "an older app"])
    func ranAfterMidnight(how: String) async throws {
        let fixture = try await TodayFixture()
        let run = PlannedExercisePayload(kind: .init(activity: .running, isIndoor: false), target: .metres(5_000))
        func plan(at time: String) async throws -> String {
            try await fixture.forecasts.createPlan(.init(exercise: run, plannedAt: instant(time), timeZone: london), for: .owner).id
        }
        let wednesday = try await plan(at: "2026-10-07T21:00:00Z"), thursday = try await plan(at: "2026-10-08T17:00:00Z")
        // Thursday 00:30 in London.
        let end = instant("2026-10-07T23:30:00Z"), uuid = "11111111-2222-4333-8444-555555555555"
        if how == "Health's copy first" { try await recordHealthSwim(fixture.database, uuid: uuid, endingAt: end, distanceMetres: 5_000, as: .running) }
        try await recordHealthSwim(fixture.database, uuid: uuid, endingAt: end, distanceMetres: 5_000, as: .running,
                                   planID: how == "an older app" ? nil : wednesday)
        #expect(try await fixture.ahead(at: "2026-10-07T23:40:00Z") == (how == "an older app" ? [] : [thursday]))
    }

    @Test("A plan added or moved to today after the workout stays ahead, until a workout of its own settles it")
    func savedAfterTheWorkout() async throws {
        let fixture = try await TodayFixture()
        let moved = try await fixture.plan("legs", at: "2026-10-09T17:00:00Z")
        try await fixture.finishWorkout("lunch", endingAt: "2026-10-07T11:00:00Z")
        fixture.clock.set(instant("2026-10-07T12:00:00Z"))
        let added = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        _ = try await fixture.forecasts.updatePlan(id: moved, .init(plannedAt: instant("2026-10-07T17:00:00Z"), timeZone: london,
                                                                    overrides: [], refreshSource: false), for: .owner)
        for time in ["2026-10-07T12:30:00Z", "2026-10-07T19:00:00Z"] {
            let week = try await fixture.week(at: time)
            #expect(Set(week.sessions.map(\.planID)) == [added, moved], "at \(time)")
        }
        try await fixture.finishWorkout("evening", endingAt: "2026-10-07T19:30:00Z")
        // Both were for 17:00. The one planned first is the one that is done.
        #expect(try await fixture.ahead(at: "2026-10-07T20:00:00Z") == [added])
    }

    @Test("A change to a session's sets that arrives after its workout leaves it done")
    func setsChangedAfterTheWorkout() async throws {
        let fixture = try await TodayFixture()
        let push = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        try await fixture.finishWorkout("evening", endingAt: "2026-10-07T18:00:00Z")
        fixture.clock.set(instant("2026-10-07T18:05:00Z"))
        let changed = try await fixture.forecasts.updatePlan(id: push, .init(
            plannedAt: instant("2026-10-07T17:00:00Z"), timeZone: london,
            overrides: [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 82.5, repetitions: 8, kind: "normal")],
            refreshSource: false), for: .owner)
        #expect(changed.overrides.count == 1)
        let week = try await fixture.week(at: "2026-10-07T18:06:00Z")
        #expect(week.sessions.isEmpty && week.actualDays.map(\.day).contains("2026-10-07"))
    }

    @Test("What only Health recorded makes the day done but leaves today's plan ahead")
    func healthLeavesThePlan() async throws {
        let fixture = try await TodayFixture()
        let plan = try await fixture.plan(at: "2026-10-07T17:00:00Z")
        try await recordHealthSwim(fixture.database, uuid: "81111111-2222-4333-8444-555555555555",
                                   endingAt: instant("2026-10-07T10:00:00Z"))
        for time in ["2026-10-07T12:00:00Z", "2026-10-07T19:00:00Z"] {
            let week = try await fixture.week(at: time)
            #expect(week.sessions.map(\.planID) == [plan], "at \(time)")
            #expect(week.actualDays.last?.day == "2026-10-07", "at \(time)")
        }
    }

    /// A swim planned from the Log can only ever be finished in Apple Health.
    @Test("An activity planned again is settled by the same activity, finished since it was planned")
    func healthSettlesItsOwnActivity() async throws {
        let fixture = try await TodayFixture()
        func finish(_ activity: ActivityType, _ uuid: String, at time: String) async throws -> String {
            let record = try await recordHealthSwim(fixture.database, uuid: uuid, endingAt: instant(time), as: activity)
            return "activity:" + ActivityAwards.activityID(foundingRecordID: record.recordID)
        }
        let saturday = try await finish(.swimming, "81111111-2222-4333-8444-555555555555", at: "2026-10-03T10:00:00Z")
        // A swim before breakfast, then one planned for the evening.
        _ = try await finish(.swimming, "82222222-2222-4333-8444-555555555555", at: "2026-10-07T06:00:00Z")
        let swim = try await fixture.forecasts.createPlan(
            .init(pastSessionID: saturday, plannedAt: instant("2026-10-07T17:00:00Z"), timeZone: london), for: .owner).id
        let push = try await fixture.plan(at: "2026-10-07T17:00:00Z")

        _ = try await finish(.running, "83333333-2222-4333-8444-555555555555", at: "2026-10-07T11:00:00Z")
        let afternoon = try await fixture.week(at: "2026-10-07T12:00:00Z")
        #expect(Set(afternoon.sessions.map(\.planID)) == [swim, push])

        _ = try await finish(.swimming, "84444444-2222-4333-8444-555555555555", at: "2026-10-07T18:00:00Z")
        let evening = try await fixture.week(at: "2026-10-07T19:00:00Z")
        #expect(evening.sessions.map(\.planID) == [push])
        #expect(evening.actualDays.last?.day == "2026-10-07")
    }

    /// The Watch records the swim and nobody logs it in Hevy.
    @Test("A routine of one activity is settled by that activity from Health, and a routine with a lift in it is not")
    func healthSettlesARoutineOfItsActivity() async throws {
        let swimming = HevyRoutineExercise(index: 0, title: swimTemplate.title, exerciseTemplateID: "B60A678F",
                                           sets: [.init(index: 0, type: .normal, distanceMeters: 1_500, durationSeconds: 1_800)])
        let bench = HevyRoutineExercise(index: 1, title: benchTemplate.title, exerciseTemplateID: "BENCH",
                                        sets: [.init(index: 0, type: .normal, weightKg: 80, reps: 8)])
        // Hevy's stretching scores as "mixed cardio", and so does a football match.
        let stretching = HevyRoutineExercise(index: 0, title: stretchTemplate.title, exerciseTemplateID: "527DA061",
                                             sets: [.init(index: 0, type: .normal, durationSeconds: 600)])
        let fixture = try await TodayFixture(routines: [
            HevyRoutine(id: "swim", title: "Swim", folderID: 1, updatedAt: "r1", exercises: [swimming]),
            HevyRoutine(id: "swimAndBench", title: "Swim and bench", folderID: 1, updatedAt: "r1", exercises: [swimming, bench]),
            HevyRoutine(id: "stretch", title: "Stretch", folderID: 1, updatedAt: "r1", exercises: [stretching])
        ])
        let swim = try await fixture.plan("swim", at: "2026-10-07T17:00:00Z")
        let mixed = try await fixture.plan("swimAndBench", at: "2026-10-07T17:00:00Z")
        let stretch = try await fixture.plan("stretch", at: "2026-10-07T17:00:00Z")
        let push = try await fixture.plan(at: "2026-10-07T17:00:00Z")

        try await recordHealthSwim(fixture.database, uuid: "81111111-2222-4333-8444-555555555555",
                                   endingAt: instant("2026-10-07T11:00:00Z"), as: .running)
        try await recordHealthSwim(fixture.database, uuid: "83333333-2222-4333-8444-555555555555",
                                   endingAt: instant("2026-10-07T11:50:00Z"), distanceMetres: nil, heartRateBaseXP: 400, as: .mixedCardio)
        let afternoon = try await fixture.week(at: "2026-10-07T12:00:00Z")
        #expect(Set(afternoon.sessions.map(\.planID)) == [swim, mixed, stretch, push])

        try await recordHealthSwim(fixture.database, uuid: "82222222-2222-4333-8444-555555555555",
                                   endingAt: instant("2026-10-07T18:00:00Z"))
        let evening = try await fixture.week(at: "2026-10-07T19:00:00Z")
        #expect(Set(evening.sessions.map(\.planID)) == [mixed, stretch, push])
    }

    @Test("A workout that earned nothing still makes its day done, with its title and no XP")
    func unpaidWorkoutIsDone() async throws {
        let fixture = try await TodayFixture()
        // Imported out of order; the last ends at 00:30 on Thursday in London.
        try await fixture.finishWorkout("c2", title: "Evening flow", template: "CUSTOM", endingAt: "2026-10-07T18:00:00Z")
        try await fixture.finishWorkout("c1", title: "Morning flow", template: "CUSTOM", endingAt: "2026-10-07T07:00:00Z")
        try await fixture.finishWorkout("c3", title: "Late flow", template: "CUSTOM", endingAt: "2026-10-07T23:30:00Z")
        let week = try await fixture.week(at: "2026-10-08T08:00:00Z")
        #expect(week.actualDays.map(\.day) == ["2026-10-05", "2026-10-07", "2026-10-08"])
        let wednesday = try #require(week.actualDays.first { $0.day == "2026-10-07" })
        #expect(wednesday.titles == ["Morning flow", "Evening flow"])
        #expect(wednesday.xp == 0 && wednesday.kineticsForged == 0)
        #expect(wednesday.skills.isEmpty && wednesday.levelUps.isEmpty && wednesday.topSkill == nil)
        #expect(week.actualDays.last?.titles == ["Late flow"])
    }

    @Test("A day that already has credits keeps exactly its row beside a workout that earned nothing")
    func creditedDayKeepsItsRow() async throws {
        let fixture = try await TodayFixture()
        let before = try await fixture.week(at: "2026-10-07T12:00:00Z").actualDays
        #expect(before.map(\.day) == ["2026-10-05"])
        try await fixture.finishWorkout("c1", title: "Monday flow", template: "CUSTOM", endingAt: "2026-10-05T12:00:00Z")
        let after = try await fixture.week(at: "2026-10-07T12:00:00Z").actualDays
        #expect(after == before)
    }

    @Test("The picker still counts today's undone session in the evening")
    func pickerKeepsToday() async throws {
        let fixture = try await TodayFixture()
        _ = try await fixture.plan("heavy", at: "2026-10-07T17:00:00Z")
        let afternoon = try await fixture.pickerFigures(at: "2026-10-07T16:00:00Z")
        let evening = try await fixture.pickerFigures(at: "2026-10-07T19:00:00Z")
        #expect(evening == afternoon)
    }

    @Test("The picker leaves out a session today's workout settled, as if it had been removed")
    func pickerDropsTheSettledPlan() async throws {
        let fixture = try await TodayFixture()
        let settled = try await fixture.plan("heavy", at: "2026-10-07T17:00:00Z")
        try await fixture.finishWorkout("gym", endingAt: "2026-10-07T11:00:00Z")
        let figures = try await fixture.pickerFigures(at: "2026-10-07T12:00:00Z")
        try await fixture.forecasts.deletePlan(id: settled, for: .owner)
        let removed = try await fixture.pickerFigures(at: "2026-10-07T12:00:00Z")
        #expect(figures == removed)
    }

    @Test("The picker's week is the one of the day being planned, without the sessions before it")
    func pickerCountsTheWeekItPlans() async throws {
        let fixture = try await TodayFixture()
        for (routine, time) in [("push", "2026-10-08T17:00:00Z"), ("legs", "2026-10-14T17:00:00Z")] { _ = try await fixture.plan(routine, at: time) }
        let from = "2026-10-11T23:00:00Z", to = "2026-10-18T23:00:00Z"
        let sessions = try await fixture.week(at: "2026-10-07T12:00:00Z", from: from, to: to).sessions
        let legs = try #require(sessions.first)
        #expect(sessions.count == 1 && legs.xp > 0)
        let library = try await fixture.forecasts.library(plannedAt: instant("2026-10-15T17:00:00Z"), weekStart: instant(from),
                                                          weekEnd: instant(to), timeZone: london, energy: .normal, for: .owner)
        #expect(abs(try #require(library.weekXP) - legs.xp) < 1e-6)
        #expect(library.weekKinetics == legs.kineticsForged)
    }

    @Test("The picker's week holds what it has earned so far, Kinetics too")
    func pickerCountsWhatTheWeekHasEarned() async throws {
        let fixture = try await TodayFixture()
        _ = try await fixture.plan("legs", at: "2026-10-08T17:00:00Z")
        let week = try await fixture.week(at: "2026-10-07T12:00:00Z")
        try #require(week.kineticsSoFar > 0 && week.plannedKinetics > 0)
        let library = try await fixture.forecasts.library(plannedAt: instant("2026-10-09T17:00:00Z"), weekStart: week.from,
                                                          weekEnd: week.to, timeZone: london, energy: .normal, for: .owner)
        #expect(library.weekKinetics == week.kineticsByEnd)
        let earned = week.actualDays.reduce(0) { $0 + $1.xp }
        #expect(abs(try #require(library.weekXP) - earned - (try #require(week.plannedXP))) < 1e-6)
    }

    @Test("The Kinetics the picker shows for a ticked routine are the ones the week has once it is saved")
    func pickerForgesWhatIsTicked() async throws {
        let fixture = try await TodayFixture()
        _ = try await fixture.plan("legs", at: "2026-10-08T17:00:00Z")
        let week = try await fixture.week(at: "2026-10-07T12:00:00Z")
        let library = try await fixture.forecasts.library(plannedAt: instant("2026-10-09T17:00:00Z"), weekStart: week.from,
                                                          weekEnd: week.to, timeZone: london, energy: .normal, for: .owner)
        let push = try #require(library.folders.flatMap(\.routines).first { $0.id == "push" }?.estimate)
        _ = try await fixture.plan("push", at: "2026-10-09T17:00:00Z")
        let saved = try await fixture.week(at: "2026-10-07T12:00:00Z").kineticsByEnd
        try #require(saved > week.kineticsByEnd)
        #expect(library.weekKinetics(adding: push.xp) == saved)
    }

    @Test("A week that has ended stays as it ended, whatever has been done since")
    func anEndedWeekKeepsItsEnd() async throws {
        let fixture = try await TodayFixture()
        // Monday's session is in the history already.
        let noon = "2026-10-07T12:00:00Z"
        let this = try await fixture.week(at: noon)
        #expect(this.now != this.periodStart)
        let last = try await fixture.week(at: noon, from: "2026-09-27T23:00:00Z", to: "2026-10-04T23:00:00Z")
        #expect(last.plan.end == this.periodStart)
        #expect(last.rest.end == this.periodStart)
        #expect(last.now == this.now)
        #expect(last.isOver && !this.isOver)
    }

    @Test("The milestone keeps its day when today's session is still undone in the evening")
    func milestoneKeepsItsDay() async throws {
        let fixture = try await TodayFixture()
        _ = try await fixture.plan("both", at: "2026-10-07T17:00:00Z")
        _ = try await fixture.plan("both", at: "2026-10-14T17:00:00Z")
        let afternoon = try await fixture.week(at: "2026-10-07T16:00:00Z").milestone
        let evening = try await fixture.week(at: "2026-10-07T19:00:00Z").milestone
        let before = try #require(afternoon?.reachedAt)
        let after = try #require(evening?.reachedAt)
        let zone = try #require(TimeZone(identifier: london))
        #expect(XPForecastService.dayString(after, zone: zone) == XPForecastService.dayString(before, zone: zone))
    }

    /// The milestone repeats one week of the plan, and a week has one Wednesday
    /// whatever time each Wednesday's session was planned for.
    @Test("The milestone does not come sooner because today's session was planned for late in the day")
    func milestoneCountsAWeekdayOnce() async throws {
        var days: [String] = []
        for planned in ["2026-10-07T17:00:00Z", "2026-10-07T18:31:00Z"] {
            let fixture = try await TodayFixture()
            _ = try await fixture.plan("both", at: planned)
            _ = try await fixture.plan("both", at: "2026-10-14T17:00:00Z")
            days.append(try await fixture.milestoneDay(at: "2026-10-07T19:00:00Z"))
        }
        #expect(days[0] == days[1])
    }

    @Test("Once today's session is done, the milestone is the same at any hour of the day")
    func milestoneKeepsItsDayOnceTodayIsDone() async throws {
        let fixture = try await TodayFixture()
        for time in ["2026-10-07T17:00:00Z", "2026-10-08T17:00:00Z", "2026-10-14T17:00:00Z"] { _ = try await fixture.plan("both", at: time) }
        try await fixture.finishWorkout("gym", endingAt: "2026-10-07T11:00:00Z")
        let noon = try await fixture.milestoneDay(at: "2026-10-07T12:00:00Z")
        #expect(try await fixture.milestoneDay(at: "2026-10-07T18:00:00Z") == noon)
    }

    /// 18:00 on both Wednesdays, with the clocks going forward in between: the
    /// second is an hour short of seven days after the first.
    @Test("The milestone keeps its day through a week the clocks change in")
    func milestoneKeepsItsDayWhenTheClocksChange() async throws {
        let fixture = try await TodayFixture(try await seededDatabase(weeksLater: 24))
        fixture.clock.set(instant("2027-03-24T12:00:00Z"))
        for time in ["2027-03-24T18:00:00Z", "2027-03-31T17:00:00Z"] { _ = try await fixture.plan("both", at: time) }
        let monday = "2027-03-22T00:00:00Z", next = "2027-03-28T23:00:00Z"
        let early = try await fixture.milestoneDay(at: "2027-03-24T16:30:00Z", from: monday, to: next)
        #expect(try await fixture.milestoneDay(at: "2027-03-24T17:30:00Z", from: monday, to: next) == early)
    }

    /// A session whose time has passed waits at the day's end, which can be more
    /// than seven days after the last one. Doing it now would not be.
    @Test("A weekly session is not forecast as a comeback because its time has passed")
    func aLateSessionIsNoComeback() async throws {
        let history = try IronroadDatabase.inMemory()
        try await SQLiteComebackStore(database: history).configure(enabled: true, at: days(-60))
        let lastWeek = instant("2026-09-30T18:00:00Z")
        try await score(history, workout("last", template: "BENCH", weight: 75, at: lastWeek), at: lastWeek)
        let fixture = try await TodayFixture(history)
        _ = try await fixture.plan("both", at: "2026-10-07T17:00:00Z")
        let ahead = try #require(try await fixture.week(at: "2026-10-07T16:00:00Z").sessions.first)
        let late = try #require(try await fixture.week(at: "2026-10-07T17:05:00Z").sessions.first)
        #expect(ahead.scoringContext?.comebackMultiplier == nil)
        #expect(late.scoringContext?.comebackMultiplier == nil)
        #expect(abs(late.xp - ahead.xp) < 1e-6)
        // By now seven days have passed, so doing it now is a comeback.
        let returning = try #require(try await fixture.week(at: "2026-10-07T18:01:00Z").sessions.first)
        #expect(returning.scoringContext?.comebackMultiplier == 2)
    }

    /// A bonus weekend is two days of UTC. In New York Sunday's session waits
    /// until after it has closed; in Auckland Saturday's was planned for before
    /// it had opened. Either, done now, earns the bonus.
    @Test("A session still waiting gets the bonus weekend that is open now", arguments: [
        ("America/New_York", "2026-10-11T14:00:00Z", "2026-10-11T16:00:00Z"),
        ("Pacific/Auckland", "2026-10-09T20:00:00Z", "2026-10-10T02:00:00Z")
    ])
    func aWaitingSessionGetsTheOpenWeekend(zone: String, planned: String, now: String) async throws {
        let weekend = BonusWeekend(startsAt: instant("2026-10-10T00:00:00Z"))
        let fixture = try await TodayFixture(bonusWeekends: OneBonusWeekend(weekend: weekend))
        _ = try await fixture.forecasts.createPlan(.init(routineID: "push", plannedAt: instant(planned), timeZone: zone), for: .owner)
        fixture.clock.set(instant(now))
        let week = try await fixture.forecasts.forecast(from: instant("2026-10-05T00:00:00Z"), to: instant("2026-10-13T00:00:00Z"),
                                                        timeZone: zone, energy: .normal, for: .owner)
        #expect(week.sessions.map { $0.scoringContext?.trainingMultiplier } == [1.5])
    }
}

/// The parts of a plan that an app and a server from before planned exercises
/// read, as they declare them.
private struct OlderPlanList: Decodable {
    struct Plan: Decodable {
        enum Kind: String, Decodable { case routine, pastSession }
        let id, routineID, routineTitle, timeZone, day: String
        let folderTitle, sourceRevision: String?
        let plannedAt, createdAt, updatedAt: Date
        let overrides: [XPForecastOverridePayload]
        let source: XPForecastPlanSource
        let kind: Kind?
        let sourceDate: Date?
    }

    let plans: [Plan]
}

private struct OlderPlanRecord: Decodable {
    struct PastSession: Decodable {
        let source: XPForecastPastSessionSource
        let occurredAt: Date
        let activity: Activity?
    }

    struct Activity: Decodable {
        let activity: ActivityType
        let activeSeconds, elapsedSeconds, distanceMetres, averageWatts, heartRateBaseXP: Double?
        let method: ActivityScoreMethod
    }

    let id, routineID, timeZone: String
    let folderTitle: String?
    let snapshot: HevyRoutine
    let plannedAt, createdAt, updatedAt: Date
    let overrides: [RoutinePlanOverride]
    let kind: OlderPlanList.Plan.Kind?
    let pastSession: PastSession?
}

@Suite("XP forecast: stretches, which one day pays less and less")
struct XPForecastStretchTests {
    /// Fifty minutes on Monday and thirty on Tuesday, for planning again.
    private let fixture: TodayFixture, long: String, short: String

    init() async throws {
        fixture = try await TodayFixture(routines: [
            HevyRoutine(id: "mat", title: "Mat", folderID: 1, updatedAt: "r1", exercises: [yogaTemplate, pilatesTemplate].enumerated().map {
                .init(index: Double($0), title: $1.title, exerciseTemplateID: $1.id, sets: [.init(index: 0, type: .normal, durationSeconds: 3_000)])
            })
        ])
        long = try await Self.stretch(fixture.database, 1, minutes: 50, endingAt: "2026-10-05T07:00:00Z")
        short = try await Self.stretch(fixture.database, 2, minutes: 30, endingAt: "2026-10-06T07:00:00Z")
    }

    /// One recorded by the phone, and the id it is paid under.
    private static func stretch(_ database: IronroadDatabase, _ number: Int, minutes: Double, endingAt time: String) async throws -> String {
        let record = try await recordHealthSwim(database, uuid: "a000000\(number)-2222-4333-8444-555555555555", endingAt: instant(time),
                                                activeSeconds: minutes * 60, distanceMetres: nil, as: .stretching)
        return ActivityAwards.activityID(foundingRecordID: record.recordID)
    }

    private func plan(_ activityID: String, at time: String) async throws -> String {
        try await fixture.forecasts.createPlan(.init(pastSessionID: "activity:" + activityID, plannedAt: instant(time), timeZone: london), for: .owner).id
    }

    /// The minutes a planned stretch is paid for in full.
    private func minutes(_ session: XPForecastSessionPayload) throws -> Double {
        let rate = try #require(ScoringVersion.current.activity).flexibilityXPPerMinute
        return (session.activities.flatMap(\.skills).reduce(0) { $0 + $1.xp } / rate * 1_000).rounded() / 1_000
    }

    @Test("Fifty, thirty and thirty minutes planned for one day are each forecast at what they are then paid")
    func threeInOneDay() async throws {
        // Added in another order than they are done in.
        let evening = try await plan(short, at: "2026-10-08T17:00:00Z")
        let morning = try await plan(long, at: "2026-10-08T07:00:00Z")
        let noon = try await plan(short, at: "2026-10-08T12:00:00Z")
        let week = try await fixture.week(at: "2026-10-07T12:00:00Z").sessions
        try #require(week.map(\.planID) == [morning, noon, evening])
        #expect(try week.map(minutes) == [50, 20, 5])
        let line = XPForecast.Assumption.flexibilityEarlierThatDay.copy
        #expect(week.map { $0.assumptions.contains(line) } == [false, true, true])

        for (index, session) in week.enumerated() {
            let done = try await Self.stretch(fixture.database, 3 + index, minutes: [50, 30, 30][index],
                                              endingAt: ["2026-10-08T07:00:00Z", "2026-10-08T12:00:00Z", "2026-10-08T17:00:00Z"][index])
            let paid = try await creditedXP(done, fixture.database)
            #expect(paid > 0 && abs(session.xp - paid) < 1e-6, "session \(index): \(session.xp) against \(paid)")
        }
    }

    @Test("A stretch saved in the morning leaves less for that evening's, on every screen, and tomorrow's pays in full")
    func savedInTheMorning() async throws {
        _ = try await Self.stretch(fixture.database, 3, minutes: 50, endingAt: "2026-10-07T07:30:00Z")
        let evening = try await plan(short, at: "2026-10-07T17:00:00Z"), tomorrow = try await plan(short, at: "2026-10-08T17:00:00Z")
        let week = try await fixture.week(at: "2026-10-07T12:00:00Z").sessions
        try #require(week.map(\.planID) == [evening, tomorrow])
        #expect(try week.map(minutes) == [20, 30])
        let page = try await fixture.forecasts.routineDetail(routineID: nil, planID: evening, plannedAt: nil, timeZone: london, energy: .normal, for: .owner)
        for shown in [page.session?.xp, page.exercises.first?.xp] { #expect(abs((shown ?? 0) - week[0].xp) < 1e-6) }

        // Another fifty minutes picked for the same time comes after both.
        let picker = try await fixture.forecasts.pastSessions(plannedAt: instant("2026-10-07T17:00:00Z"), weekStart: nil, weekEnd: nil,
                                                              timeZone: london, energy: .normal, for: .owner)
        let row = try #require(picker.sessions.first { $0.source == .activity })
        let preview = try await fixture.forecasts.routineDetail(routineID: nil, planID: nil, pastSessionID: row.id, plannedAt: instant("2026-10-07T17:00:00Z"),
                                                                timeZone: london, energy: .normal, for: .owner)
        let session = try #require(preview.session)
        #expect(try minutes(session) == 5)
        #expect(row.estimate?.xp == session.xp)

        let done = try await Self.stretch(fixture.database, 4, minutes: 30, endingAt: "2026-10-07T17:00:00Z")
        #expect(abs(try await creditedXP(done, fixture.database) - week[0].xp) < 1e-6)
    }

    @Test("Two in one workout do not count against each other in the plan, as they do not when the workout is paid")
    func twoInOneWorkout() async throws {
        let mat = try await fixture.plan("mat", at: "2026-10-08T17:00:00Z")
        let session = try #require(try await fixture.week(at: "2026-10-07T12:00:00Z").sessions.first { $0.planID == mat })
        let time = instant("2026-10-08T17:00:00Z"), stamp = ISO8601DateFormatter()
        try await score(fixture.database, HevyWorkout(
            id: "mat-done", title: "Mat", startTime: stamp.string(from: time.addingTimeInterval(-6_000)), endTime: stamp.string(from: time),
            exercises: [yogaTemplate, pilatesTemplate].map {
                HevyExercise(title: $0.title, exerciseTemplateID: $0.id, sets: [HevySet(type: .normal, durationSeconds: 3_000)])
            }), at: time)
        let paid = try await fixture.database.writer.read { db in
            try Double.fetchAll(db, sql: "SELECT founding_base_xp FROM activity WHERE occurred_at = ? ORDER BY activity_id", arguments: [time.timeIntervalSince1970])
        }
        let planned = session.activities.map { $0.skills.reduce(0) { $0 + $1.xp } }
        try #require(paid.count == 2 && planned.count == 2)
        for (one, other) in zip(paid, planned) { #expect(abs(one - other) < 1e-6) }
        #expect(try minutes(session) == 100)
    }
}

@Suite("XP forecast: an exercise by itself")
struct XPForecastExerciseTests {
    private static let treadmill = WorkoutRecordingKind(activity: .running, isIndoor: true)
    private static let outdoors = WorkoutRecordingKind(activity: .running, isIndoor: false)

    /// 5 km a day at one pace, the last of them `lastDay` days from now.
    private func run(_ database: IronroadDatabase, template: String, secondsPerKilometre: Double, count: Int = 10, lastDay: Double) async throws {
        let formatter = ISO8601DateFormatter()
        for index in 0..<count {
            let end = days(lastDay - Double(count - 1 - index)), seconds = secondsPerKilometre * 5
            let sets = [HevySet(type: .normal, distanceMeters: 5_000, durationSeconds: seconds)]
            let done = HevyWorkout(id: "\(template)-\(Int(end.timeIntervalSince1970))", title: "Run", startTime: formatter.string(from: end.addingTimeInterval(-seconds)),
                                   endTime: formatter.string(from: end),
                                   exercises: [HevyExercise(title: templateValues[template]?.title, exerciseTemplateID: template, sets: sets)])
            try await score(database, done, at: end)
        }
    }

    private func plan(_ kind: WorkoutRecordingKind, _ target: WorkoutTarget, at date: Date, in forecast: XPForecastService) async throws
        -> XPForecastPlanPayload {
        let exercise = PlannedExercisePayload(kind: kind, target: target)
        return try await forecast.createPlan(.init(exercise: exercise, plannedAt: date, timeZone: london), for: .owner)
    }

    private func week(_ forecast: XPForecastService) async throws -> XPForecastPayload {
        try await forecast.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: .normal, for: .owner)
    }

    /// What a plan is priced from, as it is stored.
    private func evidence(of planID: String, in forecast: XPForecastService) async throws -> XPForecastPastActivity {
        let plan = try #require(try await forecast.store.plans(for: .owner).first { $0.id == planID })
        return try #require(plan.pastSession?.activity)
    }

    private func baseXP(_ session: XPForecastSessionPayload) -> [Skill: Double] {
        Dictionary(uniqueKeysWithValues: (session.activities.first?.skills ?? []).map { (Skill(rawValue: $0.skill)!, $0.xp) })
    }

    @Test("A treadmill run of 15 minutes stands on its day by its name and target, with an estimate and no sets to change")
    func aTreadmillRunOnMonday() async throws {
        let forecast = service(try await seededDatabase(), source: LibrarySource(routines: []))
        let before = try await forecast.exerciseEstimate(kind: Self.treadmill, target: .seconds(900), plannedAt: instant("2026-10-12T17:00:00Z"),
                                                         timeZone: london, energy: .normal, for: .owner)
        let made = try await plan(Self.treadmill, .seconds(900), at: instant("2026-10-12T17:00:00Z"), in: forecast)
        #expect(made.routineTitle == "Treadmill run, 15 min" && made.day == "2026-10-12")
        #expect(made.exercise == PlannedExercisePayload(kind: Self.treadmill, target: .seconds(900)) && made.exercise?.name == "Treadmill run")
        // It repeats nothing, so there is no day to say it was done on.
        #expect(made.source == .current && made.sourceDate == nil)

        let monday = try await forecast.forecast(from: instant("2026-10-11T23:00:00Z"), to: instant("2026-10-18T23:00:00Z"),
                                                 timeZone: london, energy: .normal, for: .owner)
        let session = try #require(monday.sessions.first)
        #expect(session.planID == made.id && session.title == made.routineTitle)
        #expect(session.xp > 0 && abs(session.xp - before.xp) < 1e-6)
        #expect(session.exercises.isEmpty && session.scoringContext == nil)
        let page = try await forecast.routineDetail(routineID: nil, planID: made.id, plannedAt: nil, timeZone: london, energy: .normal, for: .owner)
        #expect(page.title == made.routineTitle && page.exercises.map(\.title) == ["Treadmill run"])
        await #expect(throws: XPForecastServiceError.invalidRequest("overrides")) {
            try await forecast.updatePlan(id: made.id, .init(
                plannedAt: made.plannedAt, timeZone: london,
                overrides: [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 80, repetitions: 8)], refreshSource: false), for: .owner)
        }
        // Moved to another day it is still the same exercise.
        let moved = try await forecast.updatePlan(id: made.id, .init(
            plannedAt: instant("2026-10-13T17:00:00Z"), timeZone: london, overrides: [], refreshSource: false), for: .owner)
        #expect(moved.exercise == made.exercise && moved.routineTitle == made.routineTitle)
        await #expect(throws: XPForecastServiceError.planNotFound) {
            try await forecast.routineDetail(routineID: nil, planID: made.id, plannedAt: nil, timeZone: london, energy: .normal, for: UserID("friend"))
        }

        let names: [(WorkoutRecordingKind, WorkoutTarget, String)] = [
            (Self.outdoors, .metres(5_000), "Outdoor run, 5 km"), (.init(activity: .cycling, isIndoor: false), .metres(12_500), "Outdoor cycle, 12.5 km"),
            (.init(activity: .swimming, isIndoor: true), .metres(1_200), "Pool swim, 1,200 m"),
            (.init(activity: .rowing, isIndoor: true), .metres(5_000), "Rowing machine, 5,000 m"),
            (.init(activity: .walking, isIndoor: false), .none, "Outdoor walk")
        ]
        for (kind, target, name) in names { #expect(PlannedExercisePayload(kind: kind, target: target).title == name) }
    }

    @Test("A time is priced at the player's usual pace for that kind, and a run outdoors says nothing of the treadmill")
    func atTheUsualPace() async throws {
        let database = try await seededDatabase()
        let forecast = service(database, source: LibrarySource(routines: []))
        // An older one, which the last ten leave out.
        try await run(database, template: "243710DE", secondsPerKilometre: 600, count: 1, lastDay: -60)
        try await run(database, template: "243710DE", secondsPerKilometre: 345, lastDay: -20)
        let first = try await plan(Self.treadmill, .seconds(900), at: days(1), in: forecast)
        let stored = try await evidence(of: first.id, in: forecast)
        #expect(stored.activeSeconds == 900 && stored.distanceMetres == 2_609)
        let session = try #require(try await week(forecast).sessions.first)
        let expected = try ActivityScoring.score(
            ActivityEvidence(activity: .running, source: .health, activeSeconds: 900, distanceMetres: 2_609), version: .current)
        #expect(expected.method == .performanceDistance && baseXP(session) == expected.skillShares)

        try await run(database, template: "AC1BB830", secondsPerKilometre: 300, lastDay: -5)
        let second = try await plan(Self.treadmill, .seconds(900), at: days(2), in: forecast)
        #expect(try await evidence(of: second.id, in: forecast) == stored)
        let outside = try await plan(Self.outdoors, .seconds(900), at: days(2), in: forecast)
        #expect(try await evidence(of: outside.id, in: forecast).distanceMetres == 3_000)
        // A distance takes as long as it usually does.
        let far = try await plan(Self.treadmill, .metres(5_000), at: days(3), in: forecast)
        #expect(try await evidence(of: far.id, in: forecast).activeSeconds == 1_725)
    }

    @Test("One never done is priced by its time, or by the scorer's own speed for a distance; with no target it is not estimated")
    func neverDone() async throws {
        let forecast = service(try await seededDatabase(), source: LibrarySource(routines: []))
        let bike = try await plan(.init(activity: .cycling, isIndoor: true), .seconds(1_200), at: days(1), in: forecast)
        let withBike = try await week(forecast), session = try #require(withBike.sessions.first)
        let expected = try ActivityScoring.score(ActivityEvidence(activity: .cycling, source: .health, activeSeconds: 1_200), version: .current)
        #expect(expected.method == .durationEstimate && session.xp > 0 && baseXP(session) == expected.skillShares)
        #expect(try await evidence(of: bike.id, in: forecast).distanceMetres == nil)

        let open = try await plan(Self.outdoors, .none, at: days(2), in: forecast)
        let withBoth = try await week(forecast)
        let unknown = try #require(withBoth.sessions.first { $0.planID == open.id })
        #expect(unknown.title == "Outdoor run" && unknown.xp == 0 && unknown.coverage.estimatedExerciseCount == 0)
        #expect(unknown.coverage.notEstimated.map(\.reason) == [RoutinePlanAdapter.noTarget])
        #expect(withBoth.plan.xpEarned == withBike.plan.xpEarned)

        // The scorer measures a ride outdoors by 25 km/h.
        let ride = try await plan(.init(activity: .cycling, isIndoor: false), .metres(25_000), at: days(3), in: forecast)
        let stored = try await evidence(of: ride.id, in: forecast)
        #expect(stored.activeSeconds == 3_600 && stored.distanceMetres == 25_000)
    }

    @Test("An app and a server from before it read every plan, and this one as a past session with its name and what prices it")
    func anOlderAppReadsIt() async throws {
        let database = try await seededDatabase()
        let forecast = service(database, source: LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)]))
        _ = try await forecast.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        let push = try await forecast.createPlan(.init(routineID: "push", plannedAt: days(1), timeZone: london), for: .owner)
        let ran = try await plan(Self.treadmill, .seconds(900), at: days(2), in: forecast)
        let open = try await plan(Self.outdoors, .none, at: days(3), in: forecast)

        let list = try APIJSONCoding.decode(OlderPlanList.self, from: APIJSONCoding.encode(try await forecast.plans(timeZone: nil, for: .owner)))
        #expect(list.plans.map(\.id) == [push.id, ran.id, open.id])
        #expect(list.plans.map(\.kind) == [.routine, .pastSession, .pastSession])
        #expect(list.plans.map(\.routineTitle) == ["Push A", "Treadmill run, 15 min", "Outdoor run"])

        let bodies = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT body_json FROM xp_forecast_plan ORDER BY planned_at")
        }
        let records = try bodies.map { try APIJSONCoding.decode(OlderPlanRecord.self, from: Data($0.utf8)) }
        #expect(records.map(\.snapshot.title) == ["Push A", "Treadmill run, 15 min", "Outdoor run"])
        #expect(records[1].kind == .pastSession && records[1].pastSession?.source == .activity)
        let activity = try #require(records[1].pastSession?.activity)
        #expect(activity.activity == .running && activity.activeSeconds == 900 && activity.method == .durationEstimate)
        #expect(records[2].pastSession?.activity?.method == .insufficientEvidence)
        #expect(bodies[1].contains(#""exercise":{"kind":{"activity":"running","isIndoor":true},"name":"Treadmill run","target":{"seconds":{"_0":900}}}"#))
    }

    @Test("A run on the day settles the planned run, wherever it was, and neither a walk nor a lift does")
    func doneOnTheDay() async throws {
        let fixture = try await TodayFixture()
        // The first of the day, which a lift that matches nothing used to settle.
        let run = try await plan(Self.treadmill, .seconds(900), at: instant("2026-10-12T17:00:00Z"), in: fixture.forecasts).id
        let push = try await fixture.plan(at: "2026-10-12T18:00:00Z")
        func ahead(at time: String) async throws -> [String] {
            try await fixture.week(at: time, from: "2026-10-11T23:00:00Z", to: "2026-10-18T23:00:00Z").sessions.map(\.planID)
        }
        try await recordHealthSwim(fixture.database, uuid: "81111111-2222-4333-8444-555555555555",
                                   endingAt: instant("2026-10-12T09:00:00Z"), as: .walking)
        #expect(try await ahead(at: "2026-10-12T10:00:00Z") == [run, push])
        try await fixture.finishWorkout("gym", endingAt: "2026-10-12T11:00:00Z")
        #expect(try await ahead(at: "2026-10-12T12:00:00Z") == [run])
        try await fixture.finishWorkout("more", endingAt: "2026-10-12T13:00:00Z")
        #expect(try await ahead(at: "2026-10-12T14:00:00Z") == [run])
        try await recordHealthSwim(fixture.database, uuid: "82222222-2222-4333-8444-555555555555",
                                   endingAt: instant("2026-10-12T15:00:00Z"), as: .running)
        #expect(try await ahead(at: "2026-10-12T16:00:00Z").isEmpty)
    }

    @Test("Of the workouts that name no plan, only one with the same exercise settles a planned run, walk, ride, swim or row")
    func aLiftLeavesTheRun() {
        func plan(_ id: String, hour: Double, templates: [String] = [], exercise: PlannedExercisePayload? = nil) -> XPForecastPlanRecord {
            let past = exercise.map {
                XPForecastPastSessionSnapshot(source: .activity, occurredAt: now, activity: .init(planning: $0, usualSpeed: nil), exercise: $0)
            }
            return XPForecastPlanRecord(id: id, routineID: id, folderTitle: nil, snapshot: gym(templates), plannedAt: now.addingTimeInterval(hour * 3_600),
                                        timeZone: london, overrides: [], createdAt: now, updatedAt: now,
                                        kind: exercise == nil ? .routine : .pastSession, pastSession: past)
        }
        func gym(_ templates: [String]) -> HevyRoutine {
            HevyRoutine(id: "gym", title: "Gym", exercises: templates.map { HevyRoutineExercise(exerciseTemplateID: $0, sets: []) })
        }
        func left(_ plans: [XPForecastPlanRecord], after templates: String..., from planID: String? = nil) -> [String] {
            let done = XPForecastPastSession(id: "workout:gym", title: "Gym", occurredAt: now.addingTimeInterval(36_000),
                                             content: .workout(gym(templates)), planID: planID)
            return XPForecastService.waiting(plans, after: [done]).map(\.id)
        }
        for kind in WorkoutRecordingKind.exercises.joined() {
            #expect(left([plan("alone", hour: 1, exercise: .init(kind: kind, target: .none))], after: "SQUAT") == ["alone"], "\(kind.name)")
        }
        let lift = plan("lift", hour: 1, templates: ["SQUAT"]), run = plan("run", hour: 2, exercise: .init(kind: Self.treadmill, target: .seconds(900)))
        // A routine of a run and nothing else is a planned run too.
        let road = plan("road", hour: 3, templates: ["AC1BB830"])
        #expect(left([run, road], after: "SQUAT", "B60A678F") == ["run", "road"])
        #expect(left([lift, run], after: "243710DE") == ["lift"], "A run is the planned run, though a lift comes first")
        #expect(left([run], after: "SQUAT", "243710DE").isEmpty)
        #expect(left([lift, road], after: "SQUAT", from: "road") == ["lift"], "The plan it was started from is the one it was")
    }

    @Test("One lift stands on its day with last time's sets, which can be changed; one never done has three sets of ten")
    func oneLift() async throws {
        let database = try await seededDatabase()
        let forecast = service(database, source: LibrarySource(routines: []), workouts: SQLiteLoggedWorkoutStore(database: database))
        func page(_ planID: String) async throws -> [XPForecastRoutineSetPayload] {
            let page = try await forecast.routineDetail(routineID: nil, planID: planID, plannedAt: nil, timeZone: london, energy: .normal, for: .owner)
            #expect(page.exercises.count == 1)
            return page.exercises.first?.sets ?? []
        }
        let bench = try await forecast.createPlan(.init(templateID: "BENCH", plannedAt: days(1), timeZone: london), for: .owner)
        #expect(bench.routineTitle == "Bench Press (Barbell)" && bench.source == .current)
        // An older app takes it for a past session, and it says nothing of a day it was done on.
        #expect(bench.kind == .pastSession && bench.sourceDate == nil && bench.exercise == nil)
        #expect(try await page(bench.id).map(\.weightKilograms) == [80, 80, 80, 80])
        #expect(try await page(bench.id).map(\.repetitions) == [8, 8, 8, 8])
        let session = try #require(try await week(forecast).sessions.first)
        #expect(session.planID == bench.id && session.xp > 0 && session.exercises.map(\.title) == ["Bench Press (Barbell)"])
        _ = try await forecast.updatePlan(id: bench.id, .init(
            plannedAt: bench.plannedAt, timeZone: london,
            overrides: [.init(exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 8)], refreshSource: false), for: .owner)
        let heavier = try #require(try await week(forecast).sessions.first)
        #expect(heavier.xp > session.xp)

        let body = try await database.writer.read { try String.fetchOne($0, sql: "SELECT body_json FROM xp_forecast_plan") }
        let older = try APIJSONCoding.decode(OlderPlanRecord.self, from: Data(try #require(body).utf8))
        #expect(older.kind == .pastSession && older.pastSession?.source == .workout && older.snapshot.exercises?.count == 1)

        let new = service(try IronroadDatabase.inMemory(), source: LibrarySource(routines: []))
        let squat = try await new.createPlan(.init(templateID: "SQUAT", plannedAt: days(1), timeZone: london), for: .owner)
        let sets = try await new.routineDetail(routineID: nil, planID: squat.id, plannedAt: nil, timeZone: london, energy: .normal, for: .owner)
            .exercises.first?.sets ?? []
        #expect(sets.map(\.repetitions) == [10, 10, 10] && sets.allSatisfy { $0.weightKilograms == nil })
        for id in ["", "NOBODY", String(repeating: "x", count: 129)] {
            await #expect(throws: XPForecastServiceError.invalidRequest("templateID")) {
                try await new.createPlan(.init(templateID: id, plannedAt: days(1), timeZone: london), for: .owner)
            }
        }
        #expect(try await new.plans(timeZone: nil, for: .owner).plans.map(\.id) == [squat.id])
    }

    @Test("A workout of one lift settles that lift's plan before a routine's, and a longer workout the day's first")
    func aLiftSettlesItsOwnPlan() {
        func gym(_ templates: [String]) -> HevyRoutine {
            HevyRoutine(id: "gym", title: "Gym", exercises: templates.map { HevyRoutineExercise(exerciseTemplateID: $0, sets: []) })
        }
        func plan(_ id: String, hour: Double, _ templates: [String], isLift: Bool = false) -> XPForecastPlanRecord {
            XPForecastPlanRecord(
                id: id, routineID: id, folderTitle: nil, snapshot: gym(templates), plannedAt: now.addingTimeInterval(hour * 3_600), timeZone: london,
                overrides: [], createdAt: now, updatedAt: now, kind: isLift ? .pastSession : .routine,
                pastSession: isLift ? .init(source: .workout, occurredAt: now, activity: nil, templateID: templates[0]) : nil)
        }
        let plans = [plan("push", hour: 1, ["BENCH", "SQUAT"]), plan("bench", hour: 2, ["BENCH"], isLift: true)]
        func left(after templates: String...) -> [String] {
            let done = XPForecastPastSession(id: "workout:gym", title: "Gym", occurredAt: now.addingTimeInterval(36_000), content: .workout(gym(templates)))
            return XPForecastService.waiting(plans, after: [done]).map(\.id)
        }
        #expect(left(after: "BENCH") == ["push"])
        #expect(left(after: "BENCH", "SQUAT") == ["bench"])
        #expect(left(after: "SQUAT") == ["bench"])
    }
}

@Suite("XP forecast routes")
struct XPForecastRouteTests {
    private func router(_ database: IronroadDatabase, enabled: Bool) -> Router<BasicRequestContext> {
        let source = LibrarySource(routines: [routine("push", title: "Push A", template: "BENCH", weight: 80)])
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "secret"),
            ledger: InMemoryIngestLedger(), processor: NoopProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        return WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: SQLiteSkillXPStore(database: database),
                                   readAPIKey: "read", appWriteAPIKey: "write",
                                   xpForecast: service(database, source: source), xpForecastEnabled: enabled, now: { now })
    }

    @Test("Switched off, every route is unavailable; unauthenticated calls are refused")
    func gates() async throws {
        let database = try await seededDatabase()
        try await Application(router: router(database, enabled: false)).test(.router) { client in
            try await client.execute(uri: "/forecast/plans", method: .get, headers: [.authorization: "read"]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        try await Application(router: router(database, enabled: true)).test(.router) { client in
            try await client.execute(uri: "/forecast/plans", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/forecast/routines/refresh", method: .post, headers: [.authorization: "read"]) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("A plan with two changed sets is saved")
    func twoChangedSets() async throws {
        let database = try await seededDatabase()
        try await Application(router: router(database, enabled: true)).test(.router) { client in
            let planID = try await makePlan(client)
            let body = #"{"plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London","refreshSource":false,"overrides":[{"exerciseIndex":0,"setIndex":0,"weightKilograms":82.5,"repetitions":8,"kind":"normal"},{"exerciseIndex":0,"setIndex":1,"weightKilograms":85,"repetitions":6,"kind":"normal"}]}"#
            try await client.execute(uri: "/forecast/plans/\(planID)", method: .put,
                                     headers: [.authorization: "write", .contentType: "application/json"],
                                     body: ByteBuffer(string: body)) { response in
                #expect(response.status == .ok)
                guard response.status == .ok else { return }
                let plan = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: Data(response.body.readableBytesView))
                #expect(plan.overrides.map(\.weightKilograms) == [82.5, 85])
            }
            try await client.execute(uri: "/forecast/plans", method: .get, headers: [.authorization: "read"]) { response in
                let list = try APIJSONCoding.decode(XPForecastPlanListPayload.self, from: Data(response.body.readableBytesView))
                #expect(list.plans.first?.overrides.map(\.weightKilograms) == [82.5, 85])
            }
        }
    }

    @Test("A plan change with a key twice in one place is still refused")
    func stillRefused() async throws {
        let database = try await seededDatabase()
        try await Application(router: router(database, enabled: true)).test(.router) { client in
            let planID = try await makePlan(client)
            let head = #""plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London","refreshSource":false"#
            let rest = #""exerciseIndex":0,"weightKilograms":82.5,"repetitions":8,"kind":"normal""#
            let bodies = [
                #"{\#(head),"overrides":[{"setIndex":0,"setIndex":1,\#(rest)}]}"#,
                #"{\#(head),"overrides":[],"overrides":[]}"#,
                // The same key spelled a second way.
                #"{\#(head),"overrides":[{"setIndex":0,"\u0073etIndex":1,\#(rest)}]}"#,
                #"{\#(head),"overrides":[],"extra":1}"#,
                #"{\#(head),"overrides":[[[[[[[[1]]]]]]]]}"#,
            ]
            for body in bodies {
                try await client.execute(uri: "/forecast/plans/\(planID)", method: .put,
                                         headers: [.authorization: "write", .contentType: "application/json"],
                                         body: ByteBuffer(string: body)) { response in
                    #expect(response.status == .badRequest, "body: \(body)")
                }
            }
            // The first body again in UTF-16, which Foundation would read and the
            // reader's scan, a byte at a time, cannot.
            for encoding in [String.Encoding.utf16LittleEndian, .utf16BigEndian] {
                let body = try #require(bodies[0].data(using: encoding))
                try await client.execute(uri: "/forecast/plans/\(planID)", method: .put,
                                         headers: [.authorization: "write", .contentType: "application/json"],
                                         body: ByteBuffer(bytes: body)) { response in
                    #expect(response.status == .badRequest, "encoding: \(encoding)")
                }
            }
        }
    }

    @Test("An exercise is planned and estimated over HTTP, and one that is no exercise, or set to nonsense, is refused")
    func nonsenseIsRefused() async throws {
        func body(_ activity: String, _ target: String, indoors: Bool = true, more: String = "") -> String {
            #"{\#(more)"exercise":{"kind":{"activity":"\#(activity)","isIndoor":\#(indoors)},"name":"Any","target":\#(target)},"#
                + #""plannedAt":"2026-10-12T17:00:00Z","timeZone":"Europe/London"}"#
        }
        let bodies = [
            body("running", #"{"seconds":{"_0":0}}"#), body("running", #"{"seconds":{"_0":43260}}"#),
            body("cycling", #"{"metres":{"_0":400000}}"#, indoors: false), body("swimming", #"{"metres":{"_0":-100}}"#),
            body("hiking", #"{"seconds":{"_0":900}}"#, indoors: false), body("juggling", #"{"seconds":{"_0":900}}"#),
            body("running", #"{"hops":{"_0":900}}"#), body("running", #"{"none":{}}"#, more: #""routineID":"push","#),
            #"{"plannedAt":"2026-10-12T17:00:00Z","timeZone":"Europe/London"}"#
        ]
        let queries = [
            "activity=running&indoor=true&seconds=0", "activity=running&indoor=true&seconds=43260", "activity=cycling&indoor=false&metres=400000",
            "activity=hiking&indoor=false&seconds=900", "activity=running&seconds=900", "activity=running&indoor=true&seconds=soon",
            "activity=running&indoor=true&seconds=900&metres=5000", "activity=running&indoor=true&seconds=900&plannedAt=monday"
        ]
        let sound = body("running", #"{"seconds":{"_0":900}}"#)
        @Sendable func lift(_ keys: String) -> String { #"{\#(keys),"plannedAt":"2026-10-12T17:00:00Z","timeZone":"Europe/London"}"# }
        try await Application(router: router(try await seededDatabase(), enabled: true)).test(.router) { client in
            func send(_ body: String) async throws -> (status: HTTPResponse.Status, body: Data) {
                try await client.execute(uri: "/forecast/plans", method: .post, headers: [.authorization: "write", .contentType: "application/json"],
                                         body: ByteBuffer(string: body)) { ($0.status, Data(buffer: $0.body)) }
            }
            func ask(_ query: String) async throws -> (status: HTTPResponse.Status, body: Data) {
                try await client.execute(uri: "/forecast/exercise?\(query)", method: .get, headers: [.authorization: "read"]) {
                    ($0.status, Data(buffer: $0.body))
                }
            }
            for body in bodies { #expect(try await send(body).status == .badRequest, "\(body)") }
            for keys in [#""templateID":"NOBODY""#, #""templateID":"BENCH","routineID":"push""#] {
                #expect(try await send(lift(keys)).status == .badRequest, "\(keys)")
            }
            #expect(try await send(lift(#""templateID":"BENCH""#)).status == .created)
            for query in queries { #expect(try await ask(query).status == .badRequest, "\(query)") }

            let estimated = try await ask("activity=running&indoor=true&seconds=900&plannedAt=2026-10-12T17:00:00Z&timeZone=Europe/London&energy=normal")
            #expect(estimated.status == .ok)
            #expect(try APIJSONCoding.decode(XPForecastRoutineEstimatePayload.self, from: estimated.body).xp > 0)
            let open = try await ask("activity=running&indoor=true")
            #expect(try APIJSONCoding.decode(XPForecastRoutineEstimatePayload.self, from: open.body).coverage.estimatedExerciseCount == 0)
            let made = try await send(sound)
            #expect(made.status == .created)
            #expect(try APIJSONCoding.decode(XPForecastPlanPayload.self, from: made.body).routineTitle == "Treadmill run, 15 min")
        }
    }

    /// Reads the routines in and plans Push A, as `roundTrip` does.
    private func makePlan(_ client: any TestClientProtocol) async throws -> String {
        try await client.execute(uri: "/forecast/routines/refresh?timeZone=Europe/London", method: .post,
                                 headers: [.authorization: "write"]) { response in
            #expect(response.status == .ok)
        }
        return try await client.execute(uri: "/forecast/plans", method: .post,
            headers: [.authorization: "write", .contentType: "application/json"],
            body: ByteBuffer(string: #"{"routineID":"push","plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London"}"#)) { response in
            #expect(response.status == .created)
            return try APIJSONCoding.decode(XPForecastPlanPayload.self, from: Data(response.body.readableBytesView)).id
        }
    }

    @Test("Refresh, plan, forecast and delete over HTTP")
    func roundTrip() async throws {
        let database = try await seededDatabase()
        try await Application(router: router(database, enabled: true)).test(.router) { client in
            try await client.execute(uri: "/forecast/routines/refresh?timeZone=Europe/London", method: .post,
                                     headers: [.authorization: "write"]) { response in
                #expect(response.status == .ok)
                let library = try APIJSONCoding.decode(XPForecastRoutineLibraryPayload.self, from: Data(response.body.readableBytesView))
                #expect(library.folders.first?.routines.first?.id == "push")
            }
            var planID = ""
            try await client.execute(uri: "/forecast/plans", method: .post,
                headers: [.authorization: "write", .contentType: "application/json"],
                body: ByteBuffer(string: #"{"routineID":"push","plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London"}"#)) { response in
                #expect(response.status == .created)
                planID = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: Data(response.body.readableBytesView)).id
            }
            try await client.execute(uri: "/forecast?from=2026-10-04T23:00:00Z&to=2026-10-11T23:00:00Z&timeZone=Europe/London&energy=normal",
                                     method: .get, headers: [.authorization: "read"]) { response in
                #expect(response.status == .ok)
                let forecast = try APIJSONCoding.decode(XPForecastPayload.self, from: Data(response.body.readableBytesView))
                #expect(forecast.sessions.map(\.planID) == [planID])
                #expect(forecast.sessions[0].day == "2026-10-08")
            }
            try await client.execute(uri: "/forecast?from=2026-10-04T23:00:00Z&to=2026-10-11T23:00:00Z&timeZone=Europe/London&energy=sleepy",
                                     method: .get, headers: [.authorization: "read"]) { response in
                #expect(response.status == .badRequest)
            }
            try await client.execute(uri: "/forecast/plans", method: .post,
                headers: [.authorization: "write", .contentType: "application/json"],
                body: ByteBuffer(string: #"{"routineID":"push","plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London","extra":1}"#)) { response in
                #expect(response.status == .badRequest)
            }
            try await client.execute(uri: "/forecast/past-sessions?timeZone=Europe/London&plannedAt=2026-10-08T17:00:00Z&energy=normal",
                                     method: .get, headers: [.authorization: "read"]) { response in
                #expect(response.status == .ok)
                let list = try APIJSONCoding.decode(XPForecastPastSessionListPayload.self, from: Data(response.body.readableBytesView))
                #expect(list.sessions.first?.id == "workout:bench-2")
                #expect((list.sessions.first?.estimate?.xp ?? 0) > 0)
            }
            try await client.execute(uri: "/forecast/past-sessions/workout:bench-2?timeZone=Europe/London&plannedAt=2026-10-08T17:00:00Z",
                                     method: .get, headers: [.authorization: "read"]) { response in
                #expect(response.status == .ok)
                let detail = try APIJSONCoding.decode(XPForecastRoutineDetailPayload.self, from: Data(response.body.readableBytesView))
                #expect(detail.title == "bench-2")
            }
            try await client.execute(uri: "/forecast/plans", method: .post,
                headers: [.authorization: "write", .contentType: "application/json"],
                body: ByteBuffer(string: #"{"pastSessionID":"workout:bench-2","plannedAt":"2026-10-09T17:00:00Z","timeZone":"Europe/London"}"#)) { response in
                #expect(response.status == .created)
                let plan = try APIJSONCoding.decode(XPForecastPlanPayload.self, from: Data(response.body.readableBytesView))
                #expect(plan.kind == .pastSession)
            }
            try await client.execute(uri: "/forecast/plans", method: .post,
                headers: [.authorization: "write", .contentType: "application/json"],
                body: ByteBuffer(string: #"{"routineID":"push","pastSessionID":"workout:bench-2","plannedAt":"2026-10-09T17:00:00Z","timeZone":"Europe/London"}"#)) { response in
                #expect(response.status == .badRequest)
            }
            try await client.execute(uri: "/forecast/plans/\(planID)", method: .delete, headers: [.authorization: "write"]) { response in
                #expect(response.status == .noContent)
            }
            try await client.execute(uri: "/forecast/plans/\(planID)", method: .delete, headers: [.authorization: "write"]) { response in
                #expect(response.status == .notFound)
            }
        }
    }
}

private struct NoopProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}
