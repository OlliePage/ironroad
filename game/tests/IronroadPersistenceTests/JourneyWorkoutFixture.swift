import Foundation
import GRDB
import IronroadCore
import IronroadServer
@testable import IronroadPersistence

/// A scored workout for the journey tests. Keep the player explicit on every row
/// and the two writes separate so a test can inspect the pending balance.
enum JourneyWorkoutFixture {
    static func insertApplied(
        _ database: IronroadDatabase,
        workoutID: String,
        user: UserID,
        baseXP: Double,
        endedAt: Date
    ) async throws {
        try await insertPending(database, workoutID: workoutID, user: user, baseXP: baseXP, endedAt: endedAt)
        try await apply(database, workoutID: workoutID, user: user, numerator: 1, denominator: 1, at: endedAt)
    }

    static func insertPending(
        _ database: IronroadDatabase,
        workoutID: String,
        user: UserID,
        baseXP: Double,
        endedAt: Date
    ) async throws {
        try await database.writer.write { db in
            try claimAward(
                workoutID: workoutID, kind: .earned, occurredAt: endedAt, in: db, for: user
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_log
                        (workout_id, kind, title, started_at, ended_at, user_id)
                    VALUES (?, 'earned', 'Workout', ?, ?, ?)
                    """,
                arguments: [
                    workoutID, endedAt.timeIntervalSince1970,
                    endedAt.timeIntervalSince1970, user.rawValue
                ]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise
                        (workout_id, exercise_index, title, template_id, user_id)
                    VALUES (?, 0, 'Bench Press', NULL, ?)
                    """,
                arguments: [workoutID, user.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set
                        (workout_id, exercise_index, set_index, set_type,
                         weight_kg, repetitions, is_scored, user_id)
                    VALUES (?, 0, 0, 'normal', 100, 5, 1, ?)
                    """,
                arguments: [workoutID, user.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set_xp
                        (workout_id, exercise_index, set_index, skill, xp, user_id)
                    VALUES (?, 0, 0, 'chest', ?, ?)
                    """,
                arguments: [workoutID, baseXP, user.rawValue]
            )
            try write(
                xpBySkill: [.chest: baseXP], workoutID: workoutID, kind: .earned,
                occurredAt: endedAt, to: db, for: user
            )
            try writeRecoveryEnergyWorkoutDebit(
                RecoveryEnergyWorkoutDebit(
                    workoutID: workoutID, startedAt: nil, occurredAt: endedAt,
                    title: "Workout", cost: 10, formulaVersion: 1
                ),
                pendingXPDeadlineAt: Date(timeIntervalSince1970: 1_000_000),
                to: db,
                for: user
            )
        }
    }

    /// Settle Energy directly, bypassing the phone attestation.
    static func apply(
        _ database: IronroadDatabase,
        workoutID: String,
        user: UserID,
        numerator: Int,
        denominator: Int,
        at date: Date
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'applied', pre_workout_balance = 50, tier = 'normal',
                        multiplier_numerator = ?, multiplier_denominator = ?,
                        energy_rules_version = 1, store_instance_id = 'test-store',
                        ledger_revision = 0, workout_cursor = 0, computed_at = ?,
                        evidence_status = 'complete', finalized_at = ?
                    WHERE workout_id = ? AND user_id = ?
                    """,
                arguments: [
                    numerator, denominator, date.timeIntervalSince1970,
                    date.timeIntervalSince1970, workoutID, user.rawValue
                ]
            )
            guard db.changesCount == 1 else {
                struct FinalizeDidNotMatch: Error {}
                throw FinalizeDidNotMatch()
            }
        }
    }
}
