import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Every player's sign-ins, and the fingerprints of the keys that go with the
/// open ones. Rules and reasons are in
/// `docs/superpowers/specs/2026-12-22-sign-in-design.md`, sections 2 and 3.
///
/// A player has one open sign-in at most. When it ends its keys are deleted,
/// so there is no such thing here as a key that no longer works. Their Watch's
/// key goes the same way (`SQLiteWatchKeyStore`).
public struct SQLiteSignInStore: SignInStore {
    public enum BeginError: Error, Sendable, Equatable {
        case noOpenAccount
    }

    private static let day: TimeInterval = 24 * 60 * 60
    private static let longestUnused = 180 * day
    private static let longestLife = 365 * day
    private static let longestWaitToJoin = 14 * day
    private static let mostWaiting = 20

    /// True of an open sign-in that is due to end. Every query that asks takes
    /// it from here, so a key and the daily pass cannot disagree. A sign-in
    /// from a clock that was fast is not due.
    private static let hasRunOut = "(last_used_at <= :unusedSince OR created_at <= :begunBy)"
    /// True of a sign-in whose keys work, a Watch's included (`SQLiteWatchKeyStore`).
    static let isOpen = "ended_at IS NULL AND NOT \(hasRunOut)"
    static func limits(at date: Date) -> StatementArguments {
        ["unusedSince": date.timeIntervalSince1970 - longestUnused, "begunBy": date.timeIntervalSince1970 - longestLife]
    }

    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    // MARK: Beginning and ending

    /// Signs a player in, in place of any sign-in they have open. The keys can
    /// never be read again: only their fingerprints are kept.
    public func begin(for user: UserID, at date: Date) async throws -> SignInKeys {
        try await database.writer.write { db in try Self.begin(for: user, at: date, in: db) }
    }

    /// The same inside a caller's transaction, so that a sign-in and what comes
    /// with it happen together or not at all.
    static func begin(for user: UserID, at date: Date, in db: Database) throws -> SignInKeys {
        guard try Row.fetchOne(db, sql: "SELECT 1 FROM account WHERE user_id = ? AND closed_at IS NULL",
                               arguments: [user.rawValue]) != nil else { throw BeginError.noOpenAccount }
        try end(for: user, because: .replaced, at: date, in: db)

        let id = UUID().uuidString.lowercased()
        let keys = SignInKeys()
        try db.execute(sql: "INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at) VALUES (?, ?, ?, ?)",
            arguments: [id, user.rawValue, date.timeIntervalSince1970, date.timeIntervalSince1970])
        for (scope, key) in keys.byScope {
            try db.execute(sql: "INSERT INTO access_key (key_hash, user_id, sign_in_id, scope) VALUES (?, ?, ?, ?)",
                arguments: [PersonalKey.fingerprint(of: key.text), user.rawValue, id, scope.stored])
        }
        return keys
    }

    /// Ends a player's open sign-in, and with it their keys and every device's
    /// notifications.
    ///
    /// - Parameter signInID: Ends that one or none. A sign-out that arrives late
    ///   must not end the sign-in that has taken its place.
    /// - Returns: Whether there was one to end.
    @discardableResult
    public func end(_ signInID: String? = nil, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool {
        try await database.writer.write { db in try Self.end(signInID, for: user, because: reason, at: date, in: db) }
    }

    @discardableResult
    static func end(
        _ signInID: String? = nil, for user: UserID, because reason: SignInEnd, at date: Date, in db: Database
    ) throws -> Bool {
        let open = try String.fetchOne(db, sql: "SELECT sign_in_id FROM sign_in WHERE user_id = ? AND ended_at IS NULL",
                                       arguments: [user.rawValue])
        if let signInID, signInID != open { return false }
        try endWatchKey(for: user, with: open, because: reason, in: db)
        // Every way a sign-in begins or ends comes through here. The devices go
        // off even when none was open: a shared key may have registered them.
        try SQLiteDevicePushRegistrationStore.switchOffAll(for: user, at: date, in: db)
        guard let open else { return false }
        try db.execute(sql: "DELETE FROM access_key WHERE sign_in_id = ? AND user_id = ?", arguments: [open, user.rawValue])
        try db.execute(sql: "UPDATE sign_in SET ended_at = ?, ended_reason = ? WHERE sign_in_id = ? AND user_id = ?",
            arguments: [date.timeIntervalSince1970, reason.rawValue, open, user.rawValue])
        return true
    }

    /// A Watch's key ends with the sign-in that made it. One made with a shared
    /// key goes with no sign-in, so it ends when the player is signed in or out
    /// as a whole, open sign-in or not. One old sign-in ending is not that: the
    /// iPhone may have gone back to a setup code since.
    private static func endWatchKey(for user: UserID, with signInID: String?, because reason: SignInEnd, in db: Database) throws {
        let ending = switch reason {
        case .operator, .closed: "TRUE"
        case .replaced: "(sign_in_id IS NULL OR sign_in_id IS :signIn)"
        case .signedOut, .apple, .unused, .expired: "sign_in_id IS :signIn"
        }
        try db.execute(sql: "DELETE FROM watch_key WHERE user_id = :user AND \(ending)",
            arguments: ["user": user.rawValue, "signIn": signInID])
    }

    // MARK: SignInStore

    public func players() async throws -> [UserID] {
        try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT user_id FROM account WHERE closed_at IS NULL ORDER BY joined_at, user_id").map { try UserID($0) }
        }
    }

