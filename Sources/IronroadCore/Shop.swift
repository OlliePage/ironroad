import Foundation

/// The merchant's rules: how often stock rotates, how much rotating gear it
/// carries, and how buying is priced against what selling pays
/// (`KineticsPrices`).
///
/// `docs/product/2026-09-02-world-map-and-journey-progression.md`, *Coins and
/// the shop*: "Coins come from selling loot and never from training directly
/// … Stock is small, fixed per visit and rotating … exactly one service:
/// reforging." Reforging itself is deferred to `wd-reforge` — gear carries no
/// modifiers to reroll yet.
public struct ShopRules: Sendable, Equatable {
    /// Distinct weapons and armour drawn without replacement each rotation,
    /// on top of the staples that are always stocked. **Assumption**, per
    /// the plan.
    public var rotatingGearCount: Int
    /// How many seconds one "day" of stock lasts before it rotates again.
    /// **Assumption**, per the plan: a visit is a UTC day until `wd-nodes`
    /// makes the merchant a place you arrive at, rather than a clock.
    public var rotationSeconds: Double
    /// Buying costs this many times what selling pays, so selling is a sink
    /// rather than a swap. Ollie, 22 December 2026: four times.
    public var buyPriceMultiplier: Int

    public init(
        rotatingGearCount: Int = 3,
        rotationSeconds: Double = 86_400,
        buyPriceMultiplier: Int = 4
    ) {
        self.rotatingGearCount = rotatingGearCount
        self.rotationSeconds = rotationSeconds
        self.buyPriceMultiplier = buyPriceMultiplier
    }

    public static let `default` = ShopRules()

    public enum ValidationError: Error, Sendable, Equatable {
        case invalidRotatingGearCount
        case invalidRotationSeconds
        case invalidBuyPriceMultiplier
    }

    /// Refuses a rules value with a zero or negative field. Kept as a
    /// throwing method rather than an `init` precondition — unlike
    /// `CombatRules`, a future settings surface (and this type's own test
    /// suite) needs to construct a candidate value and observe the refusal,
    /// not crash on one.
    public func validate() throws(ValidationError) {
        guard rotatingGearCount > 0 else { throw .invalidRotatingGearCount }
        guard rotationSeconds.isFinite, rotationSeconds > 0 else { throw .invalidRotationSeconds }
        guard buyPriceMultiplier > 0 else { throw .invalidBuyPriceMultiplier }
    }
}

/// Wire-facing constants for the shop routes: the request-id contract and
/// the body-size cap, named so a reviewer finds each one here.
public enum ShopConstants {
    /// The largest `/shop/sell` or `/shop/buy` body accepted.
    public static let maximumBodyBytes = 4_096

    /// The largest `quantity` a single sell or buy will act on. Named so the
    /// bound is never invented twice: without it, `quantity: 9223372036854775807`
    /// (`Int.max`) reaches a price multiplication before any balance check.
    public static let maximumTransactionQuantity = 1_000

    /// The prefix every shop transaction id carries, mirroring
    /// `DerivedAwardConstants.awardIDPrefix`'s reasoning: a stable prefix
    /// that can never collide with another kind of id.
    public static let transactionIDPrefix = "shop-"

    /// A lowercase UUID prefixed with `shop-`. Anchored `\A…\z`, not
    /// `^…$`, for the reason `DerivedAwardConstants.awardIDPattern`
    /// documents: under Foundation's ICU regex engine `$` accepts a
    /// trailing line terminator, which `\A…\z` does not, so a client retry
    /// with a trailing newline cannot mint a second transaction under what
    /// looks like the same id.
    public static let transactionIDPattern =
        #"\A"# + NSRegularExpression.escapedPattern(for: transactionIDPrefix)
            + #"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#
}

/// One stocked item: what the merchant will part with today, and whether it
/// is a staple (always stocked) or part of the rotating gear selection.
public struct ShopStockEntry: Sendable, Equatable {
    public let itemID: ItemID
    public let staple: Bool

    public init(itemID: ItemID, staple: Bool) {
        self.itemID = itemID
        self.staple = staple
    }
}

