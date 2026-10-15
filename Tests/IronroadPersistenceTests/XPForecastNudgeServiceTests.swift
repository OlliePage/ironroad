import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
private let london = "Europe/London"

private let bench = HevyExerciseTemplate(
    id: "BENCH", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
    secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false)
private let squat = HevyExerciseTemplate(
    id: "SQUAT", title: "Squat (Barbell)", type: "weight_reps", primaryMuscleGroup: .quadriceps,
    secondaryMuscleGroups: [.glutes], isCustom: false)

private struct Templates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        ["BENCH": bench, "SQUAT": squat].filter { ids.contains($0.key) }
    }
}

/// A clock the test moves.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ value: Date) { self.value = value }
    var now: Date { lock.withLock { value } }
    func set(_ date: Date) { lock.withLock { value = date } }
}

private func routine(_ id: String, title: String, template: String, weight: Double) -> HevyRoutine {
    HevyRoutine(id: id, title: title, folderID: 1, updatedAt: "2026-10-01T18:00:00Z", exercises: [
        .init(index: 0, title: template, exerciseTemplateID: template, restSeconds: 120,
              sets: (0..<4).map { .init(index: Double($0), type: .normal, weightKg: weight, reps: 8, repRange: nil) })
    ])
}

private func score(_ database: IronroadDatabase, id: String, template: String, weight: Double, at date: Date) async throws {
    let formatter = ISO8601DateFormatter()
    let workout = HevyWorkout(id: id, title: id, startTime: formatter.string(from: date.addingTimeInterval(-3600)),
                              endTime: formatter.string(from: date), exercises: [
        HevyExercise(title: template, exerciseTemplateID: template,
                     sets: (0..<4).map { _ in HevySet(type: .normal, weightKg: weight, reps: 8) })
    ])
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout }, templates: Templates(),
        scoreStore: SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
            now: { date }, user: .owner, pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
    ).process(workoutID: id)
}

private struct Fixture {
    let database: IronroadDatabase
    let clock: Clock
    let forecasts: XPForecastService

    func tick(pushEnabled: Bool = true) async throws -> Int {
        try await XPForecastNudgeService.tick(
            at: clock.now, planner: XPForecastNudgePlanner(forecasts: forecasts),
            store: SQLiteXPForecastNudgeStore(database: database, pushEnabled: pushEnabled), user: .owner)
    }

    func nudges() async throws -> [(kind: String, day: String, title: String, body: String)] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT kind, day, presentation_json FROM xp_forecast_nudge ORDER BY finalized_at, kind")
                .map { row in
                    let presentation = try APIJSONCoding.decode(WorkoutOutcomePresentationPayload.self,
                                                                from: Data((row["presentation_json"] as String).utf8))
                    return (row["kind"], row["day"], presentation.title, presentation.body)
                }
        }
    }

    func deliveryCount() async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_forecast_nudge_push_delivery") ?? 0
        }
    }
}

/// Two weeks of history up to Monday 5 October, a registered iPhone, and
/// four saved plans: Thursday 8 and Friday 9 at 10:00, Monday 12 and
/// Tuesday 13 in the evening.
private func fixture() async throws -> Fixture {
    let database = try IronroadDatabase.inMemory()
    for week in 0..<2 {
        let monday = instant("2026-09-28T08:00:00Z").addingTimeInterval(Double(week) * 7 * 86_400)
        try await score(database, id: "bench-\(week)", template: "BENCH", weight: 75 + Double(week) * 2.5, at: monday)
        try await score(database, id: "squat-\(week)", template: "SQUAT", weight: 100 + Double(week) * 5,
                        at: monday.addingTimeInterval(86_400))
    }
    let registrations = SQLiteDevicePushRegistrationStore(database: database)
    _ = try await registrations.register(
        installationID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
        token: try PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "0.1.0 (1)",
        at: Date(timeIntervalSince1970: 0), for: .owner)
    _ = try await registrations.updateTimeZone(
        installationID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", platform: .ios, timeZoneIdentifier: london,
        at: Date(timeIntervalSince1970: 0), for: .owner)

    let clock = Clock(instant("2026-10-07T08:00:00Z"))
    let routines = [routine("push", title: "Push A", template: "BENCH", weight: 82.5),
                    routine("legs", title: "Legs A", template: "SQUAT", weight: 112.5)]
    let forecasts = XPForecastService(
        store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: Templates(),
        fetchLibrary: { HevyRoutineLibrary(routines: routines, folders: [.init(id: 1, index: 0, title: "PPL")], fetchedAt: $0) },
        connection: "conn", configuredBodyMassKilograms: 80, now: { clock.now })
    _ = try await forecasts.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
    for (routineID, at) in [("push", "2026-10-08T09:00:00Z"), ("legs", "2026-10-09T09:00:00Z"),
                            ("push", "2026-10-12T17:00:00Z"), ("legs", "2026-10-13T17:00:00Z")] {
        _ = try await forecasts.createPlan(.init(routineID: routineID, plannedAt: instant(at), timeZone: london), for: .owner)
    }
    return Fixture(database: database, clock: clock, forecasts: forecasts)
}

