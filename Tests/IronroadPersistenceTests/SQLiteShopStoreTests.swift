import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite shop store")
struct SQLiteShopStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)

    private func seedBag(
        _ database: IronroadDatabase, user: UserID,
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

    private func heldQuantity(
        _ database: IronroadDatabase, user: UserID, itemID: String
    ) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [user.rawValue, itemID]
            ) ?? 0
        }
    }

    private func transactionRowCount(_ database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM shop_transaction") ?? 0
        }
    }

    // MARK: Sell

    @Test("Food the open encounter's board counts on cannot be sold until it ends; surplus can")
    func sellKeepsTheOpenEncountersFood() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 2)
        let fights = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) })
        guard case .opened(let ticket) = try await fights.open(
            speciesID: "moor_bandit", levelsBySkill: levels, seed: 5, at: Self.now, for: .owner
        ) else { Issue.record("expected a fresh encounter"); return }
        try #require(ticket.input.bag == [ItemStack(itemID: "bread", quantity: 2)])
        // Bought or found since the fight opened: not on the board.
        try await database.writer.write { db in
            try bagAdjust(db, item: "bread", by: 1, at: Self.now, for: .owner)
        }
        let store = SQLiteShopStore(database: database)
        func sell(_ id: String) async throws -> ShopTransactionResult {
            try await store.sell(ShopTransactionRequest(transactionID: id, itemID: "bread", quantity: 1),
                                 at: Self.now, for: .owner)
        }

        guard case .recorded = try await sell("shop-11111111-1111-4111-8111-000000000001") else {
            Issue.record("the surplus loaf should sell"); return
        }
        #expect(try await sell("shop-11111111-1111-4111-8111-000000000002") == .refused(.heldForOpenFight))
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 2)

        // Once the encounter ends, the bread is the player's to sell.
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            try state.apply(state.stamina >= state.attackMoves[0].staminaCost ? .play(.attack(0)) : .endTurn)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        _ = try await fights.submit(fightID: ticket.fightID, plays: state.plays,
                                    fingerprint: try log.fingerprint(), at: Self.now, for: .owner)
        guard case .recorded = try await sell("shop-11111111-1111-4111-8111-000000000003") else {
            Issue.record("the bread should sell once the fight has ended"); return
        }
    }

    @Test("Selling moves quantity from the bag to coins and writes the audit row atomically")
    func sellMovesQuantityToCoinsAtomically() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)

        let request = ShopTransactionRequest(
            transactionID: "shop-11111111-1111-4111-8111-111111111111",
            itemID: "bread", quantity: 3
        )
        let bread = try #require(ItemCatalog.item("bread"))
        let result = try await store.sell(request, at: Self.now, for: .owner)

        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        #expect(response.kind == "sell")
        #expect(response.coins == bread.sellPrice * 3)
        #expect(response.duplicate == false)
        #expect(response.bag.coins == bread.sellPrice * 3)

        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 2)
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue)
            == bread.sellPrice * 3)
        #expect(try await transactionRowCount(database) == 1)

        let row = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db, sql: "SELECT kind, item_id, quantity, coins, user_id FROM shop_transaction"
            )
        }
        #expect(row?["kind"] == "sell")
        #expect(row?["item_id"] == "bread")
        #expect(row?["quantity"] as Int? == 3)
        #expect(row?["coins"] as Int? == bread.sellPrice * 3)
        #expect(row?["user_id"] == UserID.owner.rawValue)
    }

    // MARK: Buy

    @Test("Buying is the reverse: coins move to the bag alongside the purchased item")
    func buyMovesCoinsToItemAtomically() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000)
        let store = SQLiteShopStore(database: database)
        let bread = try #require(ItemCatalog.item("bread"))
        let expectedPrice = ShopStock.buyPrice(bread, rules: .default)

        let request = ShopTransactionRequest(
            transactionID: "shop-22222222-2222-4222-8222-222222222222",
            itemID: "bread", quantity: 4
        )
        let result = try await store.buy(request, at: Self.now, for: .owner)

        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        #expect(response.kind == "buy")
        #expect(response.coins == -(expectedPrice * 4))
        #expect(response.bag.coins == 1_000 - expectedPrice * 4)

        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 4)
        #expect(
            try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue)
                == 1_000 - expectedPrice * 4
        )
        #expect(try await transactionRowCount(database) == 1)
    }

    // MARK: Idempotency

    @Test("A replay with the same id and the same body is a no-op, answering duplicate: true")
    func replayIsANoOpWithDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)
        let request = ShopTransactionRequest(
            transactionID: "shop-33333333-3333-4333-8333-333333333333",
            itemID: "bread", quantity: 2
        )

        let first = try await store.sell(request, at: Self.now, for: .owner)
        guard case .recorded = first else {
            Issue.record("Expected .recorded, got \(first)")
            return
        }

        let second = try await store.sell(
            request, at: Self.now.addingTimeInterval(60), for: .owner
        )
        guard case .duplicate(let response) = second else {
            Issue.record("Expected .duplicate, got \(second)")
            return
        }
        #expect(response.duplicate == true)
        #expect(response.coins == ItemCatalog.item("bread")!.sellPrice * 2)

        // Nothing was written twice.
        #expect(try await transactionRowCount(database) == 1)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 3)
    }

    @Test("The same transaction id under a different body answers .conflict and writes nothing")
    func changedBodyUnderSameIDIsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)
        let transactionID = "shop-44444444-4444-4444-8444-444444444444"

        let first = try await store.sell(
            ShopTransactionRequest(transactionID: transactionID, itemID: "bread", quantity: 2),
            at: Self.now, for: .owner
        )
        guard case .recorded = first else {
            Issue.record("Expected .recorded, got \(first)")
            return
        }

        let second = try await store.sell(
            ShopTransactionRequest(transactionID: transactionID, itemID: "bread", quantity: 3),
            at: Self.now, for: .owner
        )
        #expect(second == .conflict)

        // The first sale's effect stands; the conflicting retry changed nothing.
        #expect(try await transactionRowCount(database) == 1)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 3)
    }

    @Test("A duplicate buy is also a no-op, answering duplicate: true with coins debited")
    func duplicateBuyIsANoOpWithDuplicate() async throws {
        // Threading `kind` as `ShopTransactionKind` rather than a bare
        // string touches the duplicate-detection path (comparing the stored
        // row's kind) as much as the fresh-write path; only the sell side
        // had a duplicate test before this.
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000)
        let store = SQLiteShopStore(database: database)
        let bread = try #require(ItemCatalog.item("bread"))
        let price = ShopStock.buyPrice(bread, rules: .default)
        let request = ShopTransactionRequest(
            transactionID: "shop-eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee",
            itemID: "bread", quantity: 2
        )

        let first = try await store.buy(request, at: Self.now, for: .owner)
        guard case .recorded = first else {
            Issue.record("Expected .recorded, got \(first)")
            return
        }

        let second = try await store.buy(request, at: Self.now.addingTimeInterval(60), for: .owner)
        guard case .duplicate(let response) = second else {
            Issue.record("Expected .duplicate, got \(second)")
            return
        }
        #expect(response.kind == "buy")
        #expect(response.duplicate == true)
        #expect(response.coins == -(price * 2))

        #expect(try await transactionRowCount(database) == 1)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 2)
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue) == 1_000 - price * 2)
    }

    @Test("The same transaction id used by two different users records two independent rows")
    func sameTransactionIDAcrossUsersIsIndependent() async throws {
        // `UNIQUE (user_id, transaction_id)` and the `user_id` predicate on
        // the lookup are what make this harmless: without either, the
        // second user's call would be misread as a conflicting replay of
        // the first user's row.
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let other = try UserID("second-account")
        try await seedBag(database, user: other, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)
        let sharedID = "shop-13131313-1313-4131-8131-131313131313"
        let bread = try #require(ItemCatalog.item("bread"))

        let ownerResult = try await store.sell(
            ShopTransactionRequest(transactionID: sharedID, itemID: "bread", quantity: 2),
            at: Self.now, for: .owner
        )
        guard case .recorded = ownerResult else {
            Issue.record("Expected .recorded, got \(ownerResult)")
            return
        }

        let otherResult = try await store.sell(
            ShopTransactionRequest(transactionID: sharedID, itemID: "bread", quantity: 3),
            at: Self.now, for: other
        )
        guard case .recorded(let otherResponse) = otherResult else {
            Issue.record("Expected .recorded (the other user's own row, not a conflict), got \(otherResult)")
            return
        }
        #expect(otherResponse.coins == bread.sellPrice * 3)

        #expect(try await transactionRowCount(database) == 2)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 3)
        #expect(try await heldQuantity(database, user: other, itemID: "bread") == 2)

        // A replay under the owner's own id still sees only the owner's own
        // row, not the other account's.
        let ownerReplay = try await store.sell(
            ShopTransactionRequest(transactionID: sharedID, itemID: "bread", quantity: 2),
            at: Self.now, for: .owner
        )
        guard case .duplicate = ownerReplay else {
            Issue.record("Expected .duplicate, got \(ownerReplay)")
            return
        }
    }

    @Test("A failed audit-row insert rolls back the bag mutation atomically")
    func failedAuditInsertRollsBackBagMutation() async throws {
        // Decision 5's "Bag mutation and the transaction row are one SQLite
        // transaction" had no test forcing the second half to fail. A
        // trigger stands in for a real-world audit-insert failure without
        // touching the `(user_id, transaction_id)` conflict path `perform`
        // already checks (and already has its own test above).
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER force_shop_transaction_failure
                BEFORE INSERT ON shop_transaction
                WHEN NEW.item_id = 'bread'
                BEGIN
                    SELECT RAISE(ABORT, 'forced failure for the atomicity test');
                END
                """)
        }
        let store = SQLiteShopStore(database: database)

        await #expect(throws: (any Error).self) {
            _ = try await store.sell(
                ShopTransactionRequest(
                    transactionID: "shop-12121212-1212-4121-8121-121212121212",
                    itemID: "bread", quantity: 2
                ),
                at: Self.now, for: .owner
            )
        }

        // The bag debit and the coins credit `sell`'s `mutate` already made
        // must have rolled back alongside the failed insert.
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 5)
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue) == 0)
        #expect(try await transactionRowCount(database) == 0)
    }

    // MARK: Quantity bounds

    @Test("A quantity beyond the maximum transaction quantity is refused")
    func quantityAboveMaximumIsRefused() async throws {
        // The critical fix: `SQLiteShopStore.perform` must refuse before any
        // price multiplication ever runs, not merely bound the result of one.
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 2_000)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-17171717-1717-4171-8171-171717171717",
                itemID: "bread", quantity: ShopConstants.maximumTransactionQuantity + 1
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.invalidQuantity))
        #expect(try await transactionRowCount(database) == 0)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 2_000)
    }

    @Test("A quantity of zero or negative is refused", arguments: [0, -1])
    func nonPositiveQuantityIsRefused(quantity: Int) async throws {
        // `.invalidQuantity` had no test at all before this.
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-18181818-1818-4181-8181-181818181818",
                itemID: "bread", quantity: quantity
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.invalidQuantity))
        #expect(try await transactionRowCount(database) == 0)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 5)
    }

    // MARK: Refusals

    @Test("Coins can never be sold")
    func coinsCannotBeSold() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 100)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-55555555-5555-4555-8555-555555555555",
                itemID: ItemCatalog.coins.rawValue, quantity: 10
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.isCoins))
        #expect(try await transactionRowCount(database) == 0)
    }

    @Test("A worn item cannot be sold")
    func wornItemCannotBeSold() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "moor_cudgel", quantity: 1, wornSlot: "weapon")
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-66666666-6666-4666-8666-666666666666",
                itemID: "moor_cudgel", quantity: 1
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.worn))
        #expect(try await heldQuantity(database, user: .owner, itemID: "moor_cudgel") == 1)
    }

    @Test("A ledger-side item cannot be sold")
    func ledgerSideItemCannotBeSold() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "ironbound_barbell", quantity: 1)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-77777777-7777-4777-8777-777777777777",
                itemID: "ironbound_barbell", quantity: 1
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.ledgerSide))
    }

    @Test("An unknown item id refuses rather than crashing")
    func unknownItemRefuses() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-88888888-8888-4888-8888-888888888888",
                itemID: "no-such-item", quantity: 1
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.unknownItem))
    }

    @Test("Selling more than is held refuses")
    func sellingMoreThanHeldRefuses() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 2)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-99999999-9999-4999-8999-999999999999",
                itemID: "bread", quantity: 3
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.insufficientHeld))
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 2)
    }

    @Test("An item not in today's stock cannot be bought")
    func itemNotInStockCannotBeBought() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000)
        let store = SQLiteShopStore(database: database)

        // A cosmetic is never stocked: neither a staple nor rotating gear.
        let result = try await store.buy(
            ShopTransactionRequest(
                transactionID: "shop-aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
                itemID: "tattered_cape", quantity: 1
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.notInStock))
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue) == 1_000)
    }

    @Test("Insufficient coins refuses a purchase")
    func insufficientCoinsRefusesPurchase() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteShopStore(database: database)

        let result = try await store.buy(
            ShopTransactionRequest(
                transactionID: "shop-bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
                itemID: "bread", quantity: 1
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.insufficientCoins))
    }

    // MARK: Multi-user seams

    @Test("A second account cannot sell or see the first account's bag")
    func secondAccountSeesNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)
        let other = try UserID("second-account")

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-cccccccc-cccc-4ccc-8ccc-cccccccccccc",
                itemID: "bread", quantity: 1
            ),
            at: Self.now, for: other
        )
        #expect(result == .refused(.insufficientHeld))

        // The owner's stack is untouched by the other account's attempt.
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 5)
    }

    // MARK: No capacity rule anywhere

    @Test(
        "Neither the shop's buying nor the fight store's own drop credit apply a capacity limit, so the two cannot diverge silently"
    )
    func noCapacityRuleExistsForShopBuyingOrFightDropCredits() async throws {
        // The original name ("buyingHasNoCapacityLimit") asserted only the
        // shop's own half of Decision 4's claim ("a full bag whatever the
        // fight store does"). This asserts both halves — driving the fight
        // store's own credit path (`adjust`, which every drop payout in
        // `SQLiteFightStore.submit` goes through) past 28 distinct items
        // directly, the same "slot" count the bag is nominally supposed to
        // have — so a future capacity rule added to only one store would
        // fail this test rather than silently making the two disagree.
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000_000)
        let shop = SQLiteShopStore(database: database)
        let fight = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))

        // The shop's own buy: the maximum single-transaction quantity of a
        // staple, still with no full-bag refusal.
        let result = try await shop.buy(
            ShopTransactionRequest(
                transactionID: "shop-dddddddd-dddd-4ddd-8ddd-dddddddddddd",
                itemID: "bread", quantity: ShopConstants.maximumTransactionQuantity
            ),
            at: Self.now, for: .owner
        )
        guard case .recorded = result else {
            Issue.record("Expected .recorded (no full-bag refusal exists), got \(result)")
            return
        }
        #expect(
            try await heldQuantity(database, user: .owner, itemID: "bread")
                == ShopConstants.maximumTransactionQuantity
        )

        // The fight store's own credit, past 28 distinct items, directly —
        // the "28-slot bag" is a name for a rule neither store enforces yet.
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

    // MARK: Stock read

    @Test("GET /shop's store method reports the caller's coin balance")
    func stockReportsCoinBalance() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 42)
        let store = SQLiteShopStore(database: database)

        let payload = try await store.stock(at: Self.now, for: .owner)
        #expect(payload.coins == 42)
        #expect(!payload.stock.isEmpty)
    }

    @Test("At the day boundary, yesterday's rotating gear reads at 23:59 but is not_in_stock at 00:01")
    func dayBoundaryChangesBuyableStock() async throws {
        let seed = ShopStock.userSeed(.owner)
        // Find a day whose rotating gear actually changes on the following
        // day, rather than assuming day 0 does: `ShopTests
        // .nextDayDiffersForSomeSeed` already shows this is not guaranteed
        // for every (seed, day) pair.
        var day: Int64 = 0
        var onlyOnFirstDay: ItemID?
        while onlyOnFirstDay == nil, day < 100 {
            let today = Set(ShopStock.stock(userSeed: seed, day: day).filter { !$0.staple }.map(\.itemID))
            let tomorrow = Set(ShopStock.stock(userSeed: seed, day: day + 1).filter { !$0.staple }.map(\.itemID))
            onlyOnFirstDay = today.subtracting(tomorrow).first
            if onlyOnFirstDay == nil { day += 1 }
        }
        let rotatingOnlyToday = try #require(
            onlyOnFirstDay, "Expected some day in 0..<100 whose rotating gear changes the next day"
        )

        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000_000)
        let store = SQLiteShopStore(database: database)

        // 23:59 UTC on `day`: still today, still buyable.
        let lastMinuteOfDay = Date(timeIntervalSince1970: Double(day + 1) * 86_400 - 60)
        let readBeforeRollover = try await store.stock(at: lastMinuteOfDay, for: .owner)
        #expect(readBeforeRollover.stock.contains { $0.itemID == rotatingOnlyToday.rawValue })

        let boughtBeforeRollover = try await store.buy(
            ShopTransactionRequest(
                transactionID: "shop-19191919-1919-4191-8191-191919191919",
                itemID: rotatingOnlyToday.rawValue, quantity: 1
            ),
            at: lastMinuteOfDay, for: .owner
        )
        guard case .recorded = boughtBeforeRollover else {
            Issue.record("Expected .recorded at 23:59, got \(boughtBeforeRollover)")
            return
        }

        // 00:01 UTC the next day: the rotation has moved on.
        let firstMinuteOfNextDay = Date(timeIntervalSince1970: Double(day + 1) * 86_400 + 60)
        let boughtAfterRollover = try await store.buy(
            ShopTransactionRequest(
                transactionID: "shop-20202020-2020-4202-8202-202020202020",
                itemID: rotatingOnlyToday.rawValue, quantity: 1
            ),
            at: firstMinuteOfNextDay, for: .owner
        )
        #expect(boughtAfterRollover == .refused(.notInStock))
    }

    @Test("Buying a non-staple rotating gear item debits sellPrice × buyPriceMultiplier")
    func buyingRotatingGearDebitsSellPriceTimesMultiplier() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000_000)
        let store = SQLiteShopStore(database: database)

        let day = ShopStock.day(at: Self.now)
        let gearEntry = try #require(
            ShopStock.stock(userSeed: ShopStock.userSeed(.owner), day: day).first { !$0.staple },
            "Expected at least one rotating gear entry in today's stock"
        )
        let item = try #require(ItemCatalog.item(gearEntry.itemID))
        let expectedPrice = item.sellPrice * ShopRules.default.buyPriceMultiplier

        let result = try await store.buy(
            ShopTransactionRequest(
                transactionID: "shop-21212121-2121-4212-8212-212121212121",
                itemID: item.id.rawValue, quantity: 1
            ),
            at: Self.now, for: .owner
        )
        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        #expect(response.coins == -expectedPrice)
        #expect(try await heldQuantity(database, user: .owner, itemID: item.id.rawValue) == 1)
        #expect(
            try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue)
                == 1_000_000 - expectedPrice
        )
    }
}
