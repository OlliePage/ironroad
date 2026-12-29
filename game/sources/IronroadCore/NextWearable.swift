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
    /// the equipment pilot, the `gear_drop` rows, the lifting outfits and the
    /// capes given at level 99. The Prayer and Endurance gear has rows too,
    /// which only its own kind of session rolls for.
    ///
    /// The rest is left out so the answer never advertises gear nobody can
    /// have. Add a source here the day it starts to pay:
    /// - Monsters (`SpeciesRegistry`): the released app keeps the world
    ///   closed, so there is no fight to win.
    /// - The shop (`ShopStock`): it stays shut until the world opens
    ///   (`IRONROAD_SHOP_OPEN`).
    /// - Visitors and diaries: they award cosmetics, which ask for no level.
    /// - Mixing (`ItemRecipeBook`): nothing it makes can be worn.
    static let obtainable: Set<ItemID> = obtainable(
        gearDrops: (GearDropTable.builtIn.entries + GearDropTable.builtInSkillGear.entries).map(\.itemID))

    /// The same list for a content file that is still being edited, so that
    /// `ContentChecker` can hold new rows to it before they are compiled.
    static func obtainable(gearDrops: [ItemID]) -> Set<ItemID> {
        Set(EquipmentDropTable.default.entries.map { ItemID(rawValue: $0.itemID.rawValue) }
            + EquipmentPilotCatalog.all.map(\.itemID)
            + gearDrops)
            // The ids, not the live outfits: a file still missing a piece
            // must reach the check that says so.
            .union(OutfitLadder.liveIDs.values.joined())
            .union(SkillCapes.itemIDs)
    }

    /// Nil when no obtainable gear asks for more of `skill` than `peakLevel`,
    /// the best level the skill ever reached. Wearing is judged on that level
    /// (accepted rule EP13) through the same `ItemCatalog.canEquip` the server
    /// calls, so decay never puts gear a player has earned back ahead of them.
    ///
    /// An outfit piece asks for a level in any lifting skill. It is ahead on
    /// every lifting skill's page until one of them has reached that level,
    /// which `bestLiftingLevel` says.
    public static func lookup(skill: Skill, peakLevel: Int, bestLiftingLevel: Int? = nil) -> NextWearable? {
        lookup(skill: skill, peakLevel: peakLevel, bestLiftingLevel: bestLiftingLevel,
               catalogue: ItemCatalog.all, obtainable: obtainable)
    }

    /// The catalogue and its sources are parameters only so a test can put two
    /// pieces at one level; no two share one today.
    static func lookup(
        skill: Skill, peakLevel: Int, bestLiftingLevel: Int? = nil, catalogue: [ItemDefinition], obtainable: Set<ItemID>
    ) -> NextWearable? {
        let ahead = catalogue.filter { item in
            guard let requirement = item.requirement, obtainable.contains(item.id) else { return false }
            guard requirement.skill == skill || requirement.skill == nil && Skill.lifting.contains(skill) else { return false }
            let reached = requirement.skill == nil ? max(peakLevel, bestLiftingLevel ?? peakLevel) : peakLevel
            return !ItemCatalog.canEquip(item, levelsBySkill: [skill: reached])
        }
        guard let level = ahead.compactMap({ $0.requirement?.level }).min() else { return nil }
        return NextWearable(level: level, items: ahead.filter { $0.requirement?.level == level })
    }
}
