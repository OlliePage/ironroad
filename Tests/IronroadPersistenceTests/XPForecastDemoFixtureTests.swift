import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

// The phone's XP Forecast demo (`--ironroad-xp-forecast-demo`) serves these
// payloads instead of a server, so the screens can be reviewed and captured
// against the design canvas. Every figure is computed: a synthetic player's
// eight weeks of training are scored into a real database through the
// production processor, and the payloads come from `XPForecastService`.
//
// Regenerate after a scoring change with
//   IRONROAD_REGENERATE_XP_FORECAST_FIXTURES=1 swift test --filter XPForecastDemoFixtureTests
// Otherwise the test checks the committed files still match, within
// floating-point tolerance, so they never drift from the engine.

private let fixtureRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Apps/iOS/XPForecast/DemoFixtures")

private let london = "Europe/London"
private let isoFormatter: @Sendable (String) -> Date = { ISO8601DateFormatter().date(from: $0)! }

private struct Template {
    let id: String
    let title: String
    let type: String
    let primary: HevyMuscleGroup
    let secondary: [HevyMuscleGroup]
    var custom = false

    var hevy: HevyExerciseTemplate {
        .init(id: id, title: title, type: type, primaryMuscleGroup: primary, secondaryMuscleGroups: secondary, isCustom: custom)
    }
}

private let templates: [Template] = [
    .init(id: "79D0BB3A", title: "Bench Press (Barbell)", type: "weight_reps", primary: .chest, secondary: [.triceps, .shoulders]),
    .init(id: "07B38369", title: "Incline Bench Press (Dumbbell)", type: "weight_reps", primary: .chest, secondary: [.triceps, .shoulders]),
    .init(id: "7B8D84E8", title: "Overhead Press (Barbell)", type: "weight_reps", primary: .shoulders, secondary: [.triceps]),
    .init(id: "422B08F1", title: "Lateral Raise (Dumbbell)", type: "weight_reps", primary: .shoulders, secondary: []),
    .init(id: "94B7239B", title: "Triceps Pushdown", type: "weight_reps", primary: .triceps, secondary: []),
    .init(id: "55E6546F", title: "Bent Over Row (Barbell)", type: "weight_reps", primary: .upperBack, secondary: [.biceps]),
    .init(id: "6A6C31A5", title: "Lat Pulldown (Cable)", type: "weight_reps", primary: .lats, secondary: [.biceps]),
    .init(id: "F1D60854", title: "Seated Cable Row", type: "weight_reps", primary: .upperBack, secondary: [.biceps]),
    .init(id: "A5AC6449", title: "Bicep Curl (Barbell)", type: "weight_reps", primary: .biceps, secondary: [.forearms]),
    .init(id: "7E3BC8B6", title: "Hammer Curl (Dumbbell)", type: "weight_reps", primary: .biceps, secondary: [.forearms]),
    .init(id: "D04AC940", title: "Squat (Barbell)", type: "weight_reps", primary: .quadriceps, secondary: [.glutes, .hamstrings]),
    .init(id: "2B4B7310", title: "Romanian Deadlift (Barbell)", type: "weight_reps", primary: .hamstrings, secondary: [.glutes, .lowerBack]),
    .init(id: "C7973E0E", title: "Leg Press (Machine)", type: "weight_reps", primary: .quadriceps, secondary: [.glutes]),
    .init(id: "B8127AD1", title: "Lying Leg Curl (Machine)", type: "weight_reps", primary: .hamstrings, secondary: []),
    .init(id: "06745E58", title: "Standing Calf Raise", type: "weight_reps", primary: .calves, secondary: []),
    .init(id: "NORDIC01", title: "Nordic Curl", type: "reps_only", primary: .hamstrings, secondary: [], custom: true),
    .init(id: "AC1BB830", title: "Running", type: "distance_duration", primary: .cardio, secondary: []),
    .init(id: "MOBILE01", title: "Mobility Flow", type: "duration", primary: .other, secondary: [], custom: true)
]
private let templateMap = Dictionary(uniqueKeysWithValues: templates.map { ($0.id, $0.hevy) })

private struct DemoTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        templateMap.filter { ids.contains($0.key) }
    }
}

/// One exercise of a routine: template, working sets of weight × reps (or
/// a rep range), and rest.
private struct Line {
    let template: String
    let sets: Int
    let weight: Double?
    let reps: Double?
    var range: (Double, Double)?
    var warmup: (Double, Double)?
    var rest: Double = 90
    var distance: Double?
    var duration: Double?
    var superset: Double?
    var notes: String?
}

