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

private let benchTemplate = HevyExerciseTemplate(
    id: "BENCH", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
    secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false)
private let squatTemplate = HevyExerciseTemplate(
    id: "SQUAT", title: "Squat (Barbell)", type: "weight_reps", primaryMuscleGroup: .quadriceps,
    secondaryMuscleGroups: [.glutes], isCustom: false)
private let templateValues = ["BENCH": benchTemplate, "SQUAT": squatTemplate]

private struct FixedTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        templateValues.filter { ids.contains($0.key) }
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

private func score(_ database: IronroadDatabase, _ workout: HevyWorkout, at date: Date) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: FixedTemplates(),
        scoreStore: SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
            now: { date }, user: .owner, pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        dropRoll: { 0.999 }
    ).process(workoutID: workout.id!)
}

/// Three weeks of push and leg sessions up to Monday 5 October.
private func seededDatabase() async throws -> IronroadDatabase {
    let database = try IronroadDatabase.inMemory()
    for week in 0..<3 {
        let monday = days(-2 - Double(2 - week) * 7)
        try await score(database, workout("bench-\(week)", template: "BENCH", weight: 75 + Double(week) * 2.5, at: monday), at: monday)
        let tuesday = monday.addingTimeInterval(86_400)
        if week < 2 {
            try await score(database, workout("squat-\(week)", template: "SQUAT", weight: 100 + Double(week) * 5, at: tuesday), at: tuesday)
        }
    }
    return database
}

private func service(_ database: IronroadDatabase, source: LibrarySource, connection: String = "conn-a",
                     user: UserID = .owner) -> XPForecastService {
    XPForecastService(
        store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }),
        templates: FixedTemplates(),
        fetchLibrary: { try await source.read(at: $0) },
        connection: connection, configuredBodyMassKilograms: 80, now: { now })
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
        _ = try await forecast.refreshLibrary(plannedAt: days(1), weekStart: days(-2), weekEnd: days(5),
            timeZone: london, energy: .normal, for: .owner)
        let detail = try await forecast.routineDetail(routineID: "push", planID: nil, plannedAt: days(1),
            timeZone: london, energy: .normal, for: .owner)
        let previous = try #require(detail.session?.exercises.first?.previous)
        #expect(previous.occurredAt == days(-1))
        #expect(previous.sets.allSatisfy { $0.weightKilograms == 90 })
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

    @Test("A missed day becomes a plain past day and the forecast moves with it")
    func missedPlan() async throws {
        let database = try await seededDatabase()
        let source = LibrarySource(routines: [routine("legs", title: "Legs A", template: "SQUAT", weight: 115)])
        let early = service(database, source: source)
        _ = try await early.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: london, energy: nil, for: .owner)
        _ = try await early.createPlan(.init(routineID: "legs", plannedAt: days(0.2), timeZone: london), for: .owner)
        let planned = try await early.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: nil, for: .owner)
        #expect(planned.sessions.count == 1)
        let later = XPForecastService(
            store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }), templates: FixedTemplates(),
            fetchLibrary: { try await source.read(at: $0) }, connection: "conn-a", configuredBodyMassKilograms: 80,
            now: { days(1) })
        let missed = try await later.forecast(from: days(-2.4), to: days(4.6), timeZone: london, energy: nil, for: .owner)
        #expect(missed.sessions.isEmpty)
        #expect(missed.plan.end == missed.rest.end)
        #expect(missed.actualDays.allSatisfy { $0.day != "2026-10-07" })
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
