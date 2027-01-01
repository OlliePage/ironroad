import IronroadServer
import Foundation
import IronroadCore
import GRDB

public enum SQLiteIngestLedgerError: Error, Equatable, CustomStringConvertible {
    case invalidState(workoutID: String, state: String)
    case missingClaim(workoutID: String)
    case foreignWorkout(workoutID: String)

    public var description: String {
        switch self {
        case .invalidState(let workoutID, let state):
            "Workout \(workoutID) has an unrecognised ingest state ‘\(state)’ in SQLite."
        case .missingClaim(let workoutID):
            "Workout \(workoutID) cannot be updated because it has not been claimed."
        case .foreignWorkout(let workoutID):
            "Workout \(workoutID) belongs to another user and cannot be claimed or updated."
        }
    }
}

/// Durable, transactional idempotency for webhook delivery.
public struct SQLiteIngestLedger: IngestLedger {
    private let database: IronroadDatabase
    private let now: @Sendable () -> Date
    /// Every read and write is scoped to this user. The schema's global
    /// workout ID also requires an explicit ownership check before mutation.
    private let user: UserID

    public init(
        database: IronroadDatabase,
        now: @escaping @Sendable () -> Date = { Date() },
        user: UserID
    ) {
        self.database = database
        self.now = now
        self.user = user
    }

    public func claim(workoutID: String, staleAfter: TimeInterval) async throws -> Bool {
        let timestamp = now().timeIntervalSince1970

        return try await database.writer.write { db in
            try assertWorkoutOwnership(workoutID: workoutID, in: db, for: user)
            if let row = try Row.fetchOne(
                db,
                sql: "SELECT state, since FROM ingest WHERE workout_id = ? AND user_id = ?",
                arguments: [workoutID, user.rawValue]
            ) {
                let state: String = row["state"]
                let since: Double = row["since"]

                switch state {
                case "completed":
                    return false
                case "inFlight" where staleAfter > 0 && timestamp - since <= staleAfter:
                    return false
                case "inFlight", "failed":
                    break
                default:
                    throw SQLiteIngestLedgerError.invalidState(
                        workoutID: workoutID,
                        state: state
                    )
                }
            }

            try db.execute(
                sql: """
                    INSERT INTO ingest (workout_id, state, since, error, user_id)
                    VALUES (?, 'inFlight', ?, NULL, ?)
                    ON CONFLICT(workout_id) DO UPDATE SET
                        state = 'inFlight',
                        since = excluded.since,
                        error = NULL
                    WHERE ingest.user_id = excluded.user_id
                    """,
                arguments: [workoutID, timestamp, user.rawValue]
            )
            return true
        }
    }

    public func recoverableWorkoutIDs() async throws -> [String] {
        try await database.writer.read { db in
            // Two disjoint ranges on idx_ingest_user_state skip completed history
            // without hiding corrupt states, which an IN list would silently drop.
            let rows = try Row.fetchAll(db, sql: """
                SELECT workout_id, state, since FROM ingest WHERE user_id = :user AND state < 'completed'
                UNION ALL
                SELECT workout_id, state, since FROM ingest WHERE user_id = :user AND state > 'completed'
                ORDER BY since, workout_id
                """, arguments: ["user": user.rawValue])
            return try rows.map { row in
                let workoutID: String = row["workout_id"]
                let state: String = row["state"]
                guard state == "inFlight" || state == "failed" else {
                    throw SQLiteIngestLedgerError.invalidState(workoutID: workoutID, state: state)
                }
                return workoutID
            }
        }
    }

    public func claimFailedWorkoutIDs() async throws -> [String] {
        let timestamp = now().timeIntervalSince1970
        return try await database.writer.write { db in
            let workoutIDs = try String.fetchAll(
                db,
                sql: """
                    SELECT workout_id
                    FROM ingest
                    WHERE state = 'failed' AND user_id = ?
                    ORDER BY since ASC, workout_id ASC
                    """,
                arguments: [user.rawValue]
            )
            guard !workoutIDs.isEmpty else { return [] }
            for workoutID in workoutIDs {
                try assertWorkoutOwnership(workoutID: workoutID, in: db, for: user)
            }

            // The SELECT and UPDATE share one writer transaction, so neither
            // a webhook nor another retry pass can claim between them.
            try db.execute(
                sql: """
                    UPDATE ingest
                    SET state = 'inFlight', since = ?, error = NULL
                    WHERE state = 'failed' AND user_id = ?
                    """,
                arguments: [timestamp, user.rawValue]
            )
            return workoutIDs
        }
    }

    public func markCompleted(workoutID: String) async throws {
        try await update(
            workoutID: workoutID,
            state: "completed",
            error: nil
        )
    }

    public func markFailed(workoutID: String, error: String) async throws {
        try await update(
            workoutID: workoutID,
            state: "failed",
            error: error
        )
    }

    public func status(workoutID: String) async throws -> IngestStatus? {
        try await database.writer.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT state, since, error FROM ingest WHERE workout_id = ? AND user_id = ?",
                arguments: [workoutID, user.rawValue]
            ) else {
                return nil
            }

            let state: String = row["state"]
            let at = Date(timeIntervalSince1970: row["since"])
            switch state {
            case "inFlight":
                return .inFlight(since: at)
            case "completed":
                return .completed(at: at)
            case "failed":
                return .failed(at: at, error: row["error"] ?? "")
            default:
                throw SQLiteIngestLedgerError.invalidState(
                    workoutID: workoutID,
                    state: state
                )
            }
        }
    }

    /// Failed workouts, newest first, for operational diagnostics.
    public func failures() async throws -> [(workoutID: String, at: Date, error: String)] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT workout_id, since, error
                    FROM ingest
                    WHERE state = 'failed' AND user_id = ?
                    ORDER BY since DESC, workout_id ASC
                    """,
                arguments: [user.rawValue]
            ).map { row in
                (
                    workoutID: row["workout_id"],
                    at: Date(timeIntervalSince1970: row["since"]),
                    error: row["error"] ?? ""
                )
            }
        }
    }

    private func update(
        workoutID: String,
        state: String,
        error: String?
    ) async throws {
        let timestamp = now().timeIntervalSince1970
        try await database.writer.write { db in
            try assertWorkoutOwnership(workoutID: workoutID, in: db, for: user)
            try db.execute(
                sql: """
                    UPDATE ingest
                    SET state = ?, since = ?, error = ?
                    WHERE workout_id = ? AND user_id = ?
                    """,
                arguments: [state, timestamp, error, workoutID, user.rawValue]
            )
            guard db.changesCount == 1 else {
                throw SQLiteIngestLedgerError.missingClaim(workoutID: workoutID)
            }
        }
    }
}

/// The physical keys predate user scoping. Do not interpret a foreign row as
/// duplicate success, including an earned award whose ingest row is missing.
/// This check and its caller's mutation always share the writer transaction.
private func assertWorkoutOwnership(workoutID: String, in db: Database, for user: UserID) throws {
    let collision = try Bool.fetchOne(
        db,
        sql: """
            SELECT EXISTS (
                SELECT 1 FROM ingest WHERE workout_id = ? AND user_id <> ?
                UNION ALL
                SELECT 1 FROM xp_award
                WHERE workout_id = ? AND kind = 'earned' AND user_id <> ?
            )
            """,
        arguments: [workoutID, user.rawValue, workoutID, user.rawValue]
    ) ?? false
    if collision { throw SQLiteIngestLedgerError.foreignWorkout(workoutID: workoutID) }
}
