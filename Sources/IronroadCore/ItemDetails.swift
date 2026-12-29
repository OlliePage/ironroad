/// How special an item is, as Ollie recorded it in the content file's
/// `rarity` column. It decides how big the celebration is when a drop is
/// opened (`OpenedDropCelebration`), and never the odds, which are
/// `gear_drop`'s.
///
/// Most items have none. A blank means that nobody has decided yet, not that
/// the item is common, so never guess one from its odds, price or name.
public enum ItemRarity: String, CaseIterable, Sendable {
    case common
    case uncommon
    case rare
    case epic
    case legendary
}

/// An item with the parts of its row that `ItemDefinition` leaves out. They
/// stay off the definition because every Equipment Pilot find is stored with
/// a copy of one, and the frozen catalogues compare it field by field.
struct ItemDetails: Sendable, Equatable {
    let item: ItemDefinition
    /// Empty for anything but a weapon (`DamageSkills`).
    let damageSkills: [Skill]
    /// Nil keeps the item out of the log (`ItemLogCatalogue`).
    let logGroup: ItemLogGroup?
    let logWhenFound: Bool
    let examine: String?
    let rarity: ItemRarity?
    /// What the shop pays for one, in thousandths of a Kinetic
    /// (`KineticsPrices`). Nil when nobody has priced it.
    let sellThousandths: Int64?
}
