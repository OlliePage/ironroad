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

/// The road a player is on now.
struct JourneyRoad: Sendable {
    let regionID: String
    /// This road's own stops, boss and price.
    let constants: Journey.Constants
    /// Nil in the Lowlands, which every phone can draw already.
    var region: JourneyRegionPayload?

    var boss: SpeciesID? { constants.regionBoss(for: regionID) }
}

/// Which region each player is in, and what opens the next. `SQLiteFightStore`
/// and `SQLiteJourneyStore` both ask this, so they cannot disagree.
struct SQLiteJourneyRegions: Sendable {
    /// `IRONROAD_REGION_TIERS`. While it is off everybody is in the Lowlands,
    /// even a player who has opened another region, and nothing opens.
    let enabled: Bool
    /// The Lowlands' own numbers.
    let constants: Journey.Constants

    func current(_ db: Database, for user: UserID) throws -> JourneyRoad {
        guard enabled, let document = try String.fetchOne(
            db,
            sql: """
                SELECT document_json FROM journey_region
                WHERE user_id = ? ORDER BY region_index DESC LIMIT 1
                """,
            arguments: [user.rawValue]
        ) else {
            return JourneyRoad(regionID: SQLiteJourneyStore.firstRegionID, constants: constants, region: nil)
        }
        let opened = try OpenedRegion(document: WorldJSON.parse(document))
        return JourneyRoad(
            regionID: opened.id, constants: opened.constants(from: constants), region: opened.payload
        )
    }

    /// `current`, with the gates on its short cuts as this player finds them.
    func walkable(_ db: Database, for user: UserID) throws -> JourneyRoad {
        var road = try current(db, for: user)
        guard road.region?.shortcuts != nil else { return road }
        let totals = try readTotals(in: db, for: user)
        road.region = road.region?.opened(by: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.peakLevel) }))
        return road
    }

    /// Every region the player has finished, oldest first: each ended with the
    /// win that opened the one after it. Nil while no region ever ends.
    func archive(_ db: Database, for user: UserID) throws -> [JourneyArchivedRegionPayload]? {
        guard enabled else { return nil }
        var ended: (id: String, name: String?) = (SQLiteJourneyStore.firstRegionID, nil)
        return try Row.fetchAll(
            db,
            sql: """
                SELECT opened.region_index, opened.region_id, json_extract(opened.document_json, '$.name') AS name,
                    fight.species_id, fight.submitted_at
                FROM journey_region opened JOIN fight ON fight.id = opened.fight_id
                WHERE opened.user_id = ? ORDER BY opened.region_index
                """,
            arguments: [user.rawValue]
        ).map { row in
            let next: Int = row["region_index"]
            defer { ended = (row["region_id"], row["name"]) }
            return JourneyArchivedRegionPayload(
                index: next - 1, regionID: ended.id, name: ended.name, bossSpeciesID: row["species_id"],
                endedAt: Date(timeIntervalSince1970: row["submitted_at"])
            )
        }
    }

    enum Opening {
        case opened, notEarned
        /// Every seed was refused. The player keeps the win that asked for the
        /// region, and `openEarned` tries again.
        case notMade
    }

    /// Holds one rule: once the boss of the player's region is dead, the next
    /// region is there.
    @discardableResult
    func openNextIfEarned(_ db: Database, at date: Date, for user: UserID) throws -> Opening {
        guard enabled else { return .notEarned }
        let road = try current(db, for: user)
        guard let boss = road.boss,
              let win = try fightWon(db, against: boss, in: road.regionID, for: user) else { return .notEarned }

        let index = (road.region?.index ?? 0) + 1
        let levels = Dictionary(uniqueKeysWithValues: try readTotals(in: db, for: user).map { ($0.skill, $0.level) })
        guard let region = try? WorldRegionOpening.region(index: index, for: user, levels: levels) else { return .notMade }
        let document = region.document
        try db.execute(
            sql: """
                INSERT INTO journey_region
                    (user_id, region_index, region_id, fight_id, generator_version, seed,
                     levels_json, params_json, document_json, document_sha256, opened_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, index, region.id, win, region.generator, region.seed,
                text(document["levels"]), text(document["params"]), text(document),
                document.canonicalSHA256, date.timeIntervalSince1970
            ]
        )
        return .opened
    }

    /// Opens what wins from before the switch went on have earned, and anything
    /// that could not be made at the time.
    func openEarned(_ db: Database, at date: Date) throws -> (opened: Int, failed: Int) {
        guard enabled else { return (0, 0) }
        let winners = try String.fetchAll(db, sql: "SELECT DISTINCT user_id FROM fight WHERE outcome = 'won'")
        let openings = try winners.map { try openNextIfEarned(db, at: date, for: UserID($0)) }
        return (openings.count { $0 == .opened }, openings.count { $0 == .notMade })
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
