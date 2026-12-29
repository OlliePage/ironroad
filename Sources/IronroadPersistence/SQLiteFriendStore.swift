import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Who is friends with whom, and the codes still waiting to be used
/// (`docs/superpowers/plans/2026-12-22-next-features/friends.md`).
///
/// A friendship is two rows with one `link_id`, one for each player, made and
/// deleted together. Neither row outlives it, so nothing says who used to be
/// friends. A closed account's rows stay, hidden, in case it is opened again.
public struct SQLiteFriendStore: FriendStore {
    public enum StoreError: Error, Sendable, Equatable {
        /// The account closed after its key was checked.
        case noOpenAccount
    }

    static let mostOpenInvitations = 20

    private let database: IronroadDatabase
    private let liveDecay: Bool
    private let bodyMassResolver: ProjectionBodyMassResolver
    private let makeCode: @Sendable () -> FriendCode

    /// `liveDecay` must match whether `GET /skills` serves the decay forecast
    /// (`decayDigestEnabled`), as for `SQLiteLampStore`, or a friend would see
    /// other levels than the player does.
    public init(database: IronroadDatabase, liveDecay: Bool = false,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        self.init(database: database, liveDecay: liveDecay, bodyMassResolver: bodyMassResolver, makeCode: FriendCode.random)
    }

