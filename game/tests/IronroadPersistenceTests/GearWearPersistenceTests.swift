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

        init(database: IronroadDatabase? = nil) throws {
            let database = try database ?? IronroadDatabase.inMemory()
            self.database = database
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

    @Test("The smith's terms travel with the armour through wear, breakage and repair")
    func smithArmour() async throws {
        let player = try Player()
        let gold: ItemID = "golden_stag_cuirass"
        let silver: ItemID = "silver_stag_cuirass"
        let ladder = OutfitLadder.live
        #expect(ladder.itemIDs.isDisjoint(with: [gold, silver]))
        #expect(ladder.wornPieces([.body: silver], levelsBySkill: [:]).liftingXPMultiplier == 1.25)
        #expect(ladder.wornPieces([.body: gold], levelsBySkill: [:]).liftingXPMultiplier == 1.65)
        #expect(GearConditionPayload(silver, after: 20)?.repairThousandths == 40_000)
        #expect(GearConditionPayload(gold, after: 12)?.repairThousandths == 60_000)
        #expect(GearConditionPayload(gold, after: 11)?.left == 25)

        try await player.database.writer.write { db in
            try db.execute(sql: "UPDATE smith_gear SET bonus_percent = 50, workouts = 8, repair_cost = 48 WHERE product_id = ?",
                           arguments: [gold.rawValue])
            let offer = try smithGear(productID: gold.rawValue, in: db)
            try bindSmithGear(offer, in: db, for: .owner)
            try db.execute(sql: "UPDATE smith_gear SET bonus_percent = 30, workouts = 24, repair_cost = 36")
            let other = try smithGear(productID: gold.rawValue, in: db, for: Player.friend)
            #expect(other.bonusPercent == 30)
        }
        try await player.give(gold)
        _ = try await player.wear(gold, .body)
        let score = SQLiteWorkoutScoreStore(database: player.database, user: .owner)
        let worn = try await score.wornOutfit(from: ladder)
        #expect(worn.liftingXPMultiplier == 1.5)
        #expect(try await player.bag().gear?.smithPiece(gold)?.workouts == 8)
        try await player.use(gold, times: 8)
        let broken = try await player.bag()
        #expect(broken.isBroken(gold) && broken.worn.isEmpty)
        #expect(broken.gear?.condition(of: gold)?.repairThousandths == 48_000)
        try await player.forge(48)
        guard case .repaired(let bag) = try await player.repair(gold, for: 48_000) else {
            Issue.record("The agreed repair was refused")
            return
        }
        #expect(bag.gearLeft(gold) == 100)
        #expect(bag.gear?.smithPiece(gold)?.bonusPercent == 50)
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

    /// `IRONROAD_GEAR_WEAR`. One server's file, opened as each start of the server opens it.
    @Test("Switched off, nothing wears or can be repaired and nothing worn, broken or paid changes. On again, wear goes on from there")
    func switchedOffAndOnAgain() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gear-wear-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("ironroad.sqlite").path
        let paid = GearRepairRequest.newTransactionID()

        let before = try Player(database: IronroadDatabase(path: path))
        try await before.forge(20)
        for (item, slot) in [("leather_hood", .head), ("leather_jerkin", .body), ("wood_axe", .weapon)] as [(ItemID, WornSlot)] {
            try await before.give(item)
            guard case .updated = try await before.wear(item, slot) else { Issue.record("\(item) not worn"); return }
        }
        try await before.use("leather_hood", times: 20)
        guard case .repaired = try await before.repair("leather_hood", for: 6_000, id: paid) else { Issue.record("not repaired"); return }
        try await before.use("leather_hood", times: 20, named: "again")
        try await before.use("leather_jerkin", times: 10)
        try await before.use("wood_axe", times: 39)
        let stood = try await before.bag()
        #expect(stood.isBroken("leather_hood") && stood.gearLeft("leather_jerkin") == 50 && stood.gearLeft("wood_axe") == 25)
        #expect(stood.gear?.kineticsThousandths == 14_000 && stood.gear?.repairsStopped == nil)

        let off = try Player(database: IronroadDatabase(path: path, gearWears: false))
        try await off.use("leather_jerkin", times: 30, named: "while-off")
        try await off.use("wood_axe", times: 30, named: "while-off")
        let held = try await off.bag()
        #expect(held.worn == stood.worn && held.stacks == stood.stacks && held.gear?.pieces == stood.gear?.pieces)
        #expect(held.gear?.repairsStopped == true)
        #expect(try await off.wear("leather_hood", .head) == .broken, "What came off stays off")
        for (item, price) in [("leather_hood", 6_000), ("leather_jerkin", 3_000)] as [(ItemID, Int64)] {
            #expect(try await off.repair(item, for: price) == .refused(.repairsStopped))
        }
        #expect(try await off.repair("leather_hood", for: 6_000, id: paid) == .repaired(held), "Paid before, and told so again")
        #expect(try await off.ledger() == [-6_000])

        let after = try Player(database: IronroadDatabase(path: path))
        #expect(try await after.bag() == stood, "Nothing in between is charged")
        try await after.use("wood_axe", times: 1, named: "after")
        #expect(try await after.bag().isBroken("wood_axe"))
        #expect(try await after.bag().worn.map(\.itemID) == ["leather_jerkin"])
        guard case .repaired = try await after.repair("leather_hood", for: 6_000) else { Issue.record("not repaired"); return }
        #expect(try await after.ledger() == [-6_000, -6_000])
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
