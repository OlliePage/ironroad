import IronroadServer
import Foundation
import IronroadCore
import GRDB

public enum SQLiteIngestLedgerError: Error, Equatable, CustomStringConvertible {
    case invalidState(workoutID: String, state: String)
    case missingClaim(workoutID: String)

    public var description: String {
        switch self {
        case .invalidState(let workoutID, let state):
            "Workout \(workoutID) has an unrecognised ingest state ‘\(state)’ in SQLite."
        case .missingClaim(let workoutID):
            "Workout \(workoutID) cannot be updated because it has not been claimed."
        }
    }
}

/// Durable, transactional idempotency for webhook delivery.
public struct SQLiteIngestLedger: IngestLedger {
    private let database: IronroadDatabase
    private let now: @Sendable () -> Date
    /// Whose deliveries this ledger records. Reads key on the workout
    /// identifier, which Hevy makes globally unique, so the identity is only
    /// needed on write — but it is written explicitly rather than left to the
    /// column default, which exists to backfill the migration and nothing else.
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
            if let row = try Row.fetchOne(
                db,
                sql: "SELECT state, since FROM ingest WHERE workout_id = ?",
                arguments: [workoutID]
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
                    """,
                arguments: [workoutID, timestamp, user.rawValue]
            )
            return true
        }
    }

    public func recoverableWorkoutIDs() async throws -> [String] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT workout_id, state
                    FROM ingest
                    ORDER BY since ASC, workout_id ASC
                    """
            )

            return try rows.compactMap { row in
                let workoutID: String = row["workout_id"]
                let state: String = row["state"]
                switch state {
                case "inFlight", "failed":
                    return workoutID
                case "completed":
                    return nil
                default:
                    throw SQLiteIngestLedgerError.invalidState(
                        workoutID: workoutID,
                        state: state
                    )
                }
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
                    WHERE state = 'failed'
                    ORDER BY since ASC, workout_id ASC
                    """
            )
            guard !workoutIDs.isEmpty else { return [] }

            // The SELECT and UPDATE share one writer transaction, so neither
            // a webhook nor another retry pass can claim between them.
            try db.execute(
                sql: """
                    UPDATE ingest
                    SET state = 'inFlight', since = ?, error = NULL
                    WHERE state = 'failed'
                    """,
                arguments: [timestamp]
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
                sql: "SELECT state, since, error FROM ingest WHERE workout_id = ?",
                arguments: [workoutID]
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
                    WHERE state = 'failed'
                    ORDER BY since DESC
                    """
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
            try db.execute(
                sql: """
                    UPDATE ingest
                    SET state = ?, since = ?, error = ?
                    WHERE workout_id = ?
                    """,
                arguments: [state, timestamp, error, workoutID]
            )
            guard db.changesCount == 1 else {
                throw SQLiteIngestLedgerError.missingClaim(workoutID: workoutID)
            }
        }
    }
}
