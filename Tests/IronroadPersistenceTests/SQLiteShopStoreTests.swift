import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// The merchant's trades, in Kinetics. Sales are facts about the world: they are
/// written once, and nothing that works XP out again may touch them.
@Suite("SQLite shop store")
struct SQLiteShopStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)

    private static func id(_ number: Int) -> String {
        "shop-11111111-1111-4111-8111-" + String(repeating: "0", count: 12 - String(number).count) + String(number)
    }

    /// A trade at today's price, or at whatever price is given.
    private static func sale(_ number: Int, _ item: String, _ quantity: Int = 1, for total: Int64? = nil) -> ShopTransactionRequest {
        ShopTransactionRequest(transactionID: id(number), itemID: item, quantity: quantity,
                               thousandths: total ?? Int64(quantity) * (KineticsPrices.sell(ItemID(rawValue: item)) ?? 0))
    }

    private static func purchase(_ number: Int, _ item: String, _ quantity: Int = 1, for total: Int64? = nil) -> ShopTransactionRequest {
        ShopTransactionRequest(transactionID: id(number), itemID: item, quantity: quantity,
                               thousandths: total ?? Int64(quantity) * (KineticsPrices.buy(ItemID(rawValue: item)) ?? 0))
    }

    private func seedBag(
        _ database: IronroadDatabase, user: UserID = .owner,
        itemID: String, quantity: Int, wornSlot: String? = nil
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [user.rawValue, itemID, quantity, wornSlot, Self.now.timeIntervalSince1970]
            )
        }
    }

    /// Whole coins from one workout, with 2,000 XP towards the next.
    private func seedForged(_ database: IronroadDatabase, user: UserID = .owner, coins: Int64) async throws {
        let units = coins * Kinetics.unitsPerCoin + 2_000_000
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO kinetics_forge
                    (user_id, workout_id, current_units, eligible_units, forged, remainder_before, remainder_after, balance_after)
                VALUES (?, 'seed', ?, ?, ?, 0, 2000000, ?)
                """, arguments: [user.rawValue, units, units, coins, coins])
        }
    }

    private func held(_ database: IronroadDatabase, user: UserID = .owner, _ itemID: String) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                             arguments: [user.rawValue, itemID]) ?? 0
        }
    }

    private func ledger(_ database: IronroadDatabase, user: UserID = .owner) async throws -> [Int64] {
        try await database.writer.read { db in
            try Int64.fetchAll(db, sql: "SELECT thousandths FROM kinetics_ledger WHERE user_id = ? ORDER BY id", arguments: [user.rawValue])
        }
    }

    private func wallet(_ database: IronroadDatabase, user: UserID = .owner) async throws -> KineticsWallet {
        try await SQLiteKineticsStore(database: database).wallet(for: user)
    }

    private func recorded(_ result: ShopTransactionResult) throws -> ShopTransactionResponse {
        guard case .recorded(let response) = result else { throw Unexpected(result: result) }
        return response
    }

    private struct Unexpected: Error { let result: ShopTransactionResult }

    // MARK: Trading

    @Test("Selling takes the items and pays a whole number of thousandths into the wallet")
    func sell() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        try await seedForged(database, coins: 3)
        let store = SQLiteShopStore(database: database, isOpen: true)

        let response = try recorded(try await store.sell(Self.sale(1, "bread", 3), at: Self.now, for: .owner))
        #expect(response.kind == "sell" && !response.duplicate && response.transactionID == Self.id(1))
        #expect(response.thousandths == 750 && response.balanceThousandths == 3_750)
        #expect(response.bag.stacks == [ItemStack(itemID: "bread", quantity: 2)])
        #expect(try await ledger(database) == [750])
        #expect(try await wallet(database) == KineticsWallet(balance: 3, remainderUnits: 2_000_000, thousandths: 3_750))
        #expect(try await store.stock(at: Self.now, for: .owner).balanceThousandths == 3_750)
    }

    @Test("Buying costs four times the selling price and never touches what workouts forged")
    func buy() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 5)
        let store = SQLiteShopStore(database: database, isOpen: true)

        let response = try recorded(try await store.buy(Self.purchase(1, "bread", 2), at: Self.now, for: .owner))
        #expect(response.kind == "buy" && response.thousandths == -2_000 && response.balanceThousandths == 3_000)
        #expect(try await held(database, "bread") == 2)
        #expect(try await wallet(database) == KineticsWallet(balance: 3, remainderUnits: 2_000_000))
        #expect(try await database.writer.read { try bankedKineticsUnits(in: $0, for: .owner) } == 22_000_000)
    }

    @Test("A piece of today's gear is bought at its tier's price, and refused once the day has turned")
    func gearOfTheDay() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 100)
        let store = SQLiteShopStore(database: database, isOpen: true)
        let today = try await store.stock(at: Self.now, for: .owner)
        // Found by looking ahead: any day that no longer has it will do.
        let entry = try #require(today.stock.first { !$0.staple })
        let gone = try #require((1...60).map { Self.now.addingTimeInterval(Double($0) * 86_400) }.first { date in
            !ShopStock.stock(userSeed: ShopStock.userSeed(.owner), day: ShopStock.day(at: date)).contains { $0.itemID.rawValue == entry.itemID }
        })
        #expect(try recorded(try await store.buy(Self.purchase(1, entry.itemID), at: Self.now, for: .owner)).thousandths == -entry.buyThousandths)
        #expect(try await store.buy(Self.purchase(2, entry.itemID), at: gone, for: .owner) == .refused(.notInStock))
        // The first purchase, asked for again, still gets its answer.
        guard case .duplicate = try await store.buy(Self.purchase(1, entry.itemID), at: gone, for: .owner) else {
            Issue.record("a retry after midnight should get its first answer"); return
        }
        #expect(try await ledger(database) == [-entry.buyThousandths])
    }

    @Test("A purchase the wallet cannot meet by a single thousandth is refused")
    func tooFew() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 1)
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try await store.buy(Self.purchase(1, "bread", 2), at: Self.now, for: .owner) == .refused(.insufficientKinetics))
        #expect(try await held(database, "bread") == 0)
        #expect(try await ledger(database).isEmpty)
        // Exactly enough is enough.
        #expect(try recorded(try await store.buy(Self.purchase(2, "bread"), at: Self.now, for: .owner)).balanceThousandths == 0)
    }

    // MARK: Worn gear

    /// As many sessions or fights later.
    private func wear(_ database: IronroadDatabase, user: UserID = .owner, _ item: String, times: Int, named name: String = "day") async throws {
        let piece = ItemID(rawValue: item), use = try #require(GearWear.use(of: piece))
        try await database.writer.write { db in
            for index in 0..<times { try wearGear([piece], by: use, id: "\(name)-\(index)", at: Self.now, in: db, for: user) }
        }
    }

    @Test("Every piece the shop stocks, sold at 25 and bought back, has cost its repair or more, and is whole again")
    func soldWornAndBoughtBack() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 2_000)
        // Enough of a stall to hold every piece on the one day.
        let store = SQLiteShopStore(database: database, rules: ShopRules(rotatingGearCount: ItemCatalog.all.count), isOpen: true)
        let pieces = try await store.stock(at: Self.now, for: .owner).stock.filter { !$0.staple }.map(\.itemID)
        #expect(pieces.count > 20)
        for item in pieces {
            try await seedBag(database, itemID: item, quantity: 1)
            try await wear(database, item, times: GearWear.lifetime(try #require(GearWear.use(of: ItemID(rawValue: item)))) - 1)
        }
        let worn = try await store.stock(at: Self.now, for: .owner)
        #expect(Set(worn.sellable.map(\.itemID)) == Set(pieces) && worn.sellable.allSatisfy { $0.left == 25 } && worn.broken == nil)
        var paid: [String: Int64] = [:]
        for (number, entry) in worn.sellable.enumerated() {
            paid[entry.itemID] = try recorded(try await store.sell(Self.sale(number, entry.itemID, for: entry.sellThousandths), at: Self.now, for: .owner)).thousandths
        }
        for (number, entry) in try await store.stock(at: Self.now, for: .owner).stock.filter({ !$0.staple }).enumerated() {
            let piece = ItemID(rawValue: entry.itemID)
            let use = try #require(GearWear.use(of: piece))
            let repair = try #require(GearWear.repairThousandths(piece, after: GearWear.lifetime(use) - 1))
            #expect(entry.buyThousandths - (paid[entry.itemID] ?? 0) >= repair, "\(entry.itemID)")
            let bought = try recorded(try await store.buy(Self.purchase(100 + number, entry.itemID, for: entry.buyThousandths), at: Self.now, for: .owner))
            #expect(bought.bag.gearLeft(piece) == 100, "\(entry.itemID)")
        }
        #expect(try await database.writer.read { try readGearUses(in: $0, for: .owner) }.isEmpty)
        let whole = try await store.stock(at: Self.now, for: .owner)
        #expect(whole.sellable.allSatisfy { $0.left == nil } && whole.stock.allSatisfy { $0.wearThousandths == nil })
    }

    @Test("A broken piece is refused with the price of its repair, and a new one bought beside it pays for that repair too")
    func brokenPiece() async throws {
        let database = try IronroadDatabase.inMemory(), other = try UserID("second-account")
        try await seedForged(database, coins: 48)
        for user in [UserID.owner, other] { try await seedBag(database, user: user, itemID: "plate_greaves", quantity: 1) }
        try await wear(database, "plate_greaves", times: 20)
        try await wear(database, user: other, "plate_greaves", times: 5)
        let store = SQLiteShopStore(database: database, rules: ShopRules(rotatingGearCount: ItemCatalog.all.count), isOpen: true)

        let shop = try await store.stock(at: Self.now, for: .owner)
        #expect(shop.sellable.isEmpty && shop.broken == [GearConditionPayload(itemID: "plate_greaves", left: 0, repairThousandths: 40_000)])
        for total: Int64 in [8_000, 0] {
            #expect(try await store.sell(Self.sale(1, "plate_greaves", for: total), at: Self.now, for: .owner)
                == .refused(.broken(repairThousandths: 40_000)))
        }
        #expect(try await held(database, "plate_greaves") == 1)

        let entry = try #require(shop.stock.first { $0.itemID == "plate_greaves" })
        #expect(entry.buyThousandths == 48_000 && entry.wearThousandths == 16_000)
        #expect(try await store.buy(Self.purchase(2, "plate_greaves"), at: Self.now, for: .owner) == .refused(.priceChanged))
        let purchase = Self.purchase(2, "plate_greaves", for: 48_000)
        #expect(try recorded(try await store.buy(purchase, at: Self.now, for: .owner)).bag.gearLeft("plate_greaves") == 100)

        // It wears from the start, and the purchase asked for again mends nothing.
        try await wear(database, "plate_greaves", times: 5, named: "later")
        guard case .duplicate(let again) = try await store.buy(purchase, at: Self.now, for: .owner) else {
            Issue.record("expected the first answer again"); return
        }
        #expect(again.bag.gearLeft("plate_greaves") == 75)
        #expect(try await sellable(database) == [ShopSellablePayload(itemID: "plate_greaves", quantity: 2, sellThousandths: 6_000, left: 75)])
        #expect(try await ledger(database) == [-48_000])
        #expect(try await sellable(database, user: other).map(\.left) == [75])
    }

    // MARK: Refusals

    private static let refusals: [(item: String, quantity: Int, refusal: ShopTransactionRefusal)] = [
        ("bread", 6, .insufficientHeld), ("iron_maul", 1, .worn), ("lamp_lesser", 1, .ledgerSide),
        ("llama_wool_scarf", 1, .keepsake), ("summit_hood", 1, .keepsake),
        ("coins", 1, .unpriced), ("fellrunners_spear", 1, .unpriced), ("no-such-item", 1, .unknownItem),
        ("bread", 0, .invalidQuantity), ("bread", -1, .invalidQuantity),
        ("bread", ShopConstants.maximumTransactionQuantity + 1, .invalidQuantity)
    ]

    @Test("What cannot be sold is refused by name, and nothing moves", arguments: refusals)
    func sellRefusals(item: String, quantity: Int, refusal: ShopTransactionRefusal) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        try await seedBag(database, itemID: "iron_maul", quantity: 1, wornSlot: "weapon")
        for id in ["lamp_lesser", "llama_wool_scarf", "summit_hood", "coins", "fellrunners_spear"] { try await seedBag(database, itemID: id, quantity: 1) }
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try await store.sell(Self.sale(1, item, quantity), at: Self.now, for: .owner) == .refused(refusal))
        #expect(try await held(database, "bread") == 5)
        #expect(try await ledger(database).isEmpty)
    }

    @Test("A shut shop trades nothing, but a trade it already made still gets its answer")
    func shut() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        try await seedForged(database, coins: 5)
        let open = SQLiteShopStore(database: database, isOpen: true), shut = SQLiteShopStore(database: database)
        #expect(!shut.isOpen)
        _ = try recorded(try await open.sell(Self.sale(1, "bread"), at: Self.now, for: .owner))
        #expect(try await shut.sell(Self.sale(2, "bread"), at: Self.now, for: .owner) == .refused(.closed))
        #expect(try await shut.buy(Self.purchase(3, "bread"), at: Self.now, for: .owner) == .refused(.closed))
        guard case .duplicate(let again) = try await shut.sell(Self.sale(1, "bread"), at: Self.now, for: .owner) else {
            Issue.record("a retry after the shop shut should get its first answer"); return
        }
        #expect(again.thousandths == 250)
        #expect(try await held(database, "bread") == 4)
        #expect(try await ledger(database) == [250])
    }

    @Test("Food the open encounter's board counts on cannot be sold until it ends; surplus can")
    func sellKeepsTheOpenEncountersFood() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 2)
        let fights = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) })
        guard case .opened(let ticket) = try await fights.open(
            speciesID: "moor_bandit", levelsBySkill: levels, seed: 5, at: Self.now, for: .owner
        ) else { Issue.record("expected a fresh encounter"); return }
        try #require(ticket.input.bag == [ItemStack(itemID: "bread", quantity: 2)])
        // Bought or found since the fight opened: not on the board.
        try await database.writer.write { db in try bagAdjust(db, item: "bread", by: 1, at: Self.now, for: .owner) }
        let store = SQLiteShopStore(database: database, isOpen: true)

        _ = try recorded(try await store.sell(Self.sale(1, "bread"), at: Self.now, for: .owner))
        #expect(try await store.sell(Self.sale(2, "bread"), at: Self.now, for: .owner) == .refused(.heldForOpenFight))
        #expect(try await held(database, "bread") == 2)

        // Once the encounter ends, the bread is the player's to sell.
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            try state.apply(state.stamina >= state.attackMoves[0].staminaCost ? .play(.attack(0)) : .endTurn)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        _ = try await fights.finish(fightID: ticket.fightID, plays: state.plays,
                                    fingerprint: try log.fingerprint(), at: Self.now, for: .owner)
        _ = try recorded(try await store.sell(Self.sale(3, "bread"), at: Self.now, for: .owner))
    }

    // MARK: What the player may sell

    private func sellable(_ database: IronroadDatabase, user: UserID = .owner) async throws -> [ShopSellablePayload] {
        try await SQLiteShopStore(database: database, isOpen: true).stock(at: Self.now, for: user).sellable
    }

    @Test("Whatever the list offers, a sale accepts in full, for every item in the game, worn or not", arguments: [false, true])
    func everythingListedSells(worn: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        for item in ItemCatalog.all where EquipmentItemID(rawValue: item.id.rawValue) == nil {
            try await seedBag(database, itemID: item.id.rawValue, quantity: 3, wornSlot: nil)
        }
        try await seedBarbells(database, 3)
        // One piece in each slot, which is all the table allows.
        if worn {
            let pieces = Dictionary(grouping: ItemCatalog.all.filter { $0.slot != nil && KineticsPrices.sell($0.id) != nil && !$0.ledgerSide }, by: { $0.slot! })
            try await database.writer.write { db in
                for (slot, items) in pieces {
                    try db.execute(sql: "UPDATE bag_item SET worn_slot = ? WHERE item_id = ?", arguments: [slot.rawValue, items[0].id.rawValue])
                }
            }
        }
        let list = try await sellable(database)
        #expect(list.contains { $0.itemID == "bread" && $0.quantity == 3 && $0.sellThousandths == 250 })
        #expect(list.contains { $0.itemID == "ironbound_barbell" && $0.quantity == 2 && $0.sellThousandths == 2_000 })
        #expect(list.contains { $0.quantity == 2 && $0.itemID != "ironbound_barbell" } == worn)
        let store = SQLiteShopStore(database: database, isOpen: true)
        for (number, entry) in list.enumerated() {
            let total = entry.sellThousandths * Int64(entry.quantity)
            let answer = try recorded(try await store.sell(Self.sale(number, entry.itemID, entry.quantity, for: total), at: Self.now, for: .owner))
            #expect(answer.thousandths == total, "\(entry.itemID)")
        }
        #expect(try await sellable(database).isEmpty)
        // And nothing is left off that a sale would have taken.
        for item in ItemCatalog.all where !list.contains(where: { $0.itemID == item.id.rawValue }) {
            guard case .refused = try await store.sell(Self.sale(500, item.id.rawValue), at: Self.now, for: .owner) else {
                Issue.record("\(item.id) sold without being listed"); return
            }
        }
    }

    @Test("Of a stack being worn, all but one sells")
    func wornStack() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "iron_maul", quantity: 3, wornSlot: "weapon")
        #expect(try await sellable(database) == [ShopSellablePayload(itemID: "iron_maul", quantity: 2, sellThousandths: 4_000)])
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try await store.sell(Self.sale(1, "iron_maul", 3), at: Self.now, for: .owner) == .refused(.worn))
        #expect(try recorded(try await store.sell(Self.sale(2, "iron_maul", 2), at: Self.now, for: .owner)).thousandths == 8_000)
        #expect(try await held(database, "iron_maul") == 1)
        #expect(try await sellable(database).isEmpty)
    }

    @Test("A shut shop lists nothing to sell, and says that it is shut")
    func shutLists() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        let shop = try await SQLiteShopStore(database: database).stock(at: Self.now, for: .owner)
        #expect(!shop.isOpen && shop.sellable.isEmpty && !shop.stock.isEmpty)
    }

    // MARK: Spare Ironbound Barbells

    /// Copies "b1", "b2" and so on, the first the oldest.
    private func seedBarbells(_ database: IronroadDatabase, _ count: Int, user: UserID = .owner, worn: Int? = nil) async throws {
        try await database.writer.write { db in
            for number in 1...count {
                let workout = "\(user.rawValue)-b\(number)"
                let equipped: Double? = number == worn ? 1 : nil
                try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, ?)",
                               arguments: [workout, user.rawValue])
                try db.execute(sql: """
                    INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, 'Fixture workout', 0, 100, ?)
                    """, arguments: [workout, user.rawValue])
                try db.execute(sql: """
                    INSERT INTO equipment_drop (user_id, item_id, slot, source_workout_id, base_workout_xp, roll, chance, acquired_at, equipped_at)
                    VALUES (?, 'ironbound_barbell', 'weapon', ?, 100, 0.01, 0.05, ?, ?)
                    """, arguments: [user.rawValue, workout, Double(number), equipped])
            }
        }
    }

    private func barbells(_ database: IronroadDatabase, user: UserID = .owner) async throws -> [String] {
        try await SQLiteEquipmentStore(database: database).state(for: user).items.map(\.sourceWorkoutID)
    }

    @Test("Spare Barbells sell oldest first for 2 each; the one in hand stays, or the newest when none is")
    func spareBarbells() async throws {
        for (worn, sold, left) in [(1, 2, ["owner-b1", "owner-b4"]), (nil, 2, ["owner-b3", "owner-b4"])] as [(Int?, Int, [String])] {
            let database = try IronroadDatabase.inMemory(), other = try UserID("second-account")
            try await seedBarbells(database, 4, worn: worn)
            try await seedBarbells(database, 2, user: other)
            let store = SQLiteShopStore(database: database, isOpen: true)
            #expect(try await sellable(database).map(\.quantity) == [3])
            #expect(try recorded(try await store.sell(Self.sale(1, "ironbound_barbell", sold), at: Self.now, for: .owner)).thousandths == 4_000)
            #expect(try await barbells(database) == left)
            // Asked again, it takes no more.
            guard case .duplicate = try await store.sell(Self.sale(1, "ironbound_barbell", sold), at: Self.now, for: .owner) else {
                Issue.record("expected the first answer again"); return
            }
            #expect(try await store.sell(Self.sale(2, "ironbound_barbell", 2), at: Self.now, for: .owner)
                == .refused(worn == nil ? .lastOne : .worn))
            _ = try recorded(try await store.sell(Self.sale(3, "ironbound_barbell"), at: Self.now, for: .owner))
            #expect(try await barbells(database).count == 1)
            #expect(try await sellable(database).isEmpty)
            #expect(try await barbells(database, user: other).count == 2)
        }
    }

    private func found(_ database: IronroadDatabase) async throws -> [String: Int] {
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        return Dictionary(log.groups.flatMap(\.entries).map { ($0.id, $0.timesFound) }, uniquingKeysWith: +).filter { $0.value > 0 }
    }

    @Test("Buying never counts as a find, and a sold Barbell stays in the Item log")
    func itemLog() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 200)
        try await seedBarbells(database, 3)
        let before = try await found(database)
        #expect(before == ["ironbound_barbell": 3])
        let store = SQLiteShopStore(database: database, isOpen: true)
        for (number, entry) in try await store.stock(at: Self.now, for: .owner).stock.enumerated() {
            _ = try recorded(try await store.buy(Self.purchase(number, entry.itemID), at: Self.now, for: .owner))
        }
        _ = try recorded(try await store.sell(Self.sale(90, "ironbound_barbell", 2), at: Self.now, for: .owner))
        #expect(try await found(database) == before)
    }

    // MARK: The price the player saw

    @Test("A trade at any price but today's is refused, and nothing moves")
    func priceChanged() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        try await seedForged(database, coins: 9)
        let store = SQLiteShopStore(database: database, isOpen: true)
        for total: Int64 in [0, 499, 501, -500] {
            #expect(try await store.sell(Self.sale(1, "bread", 2, for: total), at: Self.now, for: .owner) == .refused(.priceChanged))
            #expect(try await store.buy(Self.purchase(1, "bread", 2, for: total), at: Self.now, for: .owner) == .refused(.priceChanged))
        }
        #expect(try await held(database, "bread") == 5)
        #expect(try await ledger(database).isEmpty)
        // The id is still free: a refusal is not an answer to keep.
        _ = try recorded(try await store.sell(Self.sale(1, "bread", 2), at: Self.now, for: .owner))
        #expect(try await store.sell(Self.sale(1, "bread", 2, for: 499), at: Self.now, for: .owner) == .conflict)
    }

    // MARK: Once, and only once

    @Test("A retry is paid once, and the same id for something else is a conflict")
    func retryAndConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database, isOpen: true)
        _ = try recorded(try await store.sell(Self.sale(1, "bread", 2), at: Self.now, for: .owner))
        guard case .duplicate(let again) = try await store.sell(Self.sale(1, "bread", 2), at: Self.now, for: .owner) else {
            Issue.record("expected the first answer again"); return
        }
        #expect(again.duplicate && again.thousandths == 500 && again.balanceThousandths == 500)
        #expect(try await store.sell(Self.sale(1, "bread", 1), at: Self.now, for: .owner) == .conflict)
        #expect(try await store.sell(Self.sale(1, "stew", 2), at: Self.now, for: .owner) == .conflict)
        #expect(try await store.buy(Self.purchase(1, "bread", 2), at: Self.now, for: .owner) == .conflict)
        #expect(try await held(database, "bread") == 3)
        #expect(try await ledger(database) == [500])
    }

    @Test("Two players trade under the same id without touching each other")
    func twoPlayers() async throws {
        let database = try IronroadDatabase.inMemory(), other = try UserID("second-account")
        for user in [UserID.owner, other] { try await seedBag(database, user: user, itemID: "bread", quantity: 5) }
        try await seedForged(database, user: other, coins: 9)
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try recorded(try await store.sell(Self.sale(1, "bread", 1), at: Self.now, for: .owner)).balanceThousandths == 250)
        #expect(try recorded(try await store.buy(Self.purchase(1, "bread", 1), at: Self.now, for: other)).balanceThousandths == 8_000)
        #expect(try await held(database, "bread") == 4)
        #expect(try await held(database, user: other, "bread") == 6)
        #expect(try await ledger(database) == [250])
        #expect(try await ledger(database, user: other) == [-1_000])
    }

    @Test("If the ledger row cannot be written, the bag does not move either")
    func allOrNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER force_ledger_failure BEFORE INSERT ON kinetics_ledger
                BEGIN SELECT RAISE(ABORT, 'forced failure'); END
                """)
        }
        let store = SQLiteShopStore(database: database, isOpen: true)
        await #expect(throws: (any Error).self) {
            _ = try await store.sell(Self.sale(1, "bread", 2), at: Self.now, for: .owner)
        }
        #expect(try await held(database, "bread") == 5)
    }

    // MARK: Workouts and corrections

    @Test("A correction leaves every sale alone; below what was spent the wallet is empty, workouts still forge, and nothing can be bought")
    func correctedBelowSpent() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 5)
        let store = SQLiteShopStore(database: database, isOpen: true)
        _ = try recorded(try await store.buy(Self.purchase(1, "bread", 4), at: Self.now, for: .owner))
        let later = Date(timeIntervalSince1970: 2_000_000_000)
        let receipt = try await database.writer.write { db -> KineticsForgeReceipt? in
            // The seeded workout has no XP behind it, so this takes all of it back.
            try reconcileKinetics(in: db, for: .owner)
            #expect(try bankedKineticsUnits(in: db, for: .owner) == 0)
            #expect(try kineticsBalanceThousandths(in: db, for: .owner) == -4_000)
            #expect(try kineticsWallet(in: db, for: .owner) == KineticsWallet(balance: 0, remainderUnits: 0, shortThousandths: 4_000))
            return try forgeKinetics(workoutID: "next", xp: 12_000, occurredAt: later, in: db, for: .owner)
        }
        #expect(receipt?.forged == 3)
        #expect(try await ledger(database) == [-4_000])
        #expect(try await wallet(database) == KineticsWallet(balance: 0, remainderUnits: 0, shortThousandths: 1_000))
        // Three forged, four spent: still one short, so even a loaf waits.
        #expect(try await store.buy(Self.purchase(2, "bread"), at: later, for: .owner) == .refused(.insufficientKinetics))
        _ = try await database.writer.write { db in
            try forgeKinetics(workoutID: "after", xp: 8_000, occurredAt: later, in: db, for: .owner)
        }
        #expect(try recorded(try await store.buy(Self.purchase(2, "bread"), at: later, for: .owner)).balanceThousandths == 0)
    }

    @Test("An older database gains an empty ledger and keeps the coin trades it had")
    func olderDatabase() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v101-routine-library")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO shop_transaction (user_id, transaction_id, kind, item_id, quantity, coins, day, occurred_at)
                VALUES ('owner', 'old', 'sell', 'bread', 1, 2, 1, 100)
                """)
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            let trades = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM shop_transaction")
            let lines = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_ledger")
            let wallet = try kineticsWallet(in: db, for: .owner)
            #expect(trades == 1)
            #expect(lines == 0)
            #expect(wallet == KineticsWallet(balance: 0, remainderUnits: 0))
        }
    }

    // MARK: No capacity rule

    /// The shop applies none either, because both go through `bagAdjust`.
    @Test("The fight store's own drop credit applies no capacity limit")
    func noCapacityRuleExistsForFightDropCredits() async throws {
        let database = try IronroadDatabase.inMemory()
        let fight = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))

        try await database.writer.write { db in
            for index in 0..<40 {
                try fight.adjust(db, item: ItemID(rawValue: "test-drop-\(index)"), by: 1, at: Self.now, for: .owner)
            }
        }
        let distinctItemCount = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ? AND quantity > 0",
                arguments: [UserID.owner.rawValue]
            ) ?? 0
        }
        #expect(distinctItemCount > 28)
    }
}
