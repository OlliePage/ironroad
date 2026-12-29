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
/// A player's own exercise, which the scorer never pays.
private let custom = HevyExerciseTemplate(
    id: "CUSTOM", title: "My Own Flow", type: "weight_reps", primaryMuscleGroup: .chest,
    secondaryMuscleGroups: [], isCustom: true)

private struct Templates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        ["BENCH": bench, "SQUAT": squat, "CUSTOM": custom].filter { ids.contains($0.key) }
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

    /// Saves one more plan, as the clock now stands.
    func plan(_ routineID: String, at time: String) async throws {
        _ = try await forecasts.createPlan(.init(routineID: routineID, plannedAt: instant(time), timeZone: london), for: .owner)
    }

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
/// Tuesday 13 in the evening. The library also holds a light session that
/// levels nothing and a heavy one that raises Power on its own.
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
                    routine("legs", title: "Legs A", template: "SQUAT", weight: 112.5),
                    routine("light", title: "Light bench", template: "BENCH", weight: 40),
                    routine("heavy", title: "Heavy legs", template: "SQUAT", weight: 160)]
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

    @Test("A planned session not done is nudged the next morning as one that was missed")
    func slipped() async throws {
        let fixture = try await fixture()
        fixture.clock.set(instant("2026-10-10T07:05:00Z")) // Saturday 08:05 London; Friday's legs not done
        #expect(try await fixture.tick() == 1)
        let nudge = try #require(try await fixture.nudges().first)
        #expect(nudge.kind == "sessionSlipped")
        #expect(nudge.day == "2026-10-10")
        #expect(nudge.title == "You missed Legs A")
        #expect(nudge.body.hasPrefix("Do it today and "))
    }

    @Test("Nor is one that was finished after midnight")
    func finishedAfterMidnight() async throws {
        let fixture = try await fixture()
        let legs = try #require(try await fixture.forecasts.store.plans(for: .owner).first { $0.plannedAt == instant("2026-10-09T09:00:00Z") })
        try await SQLiteAccountStore(database: fixture.database).prepareOwner(readKey: "the owner's read key", at: fixture.clock.now)
        // Saturday 00:20 in London.
        let end = instant("2026-10-09T23:20:00Z"), set = LoggedSet(kind: "normal", weightKilograms: 112.5, repetitions: 8)
        let sent = LoggedWorkoutSubmission(
            schemaVersion: 1, id: UUID().uuidString.lowercased(), routineID: "legs", title: "Legs A", startedAt: end.addingTimeInterval(-3_600),
            endedAt: end, keepBoth: false, exercises: [.init(templateID: "SQUAT", title: "Squat", supersetID: nil, sets: [set])], planID: legs.id)
        _ = try await SQLiteLoggedWorkoutStore(database: fixture.database)
            .record(sent, body: APIJSONCoding.encode(sent), receivedAt: end, for: .owner)
        try await score(fixture.database, id: LoggedWorkouts.workoutID(for: sent.id), template: "SQUAT", weight: 112.5, at: end)
        fixture.clock.set(instant("2026-10-10T07:05:00Z"))
        #expect(try await fixture.tick() == 0)
    }

    @Test("A session that was trained is not called slipped")
    func trainedIsNotSlipped() async throws {
        let fixture = try await fixture()
        try await score(fixture.database, id: "legs-fri", template: "SQUAT", weight: 112.5,
                        at: instant("2026-10-09T10:00:00Z"))
        fixture.clock.set(instant("2026-10-10T07:05:00Z"))
        #expect(try await fixture.tick() == 0)
    }

    // The screens keep an undone session ahead until its day ends, and call a
    // day done for a workout that earned nothing. The nudges do neither.

    @Test("Sunday's week ahead counts nothing for a session from today whose time has passed")
    func weekAheadLeavesOutToday() async throws {
        func body(withSundayUndone undone: Bool) async throws -> String {
            let fixture = try await fixture()
            if undone { try await fixture.plan("heavy", at: "2026-10-11T17:00:00Z") } // Sunday 18:00 London
            fixture.clock.set(instant("2026-10-11T18:10:00Z"))
            #expect(try await fixture.tick() == 1)
            return try #require(try await fixture.nudges().first).body
        }
        let expected = try await body(withSundayUndone: false)
        #expect(expected.contains(" levels, and Power "))
        let undone = try await body(withSundayUndone: true)
        #expect(undone == expected)
    }

    @Test("A training-day nudge names only the session still to come")
    func trainingDayLeavesOutPassedSession() async throws {
        let fixture = try await fixture()
        try await fixture.plan("heavy", at: "2026-10-10T06:00:00Z") // Saturday 07:00 London
        try await fixture.plan("light", at: "2026-10-10T09:00:00Z")
        fixture.clock.set(instant("2026-10-10T06:35:00Z"))
        #expect(try await fixture.tick() == 1)
        let nudge = try #require(try await fixture.nudges().first)
        #expect(nudge.kind == "trainingDay")
        #expect(nudge.title == "Light bench today")
    }

    @Test("No Power is promised tonight for a session whose time has passed")
    func powerDayLeavesOutPassedSession() async throws {
        let fixture = try await fixture()
        try await fixture.plan("heavy", at: "2026-10-07T09:00:00Z")
        try await fixture.plan("light", at: "2026-10-07T17:00:00Z")
        fixture.clock.set(instant("2026-10-07T16:05:00Z")) // 17:05 London, when tonight's Power would be announced
        #expect(try await fixture.tick() == 0)
    }

    @Test("The evening's session is still nudged after the morning's workout, and one already done is not")
    func trainedOnceStillHasTheEvening() async throws {
        func sent(planned: [(String, String)]) async throws -> [String] {
            let fixture = try await fixture()
            for (routine, time) in planned { try await fixture.plan(routine, at: time) }
            try await score(fixture.database, id: "early", template: "BENCH", weight: 80, at: instant("2026-10-10T06:15:00Z"))
            fixture.clock.set(instant("2026-10-10T06:35:00Z"))
            _ = try await fixture.tick()
            return try await fixture.nudges().map(\.title)
        }
        #expect(try await sent(planned: [("push", "2026-10-10T06:00:00Z"), ("light", "2026-10-10T09:00:00Z")]) == ["Light bench today"])
        // Done before its time: nothing is left to say.
        #expect(try await sent(planned: [("light", "2026-10-10T09:00:00Z")]).isEmpty)
    }

    @Test("A workout that earned nothing changes no nudge", arguments: [
        // Before a morning nudge, before Power's evening, and the morning after a missed session.
        (at: "2026-10-08T06:35:00Z", workoutEnd: "2026-10-08T05:30:00Z"),
        (at: "2026-10-12T16:05:00Z", workoutEnd: "2026-10-12T11:00:00Z"),
        (at: "2026-10-10T07:05:00Z", workoutEnd: "2026-10-10T06:00:00Z")
    ])
    func unpaidWorkoutChangesNothing(at time: String, workoutEnd: String) async throws {
        func sent(afterWorkout: Bool) async throws -> [[String]] {
            let fixture = try await fixture()
            if afterWorkout {
                try await score(fixture.database, id: "unpaid", template: "CUSTOM", weight: 20, at: instant(workoutEnd))
            }
            fixture.clock.set(instant(time))
            _ = try await fixture.tick()
            return try await fixture.nudges().map { [$0.kind, $0.day, $0.title, $0.body] }
        }
        let expected = try await sent(afterWorkout: false)
        #expect(expected.count == 1)
        let after = try await sent(afterWorkout: true)
        #expect(after == expected)
    }

    @Test("A workout that earned nothing still did yesterday's session, as the calendar says")
    func unpaidWorkoutWasDone() async throws {
        let fixture = try await fixture()
        try await score(fixture.database, id: "unpaid", template: "CUSTOM", weight: 20, at: instant("2026-10-09T10:00:00Z"))
        fixture.clock.set(instant("2026-10-10T07:05:00Z"))
        #expect(try await fixture.tick() == 0)
    }

    @Test("A missed Sunday is told on Monday: by itself, or with Monday's own session")
    func missedSunday() async throws {
        func monday(_ week: Int, at time: String) async throws -> (kind: String, day: String, title: String, body: String) {
            let fixture = try await fixture()
            try await fixture.plan("light", at: week == 0 ? "2026-10-11T09:00:00Z" : "2026-10-18T09:00:00Z")
            fixture.clock.set(instant(time))
            #expect(try await fixture.tick() == 1)
            return try #require(try await fixture.nudges().first)
        }
        // Monday 12 October has Push A in the evening, which raises Power.
        let training = try await monday(0, at: "2026-10-12T16:05:00Z")
        #expect(training.kind == "powerDay" && training.body.hasSuffix(" You missed Light bench yesterday."))
        // Monday 19 October has nothing.
        let alone = try await monday(1, at: "2026-10-19T07:05:00Z")
        #expect(alone.kind == "sessionSlipped" && alone.title == "You missed Light bench")
        #expect(alone.body.hasPrefix("Last week ended without it."))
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