private let push: [Line] = [
    .init(template: "79D0BB3A", sets: 4, weight: 80, reps: 8, warmup: (40, 10), rest: 150, notes: "Pause on the chest."),
    .init(template: "07B38369", sets: 3, weight: 28, reps: 10),
    .init(template: "7B8D84E8", sets: 3, weight: 45, reps: 8),
    .init(template: "422B08F1", sets: 3, weight: 10, reps: 15, rest: 60, superset: 1),
    .init(template: "94B7239B", sets: 2, weight: 25, reps: 10, rest: 60, superset: 1)
]
private let pull: [Line] = [
    .init(template: "55E6546F", sets: 4, weight: 80, reps: 8, rest: 150),
    .init(template: "6A6C31A5", sets: 3, weight: 60, reps: 12),
    .init(template: "F1D60854", sets: 3, weight: 65, reps: 10),
    .init(template: "A5AC6449", sets: 3, weight: 35, reps: 10),
    .init(template: "7E3BC8B6", sets: 2, weight: 16, reps: 12, rest: 60)
]
private let legs: [Line] = [
    .init(template: "D04AC940", sets: 4, weight: 100, reps: 6, warmup: (60, 8), rest: 150, notes: "Pause at the bottom."),
    .init(template: "2B4B7310", sets: 3, weight: 90, reps: nil, range: (8, 10), superset: 2),
    .init(template: "B8127AD1", sets: 3, weight: 45, reps: 12, superset: 2),
    .init(template: "C7973E0E", sets: 3, weight: 160, reps: 12),
    .init(template: "NORDIC01", sets: 3, weight: nil, reps: 6),
    .init(template: "06745E58", sets: 3, weight: 80, reps: 15, rest: 60)
]
/// A routine copied from Hevy with the lifts left unweighted, as the tester's was.
private let upperBare: [Line] = [
    .init(template: "79D0BB3A", sets: 4, weight: nil, reps: 8),
    .init(template: "7B8D84E8", sets: 3, weight: nil, reps: 8),
    .init(template: "F1D60854", sets: 3, weight: nil, reps: 10),
    .init(template: "422B08F1", sets: 3, weight: 10, reps: 15)
]
private let easyRun: [Line] = [.init(template: "AC1BB830", sets: 1, weight: nil, reps: nil, rest: 0, distance: 5_000, duration: 1_620)]
private let intervals: [Line] = [.init(template: "AC1BB830", sets: 8, weight: nil, reps: nil, rest: 90, distance: 250, duration: 60)]
private let mobility: [Line] = [.init(template: "MOBILE01", sets: 4, weight: nil, reps: nil, rest: 0, duration: 60)]

private func routine(_ id: String, _ title: String, folder: Int?, _ lines: [Line]) -> HevyRoutine {
    HevyRoutine(id: id, title: title, folderID: folder, updatedAt: "2026-09-28T18:00:00Z", createdAt: "2026-08-01T18:00:00Z",
                exercises: lines.enumerated().map { index, line in
        var sets: [HevyRoutineSet] = []
        if let warmup = line.warmup { sets.append(.init(index: 0, type: .warmup, weightKg: warmup.0, reps: warmup.1)) }
        for _ in 0..<line.sets {
            sets.append(.init(index: Double(sets.count), type: .normal, weightKg: line.weight, reps: line.reps,
                              repRange: line.range.map { .init(start: $0.0, end: $0.1) },
                              distanceMeters: line.distance, durationSeconds: line.duration))
        }
        return HevyRoutineExercise(index: Double(index), title: templateMap[line.template]?.title, notes: line.notes,
                                   exerciseTemplateID: line.template, supersetID: line.superset, restSeconds: line.rest,
                                   sets: sets)
    })
}

private let library: [HevyRoutine] = [
    routine("r-push-a", "Push A", folder: 1, push),
    routine("r-pull-a", "Pull A", folder: 1, pull),
    routine("r-legs-a", "Legs A", folder: 1, legs),
    routine("r-easy-5k", "5 km easy", folder: 2, easyRun),
    routine("r-hills", "Hill intervals", folder: 2, intervals),
    routine("r-full-a", "Full Body A", folder: nil, Array(push.prefix(2)) + Array(legs.prefix(2))),
    routine("r-mobility", "Mobility flow", folder: nil, mobility),
    routine("r-upper-bare", "Day 1: Upper", folder: nil, upperBare)
]
private let folders: [HevyRoutineFolder] = [.init(id: 1, index: 0, title: "Push Pull Legs"), .init(id: 2, index: 1, title: "Running")]

