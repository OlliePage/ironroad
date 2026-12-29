import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Every player's sign-ins, and the fingerprints of the keys that go with the
/// open ones. Rules and reasons are in
/// `docs/superpowers/specs/2026-12-22-sign-in-design.md`, sections 2 and 3.
///
/// A player has one open sign-in at most on each kind of device
/// (`SignInDevice`). When it ends its keys are deleted, so there is no such
/// thing here as a key that no longer works. Their Watch's key goes the same way
/// (`SQLiteWatchKeyStore`).
public struct SQLiteSignInStore: SignInStore {
    public enum BeginError: Error, Sendable, Equatable {
        case noOpenAccount
    }

    private static let day: TimeInterval = 24 * 60 * 60
    private static let longestUnused = 180 * day
    private static let longestLife = 365 * day
    private static let longestWaitToJoin = 14 * day
    private static let mostWaiting = 20
    /// Each account costs the server work every day, so a flood of them must end
    /// by itself. Far more than have ever joined in a day.
    public static let mostNewInADay = 50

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

    /// False of a database that an older server used last.
    static func keepsDevices(in db: Database) throws -> Bool {
        try db.tableExists("sign_in") && db.columns(in: "sign_in").contains { $0.name == "device" } && db.tableExists("hevy_connection")
    }

    // MARK: Beginning and ending

    /// Signs a player in, in place of any sign-in they have open on that kind of
    /// device. The keys can never be read again: only their fingerprints are kept.
    public func begin(for user: UserID, on device: SignInDevice = .iPhone, at date: Date) async throws -> SignInKeys {
        try await database.writer.write { db in try Self.begin(for: user, on: device, at: date, in: db).keys }
    }

    /// A Watch's own sign-in. It has no key that opens everything the iPhone's does.
    public func beginOnWatch(for user: UserID, at date: Date) async throws -> DeviceKeys {
        try await database.writer.write { db in try Self.beginOnWatch(for: user, at: date, in: db) }
    }

    static func beginOnWatch(for user: UserID, at date: Date, in db: Database) throws -> DeviceKeys {
        let (id, keys) = try begin(for: user, on: .watch, at: date, in: db)
        let changes = WatchKey()
        try SQLiteWatchKeyStore.keep(changes, for: user, madeBy: PersonalKey.fingerprint(of: keys.read.text), signInID: id,
                                     isOwn: true, at: date, in: db)
        return .watch(read: keys.read, notificationWrite: keys.notificationWrite, changes: changes)
    }

    /// The same inside a caller's transaction, so that a sign-in and what comes
    /// with it happen together or not at all.
    static func begin(for user: UserID, on device: SignInDevice, at date: Date, in db: Database) throws -> (id: String, keys: SignInKeys) {
        guard try Row.fetchOne(db, sql: "SELECT 1 FROM account WHERE user_id = ? AND closed_at IS NULL",
                               arguments: [user.rawValue]) != nil else { throw BeginError.noOpenAccount }
        if let earlier = try String.fetchOne(db, sql: """
            SELECT sign_in_id FROM sign_in WHERE user_id = ? AND device = ? AND ended_at IS NULL
            """, arguments: [user.rawValue, device.rawValue]) {
            try endOne(earlier, for: user, because: .replaced, at: date, in: db)
        }
        // An iPhone's sign-in also takes over from the shared keys: whatever they
        // registered goes off, and a Watch key made with one ends. An iPad's
        // leaves them, because the iPhone may still be on a setup code.
        if device == .iPhone {
            try SQLiteDevicePushRegistrationStore.switchOff(.withSharedKey, for: user, at: date, in: db)
            try db.execute(sql: "DELETE FROM watch_key WHERE user_id = ? AND sign_in_id IS NULL", arguments: [user.rawValue])
        }

        let id = UUID().uuidString.lowercased()
        let keys = SignInKeys()
        try db.execute(sql: "INSERT INTO sign_in (sign_in_id, user_id, device, created_at, last_used_at) VALUES (?, ?, ?, ?, ?)",
            arguments: [id, user.rawValue, device.rawValue, date.timeIntervalSince1970, date.timeIntervalSince1970])
        for (scope, key) in keys.byScope where device != .watch || scope != .appWrite {
            try db.execute(sql: "INSERT INTO access_key (key_hash, user_id, sign_in_id, scope) VALUES (?, ?, ?, ?)",
                arguments: [PersonalKey.fingerprint(of: key.text), user.rawValue, id, scope.stored])
        }
        return (id, keys)
    }

