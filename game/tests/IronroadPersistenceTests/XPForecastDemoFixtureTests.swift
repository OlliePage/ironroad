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

private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let fixtureRoot = repositoryRoot.appendingPathComponent("app/sources/iOS/XPForecast/DemoFixtures")

private let london = "Europe/London"
private let isoFormatter: @Sendable (String) -> Date = { ISO8601DateFormatter().date(from: $0)! }

/// The made-up library, which the practice server serves too (`tools/qa/practice/`).
/// Read here with a decoder of its own, because this target does not link
/// `IronroadQA`, where the file's own type is.
private struct PracticeRoutines: Decodable {
    let routines: [HevyRoutine]
    let folders: [HevyRoutineFolder]

    enum CodingKeys: String, CodingKey { case routines, folders = "routine_folders" }
}

private func practice<Value: Decodable>(_ type: Value.Type, _ file: String) -> Value {
    let url = repositoryRoot.appendingPathComponent("tools/qa/practice/" + file)
    do { return try JSONDecoder().decode(type, from: Data(contentsOf: url)) } catch {
        fatalError("tools/qa/practice/\(file) could not be read: \(error)")
    }
}

private let practiceRoutines = practice(PracticeRoutines.self, "routines.json")
private let library = practiceRoutines.routines
private let folders = practiceRoutines.folders
private let templateMap = Dictionary(uniqueKeysWithValues:
    practice([HevyExerciseTemplate].self, "exercise-templates.json").map { ($0.id!, $0) })

private struct DemoTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        templateMap.filter { ids.contains($0.key) }
    }
}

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
func matches(_ a: Any, _ b: Any) -> Bool {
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
