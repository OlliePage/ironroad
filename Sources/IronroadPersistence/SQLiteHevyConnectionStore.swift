import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The key each player has given to their own Hevy, sealed by `HevyKeyVault`
/// before it comes here, so nothing in this file has ever seen one.
///
/// A key that goes is deleted, here or by whatever closed the account
/// (`SQLiteAccountCommands`, `SQLiteAccountErasure`), so there is no such thing
/// as one that is only marked as gone.
public struct SQLiteHevyConnectionStore: HevyConnectionStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func connection(for user: UserID) async throws -> HevyConnection? {
        try await database.writer.read { db in try Self.connection(for: user, in: db) }
    }

    public func connections() async throws -> [HevyConnection] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT hevy_connection.* FROM hevy_connection JOIN account USING (user_id)
                WHERE closed_at IS NULL ORDER BY connected_at, user_id
                """).map(Self.decode)
        }
    }

    public func save(sealedKey: Data, fingerprint: String, newestWorkoutIDs: [String], at date: Date, for user: UserID) async throws
        -> HevyConnection {
        try await database.writer.write { db in
            // One write at a time, so of two players giving one key at the same
            // moment the second finds the first's. The index says so as well.
            guard try !Self.isAnothers(fingerprint: fingerprint, workoutIDs: newestWorkoutIDs, than: user, in: db) else {
                throw HevyConnectionInUse()
            }
            let kept = try Self.connection(for: user, in: db)
            if let kept, kept.fingerprint == fingerprint, kept.state == .connected { return kept }
            let now = date.timeIntervalSince1970
            // The same key, taken again after it had been refused.
            let since = kept?.fingerprint == fingerprint ? kept?.connectedAt.timeIntervalSince1970 ?? now : now
            try db.execute(sql: """
                INSERT INTO hevy_connection (user_id, sealed_key, fingerprint, state, connected_at, checked_at) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET
                    sealed_key = excluded.sealed_key, fingerprint = excluded.fingerprint, state = excluded.state,
                    connected_at = excluded.connected_at, checked_at = excluded.checked_at, exercises_read_at = NULL
                """, arguments: [user.rawValue, sealedKey, fingerprint, HevyConnection.State.connected.rawValue,
                                 since, now])
            guard let saved = try Self.connection(for: user, in: db) else { throw DatabaseError(resultCode: .SQLITE_NOTFOUND) }
            return saved
        }
    }

    public func delete(for user: UserID) async throws {
        try await database.writer.write { db in try Self.delete(for: user, in: db) }
    }

    /// For whatever ends an account in a transaction of its own.
    static func delete(for user: UserID, in db: Database) throws {
        try db.execute(sql: "DELETE FROM hevy_connection WHERE user_id = ?", arguments: [user.rawValue])
    }

    public func note(_ state: HevyConnection.State, fingerprint: String, at date: Date, for user: UserID) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE hevy_connection SET state = ?, checked_at = ? WHERE user_id = ? AND fingerprint = ?",
                           arguments: [state.rawValue, date.timeIntervalSince1970, user.rawValue, fingerprint])
        }
    }

    private static func connection(for user: UserID, in db: Database) throws -> HevyConnection? {
        try Row.fetchOne(db, sql: "SELECT * FROM hevy_connection WHERE user_id = ?", arguments: [user.rawValue]).map(decode)
    }

    private static func decode(_ row: Row) throws -> HevyConnection {
        HevyConnection(
            user: try UserID(row["user_id"]), sealedKey: row["sealed_key"], fingerprint: row["fingerprint"],
            // A state this server does not know is not one to call Hevy in.
            state: HevyConnection.State(rawValue: row["state"]) ?? .refused,
            connectedAt: Date(timeIntervalSince1970: row["connected_at"]), checkedAt: Date(timeIntervalSince1970: row["checked_at"]))
    }

    /// Whether the key is another player's, or a workout of the account it opens
    /// is, the owner's included. Two keys can open one Hevy account.
    private static func isAnothers(fingerprint: String, workoutIDs: [String], than user: UserID, in db: Database) throws -> Bool {
        if try Row.fetchOne(db, sql: "SELECT 1 FROM hevy_connection WHERE fingerprint = ? AND user_id <> ?",
                            arguments: [fingerprint, user.rawValue]) != nil { return true }
        for id in workoutIDs {
            for table in ["ingest", "workout_log", "lift_history_workout", "workout_import_queue"] {
                if try Row.fetchOne(db, sql: "SELECT 1 FROM \(table) WHERE workout_id = ? AND user_id <> ?",
                                    arguments: [id, user.rawValue]) != nil { return true }
            }
        }
        return false
    }
}

/// `pl-hevy-per-user`: each player's own key to Hevy, and which of the exercises
/// somebody made up came from whose Hevy. The owner has a row in neither: their
/// key is a setting, and an exercise with no row here is theirs, as they all were.
func migrateHevyConnections(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE hevy_connection (
            user_id TEXT PRIMARY KEY NOT NULL REFERENCES account (user_id),
            sealed_key BLOB NOT NULL CHECK (typeof(sealed_key) = 'blob'),
            fingerprint TEXT NOT NULL UNIQUE,
            state TEXT NOT NULL,
            connected_at DOUBLE NOT NULL,
            checked_at DOUBLE NOT NULL,
            exercises_read_at DOUBLE
        );
        CREATE TABLE hevy_custom_exercise (
            user_id TEXT NOT NULL REFERENCES account (user_id),
            template_id TEXT NOT NULL,
            first_read_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, template_id)
        );
        CREATE INDEX idx_hevy_custom_exercise_template ON hevy_custom_exercise (template_id);
        """)
}