/// The routine performed as a real workout, `strength` scaling the loads
/// for the player's progress through the eight weeks.
private func workout(_ id: String, _ routine: HevyRoutine, endingAt end: Date, strength: Double) -> HevyWorkout {
    let iso = ISO8601DateFormatter()
    return HevyWorkout(id: id, title: routine.title, routineID: routine.id,
                       startTime: iso.string(from: end.addingTimeInterval(-3_600)), endTime: iso.string(from: end),
                       exercises: (routine.exercises ?? []).compactMap { exercise in
        guard templateMap[exercise.exerciseTemplateID ?? ""]?.isCustom == false else { return nil }
        return HevyExercise(index: exercise.index, title: exercise.title, exerciseTemplateID: exercise.exerciseTemplateID,
                            sets: (exercise.sets ?? []).map { set in
            HevySet(index: set.index, type: set.type, weightKg: set.weightKg.map { ($0 * strength / 2.5).rounded() * 2.5 },
                    reps: set.plannedRepetitions, distanceMeters: set.distanceMeters, durationSeconds: set.durationSeconds)
        })
    })
}

private func score(_ database: IronroadDatabase, _ workout: HevyWorkout, at date: Date) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: DemoTemplates(),
        scoreStore: SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
            now: { date }, user: .owner, pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
    ).process(workoutID: workout.id!)
}

private struct Scenario {
    let name: String
    let asOf: Date
    /// Sessions of the demo week already done for real, by routine id.
    let done: [(String, Date)]
    /// A pool swim the watch recorded on Saturday 3 October, for planning a
    /// past session again.
    var swims = false
    /// The swim planned again for the picker's day, as Add does.
    var repeatsSwim = false
}

/// Monday 5 October 2026 to Sunday 11 October, the canvas's week.
private let scenarios: [Scenario] = [
    // First use: nothing planned yet (boards 1 and 2).
    .init(name: "new", asOf: isoFormatter("2026-10-07T08:00:00Z"), done: []),
    .init(name: "start", asOf: isoFormatter("2026-10-05T06:00:00Z"), done: []),
    .init(name: "mid", asOf: isoFormatter("2026-10-07T08:00:00Z"),
          done: [("r-push-a", isoFormatter("2026-10-05T18:00:00Z")), ("r-pull-a", isoFormatter("2026-10-06T18:00:00Z"))]),
    .init(name: "missed", asOf: isoFormatter("2026-10-09T08:00:00Z"),
          done: [("r-push-a", isoFormatter("2026-10-05T18:00:00Z")), ("r-pull-a", isoFormatter("2026-10-06T18:00:00Z"))]),
    // Planning a past session again: first use with a recorded swim, then
    // the same after Add (the demo switches to it once a plan is saved).
    .init(name: "repeat", asOf: isoFormatter("2026-10-07T08:00:00Z"), done: [], swims: true),
    .init(name: "repeat-planned", asOf: isoFormatter("2026-10-07T08:00:00Z"), done: [], swims: true, repeatsSwim: true)
]

/// The watch's pool swim: 1,500 m in 35 minutes, ending 09:30 London.
private func recordSwim(_ database: IronroadDatabase) async throws {
    let uuid = "5f1d2c3b-4a59-4e6f-8a7b-9c0d1e2f3a4b"
    let end = isoFormatter("2026-10-03T08:30:00Z")
    let submission = HealthActivitySubmission(
        submissionID: "health-" + uuid, workoutUUID: uuid, sourceRevision: 1, activity: .swimming,
        startedAt: end.addingTimeInterval(-2_400), endedAt: end, activeSeconds: 2_100, distanceMetres: 1_500,
        averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: ScoringVersion.current.id)
    let record = try HealthActivities.validate(submission, now: end.addingTimeInterval(60))
    _ = try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                            dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
        .record(submission, record: record, receivedAt: end.addingTimeInterval(60), for: .owner)
}

/// A past session's id as a fixture file name (no colons in the bundle).
func pastSessionFileName(_ id: String) -> String {
    "past-session-" + id.replacingOccurrences(of: ":", with: "_")
}

/// The plan: Push A Monday, Pull A Tuesday, Legs A Thursday and an easy 5 km
/// Saturday, this week and the next three.
private let planned: [(String, String)] = (0..<4).flatMap { week -> [(String, String)] in
    let monday = isoFormatter("2026-10-05T17:00:00Z").addingTimeInterval(Double(week) * 7 * 86_400)
    let iso = ISO8601DateFormatter()
    return [("r-push-a", iso.string(from: monday)),
            ("r-pull-a", iso.string(from: monday.addingTimeInterval(86_400))),
            ("r-legs-a", iso.string(from: monday.addingTimeInterval(3 * 86_400))),
            ("r-easy-5k", iso.string(from: monday.addingTimeInterval(5 * 86_400 - 8 * 3_600)))]
        // Two on one day, one of them not estimated (board 2c).
        + (week == 0 ? [("r-mobility", iso.string(from: monday.addingTimeInterval(5 * 86_400 - 7 * 3_600)))] : [])
}

