import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The merchant, over `bag_item` and `kinetics_ledger`. Every trade moves the
/// bag and writes its ledger row inside one SQLite transaction, through
/// `bagAdjust` and `bagReadBag` (`SQLiteFightStore.swift`) rather than a second
/// definition of either.
///
/// `shop_transaction` holds the trades of the coin economy and is no longer
/// written.
public struct SQLiteShopStore: ShopStore {
    private let database: IronroadDatabase
    private let rules: ShopRules
    /// `IRONROAD_SHOP_OPEN`. Shut, it still shows today's stock and refuses
    /// every trade.
    public let isOpen: Bool

    public init(database: IronroadDatabase, rules: ShopRules = .default, isOpen: Bool = false) {
        self.database = database
        self.rules = rules
        self.isOpen = isOpen
    }

    public func stock(at date: Date, for user: UserID) async throws -> ShopPayload {
        try await database.writer.read { db in
            ShopPayload.build(
                userSeed: ShopStock.userSeed(user), at: date,
                balanceThousandths: try kineticsWallet(in: db, for: user).balanceThousandths, rules: rules
            )
        }
    }

    public func sell(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult {
        try await perform(request, kind: .sell, at: date, for: user) { db, item, quantity in
            guard let held = try bagReadStacks(db, for: user).first(where: { $0.itemID == item.id }), held.quantity >= quantity else {
                return .refused(.insufficientHeld)
            }
            let price: Int64
            switch ShopStock.sellable(item.id, worn: held.wornSlot != nil) {
            case .success(let thousandths): price = thousandths
            case .failure(let refusal): return .refused(ShopTransactionRefusal(refusal))
            }
            // Resuming an open encounter replays the bag it opened with, and
            // its submission debits what was eaten from the bag as it is then.
            let packed = try fightOpenEncounter(db, for: user)?
                .input.bag.first { $0.itemID == item.id }?.quantity ?? 0
            guard held.quantity - quantity >= packed else { return .refused(.heldForOpenFight) }
            guard let total = KineticsPrices.total(price, quantity: quantity) else { return .refused(.invalidQuantity) }
            try bagAdjust(db, item: item.id, by: -quantity, at: date, for: user)
            return .proceed(thousandths: total)
        }
    }

    public func buy(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult {
        try await perform(request, kind: .buy, at: date, for: user) { db, item, quantity in
            let day = ShopStock.day(at: date, rules: rules)
            let stocked = ShopStock.stock(userSeed: ShopStock.userSeed(user), day: day, rules: rules)
            guard stocked.contains(where: { $0.itemID == item.id }), let price = KineticsPrices.buy(item.id, rules: rules) else {
                return .refused(.notInStock)
            }
            guard let total = KineticsPrices.total(price, quantity: quantity) else { return .refused(.invalidQuantity) }
            guard try kineticsBalanceThousandths(in: db, for: user) >= total else { return .refused(.insufficientKinetics) }
            // No capacity check: `SQLiteFightStore.submit` applies none when
            // it credits a fight's drops either.
            try bagAdjust(db, item: item.id, by: quantity, at: date, for: user)
            return .proceed(thousandths: -total)
        }
    }

    private enum MutationOutcome {
        /// Above zero for a sale, below it for a purchase, as the ledger keeps it.
        case proceed(thousandths: Int64)
        case refused(ShopTransactionRefusal)
    }

    /// Both trades share this shape. The id is looked up before anything can
    /// refuse, so a retry gets its first answer after midnight, or after the
    /// shop has shut.
    private func perform(
        _ request: ShopTransactionRequest,
        kind: ShopTransactionKind,
        at date: Date,
        for user: UserID,
        mutate: @escaping @Sendable (Database, ItemDefinition, Int) throws -> MutationOutcome
    ) async throws -> ShopTransactionResult {
        try await database.writer.write { db in
            func response(thousandths: Int64, duplicate: Bool) throws -> ShopTransactionResponse {
                ShopTransactionResponse(
                    kind: kind.rawValue, itemID: request.itemID, quantity: request.quantity, thousandths: thousandths,
                    balanceThousandths: try kineticsWallet(in: db, for: user).balanceThousandths,
                    bag: try bagReadBag(db, for: user), duplicate: duplicate
                )
            }
            if let first = try readKinetics(transactionID: request.transactionID, in: db, for: user) {
                guard first.kind == kind, first.itemID == request.itemID, first.quantity == request.quantity else { return .conflict }
                return .duplicate(try response(thousandths: first.thousandths, duplicate: true))
            }
            guard isOpen else { return .refused(.closed) }
            // What keeps `quantity: 9223372036854775807` away from a price.
            guard (1...ShopConstants.maximumTransactionQuantity).contains(request.quantity) else { return .refused(.invalidQuantity) }
            guard let item = ItemCatalog.item(ItemID(rawValue: request.itemID)) else { return .refused(.unknownItem) }

            switch try mutate(db, item, request.quantity) {
            case .refused(let refusal):
                return .refused(refusal)
            case .proceed(let thousandths):
                try recordKinetics(
                    KineticsLedgerEntry(kind: kind, itemID: request.itemID, quantity: request.quantity, thousandths: thousandths),
                    transactionID: request.transactionID, at: date, in: db, for: user)
                return .recorded(try response(thousandths: thousandths, duplicate: false))
            }
        }
    }
}

private extension ShopTransactionRefusal {
    init(_ refusal: ShopSellRefusal) {
        switch refusal {
        case .worn: self = .worn
        case .ledgerSide: self = .ledgerSide
        case .unpriced: self = .unpriced
        case .unknownItem: self = .unknownItem
        }
    }
}