    /// Ends a player's sign-in on one device, with its keys, its notifications
    /// and the Watch key it made, or all of theirs.
    ///
    /// - Parameter signInID: Ends that one or none. A sign-out that arrives late
    ///   must not end the sign-in that has taken its place. Nil ends every one.
    /// - Returns: Whether there was one to end.
    @discardableResult
    public func end(_ signInID: String? = nil, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool {
        try await database.writer.write { db in
            guard let signInID else { return try Self.endAll(for: user, because: reason, at: date, in: db) }
            guard try Self.open(for: user, in: db).contains(signInID) else { return false }
            try Self.endOne(signInID, for: user, because: reason, at: date, in: db)
            return true
        }
    }

    public func endWatch(_ signInID: String, for user: UserID, because reason: SignInEnd, at date: Date) async throws -> Bool {
        try await database.writer.write { db in
            guard try Row.fetchOne(db, sql: """
                SELECT 1 FROM sign_in WHERE sign_in_id = ? AND user_id = ? AND device = ? AND ended_at IS NULL
                """, arguments: [signInID, user.rawValue, SignInDevice.watch.rawValue]) != nil else { return false }
            try Self.endOne(signInID, for: user, because: reason, at: date, in: db)
            return true
        }
    }

    private static func open(for user: UserID, in db: Database) throws -> [String] {
        try String.fetchAll(db, sql: "SELECT sign_in_id FROM sign_in WHERE user_id = ? AND ended_at IS NULL", arguments: [user.rawValue])
    }

    /// Signs the player out everywhere. Every device goes off and the Watch's key
    /// ends even when none was open: a shared key may have made them.
    @discardableResult
    static func endAll(for user: UserID, because reason: SignInEnd, at date: Date, in db: Database) throws -> Bool {
        let open = try open(for: user, in: db)
        for id in open { try endOne(id, for: user, because: reason, at: date, in: db) }
        try SQLiteDevicePushRegistrationStore.switchOff(.any, for: user, at: date, in: db)
        try db.execute(sql: "DELETE FROM watch_key WHERE user_id = ?", arguments: [user.rawValue])
        return !open.isEmpty
    }

    static func endOne(_ id: String, for user: UserID, because reason: SignInEnd, at date: Date, in db: Database) throws {
        try SQLiteDevicePushRegistrationStore.switchOff(.with(signInID: id), for: user, at: date, in: db)
        // One made with a shared key goes with no sign-in, so this leaves it: the
        // iPhone may have gone back to a setup code since.
        try db.execute(sql: "DELETE FROM watch_key WHERE user_id = ? AND sign_in_id = ?", arguments: [user.rawValue, id])
        try db.execute(sql: "DELETE FROM access_key WHERE sign_in_id = ? AND user_id = ?", arguments: [id, user.rawValue])
        try db.execute(sql: "UPDATE sign_in SET ended_at = ?, ended_reason = ? WHERE sign_in_id = ? AND user_id = ?",
            arguments: [date.timeIntervalSince1970, reason.rawValue, id, user.rawValue])
    }

    // MARK: SignInStore

    public func players() async throws -> [UserID] {
        try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT user_id FROM account WHERE closed_at IS NULL ORDER BY joined_at, user_id").map { try UserID($0) }
        }
    }

