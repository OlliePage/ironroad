import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct Templates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { values.filter { ids.contains($0.key) } }
}

private let bench = HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                         primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
private let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)

/// The 19 September shape: a 90-minute lifting session whose fifth
/// exercise is a 1,000 m row in 5:00.
private func incidentWorkout(rowSet: HevySet = HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)) -> HevyWorkout {
    HevyWorkout(id: "incident", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: [
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [rowSet]),
    ])
}

private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                            pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        scoringVersion: version, dropRoll: { 0.999 }
    ).process(workoutID: workout.id!)
}

@Suite("Activity ingest through the real processor and store")
struct ActivityIngestIntegrationTests {

    @Test func theNineteenSeptemberRowScoresUnderV6() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v6, database: database)
        let base = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE activity_id = 'activity-hevy-incident-4'")
                .reduce(into: [String: Double]()) { $0[$1["skill"]] = $1["base_xp"] }
        }
        #expect(base == ["conditioning": 700, "back": 231, "hamstrings": 231, "core": 231])
        let message = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4")
        }
        #expect(message == IngestCopy.scoredAsSeparateActivity.message)
    }

    @Test func rowStaysUnscoredUnderV5() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let state = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4"))
        }
        #expect(state.0 == 0)
        #expect(state.1 == IngestCopy.timedOrMeasuredNotScored.message)
    }

    @Test func liftingIsIdenticalWithOrWithoutTheRow() async throws {
        func chest(_ version: ScoringVersion) async throws -> Double {
            let database = try IronroadDatabase.inMemory()
            try await process(incidentWorkout(), version: version, database: database)
            return try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident' AND skill = 'chest'") ?? 0
            }
        }
        #expect(try await chest(.v5) == chest(.v6))
    }

    @Test func invalidCardioDoesNotPoisonLifting() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(rowSet: HevySet(type: .normal, distanceMeters: -5, durationSeconds: 300)),
                          version: .v6, database: database)
        let state = try await database.writer.read { db in
            (try String.fetchOne(db, sql: "SELECT method FROM activity"),
             try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident'") ?? 0)
        }
        #expect(state.0 == "invalid")
        #expect(state.1 > 0)
    }

    @Test func historicalVersionsRemainStable() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description)
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_800_000_000), in: db, for: .owner,
                              bodyMassResolver: { _, _, _ in 80 })
        }
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before && after.1 == 0)
    }

    // MARK: - Review blocker 2 (PR #187, 28 Sep 2026): a real, non-frozen
    // lifting workout in the database, under the production
    // `immediateNeutral` Energy policy, with a real dated body-mass
    // resolver threaded all the way through. `readProjectionStream`
    // resolves body mass for every such workout on every replay, not only
    // those after its own anchor, so any activity path that used to default
    // to `{ _, _, _ in nil }` threw `bodyMassRequired` here. Reproduces the
    // reviewer's own two probes (`settlementSweepWithLiftingHistory`,
    // `hevyCommitUnderProductionEnergyPolicy`) plus the Health and answer
    // paths the same finding named.

    private func cardioWorkout(id: String, start: String, end: String, metres: Double = 1000, seconds: Double = 300) -> HevyWorkout {
        HevyWorkout(id: id, startTime: start, endTime: end, exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                        sets: [HevySet(type: .normal, distanceMeters: metres, durationSeconds: seconds)]),
        ])
    }

    private func processWithRealResolver(
        _ workout: HevyWorkout, database: IronroadDatabase, resolver: @escaping ProjectionBodyMassResolver, now: Date
    ) async throws {
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: resolver,
                workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            scoringVersion: .v6, dropRoll: { 0.999 }
        ).process(workoutID: workout.id!)
    }

    @Test func hevyCommitSettlesAnActivityUnderProductionEnergyPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        // Real lifting history: exactly the account shape the reviewer's
        // probe found broken (a non-frozen workout every replay must
        // resolve body mass for).
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)

        // A Health record founds an activity first, its window inside what
        // will become the Hevy workout's window (widened by the 5-minute
        // grace), figures agreeing within 5 per cent -- a sure match.
        let hevyStart = "2026-09-20T12:00:00Z", hevyEnd = "2026-09-20T12:05:20Z"
        let healthRecord = ActivityRecord(
            recordID: "health-commit", source: .health, sourceWorkoutID: "health-commit", activity: .rowing,
            windowStart: HevyTimestamp.parse("2026-09-20T12:00:30Z")!, windowEnd: HevyTimestamp.parse("2026-09-20T12:05:15Z")!,
            windowIsExact: true, occurredAt: HevyTimestamp.parse("2026-09-20T12:05:15Z")!,
            activeSeconds: 285, elapsedSeconds: 285, distanceMetres: 990, averageWatts: nil)
        try await database.writer.write { db in
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: healthRecord, rulesVersion: 6), causeKey: "test:health-commit",
                recordedAt: healthRecord.occurredAt, bodyMassResolver: resolver, in: db, for: .owner)
            guard case .founded = resolution.kind else { Issue.record("expected the Health record to found, got \(resolution.kind)"); return }
            try performReplay(anchor: resolution.replayAnchor, reason: .derivedAward, now: healthRecord.occurredAt,
                              in: db, for: .owner, bodyMassResolver: resolver)
        }
        // ...then the Hevy workout for the same effort commits, seven hours
        // later (`hevyCommitUnderProductionEnergyPolicy`'s exact scenario: a
        // late ingest, under `immediateNeutral` -- production's `fly.toml`
        // policy until 4 October 2026 -- so Energy is already terminal and
        // settlement is not held), links it, and settles inline in that
        // same commit. The held path is `hevyActivityWaitsForItsWorkoutsEnergy`.
        try await processWithRealResolver(
            cardioWorkout(id: "commit-hevy", start: hevyStart, end: hevyEnd),
            database: database, resolver: resolver,
            now: HevyTimestamp.parse("2026-09-20T19:05:20Z")!)

        let activityXP = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'activity-health-commit' AND kind = 'earned'") ?? 0
        }
        #expect(activityXP > 0, "the linked activity, scored under the real resolver, must still credit XP")
        let settlements = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT activity_id, cause FROM activity_settlement").map(\.description)
        }
        #expect(settlements.count == 1, "exactly the linked activity, settled once, inline in the Hevy commit: \(settlements)")
    }

    @Test func settlementSweepSucceedsWithRealLiftingHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)
        // Committed a minute after it ends: single-source, neither complete
        // nor yet due, so the Hevy commit's own inline settlement attempt
        // finds nothing to do -- only the sweep, below, actually settles it.
        try await processWithRealResolver(
            cardioWorkout(id: "sweep-hevy", start: "2026-09-21T06:00:00Z", end: "2026-09-21T06:05:00Z"),
            database: database, resolver: resolver,
            now: HevyTimestamp.parse("2026-09-21T06:06:00Z")!)

        let settlementStore = SQLiteActivitySettlementStore(database: database, bodyMassResolver: resolver)
        // The lifting history's own row activity (from 2026-09-19) is
        // already well past its own six-hour deadline by this point, so the
        // very first sweep settles it -- but not yet "sweep-hevy", whose own
        // deadline has not arrived.
        let notYetDue = try await settlementStore.settleDue(now: HevyTimestamp.parse("2026-09-21T06:06:01Z")!, for: .owner)
        #expect(notYetDue == 1)
        let sweepHevySettledAlready = try await database.writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_settlement WHERE activity_id = 'activity-hevy-sweep-hevy-0')") ?? false
        }
        #expect(!sweepHevySettledAlready)
        let due = HevyTimestamp.parse("2026-09-21T06:05:00Z")!.addingTimeInterval(6 * 3600 + 1)
        let settled = try await settlementStore.settleDue(now: due, for: .owner)
        #expect(settled == 1)
        let sweepHevySettledNow = try await database.writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_settlement WHERE activity_id = 'activity-hevy-sweep-hevy-0')") ?? false
        }
        #expect(sweepHevySettledNow)
    }

    @Test func healthSubmissionCompletesAnActivityUnderProductionEnergyPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)
        try await processWithRealResolver(
            cardioWorkout(id: "health-target-hevy", start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z"),
            database: database, resolver: resolver, now: HevyTimestamp.parse("2026-09-22T06:06:00Z")!)

        let submission = HealthActivitySubmission(
            submissionID: "health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", workoutUUID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            sourceRevision: 1, activity: .rowing,
            startedAt: HevyTimestamp.parse("2026-09-22T06:00:30Z")!, endedAt: HevyTimestamp.parse("2026-09-22T06:05:15Z")!,
            activeSeconds: 285, distanceMetres: 995, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        let record = try HealthActivities.validate(submission, now: HevyTimestamp.parse("2026-09-22T06:06:00Z")!)
        let healthStore = SQLiteHealthActivityStore(database: database, bodyMassResolver: resolver, dropRoll: { 0 }, pilotDropRoll: { 0.999 })
        let result = try await healthStore.record(submission, record: record, receivedAt: HevyTimestamp.parse("2026-09-22T06:06:00Z")!, for: .owner)
        guard case .recorded = result else { Issue.record("expected .recorded, got \(result)"); return }
    }

    @Test func answerCompletesUnderProductionEnergyPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)
        try await processWithRealResolver(
            cardioWorkout(id: "answer-hevy", start: "2026-09-23T06:00:00Z", end: "2026-09-23T06:05:00Z", metres: 500),
            database: database, resolver: resolver, now: HevyTimestamp.parse("2026-09-23T06:06:00Z")!)

        // Doubtful: the Health record's distance disagrees enough (500 vs
        // 990 m) to ask "Same activity?" rather than auto-link.
        let healthRecord = ActivityRecord(
            recordID: "health-answer", source: .health, sourceWorkoutID: "health-answer", activity: .rowing,
            windowStart: HevyTimestamp.parse("2026-09-23T06:00:30Z")!, windowEnd: HevyTimestamp.parse("2026-09-23T06:05:15Z")!,
            windowIsExact: true, occurredAt: HevyTimestamp.parse("2026-09-23T06:05:15Z")!,
            activeSeconds: 285, elapsedSeconds: 285, distanceMetres: 990, averageWatts: nil)
        try await database.writer.write { db in
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: healthRecord, rulesVersion: 6), causeKey: "test:health-answer",
                recordedAt: healthRecord.occurredAt, bodyMassResolver: resolver, in: db, for: .owner)
            guard case .pending = resolution.kind else { Issue.record("expected a doubtful match, got \(resolution.kind)"); return }
        }

        let answerStore = SQLiteActivityAnswerStore(database: database, bodyMassResolver: resolver)
        let outcome = try await answerStore.answer(
            recordID: "health-answer", ActivityAnswerRequest(answer: .same),
            answeredAt: HevyTimestamp.parse("2026-09-23T06:10:00Z")!, for: .owner)
        guard case .answered = outcome else { Issue.record("expected .answered, got \(outcome)"); return }
    }
}
