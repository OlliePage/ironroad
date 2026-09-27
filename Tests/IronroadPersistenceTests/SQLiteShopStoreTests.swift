import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Coins are retired (Ollie, 24 Sep 2026: "just remove coins from the game
/// now ... we use kinetics here"). `SQLiteShopStore.sell`/`.buy` now refuse
/// every request with `.coinsRetired` before touching the ledger, rather
/// than being repriced here — no client has ever shipped against
/// `/shop/sell` or `/shop/buy` (see
/// `docs/superpowers/plans/2026-09-24-it-coins-removed.md`), so the shop
/// closes outright instead of waiting on the fractional Kinetics pricing
/// decision. This suite replaces the old per-scenario sell/buy coverage
/// (moving quantity between the bag and coins, idempotency, each named
/// refusal reason) that pinned the old coin economy: every one of those
/// scenarios now resolves to the same `.coinsRetired` outcome, so they
/// collapsed into the parametrized tests below. `.stock` (`GET /shop`) does
/// not touch the ledger and keeps its own coverage unchanged.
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

    // MARK: The shop is closed

    /// Every shape a request used to succeed, be refused for its own named
    /// reason, or be malformed under — an ordinary sellable item, coins
    /// itself, an unknown item, a zero quantity and a quantity past the
    /// maximum — now answers the same way. The refusal fires before
    /// `perform`'s own quantity-range guard, so even a malformed quantity
    /// reads as "the shop is closed", not `.invalidQuantity`.
    @Test("Selling always refuses: coins are retired", arguments: [
        ("bread", 1), (ItemCatalog.coins.rawValue, 10), ("no-such-item", 1),
        ("bread", 0), ("bread", -1), ("bread", ShopConstants.maximumTransactionQuantity + 1)
    ])
    func sellAlwaysRefusesCoinsRetired(itemID: String, quantity: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-11111111-1111-4111-8111-000000000001",
                itemID: itemID, quantity: quantity
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.coinsRetired))
        #expect(try await transactionRowCount(database) == 0)
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 5)
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue) == 0)
    }

    @Test("Buying always refuses: coins are retired", arguments: [
        ("bread", 1), ("tattered_cape", 1), ("no-such-item", 1),
        ("bread", 0), ("bread", ShopConstants.maximumTransactionQuantity + 1)
    ])
    func buyAlwaysRefusesCoinsRetired(itemID: String, quantity: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 1_000_000)
        let store = SQLiteShopStore(database: database)

        let result = try await store.buy(
            ShopTransactionRequest(
                transactionID: "shop-22222222-2222-4222-8222-000000000002",
                itemID: itemID, quantity: quantity
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.coinsRetired))
        #expect(try await transactionRowCount(database) == 0)
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue) == 1_000_000)
    }

    @Test("A closed shop still never mints coins for a plainly sellable surplus item")
    func sellingNeverMintsCoinsForAnOrdinarySurplusItem() async throws {
        // Regression for the old sell path's "moves quantity from the bag to
        // coins" behaviour: proves the credit side is gone, not merely that
        // some refusal reason changed.
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-33333333-3333-4333-8333-000000000003",
                itemID: "bread", quantity: 3
            ),
            at: Self.now, for: .owner
        )
        #expect(result == .refused(.coinsRetired))
        #expect(try await heldQuantity(database, user: .owner, itemID: "bread") == 5)
        #expect(try await heldQuantity(database, user: .owner, itemID: ItemCatalog.coins.rawValue) == 0)
    }

    @Test("A second account is refused exactly the same way as the first")
    func secondAccountAlsoRefused() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("second-account")
        try await seedBag(database, user: other, itemID: "bread", quantity: 5)
        let store = SQLiteShopStore(database: database)

        let result = try await store.sell(
            ShopTransactionRequest(
                transactionID: "shop-44444444-4444-4444-8444-000000000004",
                itemID: "bread", quantity: 1
            ),
            at: Self.now, for: other
        )
        #expect(result == .refused(.coinsRetired))
        #expect(try await heldQuantity(database, user: other, itemID: "bread") == 5)
    }

    // MARK: Stock read (unaffected: `.stock` never touches the ledger)

    @Test("GET /shop's store method reports the caller's coin balance")
    func stockReportsCoinBalance() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, user: .owner, itemID: ItemCatalog.coins.rawValue, quantity: 42)
        let store = SQLiteShopStore(database: database)

        let payload = try await store.stock(at: Self.now, for: .owner)
        #expect(payload.coins == 42)
        #expect(!payload.stock.isEmpty)
    }

    // MARK: No capacity rule for the fight store's own drop credit

    @Test("The fight store's own drop credit applies no capacity limit")
    func noCapacityRuleExistsForFightDropCredits() async throws {
        // Formerly asserted alongside the shop's own buy path too (Decision
        // 4's "a full bag whatever the fight store does"); that half moved
        // with the rest of the closed shop's coverage above, since the shop
        // can no longer credit anything to compare against.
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
