import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 1_790_000_000)

/// A player's gear breaking and being repaired. What a session pays for it is
/// tested with the sessions, in `SkillGearPersistenceTests` and `GearEngineTests`.
@Suite("Gear that breaks and is repaired")
struct GearWearPersistenceTests {
    private struct Player {
        static let friend = try! UserID("friend")
        let database: IronroadDatabase
        let store: SQLiteFightStore

        init() throws {
            database = try IronroadDatabase.inMemory()
            store = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        }

        func give(_ item: ItemID, as user: UserID = .owner) async throws {
            try await database.writer.write { try bagAdjust($0, item: item, by: 1, at: now, for: user) }
        }

        func wear(_ item: ItemID, _ slot: WornSlot, as user: UserID = .owner) async throws -> BagUpdateResult {
            try await store.wear(itemID: item, slot: slot, levelsBySkill: SQLiteFightStoreTests.uniform(99), at: now, for: user)
        }

        /// As many sessions later.
        func use(_ item: ItemID, times: Int, named name: String = "day", as user: UserID = .owner) async throws {
            let use = try #require(GearWear.use(of: item))
            try await database.writer.write { db in
                for index in 0..<times { try wearGear([item], by: use, id: "\(name)-\(index)", at: now, in: db, for: user) }
            }
        }

        func forge(_ coins: Int64) async throws {
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO kinetics_forge
                        (user_id, workout_id, current_units, eligible_units, forged, remainder_before, remainder_after, balance_after)
                    VALUES ('owner', 'seed', ?, ?, ?, 0, 0, ?)
                    """, arguments: [coins * Kinetics.unitsPerCoin, coins * Kinetics.unitsPerCoin, coins, coins])
            }
        }

        func bag(_ user: UserID = .owner) async throws -> BagPayload { try await store.bag(for: user) }

        func repair(_ item: ItemID, for thousandths: Int64, id: String = GearRepairRequest.newTransactionID()) async throws -> GearRepairResult {
            try await store.repair(GearRepairRequest(transactionID: id, itemID: item.rawValue, thousandths: thousandths), at: now, for: .owner)
        }

        func ledger() async throws -> [Int64] {
            try await database.writer.read { try Int64.fetchAll($0, sql: "SELECT thousandths FROM kinetics_ledger ORDER BY id") }
        }
    }

    @Test("At 0 a piece is off the body, still held and cannot be worn, and a second copy is no way round")
    func breaks() async throws {
        let player = try Player()
        for user in [UserID.owner, Player.friend] {
            try await player.give("leather_hood", as: user)
            _ = try await player.wear("leather_hood", .head, as: user)
        }
        #expect(try await player.bag().gear == nil, "What was owned before this began reads 100")
        try await player.use("leather_hood", times: 19)
        #expect(try await player.bag().gearLeft("leather_hood") == 25)
        #expect(try await player.bag().worn.map(\.itemID) == ["leather_hood"])
        try await player.use("leather_hood", times: 1, named: "last")

        let broken = try await player.bag()
        #expect(broken.isBroken("leather_hood") && broken.worn.isEmpty)
        #expect(broken.stacks == [ItemStack(itemID: "leather_hood", quantity: 1)])
        try await player.give("leather_hood")
        #expect(try await player.wear("leather_hood", .head) == .broken)
        #expect(try await player.bag().worn.isEmpty)
        #expect(try await player.bag(Player.friend).worn.map(\.itemID) == ["leather_hood"])
        #expect(try await player.bag(Player.friend).gear == nil)
    }

    @Test("One session wears a piece once, however often it is counted")
    func onceASession() async throws {
        let player = try Player()
        try await player.give("leather_hood")
        for _ in 0..<2 { try await player.use("leather_hood", times: 5) }
        #expect(try await player.bag().gearLeft("leather_hood") == 75)
    }

    @Test("A repair takes its price once, brings back 100, and leaves the piece off until it is put on")
    func repairs() async throws {
        let player = try Player()
        try await player.give("leather_hood")
        try await player.forge(8)
        try await player.use("leather_hood", times: 20)
        let gear = try #require(try await player.bag().gear)
        #expect(gear.kineticsThousandths == 8_000)
        #expect(gear.pieces == [GearConditionPayload(itemID: "leather_hood", left: 0, repairThousandths: 6_000)])

        let id = GearRepairRequest.newTransactionID()
        for _ in 0..<2 {
            guard case .repaired(let bag) = try await player.repair("leather_hood", for: 6_000, id: id) else {
                Issue.record("not repaired"); return
            }
            #expect(bag.gearLeft("leather_hood") == 100 && bag.worn.isEmpty)
        }
        #expect(try await player.ledger() == [-6_000])
        #expect(try await player.repair("leather_hood", for: 2_000, id: id) == .conflict)
        guard case .updated = try await player.wear("leather_hood", .head) else { Issue.record("not worn"); return }
        // It wears out again, from the start.
        try await player.use("leather_hood", times: 5, named: "again")
        #expect(try await player.bag().gearLeft("leather_hood") == 75)
        #expect(try await player.bag().gear?.kineticsThousandths == 2_000)
    }

    @Test("Without the piece, without wear, at another price or without the Kinetics, nothing is repaired or taken")
    func refusals() async throws {
        let player = try Player()
        try await player.give("leather_hood")
        try await player.forge(5)
        #expect(try await player.repair("plate_greaves", for: 40_000) == .refused(.notHeld))
        #expect(try await player.repair("leather_hood", for: 6_000) == .refused(.nothingToRepair))
        try await player.use("leather_hood", times: 20)
        #expect(try await player.repair("leather_hood", for: 1_000) == .refused(.priceChanged))
        #expect(try await player.repair("leather_hood", for: 6_000) == .refused(.notEnoughKinetics))
        #expect(try await player.ledger().isEmpty)
        #expect(try await player.bag().isBroken("leather_hood"))
    }

    @Test("A fight wears the gear that only fights use, and its result names what broke")
    func fights() async throws {
        let player = try Player()
        for (item, slot) in [("wood_axe", .weapon), ("leather_hood", .head)] as [(ItemID, WornSlot)] {
            try await player.give(item)
            guard case .updated = try await player.wear(item, slot) else { Issue.record("\(item) not worn"); return }
        }
        try await player.use("wood_axe", times: 38)
        var broken: [[ItemID]?] = []
        for seed in 1...2 {
            let ticket = try #require(try await player.store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: UInt64(seed), at: now, for: .owner))
            let played = try SQLiteFightStoreTests.play(ticket)
            guard case .accepted(let result) = try await player.store.finish(
                fightID: ticket.fightID, plays: played.plays, fingerprint: try played.log.fingerprint(), at: now, for: .owner
            ) else { Issue.record("fight \(seed) was refused"); return }
            broken.append(result.broken)
        }
        #expect(broken == [nil, ["wood_axe"]])
        let bag = try await player.bag()
        #expect(bag.isBroken("wood_axe") && bag.gearLeft("leather_hood") == 100)
        #expect(bag.worn.map(\.itemID) == ["leather_hood"])
    }
}
