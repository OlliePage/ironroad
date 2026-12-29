import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Guards decision D6 and the migration's own promise (Task 5's doc comment
/// on `v57-lift-history`): the counting-only history the importer copies
/// must never be readable by scoring, drops, decay or the projection.
@Suite("Lift history isolation")
struct LiftHistoryIsolationTests {
    @Test("Only lift stores, the artwork and health reports and the account manifest name the history tables")
    func onlyTheLiftStoresNameTheHistoryTables() throws {
        let allowed: Set<String> = [
            "Database.swift", "SQLiteLiftHistoryImportStore.swift", "SQLiteLiftRecordsStore.swift",
            // Operator-only counting report, deliberately opened read-only without
            // migrations. Its byte/no-create tests cover this additional reader;
            // scoring, drops, decay and projection remain forbidden consumers.
            "ExerciseArtworkCoverageReport.swift",
            // Names every table so an operator can export or erase one account's
            // rows. It reads no lift out of them.
            "AccountTableManifest.swift",
            // The health report reads only when a workout ended, to leave out
            // the ones from before the Hevy connection. Nothing is scored from it.
            "SQLiteMonitoringStore.swift",
            // Reads what each exercise was last done with, to offer it in a
            // workout. Nothing is scored from it.
            "SQLiteTrainExerciseStore.swift",
            // Deleting Hevy's data: the first takes the history away, by each
            // workout's id and end, and the second lists what goes. What the
            // XP is worked out from again is what stays, never the history.
            "SQLitePlayerDataStore.swift", "DeletedSessions.swift",
            // Asks only whose a workout is, so that two players cannot connect
            // the same Hevy.
            "SQLiteHevyConnectionStore.swift",
            // Asks only whether a player has any of Hevy's history.
            "SQLiteWorkoutSourceStore.swift",
        ]
        let sourcesRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources")

        guard let enumerator = FileManager.default.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(sourcesRoot.path)")
            return
        }

        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            guard !allowed.contains(url.lastPathComponent) else { continue }
            let contents = try String(contentsOf: url, encoding: .utf8)
            if contents.contains("lift_history_") {
                offenders.append(url.path)
            }
        }
        #expect(offenders.isEmpty, "\(offenders)")
    }

    @Test("Accepting a history page writes nothing outside the history tables")
    func acceptingHistoryWritesNothingElse() async throws {
        let database = try IronroadDatabase.inMemory()
        try await LiftHistoryIsolationFixture.seedScoredWorkout(database: database, workoutID: "scored-1")

        let before = try await LiftHistoryIsolationTests.tableCounts(database)

        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = LiftHistoryIsolationFixture.day(30)
        let page = try (1...3).map { index in
            try HistoricalWorkout(
                workoutID: "history-\(index)",
                endedAt: LiftHistoryIsolationFixture.day(index),
                exercises: [
                    HistoricalExercise(
                        index: 0, title: "Bench Press (Barbell)", templateID: "bench",
                        sets: [HistoricalSet(index: 0, setType: "normal", weightKilograms: 100, repetitions: 5)]
                    )
                ]
            )
        }
        _ = try await store.acceptPage(page, page: 1, pageCount: 1, cutoff: cutoff, at: LiftHistoryIsolationFixture.day(0), for: .owner)

        let after = try await LiftHistoryIsolationTests.tableCounts(database)
        #expect(before == after, "accepting counting-only history changed a non-history table's row count")
    }

    @Test("A re-scan that refreshes, removes and completes writes nothing outside the history tables")
    func rescanWritesNothingElse() async throws {
        let database = try IronroadDatabase.inMemory()
        try await LiftHistoryIsolationFixture.seedScoredWorkout(database: database, workoutID: "scored-3")
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = LiftHistoryIsolationFixture.day(30)
        let workouts = try (1...3).map { index in
            try HistoricalWorkout(
                workoutID: "history-\(index)",
                endedAt: LiftHistoryIsolationFixture.day(index),
                exercises: [
                    HistoricalExercise(
                        index: 0, title: "Bench Press (Barbell)", templateID: "bench",
                        sets: [HistoricalSet(index: 0, setType: "normal", weightKilograms: 100, repetitions: 5)]
                    )
                ]
            )
        }
        _ = try await store.acceptPage(workouts, page: 1, pageCount: 1, cutoff: cutoff, at: LiftHistoryIsolationFixture.day(0), for: .owner)
        try await store.complete(at: LiftHistoryIsolationFixture.day(0), for: .owner)

        let before = try await LiftHistoryIsolationTests.tableCounts(database)

        try await store.beginRescan(at: LiftHistoryIsolationFixture.day(40), for: .owner)
        _ = try await store.acceptPage([workouts[0]], page: 1, pageCount: 1, cutoff: cutoff, at: LiftHistoryIsolationFixture.day(40), for: .owner)
        try await store.acceptConfirmed(workouts[1], cutoff: cutoff, at: LiftHistoryIsolationFixture.day(40), for: .owner)
        try await store.keepUnchanged(workoutID: "history-2", at: LiftHistoryIsolationFixture.day(40), for: .owner)
        try await store.remove(workoutID: "history-3", for: .owner)
        try await store.complete(at: LiftHistoryIsolationFixture.day(40), for: .owner)

        let after = try await LiftHistoryIsolationTests.tableCounts(database)
        #expect(before == after, "re-scanning counting-only history changed a non-history table's row count")
    }

    @Test("A projection replay produces the same xp_event totals whether or not history rows exist")
    func projectionReplayIgnoresHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        try await LiftHistoryIsolationFixture.seedScoredWorkout(database: database, workoutID: "scored-2")

        let projection = SQLiteProjectionStore(database: database)
        _ = try await projection.replay(fromDate: nil, reason: .devReplay, now: LiftHistoryIsolationFixture.day(60), for: .owner)
        let before = try await LiftHistoryIsolationTests.xpEventTotalsBySkill(database)
        #expect(!before.isEmpty)

        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = LiftHistoryIsolationFixture.day(30)
        let page = try (1...3).map { index in
            try HistoricalWorkout(
                workoutID: "history-\(index)",
                endedAt: LiftHistoryIsolationFixture.day(index),
                exercises: [
                    HistoricalExercise(
                        index: 0, title: "Bench Press (Barbell)", templateID: "bench",
                        sets: [HistoricalSet(index: 0, setType: "normal", weightKilograms: 100, repetitions: 5)]
                    )
                ]
            )
        }
        _ = try await store.acceptPage(page, page: 1, pageCount: 1, cutoff: cutoff, at: LiftHistoryIsolationFixture.day(0), for: .owner)

        _ = try await projection.replay(fromDate: nil, reason: .devReplay, now: LiftHistoryIsolationFixture.day(60), for: .owner)
        let after = try await LiftHistoryIsolationTests.xpEventTotalsBySkill(database)

        #expect(before == after)
    }

    private static func tableCounts(_ database: IronroadDatabase) async throws -> [String: Int] {
        try await database.writer.read { db in
            let tables = try String.fetchAll(
                db,
                sql: """
                    SELECT name FROM sqlite_master
                    WHERE type = 'table' AND name NOT LIKE 'lift_history_%' AND name NOT LIKE 'grdb_%'
                    ORDER BY name
                    """
            )
            var counts: [String: Int] = [:]
            for table in tables {
                counts[table] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
            }
            return counts
        }
    }

    private static func xpEventTotalsBySkill(_ database: IronroadDatabase) async throws -> [String: Double] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT skill, SUM(xp) AS total FROM xp_event GROUP BY skill")
            var totals: [String: Double] = [:]
            for row in rows {
                totals[row["skill"]] = row["total"]
            }
            return totals
        }
    }
}

