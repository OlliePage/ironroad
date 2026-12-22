import Foundation

/// What of a species the player may see on the encounter card, on the plate in
/// the fight and in the intent panel. Yes or no only: it has nowhere to carry a
/// figure, because nothing shown before a strike may predict its damage
/// (docs/product/2026-09-08-intent-only-combat.md).
public struct SpeciesSight: Sendable, Equatable {
    public let showsWeakness: Bool
    public let showsResistances: Bool
    /// The pending move's name and what it means.
    public let showsMoveMeanings: Bool
}

/// Aura sight: a high enough Prayer level shows a species' weakness, then its
/// resistances, then what its moves mean, before any fight has taught them
/// (docs/product/2026-09-23-item-concepts-and-drop-table.md, "Aura sight").
/// It only ever adds to what the compendium's reveal states show.
public enum AuraSight {
    public static let weaknessPrayerLevel = 40
    /// [ASSUMPTION] The decision says "strengths and resistances" here. What a
    /// species is strong at, its lean, is on the card for everyone already, so
    /// this step adds the resistances alone.
    public static let resistancesPrayerLevel = 60
    public static let moveMeaningsPrayerLevel = 80

    /// What a Prayer level shows on its own. `bonusLevels` is for gear that
    /// counts as more Prayer levels here and nowhere else; nothing in the
    /// catalogue does yet.
    public static func sight(prayerLevel: Int, bonusLevels: Int = 0) -> SpeciesSight {
        let level = prayerLevel + bonusLevels
        return SpeciesSight(
            showsWeakness: level >= weaknessPrayerLevel,
            showsResistances: level >= resistancesPrayerLevel,
            showsMoveMeanings: level >= moveMeaningsPrayerLevel
        )
    }

    /// The same, with what fights have earned. Whichever shows more wins, part
    /// by part, so a low Prayer level hides nothing `revealState` already shows.
    public static func sight(
        prayerLevel: Int, bonusLevels: Int = 0, revealState: RevealState
    ) -> SpeciesSight {
        let aura = sight(prayerLevel: prayerLevel, bonusLevels: bonusLevels)
        return SpeciesSight(
            showsWeakness: aura.showsWeakness || revealState >= .encountered,
            showsResistances: aura.showsResistances || revealState >= .encountered,
            showsMoveMeanings: aura.showsMoveMeanings || revealState >= .killedRepeatedly
        )
    }
}
