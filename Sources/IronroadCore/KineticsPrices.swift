/// What things are worth in Kinetics, read from the content file's
/// `sell_thousandths` column. Every figure is a whole number of thousandths, so
/// a quarter of a Kinetic is exactly 250 and no sum can drift:
/// `KineticsMoneyTests` fails if this file ever names a floating-point type.
///
/// A blank means that nobody has decided a price yet: the item is never sold,
/// bought or stocked.
public enum KineticsPrices {
    /// What the shop pays for junk, by rarity: food, draughts and cosmetics,
    /// wherever they came from. Rarer junk has no price on record.
    static let junk: [ItemRarity: Int64] = [.common: 250, .uncommon: 500, .rare: 1_000]
    /// What the shop pays for weapons and armour, by tier. The strongest grade
    /// (Blackiron, the Fellrunner's Spear) has no price on record.
    static let gear: [Int64] = [2_000, 4_000, 8_000]

    static func isGear(_ kind: ItemKind) -> Bool { kind == .weapon || kind == .armour }

    /// What the shop pays for one. Nil for an unknown item and an unpriced one.
    public static func sell(_ id: ItemID) -> Int64? {
        ItemCatalog.details(of: id)?.sellThousandths
    }

    /// What the shop pays for one after so many uses (`GearWear`): the part of its
    /// price that the piece has left, rounded down. A broken piece never sells.
    static func sell(_ id: ItemID, after uses: Int) -> Int64? {
        guard let use = GearWear.use(of: id) else { return sell(id) }
        return sell(id).map { $0 * Int64(GearWear.left(after: uses, of: use)) / Int64(GearWear.full) }
    }

    /// What the shop charges for one: a multiple of what it pays.
    ///
    /// A purchase takes the player's wear off that piece (`GearWear`), so it never
    /// costs less than a whole one sells for and the repair together. Without
    /// that, a Plate piece reading 25 could be sold and bought back for 30
    /// Kinetics when its repair costs up to 38.
    public static func buy(_ id: ItemID, after uses: Int = 0, rules: ShopRules = .default) -> Int64? {
        sell(id).map { max($0 * Int64(rules.buyPriceMultiplier), $0 + (GearWear.repairThousandths(id, after: uses) ?? 0)) }
    }

    /// `price` for `quantity` of them, or nil where that is too big to hold.
    public static func total(_ price: Int64, quantity: Int) -> Int64? {
        let (total, overflowed) = price.multipliedReportingOverflow(by: Int64(quantity))
        return overflowed ? nil : total
    }

    /// What one unit counts for when a lost fight decides what stays, and when
    /// the pile it left sheds: by price, and by the old `sell_price` between
    /// two of one price.
    struct PileValue: Comparable {
        let thousandths: Int64
        let sellPrice: Int

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.thousandths, lhs.sellPrice) < (rhs.thousandths, rhs.sellPrice)
        }
    }

    /// An unpriced item borrows the price of the dearest priced item of its
    /// kind, gear or junk, whose `sell_price` is no higher than its own. A
    /// blank read as nothing would make a Fellrunner's Spear the first thing
    /// lost. A cape given at level 99 has no price because nobody can buy one,
    /// and nothing is dearer.
    static func pileValue(of id: ItemID, in catalogue: [ItemDetails] = ItemCatalog.allDetails) -> PileValue {
        if SkillCapes.itemIDs.contains(id) { return PileValue(thousandths: .max, sellPrice: .max) }
        guard let details = catalogue.first(where: { $0.item.id == id }) else { return PileValue(thousandths: 0, sellPrice: 0) }
        let item = details.item
        let borrowed = catalogue
            .filter { isGear($0.item.kind) == isGear(item.kind) && $0.item.sellPrice <= item.sellPrice }
            .compactMap(\.sellThousandths).max()
        return PileValue(thousandths: details.sellThousandths ?? borrowed ?? 0, sellPrice: item.sellPrice)
    }
}

/// How an amount of Kinetics is written where quarters matter: "0.25", "16" or
/// "1,234.75", worked out in whole numbers. The pouch and the pill show whole
/// Kinetics instead (`CountFormat`).
public enum KineticsFormat {
    /// The amount without its sign: a purchase is below zero in the ledger, and
    /// the player reads what it cost.
    public static func amount(_ thousandths: Int64) -> String {
        let whole = CountFormat.whole(Int64(thousandths.magnitude / 1_000)), part = Int(thousandths.magnitude % 1_000)
        guard part > 0 else { return whole }
        var digits = String(String(1_000 + part).dropFirst())
        while digits.last == "0" { digits.removeLast() }
        return "\(whole).\(digits)"
    }

    /// "1 Kinetic", and "Kinetics" for any other amount.
    public static func named(_ thousandths: Int64) -> String {
        thousandths.magnitude == 1_000 ? "1 Kinetic" : "\(amount(thousandths)) Kinetics"
    }
}