/// A minimal, real-machinery scored workout: scored through
/// `LiftingXP.calculate` and committed through the production
/// `SQLiteWorkoutScoreStore.commit` overload, then its Energy outcome
/// resolved neutrally, exactly as `SQLiteProjectionStoreTests` builds its
/// fixtures — copied rather than shared, because that suite's helpers are
/// private to its own type.
private enum LiftHistoryIsolationFixture {
    static func day(_ n: Int) -> Date { Date(timeIntervalSince1970: 1_600_000_000).addingTimeInterval(Double(n) * 86_400) }

    static func seedScoredWorkout(database: IronroadDatabase, workoutID: String) async throws {
        let occurredAt = day(45)
        let liftingSets = [LiftingXP.Set(weightKilograms: 100, repetitions: 5, kind: .normal)]
        let attribution = [LiftingXP.Attribution(skill: .chest, share: 1.0)]
        let exercise = LiftingXP.Exercise(id: "bench", sets: liftingSets, attribution: attribution, rollingBest: nil)
        let result = try LiftingXP.calculate(exercises: [exercise], at: occurredAt, constants: ScoringVersion.v1.lifting)

        let setResult = result.setResults[0]
        let attributions = Skill.allCases.compactMap { skill in
            setResult.xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let setPayload = WorkoutSetPayload(
            index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
            distanceMetres: nil, durationSeconds: nil, rpe: nil,
            attributions: attributions, isScored: true, message: nil
        )
        let exercisePayload = WorkoutExercisePayload(index: 0, title: "Bench Press", templateID: "bench", sets: [setPayload])
        let workoutAttributions = Skill.allCases.compactMap { skill in
            result.xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: workoutID, startedAt: occurredAt.addingTimeInterval(-3_600), occurredAt: occurredAt,
            title: "Workout", cost: 20, formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: workoutID, title: "Workout", startedAt: debit.startedAt, endedAt: occurredAt,
            attributions: workoutAttributions, exercises: [exercisePayload],
            detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit
        )

        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        _ = try await scoreStore.commit(
            workoutID: workoutID, xpBySkill: result.xpBySkill, kind: .earned, occurredAt: occurredAt,
            rollingBests: result.rollingBestsByExerciseID, workout: workout,
            recoveryEnergyDebit: debit, equipmentDrops: [], petRolls: [:], sessionDrops: [],
            clueScrollRoll: nil, clueScrollChance: nil, scoringVersion: 1,
            attribution: [0: [.chest: 1.0]], unitRolls: []
        )

        let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [
            .init(sourceExerciseIndex: 0, exerciseType: "weight_reps", sets: [
                .init(sourceSetIndex: 0, effectiveLoadAtIngest: 100)
            ], modifiersBySkill: [:])
        ])
        let json = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO workout_scoring_input (user_id, workout_id, input_json)
                    SELECT user_id, workout_id, ? FROM workout_log WHERE workout_id = ?
                    """,
                arguments: [json, workoutID]
            )
            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'neutralUnavailable',
                        pre_workout_balance = NULL,
                        tier = NULL,
                        multiplier_numerator = 1,
                        multiplier_denominator = 1,
                        energy_rules_version = NULL,
                        store_instance_id = NULL,
                        ledger_revision = NULL,
                        workout_cursor = NULL,
                        computed_at = NULL,
                        evidence_status = 'recoveryUnavailable',
                        finalized_at = ?
                    WHERE workout_id = ?
                    """,
                arguments: [occurredAt.timeIntervalSince1970, workoutID]
            )
        }
    }
}