private actor Counter {
    var next = 0
    func id() -> String { next += 1; return String(format: "plan-%02d", next) }
}

private func generate(_ scenario: Scenario) async throws -> [String: Data] {
    let database = try IronroadDatabase.inMemory()
    // Pin the migration cutover so historical demo workouts score the same at every test time.
    try await database.writer.write { db in
        try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = ?",
                       arguments: [isoFormatter("2026-10-05T00:00:00Z").timeIntervalSince1970])
    }
    // Eight weeks of the same split before the demo week, getting stronger.
    let start = isoFormatter("2026-08-10T17:00:00Z")
    for week in 0..<8 {
        let strength = 0.82 + Double(week) * 0.022
        let monday = start.addingTimeInterval(Double(week) * 7 * 86_400)
        for (offset, id) in [(0, "r-push-a"), (1, "r-pull-a"), (3, "r-legs-a"), (5, "r-easy-5k")] {
            let date = monday.addingTimeInterval(Double(offset) * 86_400)
            let routine = library.first { $0.id == id }!
            try await score(database, workout("h\(week)-\(id)", routine, endingAt: date, strength: strength), at: date)
        }
    }
    for (id, date) in scenario.done {
        let routine = library.first { $0.id == id }!
        try await score(database, workout("done-\(id)", routine, endingAt: date, strength: 1.0), at: date)
    }
    if scenario.swims { try await recordSwim(database) }

    let counter = Counter()
    let asOf = scenario.asOf
    let planner = XPForecastService(
        store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: DemoTemplates(),
        fetchLibrary: { HevyRoutineLibrary(routines: library, folders: folders, fetchedAt: $0) },
        connection: "demo", configuredBodyMassKilograms: 80, now: { asOf }, makeID: { "plan-swim" })
    let calendar = XPForecastCalendar(timeZone: TimeZone(identifier: london)!)
    var files: [String: Data] = [:]
    func put<T: Encodable>(_ name: String, _ value: T) throws { files[name] = try APIJSONCoding.encode(value) }

    // The library first (plans need it), read at the scenario's instant.
    _ = try await planner.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: .normal, for: .owner)
    let store = SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 })
    let snapshot = try #require(try await store.cachedLibrary(for: .owner)).library
    // Mid-week also plans the unweighted routine on Friday, last so the other plans keep their ids.
    let unweighted = scenario.name == "mid" ? [("r-upper-bare", "2026-10-09T17:00:00Z")] : []
    for (routineID, at) in scenario.name == "new" || scenario.swims ? [] : planned + unweighted {
        let stamp = isoFormatter("2026-10-04T12:00:00Z")
        try await store.insertPlan(XPForecastPlanRecord(
            id: await counter.id(), routineID: routineID,
            folderTitle: snapshot.folders.first { $0.routines.contains { $0.id == routineID } }.flatMap { $0.id == nil ? nil : $0.title },
            snapshot: snapshot.routine(id: routineID)!, plannedAt: isoFormatter(at), timeZone: london, overrides: [],
            createdAt: stamp, updatedAt: stamp), for: .owner)
    }

    let week = calendar.week(containing: asOf)
    let pickerDay = calendar.day(containing: asOf).start.addingTimeInterval(18 * 3_600)
    let pickerInstant = max(pickerDay, asOf.addingTimeInterval(60))
    if scenario.repeatsSwim {
        let listed = try await planner.pastSessions(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london,
                                                    energy: .normal, for: .owner)
        let swim = try #require(listed.sessions.first { $0.title == "Swimming" })
        // The phone plans a day at 18:00 London.
        _ = try await planner.createPlan(.init(pastSessionID: swim.id, plannedAt: isoFormatter("2026-10-07T17:00:00Z"),
                                               timeZone: london), for: .owner)
    }
    for offset in -1...2 {
        let days = calendar.week(containing: asOf, offset: offset)
        let from = days[0].start
        let payload = try await planner.forecast(from: from, to: calendar.end(of: days[6]), timeZone: london, energy: .normal, for: .owner)
        try put("forecast-\(ISO8601DateFormatter().string(from: from)).json", payload)
    }
    for offset in 0...2 {
        let days = calendar.month(containing: asOf, offset: offset)
        let from = days[0].start
        let payload = try await planner.forecast(from: from, to: calendar.end(of: days.last!), timeZone: london, energy: .normal, for: .owner)
        try put("forecast-\(ISO8601DateFormatter().string(from: from)).json", payload)
    }
    let pastSessions = try await planner.pastSessions(
        plannedAt: pickerInstant, weekStart: week[0].start, weekEnd: calendar.end(of: week[6]),
        timeZone: london, energy: .normal, for: .owner)
    try put("past-sessions.json", pastSessions)
    for past in pastSessions.sessions where past.source == .workout {
        try put(pastSessionFileName(past.id) + ".json", try await planner.routineDetail(
            routineID: nil, planID: nil, pastSessionID: past.id, plannedAt: pickerInstant, timeZone: london,
            energy: .normal, for: .owner))
    }
    try put("routines.json", try await planner.library(
        plannedAt: pickerInstant, weekStart: week[0].start, weekEnd: calendar.end(of: week[6]),
        timeZone: london, energy: .normal, for: .owner))
    let plans = try await planner.plans(timeZone: nil, for: .owner)
    try put("plans.json", plans)
    for routine in library {
        try put("routine-\(routine.id!).json", try await planner.routineDetail(
            routineID: routine.id, planID: nil, plannedAt: max(pickerDay, asOf.addingTimeInterval(60)), timeZone: london,
            energy: .normal, for: .owner))
    }
    for plan in plans.plans where plan.plannedAt >= asOf && plan.plannedAt < calendar.end(of: week[6]) {
        try put("plan-routine-\(plan.id).json", try await planner.routineDetail(
            routineID: nil, planID: plan.id, plannedAt: nil, timeZone: london, energy: .normal, for: .owner))
    }
    return files
}

