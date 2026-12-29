import Foundation
import IronroadCore

/// What the merchant's stall shows, and what each button on it asks for.
public struct ShopPresentation: Sendable, Equatable {
    /// One thing on the stall.
    public struct Good: Sendable, Equatable, Identifiable {
        public let id: ItemID
        public let name: String
        /// What it does, the level it asks for, and what the player's own wear
        /// adds to its price.
        public let lines: [String]
        public let thousandths: Int64
        public let canAfford: Bool

        public var price: String { KineticsFormat.amount(thousandths) }
    }

    /// One thing the merchant would buy from the player.
    public struct Spare: Sendable, Equatable, Identifiable {
        public let id: ItemID
        public let name: String
        /// How many can go. One stays of anything worn, so this can be fewer
        /// than the bag shows.
        public let quantity: Int
        /// What the merchant pays for one.
        public let thousandths: Int64
        /// What a worn piece reads: 75, 50 or 25. Nil for anything whole.
        public let left: Int?

        public func price(of count: Int) -> String {
            KineticsFormat.amount(KineticsPrices.total(thousandths, quantity: count) ?? thousandths)
        }
        /// "Iron Maul 25", as the piece is named on its own page.
        var named: String { left.map { GearWearCopy.named(name, left: $0) } ?? name }
        public var title: String { quantity == 1 ? named : "\(named) × \(CountFormat.whole(quantity))" }
    }

    /// One thing the merchant would buy if it were not broken.
    public struct Broken: Sendable, Equatable, Identifiable {
        public let id: ItemID
        public let title: String
        /// Why it is refused, and what the repair costs.
        public let line: String
    }

    /// A trade as the player is asked about it.
    public struct Offer: Sendable, Equatable, Identifiable {
        public let trade: ShopTrade
        public let title: String
        public let detail: String
        public let action: String

        public var id: String { trade.request.transactionID }
    }

    public let balanceThousandths: Int64
    public let goods: [Good]
    public let spares: [Spare]
    public let broken: [Broken]
    /// When the stall's stock changes.
    public let changesAt: Date

    /// - Parameters:
    ///   - worldIsOpen: Whether this app lets a player reach fights. Until it
    ///     does, food and draughts stay off the stall, because fights are the
    ///     only use for them.
    ///   - outfitsCount: Whether the server pays XP for worn outfit pieces.
    public init(shop: ShopPayload, worldIsOpen: Bool, outfitsCount: Bool) {
        balanceThousandths = shop.balanceThousandths
        changesAt = shop.rotatesAt
        // An item this app does not know has no name or picture here.
        goods = shop.stock.compactMap { entry in
            guard let item = ItemCatalog.item(ItemID(rawValue: entry.itemID)),
                  worldIsOpen || item.kind == .weapon || item.kind == .armour else { return nil }
            return Good(
                id: item.id, name: item.name,
                lines: Self.lines(for: item, worldIsOpen: worldIsOpen, outfitsCount: outfitsCount)
                    + [entry.wearThousandths.map(ShopCopy.wear)].compactMap { $0 },
                thousandths: entry.buyThousandths, canAfford: entry.buyThousandths <= shop.balanceThousandths)
        }
        spares = shop.sellable.compactMap { entry in
            guard let item = ItemCatalog.item(ItemID(rawValue: entry.itemID)), entry.quantity > 0 else { return nil }
            return Spare(id: item.id, name: item.name, quantity: entry.quantity, thousandths: entry.sellThousandths, left: entry.left)
        }
        broken = (shop.broken ?? []).compactMap { piece in
            ItemCatalog.item(piece.itemID).map {
                Broken(id: $0.id, title: GearWearCopy.named($0.name, left: piece.left), line: ShopCopy.broken(piece.repairThousandths))
            }
        }
    }

    static func lines(for item: ItemDefinition, worldIsOpen: Bool, outfitsCount: Bool) -> [String] {
        let adds = outfitsCount ? OutfitLadder.live.multiplier(for: item.id) : nil
        if worldIsOpen { return EquipmentBoostSummary.facts(item, liftingXPMultiplier: adds) }
        return [adds.map(OutfitCopy.piece) ?? ShopCopy.onlyInFights] + [EquipmentBoostSummary.levelFact(item)].compactMap { $0 }
    }

    /// Nil when the player cannot pay for it.
    public func offer(buying good: Good) -> Offer? {
        guard good.canAfford else { return nil }
        return offer(.buy, good.id, good.name, quantity: 1, total: good.thousandths, leaves: balanceThousandths - good.thousandths)
    }

    /// Nil for more than can go, or none.
    public func offer(selling spare: Spare, quantity: Int) -> Offer? {
        guard (1...spare.quantity).contains(quantity),
              let total = KineticsPrices.total(spare.thousandths, quantity: quantity) else { return nil }
        return offer(.sell, spare.id, spare.named, quantity: quantity, total: total, leaves: balanceThousandths + total)
    }