@Suite("XP forecast nudge service")
struct XPForecastNudgeServiceTests {
    @Test("A training day is nudged once from 07:30 London, and the push carries the screen to open")
    func trainingDayOnce() async throws {
        let fixture = try await fixture()
        fixture.clock.set(instant("2026-10-08T06:20:00Z")) // 07:20 London: too early
        #expect(try await fixture.tick() == 0)
        fixture.clock.set(instant("2026-10-08T06:35:00Z")) // 07:35 London
        #expect(try await fixture.tick() == 1)
        #expect(try await fixture.tick() == 0)
        let nudges = try await fixture.nudges()
        #expect(nudges.count == 1)
        #expect(["trainingDay", "powerDay"].contains(nudges[0].kind))
        #expect(nudges[0].day == "2026-10-08")
        if nudges[0].kind == "trainingDay" { #expect(nudges[0].title == "Push A today") }
        #expect(try await fixture.deliveryCount() == 1)

        let outbox = SQLiteProgressionNotificationOutbox(database: fixture.database)
        let claims = try await outbox.claimDue(at: fixture.clock.now, limit: 10, leaseTTL: 60)
        let claim = try #require(claims.first { $0.planNudge != nil })
        #expect(claim.presentation.category == .planNudge)
        #expect(claim.presentation.route == .planNudge)
        #expect(claim.planNudge?.day == "2026-10-08")
        #expect(claim.planNudge?.planID != nil)
        #expect(try await outbox.complete(claim, result: .accepted, at: fixture.clock.now, retryAt: nil) == .applied)
    }

    @Test("A nudge whose window has passed is skipped, not sent late")
    func lateIsSkipped() async throws {
        let fixture = try await fixture()
        fixture.clock.set(instant("2026-10-08T08:45:00Z")) // 09:45 London, over two hours after 07:30
        #expect(try await fixture.tick() == 0)
        #expect(try await fixture.nudges().isEmpty)
    }

    @Test("Sunday evening sends the week ahead for the Monday that follows")
    func weekAhead() async throws {
        let fixture = try await fixture()
        fixture.clock.set(instant("2026-10-11T18:10:00Z")) // Sunday 19:10 London
        #expect(try await fixture.tick() == 1)
        let nudge = try #require(try await fixture.nudges().first)
        #expect(nudge.kind == "weekAhead")
        #expect(nudge.day == "2026-10-12")
        #expect(nudge.title == "Your week on the road")
        #expect(nudge.body.hasPrefix("Two sessions as planned: "))
    }

    @Test("A planned session not done is nudged the next morning as one that can still count")
    func slipped() async throws {
        let fixture = try await fixture()
        fixture.clock.set(instant("2026-10-10T07:05:00Z")) // Saturday 08:05 London; Friday's legs not done
        #expect(try await fixture.tick() == 1)
        let nudge = try #require(try await fixture.nudges().first)
        #expect(nudge.kind == "sessionSlipped")
        #expect(nudge.day == "2026-10-10")
        #expect(nudge.title == "Legs A can still count")
        #expect(nudge.body.hasPrefix("Fit it in today and "))
    }

    @Test("A session that was trained is not called slipped")
    func trainedIsNotSlipped() async throws {
        let fixture = try await fixture()
        try await score(fixture.database, id: "legs-fri", template: "SQUAT", weight: 112.5,
                        at: instant("2026-10-09T10:00:00Z"))
        fixture.clock.set(instant("2026-10-10T07:05:00Z"))
        #expect(try await fixture.tick() == 0)
    }

    @Test("With push off a nudge is recorded but nothing is queued, so no backlog follows later")
    func pushOff() async throws {
        let fixture = try await fixture()
        fixture.clock.set(instant("2026-10-08T06:35:00Z"))
        #expect(try await fixture.tick(pushEnabled: false) == 1)
        #expect(try await fixture.deliveryCount() == 0)
        #expect(try await fixture.tick(pushEnabled: true) == 0)
        #expect(try await fixture.deliveryCount() == 0)
    }

    @Test("Deciding nudges changes nothing outside the forecast's own tables")
    func noLedgerMutation() async throws {
        let fixture = try await fixture()
        func outside() async throws -> [String: [String]] {
            try await fixture.database.writer.read { db in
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
        let before = try await outside()
        for at in ["2026-10-08T06:35:00Z", "2026-10-10T07:05:00Z", "2026-10-11T18:10:00Z"] {
            fixture.clock.set(instant(at))
            _ = try await fixture.tick()
        }
        #expect(try await outside() == before)
    }
}
