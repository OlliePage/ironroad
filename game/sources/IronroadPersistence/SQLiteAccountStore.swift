import Foundation
import GRDB
import IronroadCore

/// The players on this server. Tables, commands and reasons are in
/// `docs/superpowers/specs/2026-12-22-sign-in-design.md`.
public struct SQLiteAccountStore: Sendable {
    /// Why a server cannot start.
    public enum StartError: Error, Sendable, Equatable, CustomStringConvertible {
        case noOwner

        public var description: String {
            """
            The database has no account for its owner, and READ_API_KEY is not set, so there is nothing to make one from. \
            That happens with a backup from before accounts, and after the owner has been erased. Set READ_API_KEY to the \
            read key the owner's iPhone last used, which should be in the password manager, and start the server again.
            """
        }
    }

    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    /// Makes the owner's account if there is none. A server does this each time
    /// it starts, because a migration cannot be sure of seeing the read key and
    /// a restored backup may not have the account.
    ///
    /// The tag is what the owner's iPhone calls their files, which it works out
    /// from its read key. So the tag follows that key until an Apple Account is
    /// first linked, and from then on it never changes, even if the link has
    /// been taken away since (`SQLiteAccountCommands`).
    ///
    /// - Returns: False if the key has changed after that, so that it names other
    ///   files than the tag does. `changedReadKeyWarning` says what it means.
    @discardableResult
    public func prepareOwner(readKey: String?, at date: Date) async throws -> Bool {
        let tag = readKey.flatMap(Self.tag(forReadKey:))
        return try await database.writer.write { db in
            guard let tag else {
                guard try Row.fetchOne(db, sql: "SELECT 1 FROM account WHERE user_id = ?", arguments: [UserID.owner.rawValue]) != nil
                else { throw StartError.noOwner }
                return true
            }
            try db.execute(sql: """
                INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)
                ON CONFLICT(user_id) DO UPDATE SET local_tag = excluded.local_tag WHERE apple_subject IS NULL AND apple_linked_at IS NULL
                """, arguments: [UserID.owner.rawValue, tag, date.timeIntervalSince1970])
            // A new server's owner has no speed yet. One with a history was
            // given theirs by the migration.
            if try decaySpeeds(in: db, for: .owner).isEmpty {
                try insertDecaySpeed(.initial, startingAt: date, in: db, for: .owner)
            }
            return try String.fetchOne(db, sql: "SELECT local_tag FROM account WHERE user_id = ?", arguments: [UserID.owner.rawValue]) == tag
        }
    }

    /// For the log of a server whose shared keys are on, when `prepareOwner` returns false.
    public static let changedReadKeyWarning = """
        READ_API_KEY has changed since the owner's Apple Account was linked. A device of theirs that still uses the shared \
        keys now keeps its things under a new name, and what it had not sent waits under the old one. Sign in with Apple \
        on that device, or put the old key back: "READ_API_KEY or APP_WRITE_API_KEY" in docs/operations/production-runbook.md.
        """

    public struct UnknownPlayer: Error, Sendable, Equatable {}

    /// The player a repair command names. A mistyped id is refused: it would
    /// repair nothing and still say that it had. The owner is there even in a
    /// copy of the database that no server with accounts has started on.
    public func player(_ id: String) async throws -> UserID {
        guard let user = try? UserID(id) else { throw UnknownPlayer() }
        let isKnown = try await database.writer.read { db in
            try user == .owner || Row.fetchOne(db, sql: "SELECT 1 FROM account WHERE user_id = ?", arguments: [id]) != nil
        }
        guard isKnown else { throw UnknownPlayer() }
        return user
    }

    /// What `RecoveryEnergyScopeIdentity` makes of the same key on the iPhone:
    /// spaces and line ends taken off, then SHA-256 in lower-case hex.
    private static func tag(forReadKey key: String) -> String? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : SHA256.hexDigest(Array(key.utf8))
    }
}

/// A session from before the player joined is paid what it was worth and no
/// bonus on top: they were not playing when the bonus was running. The owner
/// was, long before they had an account.
func endedBeforeJoining(_ date: Date, in db: Database, for user: UserID) throws -> Bool {
    try joinedAt(in: db, for: user).map { date < $0 } ?? false
}

/// Nil for the owner, whose history is older than their account.
func joinedAt(in db: Database, for user: UserID) throws -> Date? {
    guard user != .owner, try db.tableExists("account") else { return nil }
    return try Double.fetchOne(db, sql: "SELECT joined_at FROM account WHERE user_id = ?", arguments: [user.rawValue])
        .map(Date.init(timeIntervalSince1970:))
}

/// Everybody starts at level 1: only training from the day they joined counts
/// (Ollie, 29 December 2026). The whole day does, so that a run in the morning
/// is not lost by signing in at night. The day is UTC's, as fading's days are.
func trainingCountsFrom(in db: Database, for user: UserID) throws -> Date? {
    try joinedAt(in: db, for: user).map {
        Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400)
    }
}

func isFromBeforeJoiningDay(_ date: Date, in db: Database, for user: UserID) throws -> Bool {
    try trainingCountsFrom(in: db, for: user).map { date < $0 } ?? false
}

/// v86. It puts nobody in the tables, the owner included: see `prepareOwner`.
func migrateAccounts(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE account (
            user_id TEXT PRIMARY KEY NOT NULL CHECK (length(user_id) BETWEEN 1 AND 64),
            local_tag TEXT NOT NULL UNIQUE CHECK (length(local_tag) = 64),
            label TEXT CHECK (label IS NULL OR length(label) BETWEEN 1 AND 40),
            apple_subject TEXT UNIQUE
                CHECK (apple_subject IS NULL OR length(apple_subject) BETWEEN 1 AND 255),
            apple_linked_at DOUBLE,
            joined_at DOUBLE NOT NULL,
            shared_keys_used_at DOUBLE,
            closed_at DOUBLE,
            erase_requested_at DOUBLE,
            CHECK (erase_requested_at IS NULL OR closed_at IS NOT NULL)
        );
        CREATE TABLE join_request (
            words TEXT PRIMARY KEY NOT NULL,
            apple_subject TEXT NOT NULL UNIQUE
                CHECK (length(apple_subject) BETWEEN 1 AND 255),
            requested_at DOUBLE NOT NULL
        );
        """)
}
