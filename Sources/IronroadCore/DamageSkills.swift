import Foundation

/// Decision 18: damage comes from the weapon's named lifting skills. The one
/// table of which lifting skills each attack reads under rules v3.
///
/// A fight snapshots the resulting figures when it opens
/// (`CombatStatistics.maxHitByAttack`), so editing a row changes new fights
/// and never one already in progress. The rows decision 18 does not name are
/// assumptions by analogy to its classes (heavy two-handed or crushing swings
/// read back and shoulders like the maul; bladed, thrusting or one-handed
/// weapons read forearms and triceps like the blade), listed with their
/// reasoning in docs/superpowers/plans/2026-09-23-fi-damage-skills.md.
public enum DamageSkills {
    /// Assumption A6, in the order of `ItemCatalog.unarmedMoves`: Punch, then Kick.
    public static let unarmed: [[Skill]] = [
        [.chest, .triceps],
        [.quads, .glutes]
    ]

    public static let byWeapon: [ItemID: [Skill]] = [
        // Decision 18.
        "iron_maul": [.back, .shoulders],
        "quarry_blade": [.forearms, .triceps],
        "abbot_blade": [.forearms, .triceps],
        // Heavy crushing or two-handed swings, read as the maul.
        "moor_cudgel": [.back, .shoulders],
        "reeve_hammer": [.back, .shoulders],
        "wood_axe": [.back, .shoulders],
        "ironbound_barbell": [.back, .shoulders],
        // Bladed, thrusting or one-handed, read as the blade.
        "rusted_dirk": [.forearms, .triceps],
        "ash_spear": [.forearms, .triceps],
        "hart_spear": [.forearms, .triceps],
        "ember_brand": [.forearms, .triceps],
        "ash_king_brand": [.forearms, .triceps],
        "pitch_torch": [.forearms, .triceps],
        // The Armoury weapons follow the same two analogies: a fight cannot
        // open without a row, so each new weapon needs one. Pierce (dirk,
        // spear) reads as the blade, crush (flail, hammer) as the maul.
        "stack_pin_dirk": [.forearms, .triceps],
        "fellrunners_spear": [.forearms, .triceps],
        "plate_flail": [.back, .shoulders],
        "braemar_hammer": [.back, .shoulders]
    ]

    /// One list per attack card, in card order. Nil for a weapon with no row.
    public static func forAttacks(weapon: ItemID?) -> [[Skill]]? {
        guard let weapon else { return unarmed }
        guard let skills = byWeapon[weapon], let item = ItemCatalog.item(weapon) else { return nil }
        return item.moves.map { _ in skills }
    }
}
