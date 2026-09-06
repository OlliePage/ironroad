import Foundation

/// One stocked item as the client reads it: the catalogue facts a shop
/// screen needs, priced against `ShopRules`, plus whether it is a staple.
public struct ShopStockEntryPayload: Codable, Sendable, Equatable {
    public let itemID: String
    public let name: String
    public let kind: String
    public let buyPrice: Int
    public let sellPrice: Int
    public let requirement: EquipRequirement?
    public let staple: Bool

    public init(
        itemID: String, name: String, kind: String, buyPrice: Int, sellPrice: Int,
        requirement: EquipRequirement?, staple: Bool
    ) {
        self.itemID = itemID
        self.name = name
        self.kind = kind
        self.buyPrice = buyPrice
        self.sellPrice = sellPrice
        self.requirement = requirement
        self.staple = staple
    }
}

/// `GET /shop`'s read model.
public struct ShopPayload: Codable, Sendable, Equatable {
    public let day: Int64
    public let rotatesAt: Date
    public let stock: [ShopStockEntryPayload]
    public let coins: Int

    public init(day: Int64, rotatesAt: Date, stock: [ShopStockEntryPayload], coins: Int) {
        self.day = day
        self.rotatesAt = rotatesAt
        self.stock = stock
        self.coins = coins
    }

    /// Builds today's payload from the pure stock list plus the caller's
    /// current coin balance — the one place `ShopStockEntry` (the domain
    /// list `ShopStock.stock` returns) becomes the wire shape a client
    /// reads. Any stocked id the catalogue no longer recognises is dropped
    /// rather than crashing a read.
    public static func build(
        userSeed: UInt64,
        at date: Date,
        coins: Int,
        rules: ShopRules = .default
    ) -> ShopPayload {
        let day = ShopStock.day(at: date, rules: rules)
        let entries = ShopStock.stock(userSeed: userSeed, day: day, rules: rules)
        let stock = entries.compactMap { entry -> ShopStockEntryPayload? in
            guard let item = ItemCatalog.item(entry.itemID) else { return nil }
            return ShopStockEntryPayload(
                itemID: item.id.rawValue,
                name: item.name,
                kind: item.kind.rawValue,
                buyPrice: ShopStock.buyPrice(item, rules: rules),
                sellPrice: item.sellPrice,
                requirement: item.requirement,
                staple: entry.staple
            )
        }
        return ShopPayload(
            day: day, rotatesAt: ShopStock.rotatesAt(day: day, rules: rules),
            stock: stock, coins: coins
        )
    }
}

/// `POST /shop/sell` and `POST /shop/buy`'s shared request shape (Decision
/// 5). `transactionID` must match `ShopConstants.transactionIDPattern`.
public struct ShopTransactionRequest: Codable, Sendable, Equatable {
    public let transactionID: String
    public let itemID: String
    public let quantity: Int

    public init(transactionID: String, itemID: String, quantity: Int) {
        self.transactionID = transactionID
        self.itemID = itemID
        self.quantity = quantity
    }
}

/// The response to a successful sell or buy, whether this call recorded the
/// transaction or merely replayed an identical earlier one. `coins` is the
/// signed delta this call applied: positive for a sale, negative for a
/// purchase.
public struct ShopTransactionResponse: Codable, Sendable, Equatable {
    public let kind: String
    public let itemID: String
    public let quantity: Int
    public let coins: Int
    public let bag: BagPayload
    public let duplicate: Bool

    public init(
        kind: String, itemID: String, quantity: Int, coins: Int, bag: BagPayload, duplicate: Bool
    ) {
        self.kind = kind
        self.itemID = itemID
        self.quantity = quantity
        self.coins = coins
        self.bag = bag
        self.duplicate = duplicate
    }
}
