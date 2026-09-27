import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Resumable, idempotent store for the counting-only Hevy history importer
/// (plan 2026-09-27, decision D6). Every accepted page and its cursor share
/// one transaction; nothing here ever touches `workout_log`, `xp_award` or
/// any table the scoring, drops, decay or projection paths read.
public struct SQLiteLiftHistoryImportStore: LiftHistoryImportStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func state(for user: UserID) async throws -> LiftHistoryImportState {
        try await database.writer.read { db in try Self.readState(in: db, for: user) }
    }

    public func cutoff(for user: UserID) async throws -> Date? {
        try await database.writer.read { db in
            if let connectedAt = try Double.fetchOne(
                db, sql: "SELECT connected_at FROM workout_import_state WHERE user_id = ?", arguments: [user.rawValue]
            ) {
                return Date(timeIntervalSince1970: connectedAt)
            }
            if let earliest = try Double.fetchOne(
                db, sql: "SELECT MIN(ended_at) FROM workout_log WHERE user_id = ?", arguments: [user.rawValue]
            ) {
                return Date(timeIntervalSince1970: earliest)
            }
            return nil
        }
    }

    public func acceptPage(
        _ workouts: [HistoricalWorkout], page: Int, pageCount: Int, cutoff: Date,
        at date: Date, for user: UserID
    ) async throws -> LiftHistoryImportState {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO lift_history_import (user_id, next_page, started_at)
                    VALUES (?, 1, ?) ON CONFLICT(user_id) DO NOTHING
                    """,
                arguments: [user.rawValue, date.timeIntervalSince1970]
            )
            let currentNextPage = try Int.fetchOne(
                db, sql: "SELECT next_page FROM lift_history_import WHERE user_id = ?", arguments: [user.rawValue]
            ) ?? 1
            guard page == currentNextPage else { throw LiftHistoryImportError.stalePage }

            for workout in workouts where workout.endedAt < cutoff {
                let alreadyScored = try Bool.fetchOne(
                    db,
                    sql: "SELECT EXISTS(SELECT 1 FROM workout_log WHERE user_id = ? AND workout_id = ?)",
                    arguments: [user.rawValue, workout.workoutID]
                ) ?? false
                guard !alreadyScored else { continue }

                try db.execute(
                    sql: "DELETE FROM lift_history_workout WHERE user_id = ? AND workout_id = ?",
                    arguments: [user.rawValue, workout.workoutID]
                )
                try db.execute(
                    sql: """
                        INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [user.rawValue, workout.workoutID, workout.endedAt.timeIntervalSince1970, date.timeIntervalSince1970]
                )
                for exercise in workout.exercises {
                    try db.execute(
                        sql: """
                            INSERT INTO lift_history_exercise (user_id, workout_id, exercise_index, title, template_id)
                            VALUES (?, ?, ?, ?, ?)
                            """,
                        arguments: [user.rawValue, workout.workoutID, exercise.index, exercise.title, exercise.templateID]
                    )
                    for set in exercise.sets {
                        try db.execute(
                            sql: """
                                INSERT INTO lift_history_set
                                    (user_id, workout_id, exercise_index, set_index, set_type, weight_kg, repetitions)
                                VALUES (?, ?, ?, ?, ?, ?, ?)
                                """,
                            arguments: [
                                user.rawValue, workout.workoutID, exercise.index, set.index,
                                set.setType, set.weightKilograms, set.repetitions
                            ]
                        )
                    }
                }
            }

            try db.execute(
                sql: """
                    UPDATE lift_history_import
                    SET next_page = ?, page_count = ?, last_attempt_at = ?, failure_code = NULL
                    WHERE user_id = ?
                    """,
                arguments: [page + 1, pageCount, date.timeIntervalSince1970, user.rawValue]
            )

            return try Self.readState(in: db, for: user)
        }
    }

    public func complete(at date: Date, for user: UserID) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO lift_history_import (user_id, next_page, started_at, completed_at)
                    VALUES (?, 1, ?, ?)
                    ON CONFLICT(user_id) DO UPDATE SET completed_at = excluded.completed_at
                    """,
                arguments: [user.rawValue, date.timeIntervalSince1970, date.timeIntervalSince1970]
            )
        }
    }

    public func restartScan(for user: UserID) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO lift_history_import (user_id, next_page, page_count)
                    VALUES (?, 1, NULL)
                    ON CONFLICT(user_id) DO UPDATE SET next_page = 1, page_count = NULL
                    """,
                arguments: [user.rawValue]
            )
        }
    }

    public func recordFailure(_ code: String, at date: Date, for user: UserID) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO lift_history_import (user_id, next_page, last_attempt_at, failure_code)
                    VALUES (?, 1, ?, ?)
                    ON CONFLICT(user_id) DO UPDATE SET last_attempt_at = excluded.last_attempt_at, failure_code = excluded.failure_code
                    """,
                arguments: [user.rawValue, date.timeIntervalSince1970, code]
            )
        }
    }

    private static func readState(in db: Database, for user: UserID) throws -> LiftHistoryImportState {
        let workoutsCounted = try Int.fetchOne(
            db, sql: "SELECT COUNT(*) FROM lift_history_workout WHERE user_id = ?", arguments: [user.rawValue]
        ) ?? 0

        guard let row = try Row.fetchOne(
            db, sql: """
                SELECT next_page, page_count, started_at, completed_at, last_attempt_at, failure_code
                FROM lift_history_import WHERE user_id = ?
                """, arguments: [user.rawValue]
        ) else {
            return LiftHistoryImportState(workoutsCounted: workoutsCounted)
        }

        return LiftHistoryImportState(
            nextPage: row["next_page"],
            pageCount: row["page_count"],
            startedAt: (row["started_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
            completedAt: (row["completed_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
            lastAttemptAt: (row["last_attempt_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
            failureCode: row["failure_code"],
            workoutsCounted: workoutsCounted
        )
    }
}
