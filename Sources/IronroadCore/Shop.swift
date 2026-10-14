import Foundation

/// The merchant's rules: how often stock rotates, how much rotating gear it
/// carries, and how buying is priced against the catalogue's own sell price.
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
    /// Buying costs `sellPrice × buyPriceMultiplier`: the sell-for-a-quarter
    /// convention that makes selling a sink rather than a swap.
    /// **Assumption**, per the plan.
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
    /// (`Int.max`) reaches `buyPrice × quantity` before any coin-balance
    /// check, and Swift's `*` traps on overflow rather than returning a
    /// refusal — this is the ceiling that keeps that multiplication in
    /// range for every real catalogue price.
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

/// Whether a shop transaction sold an item for coins or bought one with
/// them. Kept as an enum rather than a bare string: a bare string leaves
/// `signedCoins` (`SQLiteShopStore.swift`) to fail open — anything not
/// exactly `"sell"` would be treated as a debit — where this makes the two
/// cases exhaustive at compile time. `rawValue` is what reaches SQLite and
/// `ShopTransactionResponse.kind` on the wire, unchanged: `"sell"`/`"buy"`.
public enum ShopTransactionKind: String, Codable, Sendable, Equatable {
    case sell
    case buy
}

/// Why an item in the bag cannot be sold (Decision 3).
public enum ShopSellRefusal: Error, Sendable, Equatable {
    case isCoins
    case worn
    case ledgerSide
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
    /// ledger-side — are drawn without replacement from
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
            .filter { !$0.ledgerSide && $0.soldInShop && ($0.kind == .weapon || $0.kind == .armour) }
        var stream = SeededStream(seed: userSeed, name: "shop", ordinals: [day])
        var gear: [ShopStockEntry] = []
        while gear.count < rules.rotatingGearCount, !candidates.isEmpty {
            let index = stream.draw(0, candidates.count - 1)
            gear.append(ShopStockEntry(itemID: candidates.remove(at: index).id, staple: false))
        }
        return staples + gear
    }

    /// Unticking `sold_in_shop` takes a staple off the shelf as it does a
    /// piece of gear.
    static func stapleItems(in items: [ItemDefinition]) -> [ItemDefinition] {
        items.filter { !$0.ledgerSide && $0.soldInShop && ($0.kind == .food || $0.kind == .potion) }
    }

    /// `sellPrice × buyPriceMultiplier` (Decision 2).
    public static func buyPrice(_ item: ItemDefinition, rules: ShopRules = .default) -> Int {
        item.sellPrice * rules.buyPriceMultiplier
    }

    /// Decision 3: a catalogue item may be sold unless it is coins, worn, or
    /// ledger-side (the Ironbound Barbell is unique and never re-rolls, and
    /// lamps, fragments and the ledger potions are XP-shaped, not
    /// coin-shaped). Returns the resolved definition on success, so the
    /// caller need not look it up a second time to price the sale.
    public static func sellable(
        _ itemID: ItemID, worn: Bool
    ) -> Result<ItemDefinition, ShopSellRefusal> {
        guard let item = ItemCatalog.item(itemID) else { return .failure(.unknownItem) }
        guard itemID != ItemCatalog.coins else { return .failure(.isCoins) }
        guard !worn else { return .failure(.worn) }
        guard !item.ledgerSide else { return .failure(.ledgerSide) }
        return .success(item)
    }
}
