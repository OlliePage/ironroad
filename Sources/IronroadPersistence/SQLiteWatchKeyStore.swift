import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The fingerprint of each player's Watch key. Rules and reasons are in
/// `docs/superpowers/specs/2026-12-26-watch-key-design.md`.
///
/// A key that ends is deleted, here or by whatever ended its sign-in
/// (`SQLiteSignInStore`, `SQLiteAccountCommands`), so there is no such thing as
/// one that no longer works.
public struct SQLiteWatchKeyStore: WatchKeyStore {
    private static let day: TimeInterval = 24 * 60 * 60

    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func watchKey(fingerprint: Data, at date: Date) async throws -> OpenWatchKey? {
        try await database.writer.read { db in
            // The sign-in is found by its id. A player may have an open one for
            // each kind of device, and the key goes with only one.
            let arguments: StatementArguments = ["fingerprint": fingerprint]
            return try Row.fetchOne(db, sql: """
                SELECT user_id, sign_in_id, made_by, last_used_at
                FROM watch_key JOIN account USING (user_id)
                WHERE key_hash = :fingerprint AND closed_at IS NULL
                  AND (sign_in_id IS NULL OR EXISTS (
                      SELECT 1 FROM sign_in
                      WHERE sign_in.sign_in_id = watch_key.sign_in_id AND sign_in.user_id = watch_key.user_id
                        AND \(SQLiteSignInStore.isOpen)))
                """, arguments: arguments &+ SQLiteSignInStore.limits(at: date)).map { row in
                OpenWatchKey(user: try UserID(row["user_id"]), signInID: row["sign_in_id"], madeBy: row["made_by"],
                             lastUsedAt: (row["last_used_at"] as Double?).map(Date.init(timeIntervalSince1970:)))
            }
        }
    }

    public func makeWatchKey(for caller: Caller, madeBy: Data, at date: Date) async throws -> WatchKey? {
        try await database.writer.write { db in
            guard try Self.canStillAsk(caller, at: date, in: db) else { return nil }
            let key = WatchKey()
            try Self.keep(key, for: caller.user, madeBy: madeBy, signInID: caller.signInID, isOwn: false, at: date, in: db)
            return key
        }
    }

    /// In place of any earlier one that came the same way: a Watch's own, from
    /// signing in on it, or one that its iPhone asked for.
    static func keep(_ key: WatchKey, for user: UserID, madeBy: Data, signInID: String?, isOwn: Bool, at date: Date,
                     in db: Database) throws {
        try db.execute(sql: "DELETE FROM watch_key WHERE user_id = ? AND is_own = ?", arguments: [user.rawValue, isOwn])
        try db.execute(sql: """
            INSERT INTO watch_key (user_id, key_hash, made_by, sign_in_id, is_own, created_at) VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, WatchKey.fingerprint(of: key.text), madeBy, signInID, isOwn, date.timeIntervalSince1970])
    }

    /// The caller's key was good when it was looked up. A sign-out, a new
    /// sign-in or a closed account may have come between.
    private static func canStillAsk(_ caller: Caller, at date: Date, in db: Database) throws -> Bool {
        guard try Row.fetchOne(db, sql: "SELECT 1 FROM account WHERE user_id = ? AND closed_at IS NULL",
                               arguments: [caller.user.rawValue]) != nil else { return false }
        guard let signInID = caller.signInID else { return true }
        let arguments: StatementArguments = ["id": signInID, "user": caller.user.rawValue]
        return try Row.fetchOne(db, sql: """
            SELECT 1 FROM sign_in WHERE sign_in_id = :id AND user_id = :user AND \(SQLiteSignInStore.isOpen)
            """, arguments: arguments &+ SQLiteSignInStore.limits(at: date)) != nil
    }

    public func endWatchKey(for user: UserID, at date: Date) async throws {
        // Its own too, or "off" on the iPhone would leave a lost Watch making
        // changes. That goes with its sign-in, so that none is left half open.
        try await database.writer.write { db in
            for signIn in try String.fetchAll(db, sql: "SELECT sign_in_id FROM watch_key WHERE user_id = ? AND is_own = 1",
                                              arguments: [user.rawValue]) {
                try SQLiteSignInStore.endOne(signIn, for: user, because: .signedOut, at: date, in: db)
            }
            try db.execute(sql: "DELETE FROM watch_key WHERE user_id = ?", arguments: [user.rawValue])
        }
    }

    public func noteWatchKeyUse(for user: UserID, at date: Date) async throws {
        try await database.writer.write { db in
            let now = date.timeIntervalSince1970
            try db.execute(sql: """
                UPDATE watch_key SET last_used_at = :now
                WHERE user_id = :user AND (last_used_at IS NULL OR last_used_at NOT BETWEEN :yesterday AND :now)
                """, arguments: ["now": now, "yesterday": now - Self.day, "user": user.rawValue])
        }
    }
}

/// v92. A table of its own and not a fourth `access_key` scope: every row there
/// needs a sign-in, and a key made with a shared key has none.
func migrateWatchKey(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE watch_key (
            user_id TEXT PRIMARY KEY NOT NULL REFERENCES account (user_id),
            key_hash BLOB NOT NULL UNIQUE
                CHECK (typeof(key_hash) = 'blob' AND length(key_hash) = 32),
            made_by BLOB NOT NULL
                CHECK (typeof(made_by) = 'blob' AND length(made_by) = 32),
            sign_in_id TEXT REFERENCES sign_in (sign_in_id),
            created_at DOUBLE NOT NULL,
            last_used_at DOUBLE
        );
        """)
}
