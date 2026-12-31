import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Everybody who plays, their levels, and what each goes by
/// (`docs/product/2026-12-28-friends-everybody.md`).
public struct SQLiteFriendStore: FriendStore {
    public enum StoreError: Error, Sendable, Equatable {
        /// The account closed after its key was checked.
        case noOpenAccount
    }

    private let database: IronroadDatabase
    private let liveDecay: Bool
    private let bodyMassResolver: ProjectionBodyMassResolver

    /// `liveDecay` must match whether `GET /skills` serves the decay forecast
    /// (`decayDigestEnabled`), as for `SQLiteLampStore`, or the others would see
    /// other levels than the player does.
    public init(database: IronroadDatabase, liveDecay: Bool = false,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        self.database = database
        self.liveDecay = liveDecay
        self.bodyMassResolver = bodyMassResolver
    }

    public func friends(at date: Date, for user: UserID) async throws -> FriendsPayload {
        try await database.writer.read { db in
            let players = try everybody(in: db)
            guard let you = players.first(where: { $0.user == user }) else { throw StoreError.noOpenAccount }
            let suggestedName = try you.name == nil
                ? String.fetchOne(db, sql: "SELECT label FROM account WHERE user_id = ?", arguments: [user.rawValue]).flatMap(FriendName.kept)
                : nil
            return try FriendsPayload(
                name: you.name, suggestedName: suggestedName, you: levels(of: user, at: date, in: db),
                friends: players.filter { $0.user != user }.map {
                    try FriendPayload(name: $0.name ?? FriendName.none, levels: levels(of: $0.user, at: date, in: db),
                                      outfit: $0.sharing ? outfit(of: $0.user, in: db) : nil)
                }, yourOutfit: outfit(of: user, in: db), sharingOutfit: you.sharing)
        }
    }

    /// Who sees whom, decided here and nowhere else: everybody who has an account
    /// sees everybody else who has one. While signing in makes accounts
    /// (`SignInMode.open`), whoever can install the app can have one. Whoever is
    /// still waiting is in `join_request` and has no account, and one that was
    /// closed, or is being deleted, says so in `closed_at`.
    private func everybody(in db: Database) throws -> [(user: UserID, name: String?, sharing: Bool)] {
        try Row.fetchAll(db, sql: """
            SELECT user_id, name, visibility IS 'shared' AS sharing FROM account
            LEFT JOIN player_name USING (user_id) LEFT JOIN friend_outfit USING (user_id)
            WHERE closed_at IS NULL ORDER BY joined_at, user_id
            """).map { try (UserID($0["user_id"]), $0["name"], $0["sharing"]) }
    }

    /// Project only the two display columns. Reject anything outside the
    /// catalogue, including a valid item stored in the wrong slot.
    private func outfit(of user: UserID, in db: Database) throws -> FriendOutfit {
        let rows = try Row.fetchAll(db, sql: """
            SELECT worn_slot AS slot, item_id FROM bag_item
            WHERE user_id = :user AND quantity > 0 AND worn_slot IS NOT NULL
            UNION ALL
            SELECT slot, item_id FROM equipment_drop
            WHERE user_id = :user AND equipped_at IS NOT NULL AND discarded_at IS NULL
            """, arguments: ["user": user.rawValue])
        var worn: [String: String] = [:]
        for row in rows {
            let slot: String = row["slot"], id: String = row["item_id"]
            let expected = EquipmentItemID(rawValue: id).map { EquipmentCatalog.item($0).slot.rawValue }
                ?? ItemCatalog.item(ItemID(rawValue: id))?.slot?.rawValue
            if slot == expected { worn[slot] = id }
        }
        return FriendOutfit(worn: worn)
    }

    public func setOutfitSharing(_ shared: Bool, for user: UserID) async throws {
        try await database.writer.write { db in
            guard try everybody(in: db).contains(where: { $0.user == user }) else { throw StoreError.noOpenAccount }
            try db.execute(sql: """
                INSERT INTO friend_outfit (user_id, visibility) VALUES (?, ?)
                ON CONFLICT (user_id) DO UPDATE SET visibility = excluded.visibility
                """, arguments: [user.rawValue, shared ? "shared" : "hidden"])
        }
    }

    /// The levels that this player's own `GET /skills` shows.
    func levels(of user: UserID, at date: Date, in db: Database) throws -> FriendLevels {
        let totals = liveDecay
            ? Array(try readDecayedTotals(at: [date], in: db, for: user, bodyMassResolver: bodyMassResolver)[0].values)
            : try readTotals(in: db, for: user)
        return FriendLevels(levelsBySkill: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) }))
    }

    public func setName(_ name: String, at date: Date, for user: UserID) async throws {
        try await database.writer.write { db in
            guard try everybody(in: db).contains(where: { $0.user == user }) else { throw StoreError.noOpenAccount }
            try db.execute(sql: """
                INSERT INTO player_name (user_id, name, set_at) VALUES (?, ?, ?)
                ON CONFLICT (user_id) DO UPDATE SET name = excluded.name, set_at = excluded.set_at
                """, arguments: [user.rawValue, name, date.timeIntervalSince1970])
        }
    }
}

/// No row means private. A player can choose this before choosing a name.
func migrateFriendOutfits(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE friend_outfit (
            user_id TEXT PRIMARY KEY NOT NULL REFERENCES account (user_id),
            visibility TEXT NOT NULL CHECK (visibility IN ('hidden', 'shared'))
        )
        """)
}

/// v103. What each player goes by, which everybody else who plays can see. They
/// chose it, unlike `account.label`, which is Ollie's own note of who it is.
func migratePlayerNames(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE player_name (
            user_id TEXT PRIMARY KEY NOT NULL REFERENCES account (user_id),
            name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 40),
            set_at DOUBLE NOT NULL
        );
        """)
}
