/// Defaults for a new forge and for clients without a bag snapshot. The smith's
/// pieces fit the body slot but never enter the ordinary outfit draw.
public enum SmithArmour {
    public static let silver = SmithGear(productID: "silver_stag_cuirass", name: "Silver Stag",
                                         bonusPercent: 25, workouts: 20, repairCost: 40)
    public static let gold = SmithGear(productID: "golden_stag_cuirass", name: "Golden Stag",
                                       bonusPercent: 65, workouts: 12, repairCost: 60)
    public static let products = [silver, gold]

    public static func piece(_ id: ItemID, snapshot: SmithGear? = nil) -> SmithGear? {
        guard let product = products.first(where: { $0.productID == id.rawValue }) else { return nil }
        return snapshot?.productID == id.rawValue ? snapshot : product
    }
}