/// Whether a shop transaction sold an item for Kinetics or bought one with
/// them. `rawValue` is what reaches SQLite and `ShopTransactionResponse.kind`
/// on the wire: `"sell"`/`"buy"`.
public enum ShopTransactionKind: String, Codable, Sendable, Equatable {
    case sell
    case buy
    /// Not the shop's: a piece mended at a campfire (`MendRequest`), which
    /// spends from the same ledger. No shop reply carries it.
    case mend
}

/// Why an item in the bag cannot be sold (Decision 3).
public enum ShopSellRefusal: Error, Sendable, Equatable {
    case worn
    case ledgerSide
    case unpriced
    case unknownItem
}

/// A pure function of the user and the day (Decision 1): the same inputs
/// always produce the same stock, so a server, a test and a second server
/// never need to agree on anything but the day.
public enum ShopStock {
    /// `floor(now / rotationSeconds)`.
    public static func day(at date: Date, rules: ShopRules = .default) -> Int64 {
        Int64((date.timeIntervalSince1970 / rules.rotationSeconds).rounded(.down))
    }

    /// The instant the given day's stock gives way to the next.
    public static func rotatesAt(day: Int64, rules: ShopRules = .default) -> Date {
        Date(timeIntervalSince1970: Double(day + 1) * rules.rotationSeconds)
    }

    /// The one seed every stream this enum draws from for a given user.
    public static func userSeed(_ user: UserID) -> UInt64 {
        FNV1a64.hash(user.rawValue.utf8)
    }

    /// Every catalogue item of kind `food` and every fight-side `potion`
    /// (never ledger-side) is always stocked, unlimited quantity. On top,
    /// `rules.rotatingGearCount` distinct weapons and armour — also never
    /// ledger-side, and never without a price — are drawn without replacement from
    /// `SeededStream(seed: userSeed, name: "shop", ordinals: [day])`, using
    /// `draw` in the contract's style (`WildEncounter.roll`,
    /// `DropRoll.roll`). No equip-level ceiling: the equip requirement is
    /// the gate, as the fights design says, not the shop.
    public static func stock(
        userSeed: UInt64,
        day: Int64,
        rules: ShopRules = .default
    ) -> [ShopStockEntry] {
        let staples = stapleItems(in: ItemCatalog.all).map { ShopStockEntry(itemID: $0.id, staple: true) }

        var candidates = ItemCatalog.all
            .filter { stocked($0) && KineticsPrices.isGear($0.kind) }
        var stream = SeededStream(seed: userSeed, name: "shop", ordinals: [day])
        var gear: [ShopStockEntry] = []
        while gear.count < rules.rotatingGearCount, !candidates.isEmpty {
            let index = stream.draw(0, candidates.count - 1)
            gear.append(ShopStockEntry(itemID: candidates.remove(at: index).id, staple: false))
        }
        return staples + gear
    }

    static func stapleItems(in items: [ItemDefinition]) -> [ItemDefinition] {
        items.filter { stocked($0) && ($0.kind == .food || $0.kind == .potion) }
    }

    /// Unticking `sold_in_shop`, or leaving `sell_thousandths` blank, keeps an
    /// item off the shelf.
    private static func stocked(_ item: ItemDefinition) -> Bool {
        !item.ledgerSide && item.soldInShop && KineticsPrices.sell(item.id) != nil
    }

    /// Decision 3: a catalogue item may be sold unless it is worn, ledger-side
    /// (lamps, fragments and the ledger potions are XP-shaped) or unpriced, as
    /// coins are. What the shop pays for one, in thousandths of a Kinetic.
    public static func sellable(_ itemID: ItemID, worn: Bool) -> Result<Int64, ShopSellRefusal> {
        guard let item = ItemCatalog.item(itemID) else { return .failure(.unknownItem) }
        guard !worn else { return .failure(.worn) }
        guard !item.ledgerSide else { return .failure(.ledgerSide) }
        guard let price = KineticsPrices.sell(itemID) else { return .failure(.unpriced) }
        return .success(price)
    }
}
