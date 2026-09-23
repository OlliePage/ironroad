import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The merchant, over `bag_item` and its own append-only audit table
/// (`shop_transaction`, migration `v18-shop-transaction`). Every sell or buy
/// mutates the bag and writes its audit row inside one SQLite transaction
/// (Decision 5 of `docs/superpowers/plans/2026-09-06-coins-and-shop.md`),
/// reusing `bagAdjust` and `bagReadBag` (`SQLiteFightStore.swift`) for the
/// credit or debit and the read rather than a second definition of either.
public struct SQLiteShopStore: ShopStore {
    private let database: IronroadDatabase
    private let rules: ShopRules

    public init(database: IronroadDatabase, rules: ShopRules = .default) {
        self.database = database
        self.rules = rules
    }

    public func stock(at date: Date, for user: UserID) async throws -> ShopPayload {
        try await database.writer.read { db in
            ShopPayload.build(
                userSeed: ShopStock.userSeed(user), at: date,
                coins: try coinBalance(db, for: user), rules: rules
            )
        }
    }

    public func sell(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult {
        try await perform(request, kind: .sell, at: date, for: user) { db, item, quantity in
            guard let row = try heldStack(db, itemID: item.id, for: user), row.quantity >= quantity else {
                return .refused(.insufficientHeld)
            }
            if case .failure(let refusal) = ShopStock.sellable(item.id, worn: row.wornSlot != nil) {
                return .refused(ShopTransactionRefusal(refusal))
            }
            // Resuming an open encounter replays the bag it opened with, and
            // its submission debits what was eaten from the bag as it is then.
            let packed = try fightOpenEncounter(db, for: user)?
                .input.bag.first { $0.itemID == item.id }?.quantity ?? 0
            guard row.quantity - quantity >= packed else {
                return .refused(.heldForOpenFight)
            }
            // `multipliedReportingOverflow`, not `*`: Swift's `*` traps on
            // overflow, and the quantity bound in `perform` alone should
            // never be the only thing standing between a price and a trap.
            let (coins, overflowed) = item.sellPrice.multipliedReportingOverflow(by: quantity)
            guard !overflowed else { return .refused(.invalidQuantity) }
            try bagAdjust(db, item: item.id, by: -quantity, at: date, for: user)
            try bagAdjust(db, item: ItemCatalog.coins, by: coins, at: date, for: user)
            return .proceed(coins: coins)
        }
    }

    public func buy(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult {
        try await perform(request, kind: .buy, at: date, for: user) { db, item, quantity in
            let day = ShopStock.day(at: date, rules: rules)
            let stocked = ShopStock.stock(userSeed: ShopStock.userSeed(user), day: day, rules: rules)
            guard stocked.contains(where: { $0.itemID == item.id }) else {
                return .refused(.notInStock)
            }
            // `multipliedReportingOverflow`, not `*`: see the matching note
            // in `sell` above — this is the site the trap was actually
            // reported against (`buyPrice × quantity` with `quantity:
            // 9223372036854775807`).
            let (coins, overflowed) = ShopStock.buyPrice(item, rules: rules)
                .multipliedReportingOverflow(by: quantity)
            guard !overflowed else { return .refused(.invalidQuantity) }
            guard try coinBalance(db, for: user) >= coins else {
                return .refused(.insufficientCoins)
            }
            // No capacity check: `SQLiteFightStore.submit` applies none when
            // it credits a fight's drops, and the plan's Decision 4 says
            // buying follows "whatever the fight store does" — nothing.
            try bagAdjust(db, item: ItemCatalog.coins, by: -coins, at: date, for: user)
            try bagAdjust(db, item: item.id, by: quantity, at: date, for: user)
            return .proceed(coins: coins)
        }
    }

    // MARK: The shared transaction shape

    private enum MutationOutcome {
        /// `coins` is always positive: the price paid or received, before
        /// `perform` signs it for the response (Decision 6: "coins (delta,
        /// signed)").
        case proceed(coins: Int)
        case refused(ShopTransactionRefusal)
    }

    /// Every `shop_transaction` write shares this shape: look up a prior
    /// transaction under this id first (a replay answers `.duplicate`, a
    /// changed body `.conflict`), otherwise resolve the item, run the
    /// sell- or buy-specific `mutate`, and record the audit row alongside
    /// whatever bag mutation `mutate` already made — all inside one write.
    private func perform(
        _ request: ShopTransactionRequest,
        kind: ShopTransactionKind,
        at date: Date,
        for user: UserID,
        mutate: @escaping @Sendable (Database, ItemDefinition, Int) throws -> MutationOutcome
    ) async throws -> ShopTransactionResult {
        // `1...maximumTransactionQuantity`, not `> 0`: this is what stops
        // `quantity: 9223372036854775807` ever reaching a price
        // multiplication (`sell`/`buy` above), rather than merely capping it
        // after the fact.
        guard (1...ShopConstants.maximumTransactionQuantity).contains(request.quantity) else {
            return .refused(.invalidQuantity)
        }

        return try await database.writer.write { db in
            if let existing = try Row.fetchOne(
                db,
                sql: """
                    SELECT kind, item_id, quantity, coins
                    FROM shop_transaction
                    WHERE user_id = ? AND transaction_id = ?
                    """,
                arguments: [user.rawValue, request.transactionID]
            ) {
                let sameBody = (existing["kind"] as String) == kind.rawValue
                    && (existing["item_id"] as String) == request.itemID
                    && (existing["quantity"] as Int) == request.quantity
                guard sameBody else { return .conflict }
                let storedCoins: Int = existing["coins"]
                return .duplicate(ShopTransactionResponse(
                    kind: kind.rawValue, itemID: request.itemID, quantity: request.quantity,
                    coins: signedCoins(storedCoins, kind: kind),
                    bag: try bagReadBag(db, for: user), duplicate: true
                ))
            }

            guard let item = ItemCatalog.item(ItemID(rawValue: request.itemID)) else {
                return .refused(.unknownItem)
            }

            switch try mutate(db, item, request.quantity) {
            case .refused(let refusal):
                return .refused(refusal)
            case .proceed(let coins):
                let day = ShopStock.day(at: date, rules: rules)
                try db.execute(
                    sql: """
                        INSERT INTO shop_transaction
                            (user_id, transaction_id, kind, item_id, quantity, coins, day, occurred_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        user.rawValue, request.transactionID, kind.rawValue, request.itemID,
                        request.quantity, coins, day, date.timeIntervalSince1970
                    ]
                )
                return .recorded(ShopTransactionResponse(
                    kind: kind.rawValue, itemID: request.itemID, quantity: request.quantity,
                    coins: signedCoins(coins, kind: kind),
                    bag: try bagReadBag(db, for: user), duplicate: false
                ))
            }
        }
    }
}

/// A sale credits coins; a purchase debits them. Exhaustive over
/// `ShopTransactionKind` rather than a string comparison, so a third case
/// added later cannot fail open into a debit (or a credit) by accident.
private func signedCoins(_ coins: Int, kind: ShopTransactionKind) -> Int {
    switch kind {
    case .sell: coins
    case .buy: -coins
    }
}

private extension ShopTransactionRefusal {
    init(_ refusal: ShopSellRefusal) {
        switch refusal {
        case .isCoins: self = .isCoins
        case .worn: self = .worn
        case .ledgerSide: self = .ledgerSide
        case .unknownItem: self = .unknownItem
        }
    }
}

private struct HeldStack {
    let quantity: Int
    let wornSlot: WornSlot?
}

private func heldStack(_ db: Database, itemID: ItemID, for user: UserID) throws -> HeldStack? {
    guard let row = try Row.fetchOne(
        db,
        sql: "SELECT quantity, worn_slot FROM bag_item WHERE user_id = ? AND item_id = ?",
        arguments: [user.rawValue, itemID.rawValue]
    ) else { return nil }
    let quantity: Int = row["quantity"]
    guard quantity > 0 else { return nil }
    return HeldStack(
        quantity: quantity,
        wornSlot: (row["worn_slot"] as String?).flatMap(WornSlot.init(rawValue:))
    )
}

private func coinBalance(_ db: Database, for user: UserID) throws -> Int {
    try Int.fetchOne(
        db,
        sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
        arguments: [user.rawValue, ItemCatalog.coins.rawValue]
    ) ?? 0
}
