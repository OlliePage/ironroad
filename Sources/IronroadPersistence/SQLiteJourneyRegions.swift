import Foundation
import GRDB
import IronroadCore

/// `wd-region-tiers`: the region a player's beaten boss opened, one row for
/// each, never changed afterwards. No row means the Lowlands, index 0. A row
/// keeps everything the region was made from beside what came out, so a later
/// build can still make it again and compare (the world contract, 8.3).
///
/// `fight.region_id` is where a fight was opened, NULL on every one from
/// before this: there was only one region then, the Lowlands. Additive column,
/// no CHECK; see `MigrationPortabilityTests`.
func migrateJourneyRegions(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE journey_region (
            user_id TEXT NOT NULL,
            region_index INTEGER NOT NULL CHECK (region_index >= 1),
            region_id TEXT NOT NULL CHECK (length(region_id) > 0),
            fight_id INTEGER NOT NULL REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
            generator_version TEXT NOT NULL,
            seed TEXT NOT NULL CHECK (length(seed) = 16),
            levels_json TEXT NOT NULL,
            params_json TEXT NOT NULL,
            document_json TEXT NOT NULL,
            document_sha256 TEXT NOT NULL CHECK (length(document_sha256) = 64),
            opened_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, region_index),
            UNIQUE (user_id, region_id)
        )
        """)
    try db.execute(sql: "ALTER TABLE fight ADD COLUMN region_id TEXT")
}

/// `wd-shortcuts`: the stops a walk went round, as a JSON list of legs, so that
/// its row alone says what it came to. NULL on one that kept to the road, as
/// every walk from before this did. Additive column, no CHECK; see
/// `MigrationPortabilityTests`.
func migrateJourneyShortcuts(in db: Database) throws {
    try db.execute(sql: "ALTER TABLE journey_spend ADD COLUMN skipped_legs TEXT")
}

/// `wd-route-forks`: the way a walk took at each fork it was the first into, as
/// a JSON list of ids (`JourneyRegionPayload.Way`). The log is the only place it
/// is kept: which way is closed is worked out from it, as the traveller's place
/// is, and no row is ever changed, so nothing opens one again. NULL on a walk
/// that decided nothing, and on every one from before this: a walk through a
/// fork that names no way was on the main road. Additive column, no CHECK; see
/// `MigrationPortabilityTests`.
func migrateJourneyForks(in db: Database) throws {
    try db.execute(sql: "ALTER TABLE journey_spend ADD COLUMN ways TEXT")
}

/// The road a player is on now.
struct JourneyRoad: Sendable {
    /// Nil in the Lowlands, whose stops every phone knows.
    let opened: OpenedRegion?
    /// This road's own stops, boss and price.
    let constants: Journey.Constants
    let document: JourneyRegionDocumentKey
    private let lowlands: Journey.Constants

    init(_ opened: OpenedRegion?, lowlands: Journey.Constants, document: JourneyRegionDocumentKey) {
        self.opened = opened
        constants = opened?.constants(from: lowlands) ?? lowlands
        self.document = document
        self.lowlands = lowlands
    }

    var regionID: String { opened?.id ?? SQLiteJourneyStore.firstRegionID }
    var region: JourneyRegionPayload? { opened?.payload }
    var boss: SpeciesID? { constants.regionBoss(for: regionID) }

    /// This road once a walk to `leg` has gone by `ways`, or nil when there is
    /// no such walk: one is not named, or is closed, or was never there.
    func taking(_ ways: [String], to leg: Int) -> JourneyRoad? {
        guard let opened else { return ways.isEmpty ? self : nil }
        return opened.taking(ways, to: leg).map { JourneyRoad($0, lowlands: lowlands, document: document) }
    }

    /// With the gates on its short cuts as a player's best levels leave them.
    func opened(by peakLevels: [Skill: Int]) -> JourneyRoad {
        JourneyRoad(opened?.opened(by: peakLevels), lowlands: lowlands, document: document)
    }
}

/// Which region each player is in, and what opens the next. `SQLiteFightStore`
/// and `SQLiteJourneyStore` both ask this, so they cannot disagree.
struct SQLiteJourneyRegions: Sendable {
    /// `IRONROAD_REGION_TIERS`. While it is off everybody is in the Lowlands,
    /// even a player who has opened another region, and nothing opens.
    let enabled: Bool
    /// The Lowlands' own numbers.
    let constants: Journey.Constants
    /// Makes a region. A test puts its own here, to do something meanwhile.
    var make: @Sendable (_ index: Int, _ user: UserID, _ levels: [Skill: Int]) async throws -> WorldRegion = {
        try await WorldRegionOpening.regionInTurns(index: $0, for: $1, levels: $2)
    }

    func current(_ db: Database, for user: UserID) throws -> JourneyRoad {
        try latest(db, for: user).map { try road($0, db, for: user) } ?? lowlands
    }

    /// Every road the player has been let onto, in order.
    func roads(_ db: Database, for user: UserID) throws -> [JourneyRoad] {
        guard enabled else { return [lowlands] }
        return try [lowlands] + Row.fetchAll(
            db, sql: "SELECT * FROM journey_region WHERE user_id = ? ORDER BY region_index", arguments: [user.rawValue]
        ).map { try road($0, db, for: user) }
    }

    /// The document of the region the player is in, as it was stored.
    func document(_ db: Database, for user: UserID) throws -> String {
        guard let row = try latest(db, for: user) else { return text(WorldRegion.lowlands.document) }
        return row["document_json"]
    }

    private func latest(_ db: Database, for user: UserID) throws -> Row? {
        guard enabled else { return nil }
        return try Row.fetchOne(
            db, sql: "SELECT * FROM journey_region WHERE user_id = ? ORDER BY region_index DESC LIMIT 1",
            arguments: [user.rawValue]
        )
    }

    private var lowlands: JourneyRoad {
        JourneyRoad(nil, lowlands: constants, document: Self.lowlandsKey)
    }

    private static let lowlandsKey = WorldRegion.lowlands.documentKey

    /// With every way its player's walks have closed left out, so that nothing
    /// that reads a road can find what was on one.
    private func road(_ row: Row, _ db: Database, for user: UserID) throws -> JourneyRoad {
        var opened = try OpenedRegion(document: WorldJSON.parse(row["document_json"]))
        if opened.payload.forks != nil {
            let walks = try journeyWalks(db, in: opened.id, for: user)
            opened = opened.walked(
                to: walks.map(\.toLeg).max() ?? Journey.entranceLeg, by: Set(walks.flatMap(\.ways)))
        }
        return JourneyRoad(
            opened, lowlands: constants,
            document: JourneyRegionDocumentKey(
                seed: row["seed"], generatorVersion: row["generator_version"], sha256: row["document_sha256"])
        )
    }

    /// `current`, with the gates on its short cuts as this player finds them.
    func walkable(_ db: Database, for user: UserID) throws -> JourneyRoad {
        let road = try current(db, for: user)
        guard road.region?.shortcuts != nil else { return road }
        let totals = try readTotals(in: db, for: user)
        return road.opened(by: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.peakLevel) }))
    }

    /// Every region the player has finished, oldest first: each ended with the
    /// win that opened the one after it. Nil while no region ever ends.
    func archive(_ db: Database, for user: UserID) throws -> [JourneyArchivedRegionPayload]? {
        guard enabled else { return nil }
        let wins = try Row.fetchAll(
            db,
            sql: """
                SELECT fight.species_id, fight.submitted_at
                FROM journey_region opened JOIN fight ON fight.id = opened.fight_id
                WHERE opened.user_id = ? ORDER BY opened.region_index
                """,
            arguments: [user.rawValue]
        )
        guard !wins.isEmpty else { return [] }
        let lost = try lostInFights(db, for: user)
        // The road the player is on now has no win yet, and falls away here.
        return zip(try roads(db, for: user), wins).map { road, win in
            JourneyArchivedRegionPayload(
                index: road.region?.index ?? 0, regionID: road.regionID, name: road.region?.name,
                bossSpeciesID: win["species_id"], endedAt: Date(timeIntervalSince1970: win["submitted_at"]),
                legs: max(0, (road.constants.regionLegCount(for: road.regionID) ?? 0) - 1),
                lost: lost[road.regionID] ?? []
            )
        }
    }

    /// What each region has kept of the player's: everything dropped there but
    /// what was picked up, which is what had not rotted by then (`PileRot`).
    private func lostInFights(_ db: Database, for user: UserID) throws -> [String: [ItemStack]] {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT pile.fight_id, pile.item_id, pile.quantity, pile.dropped_at, pile.recovered_at,
                    COALESCE(fight.region_id, ?) AS region_id
                FROM pile_item pile JOIN fight ON fight.id = pile.fight_id
                WHERE pile.user_id = ? ORDER BY pile.dropped_at, pile.id
                """,
            arguments: [SQLiteJourneyStore.firstRegionID, user.rawValue]
        )
        let pauses = try rawPauseIntervals(in: db, for: user)
        var lost: [String: [ItemStack]] = [:]
        let piles = Dictionary(grouping: rows) { row -> Int64 in row["fight_id"] }
        for (_, pile) in piles.sorted(by: { $0.key < $1.key }) {
            let regionID: String = pile[0]["region_id"], droppedAt: Double = pile[0]["dropped_at"]
            let recoveredAt: Double? = pile[0]["recovered_at"]
            let dropped = pile.map { ItemStack(itemID: ItemID(rawValue: $0["item_id"]), quantity: $0["quantity"]) }
            var saved: [ItemID: Int] = [:]
            if let recoveredAt {
                let pickedUp = Date(timeIntervalSince1970: recoveredAt)
                let left = PileRot.remaining(
                    dropped: dropped, droppedAt: Date(timeIntervalSince1970: droppedAt), now: pickedUp,
                    pauses: SkillDecay.effectiveIntervals(pauses, rules: .default, now: pickedUp))
                for stack in left { saved[stack.itemID, default: 0] += stack.quantity }
            }
            var region = lost[regionID] ?? []
            for stack in dropped {
                let kept = min(stack.quantity, saved[stack.itemID] ?? 0)
                saved[stack.itemID, default: 0] -= kept
                guard stack.quantity > kept else { continue }
                if let known = region.firstIndex(where: { $0.itemID == stack.itemID }) {
                    region[known] = ItemStack(itemID: stack.itemID, quantity: region[known].quantity + stack.quantity - kept)
                } else {
                    region.append(ItemStack(itemID: stack.itemID, quantity: stack.quantity - kept))
                }
            }
            lost[regionID] = region
        }
        return lost
    }

    enum Opening: Sendable {
        case opened, notOwed
        /// No seed gave a road. The player keeps the win, and the next start of
        /// the server tries again.
        case notMade
    }

    /// A region that a win has earned and that is not there yet. Everything it
    /// is made from is as it was at the win, so it comes out the same whoever
    /// makes it, and whenever.
    struct Owed: Sendable {
        let index: Int
        /// The fight that was won.
        let win: Int64
        let wonAt: Double
        let levels: [Skill: Int]
    }

    /// Holds one rule: once the boss of the player's region is dead, the next
    /// region is there or is owed.
    func owed(_ db: Database, to user: UserID) throws -> Owed? {
        guard enabled, try hasBeatenABoss(db, for: user) else { return nil }
        let road = try current(db, for: user)
        guard let boss = road.boss,
              let win = try fightWon(db, against: boss, in: road.regionID, for: user),
              let wonAt = try Double.fetchOne(
                  db, sql: "SELECT submitted_at FROM fight WHERE id = ? AND user_id = ?", arguments: [win, user.rawValue])
        else { return nil }
        return Owed(
            index: (road.region?.index ?? 0) + 1, win: win, wonAt: wonAt,
            levels: try readWorldTraining(in: db, for: user, at: Date(timeIntervalSince1970: wonAt)))
    }

    /// Whether any boss has fallen in the region the player is in. Asked before
    /// every look at the road, so it reads no region's document.
    private func hasBeatenABoss(_ db: Database, for user: UserID) throws -> Bool {
        try String.fetchAll(
            db,
            sql: """
                SELECT DISTINCT species_id FROM fight
                WHERE user_id = :user AND outcome = 'won' AND COALESCE(region_id, :first) = COALESCE((
                    SELECT region_id FROM journey_region WHERE user_id = :user ORDER BY region_index DESC LIMIT 1
                ), :first)
                """,
            arguments: ["user": user.rawValue, "first": SQLiteJourneyStore.firstRegionID]
        ).contains { SpeciesRegistry.species(SpeciesID(rawValue: $0))?.isBoss == true }
    }

    /// Makes the region the player is owed, if there is one, and stores it. It is
    /// made between two turns at the database, never inside one, so that nobody
    /// else's save waits for it.
    @discardableResult
    func openNext(in database: IronroadDatabase, for user: UserID) async throws -> Opening {
        guard enabled, let owed = try await database.writer.read({ db in try self.owed(db, to: user) }) else { return .notOwed }
        return try await database.regionsBeingMade.opening(for: user, win: owed.win) {
            guard let region = try? await make(owed.index, user, owed.levels) else { return .notMade }
            return try await database.writer.write { db in
                try store(region, for: owed, in: db, of: user) ? .opened : .notOwed
            }
        }
    }

    /// False when it is no longer owed: another device got there first.
    func store(_ region: WorldRegion, for owed: Owed, in db: Database, of user: UserID) throws -> Bool {
        guard try self.owed(db, to: user)?.win == owed.win else { return false }
        let document = region.document
        try db.execute(
            sql: """
                INSERT INTO journey_region
                    (user_id, region_index, region_id, fight_id, generator_version, seed,
                     levels_json, params_json, document_json, document_sha256, opened_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, owed.index, region.id, owed.win, region.generator, region.seed,
                text(document["levels"]), text(document["params"]), text(document),
                document.canonicalSHA256, owed.wonAt
            ]
        )
        return true
    }

    /// Opens what wins from before the switch went on have earned, and whatever
    /// a server that stopped had not made, one player after another.
    func openEarned(in database: IronroadDatabase) async throws -> (opened: Int, failed: Int) {
        guard enabled else { return (0, 0) }
        let winners = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT user_id FROM fight WHERE outcome = 'won'").map { try UserID($0) }
        }
        var (opened, failed) = (0, 0)
        for winner in winners {
            switch try await openNext(in: database, for: winner) {
            case .opened: opened += 1
            case .notMade: failed += 1
            case .notOwed: break
            }
        }
        return (opened, failed)
    }

    private func text(_ json: WorldJSON?) -> String {
        String(decoding: (json ?? .null).canonicalBytes, as: UTF8.self)
    }
}

/// The first fight the player won against `species` in a region, or anywhere
/// when `regionID` is nil. A knock-out or a Flee is no win, so it leaves the
/// creature standing. `before` leaves out a fight opened then or later.
func fightWon(
    _ db: Database, against species: SpeciesID, in regionID: String?, before: Double? = nil, for user: UserID
) throws -> Int64? {
    try Int64.fetchOne(
        db,
        sql: """
            SELECT id FROM fight
            WHERE user_id = ? AND species_id = ? AND outcome = 'won'
                AND (? IS NULL OR COALESCE(region_id, ?) = ?) AND (? IS NULL OR opened_at < ?)
            ORDER BY id LIMIT 1
            """,
        arguments: [
            user.rawValue, species.rawValue, regionID, SQLiteJourneyStore.firstRegionID, regionID, before, before
        ]
    )
}

/// The regions being made at this moment, one a player at the most. Whoever asks
/// for one that is under way waits for that one. The making belongs to nobody's
/// request, so a phone that gives up waiting does not stop it.
actor RegionsBeingMade {
    private var making: [UserID: Task<SQLiteJourneyRegions.Opening, any Error>] = [:]
    /// Wins that no seed gave a road for. Trying them all again at every look at
    /// the road would only cost everybody else.
    private var refused: Set<Int64> = []

    func opening(
        for user: UserID, win: Int64, _ make: @escaping @Sendable () async throws -> SQLiteJourneyRegions.Opening
    ) async throws -> SQLiteJourneyRegions.Opening {
        guard !refused.contains(win) else { return .notMade }
        if let underWay = making[user] { return try await underWay.value }
        let task = Task.detached { try await make() }
        making[user] = task
        defer { making[user] = nil }
        let opening = try await task.value
        if opening == .notMade { refused.insert(win) }
        return opening
    }
}
