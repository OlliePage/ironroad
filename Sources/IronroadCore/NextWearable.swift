/// What one skill lets a player wear next: the lowest level above their best
/// that some gear asks for, and every piece that asks for exactly that level.
/// All of them, because nobody has chosen which should speak for the rest.
public struct NextWearable: Sendable, Equatable {
    public let level: Int
    /// In catalogue order.
    public let items: [ItemDefinition]

    public init(level: Int, items: [ItemDefinition]) {
        self.level = level
        self.items = items
    }

    /// Gear a player can come by today. The catalogue marks nothing as
    /// unreleased, so a piece counts only when a source that pays today names
    /// it, and today every such source is a workout: the Barbell's own table,
    /// the equipment pilot and the `gear_drop` rows.
    ///
    /// The rest is left out so the answer never advertises gear nobody can
    /// have. Add a source here the day it starts to pay:
    /// - Monsters (`SpeciesRegistry`): the released app keeps the world
    ///   closed, so there is no fight to win.
    /// - The shop (`ShopStock`): it has refused every sale since coins went.
    /// - Visitors and diaries: they award cosmetics, which ask for no level.
    /// - Mixing (`ItemRecipeBook`): nothing it makes can be worn.
    static let obtainable: Set<ItemID> = obtainable(gearDrops: GearDropTable.builtIn.entries.map(\.itemID))

    /// The same list for a content file that is still being edited, so that
    /// `ContentChecker` can hold new rows to it before they are compiled.
    static func obtainable(gearDrops: [ItemID]) -> Set<ItemID> {
        Set(EquipmentDropTable.default.entries.map { ItemID(rawValue: $0.itemID.rawValue) }
            + EquipmentPilotCatalog.all.map(\.itemID)
            + gearDrops)
    }

    /// Nil when no obtainable gear asks for more of `skill` than `peakLevel`,
    /// the best level the skill ever reached. Wearing is judged on that level
    /// (accepted rule EP13) through the same `ItemCatalog.canEquip` the server
    /// calls, so decay never puts gear a player has earned back ahead of them.
    public static func lookup(skill: Skill, peakLevel: Int) -> NextWearable? {
        lookup(skill: skill, peakLevel: peakLevel, catalogue: ItemCatalog.all, obtainable: obtainable)
    }

    /// The catalogue and its sources are parameters only so a test can put two
    /// pieces at one level; no two share one today.
    static func lookup(
        skill: Skill, peakLevel: Int, catalogue: [ItemDefinition], obtainable: Set<ItemID>
    ) -> NextWearable? {
        let ahead = catalogue.filter {
            $0.requirement?.skill == skill && obtainable.contains($0.id)
                && !ItemCatalog.canEquip($0, levelsBySkill: [skill: peakLevel])
        }
        guard let level = ahead.compactMap({ $0.requirement?.level }).min() else { return nil }
        return NextWearable(level: level, items: ahead.filter { $0.requirement?.level == level })
    }
}