    private func offer(
        _ kind: ShopTransactionKind, _ itemID: ItemID, _ name: String, quantity: Int, total: Int64, leaves: Int64
    ) -> Offer {
        Offer(
            trade: ShopTrade(kind: kind, itemID: itemID, quantity: quantity, thousandths: total),
            title: ShopCopy.question(kind, name: name, quantity: quantity, thousandths: total),
            detail: ShopCopy.leaves(leaves), action: kind == .buy ? ShopCopy.buy : ShopCopy.sell)
    }
}

/// Every word on the merchant's stall. The merchant never comments on training.
public enum ShopCopy {
    public static let title = "Merchant's stall"
    public static let forSale = "For sale"
    public static let spares = "You can sell"
    public static let buy = "Buy"
    public static let sell = "Sell"
    public static let sellOne = "Sell one"
    public static let sellAll = "Sell all"
    public static let notNow = "Not now"
    public static let tryAgain = "Try again"
    public static let nothingForSale = "Nothing for sale today."
    public static let nothingToSell = "You have nothing the merchant would buy."
    public static let onlyInFights = "Only counts in fights, which are not open yet"
    public static let closed = "The stall is closed."
    public static let looking = "Looking over the stall…"
    public static let unreachable = "Couldn't reach the stall. Check the connection and try again."
    public static let unanswered = "Your last trade had no answer. Trying again is safe: no trade is paid for twice."
    public static let blocked = "Finish your last trade first."
    public static let notSaved = "Couldn't save this trade, so it was not sent. Try again."
    public static let needsFullAccess = ConnectionCopy.needsFullAccess(to: "trade")

    public static func refusal(_ refusal: ShopReply.Refusal) -> String {
        switch refusal {
        case .closed: "The stall has closed. Nothing was traded."
        case .priceChanged: "The price has changed. Nothing was traded."
        case .notInStock: "That is no longer on the stall. Nothing was traded."
        case .insufficientKinetics: "You don't have enough Kinetics. Nothing was traded."
        case .notSellable: "You can't sell that right now. Nothing was traded."
        case .broken: "That piece is broken. Nothing was traded."
        case .notTaken: "The merchant couldn't take that trade. Nothing was traded."
        }
    }

    /// "Buy the Wood Axe for 8 Kinetics?" or "Sell 4 × Bread for 1 Kinetic?"
    public static func question(_ kind: ShopTransactionKind, name: String, quantity: Int, thousandths: Int64) -> String {
        "\(kind == .buy ? buy : sell) \(what(name, quantity)) for \(KineticsFormat.named(thousandths))?"
    }

    /// "Bought the Wood Axe for 8 Kinetics."
    public static func traded(_ trade: ShopTrade) -> String {
        "\(trade.kind == .buy ? "Bought" : "Sold") \(what(ItemCatalog.name(of: trade.itemID), trade.request.quantity)) "
            + "for \(KineticsFormat.named(trade.request.thousandths))."
    }

    /// Beside a broken piece.
    public static func broken(_ repairThousandths: Int64) -> String {
        "Broken. The merchant won't buy it. The repair costs \(KineticsFormat.named(repairThousandths))."
    }

    /// Under a price that the player's own wear has raised.
    public static func wear(_ thousandths: Int64) -> String {
        "\(KineticsFormat.named(thousandths)) of this is for the wear on your last one"
    }

    public static func leaves(_ thousandths: Int64) -> String { "You will have \(KineticsFormat.named(thousandths))." }

    private static func what(_ name: String, _ quantity: Int) -> String {
        quantity == 1 ? "the \(name)" : "\(CountFormat.whole(quantity)) × \(name)"
    }

    /// "New stock at 01:00", on the player's own clock.
    public static func newStock(at date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return "New stock at " + [time.hour, time.minute].map { String(format: "%02d", $0 ?? 0) }.joined(separator: ":")
    }

    static let fixed = [
        title, forSale, spares, buy, sell, sellOne, sellAll, notNow, tryAgain, nothingForSale, nothingToSell,
        onlyInFights, closed, looking, unreachable, unanswered, blocked, notSaved, needsFullAccess
    ] + ShopReply.Refusal.allCases.map(refusal)

    /// Registers the stall's words under `shop`, as
    /// `BestiaryPresentation.registerDisplayStrings()` does the bestiary's: every
    /// fixed line, and each priced item bought, sold and described.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "shop") {
            let priced = ItemCatalog.all.filter { KineticsPrices.sell($0.id) != nil }
            let trades = priced.flatMap { item in
                [ShopTrade(kind: .buy, itemID: item.id, quantity: 1, thousandths: 8_000),
                 ShopTrade(kind: .sell, itemID: item.id, quantity: 4, thousandths: 1_000)].flatMap { trade in
                    [traded(trade), question(trade.kind, name: item.name, quantity: trade.request.quantity,
                                             thousandths: trade.request.thousandths)]
                }
            }
            let lines = priced.filter { $0.kind == .weapon || $0.kind == .armour }.flatMap { item in
                [false, true].flatMap { ShopPresentation.lines(for: item, worldIsOpen: false, outfitsCount: $0) }
            }
            return fixed + [leaves(1_234_750), broken(16_000), wear(1_000), wear(16_000), newStock(at: Date(timeIntervalSince1970: 0), in: .gmt)]
                + Set(trades + lines).sorted()
        }
    }
}