    init(database: IronroadDatabase, liveDecay: Bool = false,
         bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }, makeCode: @escaping @Sendable () -> FriendCode) {
        self.database = database
        self.liveDecay = liveDecay
        self.bodyMassResolver = bodyMassResolver
        self.makeCode = makeCode
    }

    // MARK: Reading

    public func friends(at date: Date, for user: UserID) async throws -> FriendsPayload {
        try await database.writer.read { db in
            guard let you = try levels(of: user, at: date, in: db) else { throw StoreError.noOpenAccount }
            let friends = try Row.fetchAll(db, sql: """
                SELECT friend_id, link_id, name FROM friendship WHERE user_id = ? ORDER BY made_at, link_id
                """, arguments: [user.rawValue]).compactMap { row in
                try levels(of: UserID(row["friend_id"]), at: date, in: db)
                    .map { FriendPayload(linkID: row["link_id"], name: row["name"], levels: $0) }
            }
            let invitations = try Row.fetchAll(db, sql: """
                SELECT request_id, name, code, expires_at FROM friend_invitation
                WHERE user_id = ? AND expires_at > ? ORDER BY made_at, request_id
                """, arguments: [user.rawValue, date.timeIntervalSince1970]).map { row in
                FriendInvitationPayload(requestID: row["request_id"], name: row["name"], code: row["code"],
                                        expiresAt: Date(timeIntervalSince1970: row["expires_at"]))
            }
            return FriendsPayload(you: you, friends: friends, invitations: invitations)
        }
    }

    /// The one place where a player's levels are read for somebody else. They
    /// are the levels that player's own `GET /skills` shows. Nil for an account
    /// that is closed or is not there.
    private func levels(of user: UserID, at date: Date, in db: Database) throws -> FriendLevels? {
        guard try isOpen(user, in: db) else { return nil }
        let totals = liveDecay
            ? Array(try readDecayedTotals(at: [date], in: db, for: user, bodyMassResolver: bodyMassResolver)[0].values)
            : try readTotals(in: db, for: user)
        return FriendLevels(levelsBySkill: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) }))
    }

    private func isOpen(_ user: UserID, in db: Database) throws -> Bool {
        try Row.fetchOne(db, sql: "SELECT 1 FROM account WHERE user_id = ? AND closed_at IS NULL", arguments: [user.rawValue]) != nil
    }

    // MARK: Inviting

    public func invite(requestID: String, name: String, at date: Date, for user: UserID) async throws -> FriendInviting {
        try await write(at: date, for: user) { db in
            if let kept = try String.fetchOne(db, sql: "SELECT name FROM friend_invitation WHERE user_id = ? AND request_id = ?",
                                              arguments: [user.rawValue, requestID]) {
                return kept == name ? .made : .nameChanged
            }
            let open = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM friend_invitation WHERE user_id = ?", arguments: [user.rawValue]) ?? 0
            guard open < Self.mostOpenInvitations else { return .tooMany }
            // Not one that somebody has used either, or they would seem to be
            // sending it again.
            var code = makeCode()
            while try Row.fetchOne(db, sql: """
                SELECT 1 FROM friend_invitation WHERE code = :code UNION ALL SELECT 1 FROM friendship WHERE accepted_code = :code
                """, arguments: ["code": code.text]) != nil { code = makeCode() }
            try db.execute(sql: """
                INSERT INTO friend_invitation (code, user_id, request_id, name, made_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [code.text, user.rawValue, requestID, name, date.timeIntervalSince1970,
                                 date.timeIntervalSince1970 + FriendCode.life])
            return .made
        }
    }

    public func cancelInvitation(requestID: String, at date: Date, for user: UserID) async throws {
        try await write(at: date, for: user) { db in
            try db.execute(sql: "DELETE FROM friend_invitation WHERE user_id = ? AND request_id = ?", arguments: [user.rawValue, requestID])
        }
    }

    // MARK: Accepting

    public func accept(_ code: FriendCode, name: String, at date: Date, for user: UserID) async throws -> FriendAccepting {
        try await write(at: date, for: user) { db in
            guard let invitation = try Row.fetchOne(db, sql: """
                SELECT user_id, friend_invitation.name FROM friend_invitation JOIN account USING (user_id)
                WHERE code = ? AND closed_at IS NULL
                """, arguments: [code.text]) else {
                // They may be sending it again because the answer was lost.
                let isRepeat = try Row.fetchOne(db, sql: """
                    SELECT 1 FROM friendship JOIN account ON account.user_id = friend_id
                    WHERE friendship.user_id = ? AND accepted_code = ? AND closed_at IS NULL
                    """, arguments: [user.rawValue, code.text]) != nil
                return isRepeat ? .friends : .unknown
            }
            let inviter: String = invitation["user_id"]
            guard inviter != user.rawValue else { return .ownCode }
            try db.execute(sql: "DELETE FROM friend_invitation WHERE code = ?", arguments: [code.text])
            // Two who already are, as when each had invited the other, keep the
            // names they have.
            try db.execute(sql: "UPDATE friendship SET accepted_code = ? WHERE user_id = ? AND friend_id = ?",
                           arguments: [code.text, user.rawValue, inviter])
            guard db.changesCount == 0 else { return .friends }
            let linkID = UUID().uuidString.lowercased()
            let sides: [(user: String, friend: String, name: String, code: String?)] = [
                (inviter, user.rawValue, invitation["name"], nil), (user.rawValue, inviter, name, code.text)
            ]
            for side in sides {
                try db.execute(sql: """
                    INSERT INTO friendship (user_id, friend_id, link_id, name, made_at, accepted_code) VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [side.user, side.friend, linkID, side.name, date.timeIntervalSince1970, side.code])
            }
            return .friends
        }
    }

    // MARK: Friends already made

    public func rename(linkID: String, to name: String, at date: Date, for user: UserID) async throws -> Bool {
        try await write(at: date, for: user) { db in
            try db.execute(sql: "UPDATE friendship SET name = ? WHERE user_id = ? AND link_id = ?",
                           arguments: [name, user.rawValue, linkID])
            return db.changesCount == 1
        }
    }

    public func remove(linkID: String, at date: Date, for user: UserID) async throws {
        try await write(at: date, for: user) { db in
            // Both rows, but only for one of the two.
            try db.execute(sql: """
                DELETE FROM friendship WHERE link_id IN (SELECT link_id FROM friendship WHERE user_id = ? AND link_id = ?)
                """, arguments: [user.rawValue, linkID])
        }
    }

    // MARK: -

    /// Everything a player changes, in one transaction with a check that their
    /// account is still open.
    private func write<T: Sendable>(
        at date: Date, for user: UserID, _ change: @escaping @Sendable (Database) throws -> T
    ) async throws -> T {
        try await database.writer.write { db in
            guard try isOpen(user, in: db) else { throw StoreError.noOpenAccount }
            _ = try Self.forgetOldInvitations(at: date, in: db)
            return try change(db)
        }
    }

    /// Also part of the daily pass (`SQLiteSignInStore.upkeep`).
    static func forgetOldInvitations(at date: Date, in db: Database) throws -> Int {
        try db.execute(sql: "DELETE FROM friend_invitation WHERE expires_at <= ?", arguments: [date.timeIntervalSince1970])
        return db.changesCount
    }
}

/// v103. Friends, and the codes that make them.
func migrateFriends(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE friendship (
            user_id TEXT NOT NULL REFERENCES account (user_id),
            friend_id TEXT NOT NULL REFERENCES account (user_id),
            link_id TEXT NOT NULL CHECK (length(link_id) = 36),
            name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 40),
            made_at DOUBLE NOT NULL,
            accepted_code TEXT UNIQUE CHECK (accepted_code IS NULL OR length(accepted_code) = 8),
            PRIMARY KEY (user_id, friend_id),
            UNIQUE (link_id, user_id),
            CHECK (user_id <> friend_id)
        );
        CREATE INDEX idx_friendship_friend ON friendship (friend_id);
        CREATE TABLE friend_invitation (
            code TEXT PRIMARY KEY NOT NULL CHECK (length(code) = 8),
            user_id TEXT NOT NULL REFERENCES account (user_id),
            request_id TEXT NOT NULL CHECK (length(request_id) = 36),
            name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 40),
            made_at DOUBLE NOT NULL,
            expires_at DOUBLE NOT NULL,
            UNIQUE (user_id, request_id)
        );
        """)
}
