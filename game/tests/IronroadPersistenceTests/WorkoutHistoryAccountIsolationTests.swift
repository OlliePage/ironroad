import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Workout history account isolation")
struct WorkoutHistoryAccountIsolationTests {
    private let date = Date(timeIntervalSince1970: 1_788_270_000)

    private func commit(
        _ id: String, user: UserID, xp: Double = 100,
        policy: WorkoutXPFinalizationPolicy = .energyEvidence,
        database: IronroadDatabase
    ) async throws -> WorkoutDetailPayload {
        let attributions = [WorkoutXPAttributionPayload(skill: .chest, xp: xp)]
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id, startedAt: date.addingTimeInterval(-600),
            occurredAt: date, title: id, cost: 10, formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: id, title: id, startedAt: debit.startedAt, endedAt: date,
            attributions: attributions,
            exercises: [.init(
                index: 0, title: "Exercise \(id)", templateID: "bench",
                sets: [.init(
                    index: 0, type: "normal", weightKilograms: 80, repetitions: 5,
                    distanceMetres: nil, durationSeconds: nil, rpe: nil,
                    attributions: attributions, isScored: true, message: nil
                )]
            )],
            detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit
        )
        try await seedEnergyTestNotificationPreferences(database, user: user)
        try await SQLiteWorkoutScoreStore(database: database, workoutXPFinalizationPolicy: policy, user: user, pilotDropRoll: { 0.999 }).commit(
            workoutID: id, xpBySkill: [.chest: xp], kind: .earned,
            occurredAt: date, rollingBests: [:], workout: workout,
            recoveryEnergyDebit: debit
        )
        return workout
    }

    @Test("Two accounts read only their own summaries, trace, XP and Energy")
    func independentHistories() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("history-other")
        let ownerWorkout = try await commit("owner-workout", user: .owner, database: database)
        let otherWorkout = try await commit("other-workout", user: other, xp: 250, database: database)
        let history = SQLiteWorkoutHistoryStore(database: database)

        for (user, expected) in [(UserID.owner, ownerWorkout), (other, otherWorkout)] {
            let page = try await history.workoutHistoryPage(limit: 50, for: user)
            let summaries = page.workouts
            #expect(summaries.map(\.id) == [expected.id])
            let summary = try #require(summaries.first)
            #expect(summary.title == expected.title)
            #expect(summary.exerciseCount == 1)
            #expect(summary.totalXP == expected.totalXP)
            #expect(summary.recoveryEnergyDebit == expected.recoveryEnergyDebit)
            #expect(summary.recoveryEnergyXP?.baseXP == expected.totalXP)
            let detail = try #require(try await history.workout(id: expected.id, for: user))
            #expect(detail.exercises == expected.exercises)
            #expect(detail.attributions == expected.attributions)
            #expect(detail.recoveryEnergyDebit == expected.recoveryEnergyDebit)
            let prior = try await page.previousTotals([ownerWorkout.id, otherWorkout.id])
            #expect(prior == [expected.id: detail.totalXPIncludingMuscleMemory])
        }
        #expect(try await history.workout(id: ownerWorkout.id, for: other) == nil)
        #expect(try await history.workout(id: otherWorkout.id, for: .owner) == nil)
        #expect(try await history.recentWorkouts(limit: 50, for: UserID("empty-account")).isEmpty)
        #expect(try await history.removeWorkout(id: ownerWorkout.id, for: other) == false)
        #expect(try await history.workout(id: ownerWorkout.id, for: .owner) != nil)
    }

    // The current schema has global workout IDs but does not include user_id
    // in history foreign keys. These rows are legal SQL and must not become
    // visible just because their workout ID belongs to the requesting account.
    @Test("Foreign child rows cannot enter an account's history", arguments: [
        "event", "exercise", "set", "setXP", "outcome"
    ])
    func foreignRowsAreIgnored(_ rowKind: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let expected = try await commit("own", user: .owner, database: database)
        let other = try UserID("history-other")
        try await database.writer.write { db in
            switch rowKind {
            case "event":
                try db.execute(sql: """
                    INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at)
                    VALUES (?, 'own', 'chest', 700, 'earned', 1788270000)
                    """, arguments: [other.rawValue])
            case "exercise":
                try db.execute(sql: """
                    INSERT INTO workout_exercise (user_id, workout_id, exercise_index, title)
                    VALUES (?, 'own', 9, 'Private exercise')
                    """, arguments: [other.rawValue])
            case "set":
                try db.execute(sql: """
                    INSERT INTO workout_set
                        (user_id, workout_id, exercise_index, set_index, set_type, weight_kg, is_scored, message)
                    VALUES (?, 'own', 0, 9, 'unknown', 999, 0, 'Private set')
                    """, arguments: [other.rawValue])
            case "setXP":
                try db.execute(sql: """
                    INSERT INTO workout_set_xp (user_id, workout_id, exercise_index, set_index, skill, xp)
                    VALUES (?, 'own', 0, 0, 'back', 700)
                    """, arguments: [other.rawValue])
            case "outcome":
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET user_id = ?, status = 'applied', pre_workout_balance = 100,
                        tier = 'freshLegs', multiplier_numerator = 2,
                        energy_rules_version = 1, store_instance_id = 'fixture',
                        ledger_revision = 1, workout_cursor = 1, computed_at = 1788270000,
                        evidence_status = 'complete', finalized_at = 1788270000
                    WHERE workout_id = 'own'
                    """, arguments: [other.rawValue])
                try db.execute(sql: """
                    INSERT INTO muscle_memory_event (user_id, workout_id, skill, xp_bonus, occurred_at)
                    VALUES (?, 'own', 'chest', 25, 1788270000)
                    """, arguments: [UserID.owner.rawValue])
            default:
                Issue.record("Unknown fixture \(rowKind)")
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }

        let history = SQLiteWorkoutHistoryStore(database: database)
        let summary = try #require(try await history.recentWorkouts(limit: 50, for: .owner).first)
        #expect(summary.exerciseCount == 1)
        #expect(summary.attributions == expected.attributions)
        let detail = try #require(try await history.workout(id: "own", for: .owner))
        #expect(detail.exercises == expected.exercises)
        #expect(detail.attributions == expected.attributions)
        if rowKind == "outcome" {
            #expect(summary.recoveryEnergyXP == nil)
            #expect(detail.recoveryEnergyXP == nil)
            let ledger = try await SQLiteSkillLedgerStore(database: database)
                .entries(for: .chest, awardLimit: 50, user: .owner)
            #expect(ledger.entries.map(\.xp) == [100])
            let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
            let chest = try #require(totals.first { $0.skill == .chest })
            #expect(chest.earned == 100)
            #expect(chest.muscleMemory == 25)
        }
        #expect(try await history.workout(id: "own", for: other) == nil)
    }

    @Test("Skill history never borrows foreign metadata or pending state", arguments: [
        "history", "exercise", "pendingOutcome"
    ])
    func skillHistoryStaysScoped(_ rowKind: String) async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await commit("own", user: .owner, policy: .immediateNeutral, database: database)
        // Deliberately corrupt ownership to exercise defensive reads of old/imported
        // data. New receipt FKs correctly prevent this through ordinary writes.
        try await database.writer.writeWithoutTransaction { db in
            if rowKind == "history" { try db.execute(sql: "PRAGMA foreign_keys = OFF") }
            defer { if rowKind == "history" { try? db.execute(sql: "PRAGMA foreign_keys = ON") } }
            if rowKind == "pendingOutcome" {
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome SET user_id = 'history-other'
                    WHERE workout_id = 'own'
                    """)
            } else {
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'neutralUnavailable', evidence_status = 'recoveryUnavailable',
                        finalized_at = 1788270000
                    WHERE workout_id = 'own'
                    """)
                let table = rowKind == "history" ? "workout_log" : "workout_exercise"
                try db.execute(sql: """
                    UPDATE \(table) SET user_id = 'history-other', title = 'Private title'
                    WHERE workout_id = 'own'
                    """)
            }
        }
        let store = SQLiteSkillLedgerStore(database: database)
        if rowKind == "exercise" {
            // A missing own-account trace must still fail reconciliation.
            await #expect(throws: SQLiteSkillLedgerError.attributionMismatch(workoutID: "own", skill: .chest)) {
                _ = try await store.entries(for: .chest, awardLimit: 50, user: .owner)
            }
        } else {
            let entries = try await store.entries(for: .chest, awardLimit: 50, user: .owner).entries
            #expect(entries.count == 1)
            let entry = try #require(entries.first)
            #expect(entry.xp == 100)
            #expect(entry.workoutTitle == (rowKind == "history" ? "Workout" : "own"))
            #expect(entry.exerciseTitle == (rowKind == "history" ? nil : "Exercise own"))
            #expect(entry.detailsAvailable == (rowKind != "history"))
        }
    }

    @Test("Legacy summary-only history ignores foreign XP for the same workout ID")
    func legacyAttributionsStayScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "legacy", xpBySkill: [.back: 250], kind: .earned,
            occurredAt: date, for: .owner
        )
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at)
                VALUES ('history-other', 'legacy', 'back', 700, 'earned', 1788270000)
                """)
        }
        let history = SQLiteWorkoutHistoryStore(database: database)
        let detail = try #require(try await history.workout(id: "legacy", for: .owner))
        #expect(detail.totalXP == 250)
        #expect(!detail.detailsAvailable)
        #expect(detail.exercises.isEmpty)
        let summary = try #require(try await history.recentWorkouts(limit: 50, for: .owner).first)
        #expect(summary.totalXP == 250)
    }
}
