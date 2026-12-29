import Foundation
import GRDB
import IronroadServer
import Testing

@testable import IronroadCore
@testable import IronroadPersistence

/// `fi-progression-loot-sources`: a win may leave a piece of an outfit, once
/// for each creature the road put in front of the player.
@Suite("Outfit pieces from fights")
struct FightGearPersistenceTests {
    private static let start = Date(timeIntervalSince1970: 1_788_270_000)
    private static func minute(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private let database: IronroadDatabase

    init() throws { database = try IronroadDatabase.inMemory() }

    private func makeStore(outfits: OutfitLadder? = .live, roll: Double = 0) -> SQLiteFightStore {
        SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database), outfits: outfits,
                         gearRoll: { roll })
    }

    /// A walk already paid for.
    private func walk(_ ordinal: Int64, from: Int, to: Int, at minute: Double, for user: UserID = .owner) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO journey_spend (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
                VALUES (?, ?, 'lowlands', ?, ?, ?, ?)
                """, arguments: [user.rawValue, ordinal, from, to, to - from, Self.minute(minute).timeIntervalSince1970])
        }
    }

    private struct Win {
        /// What the phone's own log says fell, and what the server gave.
        let played: [ItemStack]
        let left: [ItemStack]
        var pieces: [ItemID] { left.map(\.itemID).filter(OutfitLadder.live.itemIDs.contains) }
    }

    private struct NotWon: Error {}

    private func win(
        _ species: SpeciesID = "moor_bandit", onLeg leg: Int? = nil, seed: UInt64 = 8, at minute: Double,
        for user: UserID = .owner, in store: SQLiteFightStore
    ) async throws -> Win {
        guard case .opened(let ticket) = try await store.open(
            speciesID: species, onLeg: leg, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: seed, at: Self.minute(minute),
            for: user
        ) else { throw NotWon() }
        let fight = try SQLiteFightStoreTests.play(ticket), fingerprint = try fight.log.fingerprint()
        let answer = try await store.finish(
            fightID: ticket.fightID, plays: fight.plays, fingerprint: fingerprint, at: Self.minute(minute + 0.5), for: user)
        guard case .won(let played) = fight.log.outcome, case .accepted(let result) = answer,
              case .won(let left) = result.outcome else { throw NotWon() }
        // A lost answer asked for again is the same one, and nothing is paid twice.
        #expect(try await store.finish(
            fightID: ticket.fightID, plays: fight.plays, fingerprint: fingerprint, at: Self.minute(minute + 0.6), for: user) == answer)
        #expect(try await store.bag(for: user) == result.bag)
        return Win(played: played, left: left)
    }

    @Test("Each creature a walk meets leaves a piece at most once, and another walk is another chance")
    func oncePerCreature() async throws {
        let fights = makeStore(), friend = try UserID("friend")
        try await walk(1, from: 0, to: 8, at: 0)
        try await walk(1, from: 0, to: 8, at: 0, for: friend)

        // The den, the den again, and the bandit that stepped out on leg 7.
        #expect(try await win(onLeg: 8, at: 1, in: fights).pieces == ["leather_hood"])
        #expect(try await win(onLeg: 8, at: 3, in: fights).pieces == [])
        #expect(try await win(onLeg: 7, at: 5, in: fights).pieces == ["leather_hood"])
        #expect(try await win(onLeg: 7, at: 7, in: fights).pieces == [])
        // Nobody else's win uses up a player's own.
        #expect(try await win(onLeg: 8, at: 9, for: friend, in: fights).pieces == ["leather_hood"])

        // The road back to the den after a knock-out is a walk of its own.
        try await walk(2, from: 2, to: 8, at: 20)
        #expect(try await win(onLeg: 8, at: 21, in: fights).pieces == ["leather_hood"])

        let bag = try await fights.bag(for: .owner)
        #expect(bag.stacks.first { $0.itemID == "leather_hood" }?.quantity == 3)
        let paid = try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM xp_event") }
        #expect(paid == 0, "a fight never pays XP")
    }

    @Test("What the road does not hold leaves no piece: before any walk, on an empty leg, or a creature from elsewhere")
    func onlyWhatTheRoadHolds() async throws {
        let fights = makeStore()
        #expect(try await win(at: 0, in: fights).pieces == [])
        try await walk(1, from: 0, to: 8, at: 10)
        #expect(try await win(onLeg: 6, at: 11, in: fights).pieces == [])
        #expect(try await win("fell_wolf", onLeg: 8, at: 13, in: fights).pieces == [])
        #expect(try await win("warden", onLeg: 8, at: 15, in: fights).pieces == [])
    }

    @Test("A win leaves the road's own finds beside the outfit piece, once for each creature a walk meets, and they are kept")
    func wildFinds() async throws {
        let fights = makeStore(), bandit = try #require(SpeciesRegistry.species("moor_bandit"))
        // A roll of 0 wins every one of them, and picks the first piece of junk.
        let expected = WildFinds.roll(from: bandit) { 0 }
        try await walk(1, from: 0, to: 8, at: 0)
        let first = try await win(onLeg: 8, at: 1, in: fights)
        let withheld = OutfitLadder.live.itemIDs.union([ItemCatalog.coins])
        let own = first.played.map(\.itemID).filter { !withheld.contains($0) }
        #expect(first.left.map(\.itemID) == own + ["leather_hood"] + expected)
        let second = try await win(onLeg: 8, at: 3, in: fights)
        #expect(Set(second.left.map(\.itemID)).isDisjoint(with: ["sandbag_cosh", "bent_collar_clip"]))

        let bag = try await fights.bag(for: .owner)
        #expect(bag.stacks.first { $0.itemID == "sandbag_cosh" }?.quantity == 1)
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner).groups.flatMap(\.entries)
        #expect(log.first { $0.id == "sandbag_cosh" }?.timesFound == 1)
    }

    @Test("Nothing of the road's falls while gear does not count, or on a roll that misses")
    func noWildFinds() async throws {
        try await walk(1, from: 0, to: 8, at: 0)
        for (store, minute) in [(makeStore(outfits: nil), 1.0), (makeStore(roll: 0.999), 3)] {
            let left = try await win(onLeg: 8, at: minute, in: store).left.map(\.itemID)
            #expect(WildFinds.itemIDs.isDisjoint(with: left))
        }
    }

    @Test("What is worn goes into the numbers a fight opens with, and what is carried does not")
    func wornBonuses() async throws {
        let fights = makeStore(), levels = SQLiteFightStoreTests.uniform(99)
        try await database.writer.write { db in
            for (item, slot) in [("still_hour_robe", "body"), ("cape_of_the_iron_bar", "cape"), ("book_of_the_dead", nil)] as [(String, String?)] {
                try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES ('owner', ?, 1, ?, 0)",
                               arguments: [item, slot])
            }
        }
        guard case .opened(let ticket) = try await fights.open(
            speciesID: "moor_bandit", levelsBySkill: levels, seed: 1, at: Self.minute(0), for: .owner) else { throw NotWon() }
        let bare = CombatStatistics.project(levelsBySkill: levels, weapon: nil)
        #expect(ticket.input.character.chi == bare.chi + 3 && ticket.input.character.maxHit == bare.maxHit + 3)
        #expect(ticket.input.armourDefence == (ItemCatalog.item("still_hour_robe")?.defence ?? 0) + 3)
        // The phone plays from those numbers, so the server's own replay agrees.
        let fight = try SQLiteFightStoreTests.play(ticket)
        guard case .accepted = try await fights.finish(
            fightID: ticket.fightID, plays: fight.plays, fingerprint: fight.log.fingerprint(), at: Self.minute(1), for: .owner
        ) else { throw NotWon() }
    }

    @Test("The region's boss may leave the grade above")
    func boss() async throws {
        try await walk(1, from: 0, to: 11, at: 0)
        // Past Leather's share and inside Ironbound's.
        #expect(try await win("anvil", onLeg: 11, at: 1, in: makeStore(roll: 0.045)).pieces == ["ironbound_headguard"])
    }

    /// The table's own pieces fall about one win in twenty-five here, so a
    /// hundred and fifty wins hold several, the same ones on every run.
    @Test("An outfit piece the creature's own table rolls is held back only while gear counts for XP", arguments: [true, false])
    func ownTable(gearCounts: Bool) async throws {
        let fights = makeStore(outfits: gearCounts ? .live : nil)
        let outfits = OutfitLadder.live.itemIDs
        var rolled = 0
        for seed in UInt64(1)...150 {
            let fight = try await win("grove_sprite", seed: seed, at: Double(seed), in: fights)
            let real = fight.played.filter { $0.itemID != ItemCatalog.coins }
            rolled += real.count { outfits.contains($0.itemID) }
            #expect(fight.left == (gearCounts ? real.filter { !outfits.contains($0.itemID) } : real), "seed \(seed)")
        }
        #expect(rolled > 0)
    }
}
