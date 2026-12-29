import Foundation

/// One stocked item as the client reads it: priced against `ShopRules`, plus
/// whether it is a staple. The level it asks for is not sent, because the phone
/// has the catalogue and an older one could not read a new kind of requirement.
public struct ShopStockEntryPayload: Codable, Sendable, Equatable {
    public let itemID: String
    public let name: String
    public let kind: String
    /// Both prices are for one, in thousandths of a Kinetic, and for a whole one.
    public let buyThousandths: Int64
    public let sellThousandths: Int64
    public let staple: Bool
    /// How much of `buyThousandths` is there because this player has worn the
    /// piece down (`KineticsPrices.buy`). Nil when none of it is.
    public let wearThousandths: Int64?

    public init(
        itemID: String, name: String, kind: String, buyThousandths: Int64, sellThousandths: Int64, staple: Bool,
        wearThousandths: Int64? = nil
    ) {
        self.itemID = itemID
        self.name = name
        self.kind = kind
        self.buyThousandths = buyThousandths
        self.sellThousandths = sellThousandths
        self.staple = staple
        self.wearThousandths = wearThousandths
    }
}

/// Something this player may sell now: how many at most, and what the shop pays
/// for one, in thousandths of a Kinetic.
public struct ShopSellablePayload: Codable, Sendable, Equatable {
    public let itemID: String
    public let quantity: Int
    public let sellThousandths: Int64
    /// What a worn piece reads: 75, 50 or 25. Nil for anything whole.
    public let left: Int?

    public init(itemID: String, quantity: Int, sellThousandths: Int64, left: Int? = nil) {
        self.itemID = itemID
        self.quantity = quantity
        self.sellThousandths = sellThousandths
        self.left = left
    }
}

/// `GET /shop`'s read model.
public struct ShopPayload: Codable, Sendable, Equatable {
    /// Whether trades are taken. Shut, `sellable` is empty and `broken` is nil.
    public let isOpen: Bool
    public let day: Int64
    public let rotatesAt: Date
    public let stock: [ShopStockEntryPayload]
    public let sellable: [ShopSellablePayload]
    /// What would sell if it were not broken, and what repairing it costs. Nil
    /// when there is nothing.
    public let broken: [GearConditionPayload]?
    /// What the player has to spend, in thousandths of a Kinetic. Never below
    /// zero, whatever the server knows.
    public let balanceThousandths: Int64

    public init(
        isOpen: Bool, day: Int64, rotatesAt: Date, stock: [ShopStockEntryPayload], sellable: [ShopSellablePayload],
        broken: [GearConditionPayload]? = nil, balanceThousandths: Int64
    ) {
        self.isOpen = isOpen
        self.day = day
        self.rotatesAt = rotatesAt
        self.stock = stock
        self.sellable = sellable
        self.broken = broken
        self.balanceThousandths = balanceThousandths
    }

    /// Builds today's payload from the pure stock list plus the caller's
    /// current balance, holdings and wear (`uses`, which outlives a piece that has
    /// been sold) — the one place `ShopStockEntry` (the domain list
    /// `ShopStock.stock` returns) becomes the wire shape a client reads. A
    /// stocked id with no price or no catalogue row is dropped rather than
    /// crashing a read.
    public static func build(
        userSeed: UInt64,
        at date: Date,
        balanceThousandths: Int64,
        holdings: [ItemID: ShopHolding] = [:],
        uses: [ItemID: Int] = [:],
        isOpen: Bool = false,
        rules: ShopRules = .default
    ) -> ShopPayload {
        let day = ShopStock.day(at: date, rules: rules)
        let entries = ShopStock.stock(userSeed: userSeed, day: day, rules: rules)
        let stock = entries.compactMap { entry -> ShopStockEntryPayload? in
            guard let item = ItemCatalog.item(entry.itemID), let sell = KineticsPrices.sell(item.id),
                  let whole = KineticsPrices.buy(item.id, rules: rules),
                  let buy = KineticsPrices.buy(item.id, after: uses[item.id] ?? 0, rules: rules) else { return nil }
            return ShopStockEntryPayload(
                itemID: item.id.rawValue,
                name: item.name,
                kind: item.kind.rawValue,
                buyThousandths: buy,
                sellThousandths: sell,
                staple: entry.staple,
                wearThousandths: buy > whole ? buy - whole : nil
            )
        }
        var sellable: [ShopSellablePayload] = [], broken: [GearConditionPayload] = []
        for item in ItemCatalog.all where isOpen {
            guard let holding = holdings[item.id] else { continue }
            switch ShopStock.sale(of: item.id, from: holding) {
            case .success(let sale):
                sellable.append(ShopSellablePayload(
                    itemID: item.id.rawValue, quantity: sale.most, sellThousandths: sale.thousandths,
                    left: GearConditionPayload(item.id, after: holding.uses)?.left))
            case .failure(.broken(let repair)):
                broken.append(GearConditionPayload(itemID: item.id, left: 0, repairThousandths: repair))
            case .failure: continue
            }
        }
        return ShopPayload(
            isOpen: isOpen, day: day, rotatesAt: ShopStock.rotatesAt(day: day, rules: rules),
            stock: stock, sellable: sellable, broken: broken.isEmpty ? nil : broken, balanceThousandths: balanceThousandths
        )
    }
}

/// `POST /shop/sell` and `POST /shop/buy`'s shared request shape (Decision
/// 5). `transactionID` must match `ShopConstants.transactionIDPattern`.
public struct ShopTransactionRequest: Codable, Sendable, Equatable {
    public let transactionID: String
    public let itemID: String
    public let quantity: Int
    /// The whole price the player agreed to, in thousandths of a Kinetic, and
    /// above zero either way. If it is no longer the price, nothing is traded.
    public let thousandths: Int64

    public init(transactionID: String, itemID: String, quantity: Int, thousandths: Int64) {
        self.transactionID = transactionID
        self.itemID = itemID
        self.quantity = quantity
        self.thousandths = thousandths
    }
}

/// The response to a successful sell or buy, whether this call recorded the
/// transaction or merely replayed an identical earlier one. `thousandths` is
/// what the trade moved: above zero for a sale, below it for a purchase. The
/// balance and the bag are as they stand now.
public struct ShopTransactionResponse: Codable, Sendable, Equatable {
    /// The request's own id, so that the phone can tell whose answer it is.
    public let transactionID: String
    public let kind: String
    public let itemID: String
    public let quantity: Int
    public let thousandths: Int64
    public let balanceThousandths: Int64
    public let bag: BagPayload
    public let duplicate: Bool

    public init(
        transactionID: String, kind: String, itemID: String, quantity: Int, thousandths: Int64, balanceThousandths: Int64,
        bag: BagPayload, duplicate: Bool
    ) {
        self.transactionID = transactionID
        self.kind = kind
        self.itemID = itemID
        self.quantity = quantity
        self.thousandths = thousandths
        self.balanceThousandths = balanceThousandths
        self.bag = bag
        self.duplicate = duplicate
    }
}
