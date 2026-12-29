import Foundation

/// One stocked item as the client reads it: the catalogue facts a shop
/// screen needs, priced against `ShopRules`, plus whether it is a staple.
public struct ShopStockEntryPayload: Codable, Sendable, Equatable {
    public let itemID: String
    public let name: String
    public let kind: String
    /// Both prices are for one, in thousandths of a Kinetic.
    public let buyThousandths: Int64
    public let sellThousandths: Int64
    public let requirement: EquipRequirement?
    public let staple: Bool

    public init(
        itemID: String, name: String, kind: String, buyThousandths: Int64, sellThousandths: Int64,
        requirement: EquipRequirement?, staple: Bool
    ) {
        self.itemID = itemID
        self.name = name
        self.kind = kind
        self.buyThousandths = buyThousandths
        self.sellThousandths = sellThousandths
        self.requirement = requirement
        self.staple = staple
    }
}

/// `GET /shop`'s read model.
public struct ShopPayload: Codable, Sendable, Equatable {
    public let day: Int64
    public let rotatesAt: Date
    public let stock: [ShopStockEntryPayload]
    /// What the player has to spend, in thousandths of a Kinetic. Never below
    /// zero, whatever the server knows.
    public let balanceThousandths: Int64

    public init(day: Int64, rotatesAt: Date, stock: [ShopStockEntryPayload], balanceThousandths: Int64) {
        self.day = day
        self.rotatesAt = rotatesAt
        self.stock = stock
        self.balanceThousandths = balanceThousandths
    }

    /// Builds today's payload from the pure stock list plus the caller's
    /// current balance — the one place `ShopStockEntry` (the domain list
    /// `ShopStock.stock` returns) becomes the wire shape a client reads. A
    /// stocked id with no price or no catalogue row is dropped rather than
    /// crashing a read.
    public static func build(
        userSeed: UInt64,
        at date: Date,
        balanceThousandths: Int64,
        rules: ShopRules = .default
    ) -> ShopPayload {
        let day = ShopStock.day(at: date, rules: rules)
        let entries = ShopStock.stock(userSeed: userSeed, day: day, rules: rules)
        let stock = entries.compactMap { entry -> ShopStockEntryPayload? in
            guard let item = ItemCatalog.item(entry.itemID), let sell = KineticsPrices.sell(item.id),
                  let buy = KineticsPrices.buy(item.id, rules: rules) else { return nil }
            return ShopStockEntryPayload(
                itemID: item.id.rawValue,
                name: item.name,
                kind: item.kind.rawValue,
                buyThousandths: buy,
                sellThousandths: sell,
                requirement: item.requirement,
                staple: entry.staple
            )
        }
        return ShopPayload(
            day: day, rotatesAt: ShopStock.rotatesAt(day: day, rules: rules),
            stock: stock, balanceThousandths: balanceThousandths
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
/// transaction or merely replayed an identical earlier one. `thousandths` is
/// what the trade moved: above zero for a sale, below it for a purchase. The
/// balance and the bag are as they stand now.
public struct ShopTransactionResponse: Codable, Sendable, Equatable {
    public let kind: String
    public let itemID: String
    public let quantity: Int
    public let thousandths: Int64
    public let balanceThousandths: Int64
    public let bag: BagPayload
    public let duplicate: Bool

    public init(
        kind: String, itemID: String, quantity: Int, thousandths: Int64, balanceThousandths: Int64,
        bag: BagPayload, duplicate: Bool
    ) {
        self.kind = kind
        self.itemID = itemID
        self.quantity = quantity
        self.thousandths = thousandths
        self.balanceThousandths = balanceThousandths
        self.bag = bag
        self.duplicate = duplicate
    }
}
