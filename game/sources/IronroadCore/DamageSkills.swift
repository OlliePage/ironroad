import Foundation

/// Decision 18: damage comes from the weapon's named lifting skills. The one
/// table of which lifting skills each attack reads under rules v3, held in
/// the content file's `damage_skills` column.
///
/// A fight snapshots the resulting figures when it opens
/// (`CombatStatistics.maxHitByAttack`), so editing a row changes new fights
/// and never one already in progress. Decision 18 names the Iron Maul, the
/// Quarry Blade and the Abbot's Blade. The other rows are
/// assumptions by analogy to its classes (heavy two-handed or crushing swings
/// read back and shoulders like the maul; bladed, thrusting or one-handed
/// weapons read forearms and triceps like the blade), listed with their
/// reasoning in docs/superpowers/plans/2026-09-23-fi-damage-skills.md. The
/// Armoury weapons follow the same two analogies: pierce (dirk, spear) reads
/// as the blade, crush (flail, hammer) as the maul.
public enum DamageSkills {
    /// Assumption A6, in the order of `ItemCatalog.unarmedMoves`: Punch, then Kick.
    public static let unarmed: [[Skill]] = [
        [.chest, .triceps],
        [.quads, .glutes]
    ]

    /// A fight cannot open without its weapon here, so the content check
    /// refuses a weapon whose `damage_skills` is blank.
    public static let byWeapon: [ItemID: [Skill]] = table(from: ItemCatalog.allDetails)

    static func table(from details: [ItemDetails]) -> [ItemID: [Skill]] {
        Dictionary(uniqueKeysWithValues: details.filter { !$0.damageSkills.isEmpty }
            .map { ($0.item.id, $0.damageSkills) })
    }

    /// One list per attack card, in card order. Nil for a weapon with no row.
    public static func forAttacks(weapon: ItemID?) -> [[Skill]]? {
        guard let weapon else { return unarmed }
        guard let skills = byWeapon[weapon], let item = ItemCatalog.item(weapon) else { return nil }
        return item.moves.map { _ in skills }
    }
}