/// Numbers within a relative tolerance, everything else exactly: libm can
/// differ in the last bit between platforms.
private func matches(_ a: Any, _ b: Any) -> Bool {
    switch (a, b) {
    case let (x as [String: Any], y as [String: Any]):
        return Set(x.keys) == Set(y.keys) && x.keys.allSatisfy { matches(x[$0]!, y[$0]!) }
    case let (x as [Any], y as [Any]):
        return x.count == y.count && zip(x, y).allSatisfy(matches)
    case let (x as NSNumber, y as NSNumber):
        let p = x.doubleValue, q = y.doubleValue
        return p == q || abs(p - q) <= 1e-9 * max(abs(p), abs(q))
    case let (x as String, y as String):
        return x == y
    case (is NSNull, is NSNull):
        return true
    default:
        return false
    }
}

@Suite("XP forecast demo fixtures")
struct XPForecastDemoFixtureTests {
    @Test("The committed demo payloads match what the engine computes",
          arguments: ["new", "start", "mid", "missed", "repeat", "repeat-planned"])
    func fixtures(name: String) async throws {
        let scenario = scenarios.first { $0.name == name }!
        let generated = try await generate(scenario)
        let folder = fixtureRoot.appendingPathComponent(name)
        if ProcessInfo.processInfo.environment["IRONROAD_REGENERATE_XP_FORECAST_FIXTURES"] == "1" {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (file, data) in generated { try data.write(to: folder.appendingPathComponent(file)) }
            return
        }
        let committed = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
        #expect(Set(committed) == Set(generated.keys))
        for (file, data) in generated {
            let stored = try Data(contentsOf: folder.appendingPathComponent(file))
            let lhs = try JSONSerialization.jsonObject(with: data)
            let rhs = try JSONSerialization.jsonObject(with: stored)
            #expect(matches(lhs, rhs), "\(name)/\(file) is stale: regenerate the demo fixtures")
        }
        // The demo week has a plan, a Power level-up and estimates.
        let week = try APIJSONCoding.decode(XPForecastPayload.self,
            from: generated[generated.keys.first { $0.hasPrefix("forecast-2026-10-04T23") }!]!)
        #expect(!week.sessions.isEmpty || name == "new" || name == "repeat")
        // Every scenario offers its past sessions; the swim scenarios offer the swim with an estimate.
        let past = try APIJSONCoding.decode(XPForecastPastSessionListPayload.self, from: generated["past-sessions.json"]!)
        #expect(!past.sessions.isEmpty)
        if scenario.swims {
            let swim = try #require(past.sessions.first { $0.title == "Swimming" })
            #expect((swim.estimate?.xp ?? 0) > 0)
        }
        if scenario.repeatsSwim {
            let planned = try #require(week.sessions.first { $0.planID == "plan-swim" })
            #expect(planned.day == "2026-10-07" && planned.xp > 0)
        }
        #expect(week.plan.xpEarned >= 0)
    }
}