    public func signIn(
        with subject: AppleSubject, on device: SignInDevice, through door: SignInDoor, at date: Date
    ) async throws -> SignInOutcome {
        try await database.writer.write { db in
            if let account = try Row.fetchOne(db, sql: """
                SELECT user_id, local_tag FROM account WHERE apple_subject = ? AND closed_at IS NULL
                """, arguments: [subject.value]) {
                let user = try UserID(account["user_id"])
                if case .ownerOnly = door, user != .owner { return .notOpenYet(user) }
                return .signedIn(user, accountTag: account["local_tag"], keys: try Self.keys(for: user, on: device, at: date, in: db))
            }
            if case .anybody = door {
                let made = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM account WHERE joined_at > ? AND user_id <> ?",
                    arguments: [date.timeIntervalSince1970 - Self.day, UserID.owner.rawValue]) ?? 0
                guard made < Self.mostNewInADay else { return .tooManyNew }
                // They may have asked while others still had to be let in.
                try db.execute(sql: "DELETE FROM join_request WHERE apple_subject = ?", arguments: [subject.value])
                let new = try Self.makeAccount(for: subject.value, label: nil, at: date, in: db)
                return .joined(new.user, accountTag: new.tag, keys: try Self.keys(for: new.user, on: device, at: date, in: db))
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

    private static func keys(for user: UserID, on device: SignInDevice, at date: Date, in db: Database) throws -> DeviceKeys {
        device == .watch
            ? try beginOnWatch(for: user, at: date, in: db)
            : .phone(try begin(for: user, on: device, at: date, in: db).keys)
    }

    /// An account of its own for an Apple Account that has none, with all that a
    /// player starts with.
    static func makeAccount(
        for subject: String, label: String?, at date: Date, in db: Database
    ) throws -> (user: UserID, tag: String) {
        let user = try UserID(UUID().uuidString.lowercased())
        let tag = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        let now = date.timeIntervalSince1970
        try db.execute(sql: """
            INSERT INTO account (user_id, local_tag, label, apple_subject, apple_linked_at, joined_at) VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, tag, label, subject, now, now])
        try provisionDefaultNotificationPreferences(for: user, at: date, in: db)
        try insertDecaySpeed(.initial, startingAt: date, in: db, for: user)
        return (user, tag)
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
                SELECT sign_in_id, user_id, created_at <= :begunBy AS is_year_old FROM sign_in WHERE ended_at IS NULL AND \(Self.hasRunOut)
                """, arguments: Self.limits(at: date))
            for row in due {
                try Self.endOne(row["sign_in_id"], for: UserID(row["user_id"]), because: row["is_year_old"] ? .expired : .unused,
                                at: date, in: db)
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

/// v102. An iPhone, an iPad and a Watch signed in side by side (Ollie, 28
/// December 2026), each with its own notifications. A Watch's own key stands
/// beside the one its iPhone asks for, so neither ends the other. Every sign-in from before was an iPhone's,
/// and every registration a shared key's. No CHECK; see `MigrationPortabilityTests`.
func migrateSignInDevices(in db: Database) throws {
    try db.execute(sql: """
        ALTER TABLE sign_in ADD COLUMN device TEXT NOT NULL DEFAULT 'iphone';
        DROP INDEX idx_sign_in_one_open;
        CREATE UNIQUE INDEX idx_sign_in_one_open_on_device ON sign_in (user_id, device) WHERE ended_at IS NULL;
        ALTER TABLE device_push_registration ADD COLUMN sign_in_id TEXT;
        """)
    try db.execute(sql: """
        CREATE TABLE watch_key_v102 (
            key_hash BLOB PRIMARY KEY NOT NULL
                CHECK (typeof(key_hash) = 'blob' AND length(key_hash) = 32),
            user_id TEXT NOT NULL REFERENCES account (user_id),
            made_by BLOB NOT NULL
                CHECK (typeof(made_by) = 'blob' AND length(made_by) = 32),
            sign_in_id TEXT REFERENCES sign_in (sign_in_id),
            is_own INTEGER NOT NULL DEFAULT 0 CHECK (is_own IN (0, 1)),
            created_at DOUBLE NOT NULL,
            last_used_at DOUBLE,
            CHECK (is_own = 0 OR sign_in_id IS NOT NULL),
            UNIQUE (user_id, is_own)
        );
        INSERT INTO watch_key_v102 (key_hash, user_id, made_by, sign_in_id, created_at, last_used_at)
            SELECT key_hash, user_id, made_by, sign_in_id, created_at, last_used_at FROM watch_key;
        DROP TABLE watch_key;
        ALTER TABLE watch_key_v102 RENAME TO watch_key;
        """)
}
