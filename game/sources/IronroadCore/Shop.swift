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

/// Whether an item was sold for Kinetics, bought with them, or repaired
/// (`GearWear`), or was won by a workout that has been deleted and was gone from
/// the bag by then. `rawValue` is what reaches SQLite, and
/// `ShopTransactionResponse.kind` for the shop's own two.
public enum ShopTransactionKind: String, Codable, Sendable, Equatable {
    case sell
    case buy
    case repair
    case workoutDeleted = "workout_deleted"
}

/// Why something the player holds cannot be sold (Decision 3).
public enum ShopSellRefusal: Error, Sendable, Equatable {
    case worn
    /// The last Ironbound Barbell.
    case lastOne
    case ledgerSide
    /// A visitor's gift or a diary's reward.
    case keepsake
    case unpriced
    case unknownItem
    case insufficientHeld
    case heldForOpenFight
    /// It reads 0. Repaired for this much, it would sell.
    case broken(repairThousandths: Int64)
}

/// How many of one item a player has, and what holds some of them back.
public struct ShopHolding: Sendable, Equatable {
    public let held: Int
    /// One of them is being worn.
    public let worn: Bool
    /// Food or draughts that the open fight counts on.
    public let packed: Int
    /// What has worn the piece since it was new or last repaired (`GearWear`).
    public let uses: Int

    public init(held: Int, worn: Bool = false, packed: Int = 0, uses: Int = 0) {
        self.held = held
        self.worn = worn
        self.packed = packed
        self.uses = uses
    }
}

/// The most a player may sell of one item now, and what the shop pays for one,
/// in thousandths of a Kinetic.
public struct ShopSale: Sendable, Equatable {
    public let most: Int
    public let thousandths: Int64

    public init(most: Int, thousandths: Int64) {
        self.most = most
        self.thousandths = thousandths
    }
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
    /// ledger-side, and never without a price — are drawn without replacement
    /// from `SeededStream(seed: userSeed, name: "shop", ordinals: [day])`, using
    /// `draw` in the contract's style (`WildEncounter.roll`,
    /// `DropRoll.roll`). No equip-level ceiling: the equip requirement is
    /// the gate, as the fights design says, not the shop.
    public static func stock(
        userSeed: UInt64,
        day: Int64,
        rules: ShopRules = .default
    ) -> [ShopStockEntry] {
        let staples = stapleItems(in: ItemCatalog.all).map { ShopStockEntry(itemID: $0.id, staple: true) }

        var candidates = Self.gear
        var stream = SeededStream(seed: userSeed, name: "shop", ordinals: [day])
        var drawn: [ShopStockEntry] = []
        while drawn.count < rules.rotatingGearCount, !candidates.isEmpty {
            let index = stream.draw(0, candidates.count - 1)
            drawn.append(ShopStockEntry(itemID: candidates.remove(at: index).id, staple: false))
        }
        return staples + drawn
    }

    /// Every piece the daily draw can put on the shelf.
    static let gear = ItemCatalog.all.filter { stocked($0) && KineticsPrices.isGear($0.kind) }

    static func stapleItems(in items: [ItemDefinition]) -> [ItemDefinition] {
        items.filter { stocked($0) && ($0.kind == .food || $0.kind == .potion) }
    }

    /// Unticking `sold_in_shop`, or leaving `sell_thousandths` blank, keeps an
    /// item off the shelf.
    private static func stocked(_ item: ItemDefinition) -> Bool {
        !item.ledgerSide && item.soldInShop && KineticsPrices.sell(item.id) != nil
    }

    /// What visitors and diaries give. A diary pays once, so one sold by
    /// mistake would be gone for good.
    static let keepsakes = Set(RandomEventVisitors.all.map(\.cosmeticItemID))
        .union(RookKeepsake.allCases.map(\.itemID))
        .union(DiaryCatalogue.builtIn.document.rewards.map { ItemID(rawValue: $0.itemID) })

    /// Whether `quantity` of an item can be sold. The list of what a player may
    /// sell and the sale itself both ask this, so they cannot disagree.
    ///
    /// Lamps, fragments and the ledger's own potions are XP in another shape and
    /// never sell. The Ironbound Barbell is on that side too, but spare copies
    /// do sell, always leaving one. Of anything being worn, one stays. A broken
    /// piece is refused last, so a player who hears of the repair can sell the
    /// piece once it is done.
    public static func sale(
        of itemID: ItemID, quantity: Int = 1, from holding: ShopHolding
    ) -> Result<ShopSale, ShopSellRefusal> {
        guard let item = ItemCatalog.item(itemID) else { return .failure(.unknownItem) }
        guard quantity <= holding.held else { return .failure(.insufficientHeld) }
        let isBarbell = EquipmentItemID(rawValue: itemID.rawValue) != nil
        guard !item.ledgerSide || isBarbell else { return .failure(.ledgerSide) }
        guard !keepsakes.contains(itemID) else { return .failure(.keepsake) }
        guard let price = KineticsPrices.sell(itemID, after: holding.uses) else { return .failure(.unpriced) }
        let stays = holding.worn || isBarbell ? 1 : 0
        guard quantity <= holding.held - stays else { return .failure(holding.worn ? .worn : .lastOne) }
        guard quantity <= holding.held - holding.packed else { return .failure(.heldForOpenFight) }
        if let gear = GearConditionPayload(itemID, after: holding.uses), gear.left == 0 {
            return .failure(.broken(repairThousandths: gear.repairThousandths))
        }
        return .success(ShopSale(
            most: min(holding.held - max(stays, holding.packed), ShopConstants.maximumTransactionQuantity), thousandths: price))
    }
}