    public func signIn(with subject: AppleSubject, onlyOwner: Bool, at date: Date) async throws -> SignInOutcome {
        try await database.writer.write { db in
            if let account = try Row.fetchOne(db, sql: """
                SELECT user_id, local_tag FROM account WHERE apple_subject = ? AND closed_at IS NULL
                """, arguments: [subject.value]) {
                let user = try UserID(account["user_id"])
                guard user == .owner || !onlyOwner else { return .notOpenYet(user) }
                return .signedIn(user, accountTag: account["local_tag"], keys: try Self.begin(for: user, at: date, in: db))
            }
            try Self.forgetOldRequests(at: date, in: db)
            if let words = try String.fetchOne(db, sql: "SELECT words FROM join_request WHERE apple_subject = ?",
                                               arguments: [subject.value]) {
                return .waiting(words: words.components(separatedBy: "-"))
            }
            let taken = try String.fetchSet(db, sql: "SELECT words FROM join_request")
            guard taken.count < Self.mostWaiting else { return .waitingListFull }
            let words = JoinWords.pick(besides: taken)
            try db.execute(sql: "INSERT INTO join_request (words, apple_subject, requested_at) VALUES (?, ?, ?)",
                arguments: [words, subject.value, date.timeIntervalSince1970])
            return .waiting(words: words.components(separatedBy: "-"))
        }
    }

    private static func forgetOldRequests(at date: Date, in db: Database) throws {
        try db.execute(sql: "DELETE FROM join_request WHERE requested_at < ?",
            arguments: [date.timeIntervalSince1970 - longestWaitToJoin])
    }

    public func signIn(fingerprint: Data, scope: AppAuthenticator.Scope, at date: Date) async throws -> OpenSignIn? {
        try await database.writer.read { db in
            let arguments: StatementArguments = ["fingerprint": fingerprint, "scope": scope.stored]
            return try Row.fetchOne(db, sql: """
                SELECT sign_in_id, user_id, last_used_at
                FROM access_key JOIN sign_in USING (sign_in_id, user_id) JOIN account USING (user_id)
                WHERE key_hash = :fingerprint AND scope = :scope
                  AND closed_at IS NULL AND \(Self.isOpen)
                """, arguments: arguments &+ Self.limits(at: date)).map { row in
                OpenSignIn(id: row["sign_in_id"], user: try UserID(row["user_id"]),
                           lastUsedAt: Date(timeIntervalSince1970: row["last_used_at"]))
            }
        }
    }

    public func noteUse(of signIn: OpenSignIn, at date: Date) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE sign_in SET last_used_at = ? WHERE sign_in_id = ? AND user_id = ? AND ended_at IS NULL",
                arguments: [date.timeIntervalSince1970, signIn.id, signIn.user.rawValue])
        }
    }

    public func noteSharedKeyUse(for user: UserID, at date: Date) async throws {
        try await database.writer.write { db in
            let now = date.timeIntervalSince1970
            try db.execute(sql: """
                UPDATE account SET shared_keys_used_at = :now
                WHERE user_id = :user AND (shared_keys_used_at IS NULL OR shared_keys_used_at NOT BETWEEN :yesterday AND :now)
                """, arguments: ["now": now, "yesterday": now - Self.day, "user": user.rawValue])
        }
    }

    public func upkeep(at date: Date) async throws -> AccountUpkeep {
        try await database.writer.write { db in
            let due = try Row.fetchAll(db, sql: """
                SELECT user_id, created_at <= :begunBy AS is_year_old FROM sign_in WHERE ended_at IS NULL AND \(Self.hasRunOut)
                """, arguments: Self.limits(at: date))
            for row in due {
                try Self.end(for: UserID(row["user_id"]), because: row["is_year_old"] ? .expired : .unused, at: date, in: db)
            }
            try Self.forgetOldRequests(at: date, in: db)
            return AccountUpkeep(signInsEnded: due.count, requestsForgotten: db.changesCount)
        }
    }
}

private extension AppAuthenticator.Scope {
    /// How the table writes it. Nil for the two scopes that are never a player's.
    var stored: String? {
        switch self {
        case .read: "read"
        case .appWrite: "app_write"
        case .notificationWrite: "notification_write"
        case .contentPublish, .operator: nil
        }
    }
}

/// v90. The design's section 2 gives the reason for each rule.
func migrateSignInKeys(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE sign_in (
            sign_in_id TEXT PRIMARY KEY NOT NULL CHECK (length(sign_in_id) = 36),
            user_id TEXT NOT NULL REFERENCES account (user_id),
            created_at DOUBLE NOT NULL,
            last_used_at DOUBLE NOT NULL,
            ended_at DOUBLE,
            ended_reason TEXT,
            CHECK ((ended_at IS NULL) = (ended_reason IS NULL))
        );
        CREATE UNIQUE INDEX idx_sign_in_one_open ON sign_in (user_id) WHERE ended_at IS NULL;
        CREATE TABLE access_key (
            key_hash BLOB PRIMARY KEY NOT NULL
                CHECK (typeof(key_hash) = 'blob' AND length(key_hash) = 32),
            user_id TEXT NOT NULL REFERENCES account (user_id),
            sign_in_id TEXT NOT NULL REFERENCES sign_in (sign_in_id),
            scope TEXT NOT NULL CHECK (scope IN ('read', 'app_write', 'notification_write')),
            UNIQUE (sign_in_id, scope)
        );
        """)
}
