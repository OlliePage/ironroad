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

    private static func request(_ number: Int, _ item: String, _ quantity: Int = 1) -> ShopTransactionRequest {
        ShopTransactionRequest(transactionID: id(number), itemID: item, quantity: quantity)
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

        let response = try recorded(try await store.sell(Self.request(1, "bread", 3), at: Self.now, for: .owner))
        #expect(response.kind == "sell" && !response.duplicate)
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

        let response = try recorded(try await store.buy(Self.request(1, "bread", 2), at: Self.now, for: .owner))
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
        #expect(try recorded(try await store.buy(Self.request(1, entry.itemID), at: Self.now, for: .owner)).thousandths == -entry.buyThousandths)
        #expect(try await store.buy(Self.request(2, entry.itemID), at: gone, for: .owner) == .refused(.notInStock))
        // The first purchase, asked for again, still gets its answer.
        guard case .duplicate = try await store.buy(Self.request(1, entry.itemID), at: gone, for: .owner) else {
            Issue.record("a retry after midnight should get its first answer"); return
        }
        #expect(try await ledger(database) == [-entry.buyThousandths])
    }

    @Test("A purchase the wallet cannot meet by a single thousandth is refused")
    func tooFew() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 1)
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try await store.buy(Self.request(1, "bread", 2), at: Self.now, for: .owner) == .refused(.insufficientKinetics))
        #expect(try await held(database, "bread") == 0)
        #expect(try await ledger(database).isEmpty)
        // Exactly enough is enough.
        #expect(try recorded(try await store.buy(Self.request(2, "bread"), at: Self.now, for: .owner)).balanceThousandths == 0)
    }

    // MARK: Refusals

    private static let refusals: [(item: String, quantity: Int, refusal: ShopTransactionRefusal)] = [
        ("bread", 6, .insufficientHeld), ("iron_maul", 1, .worn), ("lamp_lesser", 1, .ledgerSide),
        ("coins", 1, .unpriced), ("fellrunners_spear", 1, .unpriced), ("no-such-item", 1, .unknownItem),
        ("bread", 0, .invalidQuantity), ("bread", -1, .invalidQuantity),
        ("bread", ShopConstants.maximumTransactionQuantity + 1, .invalidQuantity)
    ]

    @Test("What cannot be sold is refused by name, and nothing moves", arguments: refusals)
    func sellRefusals(item: String, quantity: Int, refusal: ShopTransactionRefusal) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        try await seedBag(database, itemID: "iron_maul", quantity: 1, wornSlot: "weapon")
        for id in ["lamp_lesser", "coins", "fellrunners_spear"] { try await seedBag(database, itemID: id, quantity: 1) }
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try await store.sell(Self.request(1, item, quantity), at: Self.now, for: .owner) == .refused(refusal))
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
        _ = try recorded(try await open.sell(Self.request(1, "bread"), at: Self.now, for: .owner))
        #expect(try await shut.sell(Self.request(2, "bread"), at: Self.now, for: .owner) == .refused(.closed))
        #expect(try await shut.buy(Self.request(3, "bread"), at: Self.now, for: .owner) == .refused(.closed))
        guard case .duplicate(let again) = try await shut.sell(Self.request(1, "bread"), at: Self.now, for: .owner) else {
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

        _ = try recorded(try await store.sell(Self.request(1, "bread"), at: Self.now, for: .owner))
        #expect(try await store.sell(Self.request(2, "bread"), at: Self.now, for: .owner) == .refused(.heldForOpenFight))
        #expect(try await held(database, "bread") == 2)

        // Once the encounter ends, the bread is the player's to sell.
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            try state.apply(state.stamina >= state.attackMoves[0].staminaCost ? .play(.attack(0)) : .endTurn)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        _ = try await fights.finish(fightID: ticket.fightID, plays: state.plays,
                                    fingerprint: try log.fingerprint(), at: Self.now, for: .owner)
        _ = try recorded(try await store.sell(Self.request(3, "bread"), at: Self.now, for: .owner))
    }

    // MARK: Once, and only once

    @Test("A retry is paid once, and the same id for something else is a conflict")
    func retryAndConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database, isOpen: true)
        _ = try recorded(try await store.sell(Self.request(1, "bread", 2), at: Self.now, for: .owner))
        guard case .duplicate(let again) = try await store.sell(Self.request(1, "bread", 2), at: Self.now, for: .owner) else {
            Issue.record("expected the first answer again"); return
        }
        #expect(again.duplicate && again.thousandths == 500 && again.balanceThousandths == 500)
        #expect(try await store.sell(Self.request(1, "bread", 1), at: Self.now, for: .owner) == .conflict)
        #expect(try await store.sell(Self.request(1, "stew", 2), at: Self.now, for: .owner) == .conflict)
        #expect(try await store.buy(Self.request(1, "bread", 2), at: Self.now, for: .owner) == .conflict)
        #expect(try await held(database, "bread") == 3)
        #expect(try await ledger(database) == [500])
    }

    @Test("Two players trade under the same id without touching each other")
    func twoPlayers() async throws {
        let database = try IronroadDatabase.inMemory(), other = try UserID("second-account")
        for user in [UserID.owner, other] { try await seedBag(database, user: user, itemID: "bread", quantity: 5) }
        try await seedForged(database, user: other, coins: 9)
        let store = SQLiteShopStore(database: database, isOpen: true)
        #expect(try recorded(try await store.sell(Self.request(1, "bread", 1), at: Self.now, for: .owner)).balanceThousandths == 250)
        #expect(try recorded(try await store.buy(Self.request(1, "bread", 1), at: Self.now, for: other)).balanceThousandths == 8_000)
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
            _ = try await store.sell(Self.request(1, "bread", 2), at: Self.now, for: .owner)
        }
        #expect(try await held(database, "bread") == 5)
    }

    // MARK: Workouts and corrections

    @Test("A correction leaves every sale alone; below what was spent the wallet is empty, workouts still forge, and nothing can be bought")
    func correctedBelowSpent() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedForged(database, coins: 5)
        let store = SQLiteShopStore(database: database, isOpen: true)
        _ = try recorded(try await store.buy(Self.request(1, "bread", 4), at: Self.now, for: .owner))
        let later = Date(timeIntervalSince1970: 2_000_000_000)
        let receipt = try await database.writer.write { db -> KineticsForgeReceipt? in
            // The seeded workout has no XP behind it, so this takes all of it back.
            try reconcileKinetics(in: db, for: .owner)
            #expect(try bankedKineticsUnits(in: db, for: .owner) == 0)
            #expect(try kineticsBalanceThousandths(in: db, for: .owner) == -4_000)
            #expect(try kineticsWallet(in: db, for: .owner) == KineticsWallet(balance: 0, remainderUnits: 0))
            return try forgeKinetics(workoutID: "next", xp: 12_000, occurredAt: later, in: db, for: .owner)
        }
        #expect(receipt?.forged == 3)
        #expect(try await ledger(database) == [-4_000])
        #expect(try await wallet(database) == KineticsWallet(balance: 0, remainderUnits: 0))
        // Three forged, four spent: still one short, so even a loaf waits.
        #expect(try await store.buy(Self.request(2, "bread"), at: later, for: .owner) == .refused(.insufficientKinetics))
        _ = try await database.writer.write { db in
            try forgeKinetics(workoutID: "after", xp: 8_000, occurredAt: later, in: db, for: .owner)
        }
        #expect(try recorded(try await store.buy(Self.request(2, "bread"), at: later, for: .owner)).balanceThousandths == 0)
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
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM shop_transaction") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_ledger") == 0)
            #expect(try kineticsWallet(in: db, for: .owner) == KineticsWallet(balance: 0, remainderUnits: 0))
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
