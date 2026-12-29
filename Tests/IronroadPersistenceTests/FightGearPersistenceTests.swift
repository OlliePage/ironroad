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
        let answer = try await store.submit(
            fightID: ticket.fightID, plays: fight.plays, fingerprint: fingerprint, at: Self.minute(minute + 0.5), for: user)
        guard case .won(let played) = fight.log.outcome, case .accepted(let result) = answer,
              case .won(let left) = result.outcome else { throw NotWon() }
        // A lost answer asked for again is the same one, and nothing is paid twice.
        #expect(try await store.submit(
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
