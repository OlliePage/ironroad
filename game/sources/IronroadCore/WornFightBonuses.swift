import Foundation

/// What worn gear adds in a fight besides its defence. The numbers are the
/// approved Armoury's (14 October 2026,
/// `design/items/approved/armoury-v1/balance-draft/catalogue.json`).
///
/// They go into the numbers a fight opens with, which the fight keeps, so a
/// change here reaches new fights only and needs no new combat rules.
public enum WornFightBonuses {
    public enum Bonus: Sendable, Equatable {
        case maximumStamina(Int)
        case chi(Int)
        /// Points of the chance to flee, in a hundred.
        case escapeChance(Int)
        /// Levels added to the ones every blow is read from.
        case maxHit(Int)
    }

    static let table: [ItemID: Bonus] = [
        "abbey_cowl": .chi(1), "abbey_robe": .chi(2), "abbey_robe_skirt": .chi(1),
        "still_hour_cowl": .chi(2), "still_hour_robe": .chi(3), "still_hour_skirt": .chi(2),
        "still_hour_handwraps": .chi(1), "still_hour_slippers": .chi(1),
        "book_of_the_dead": .chi(6),
        "fellrunners_vest": .maximumStamina(1), "fellrunners_studs": .escapeChance(5),
        "tidewalker_hood": .maximumStamina(1), "tidewalker_coat": .maximumStamina(1), "tidewalker_breeches": .maximumStamina(1),
        "tidewalker_gloves": .escapeChance(5), "tidewalker_boots": .escapeChance(5),
        "cape_of_the_iron_bar": .maxHit(3), "cape_of_the_long_road": .maximumStamina(2), "cape_of_the_still_hour": .chi(3)
    ]

    /// `statistics` with everything `worn` adds.
    ///
    /// A cape counts only while its skill stands at 99 today. It may still be
    /// worn after the skill has faded, by the rule all gear follows (EP13), and
    /// then it is a cape and no more.
    ///
    /// Boots make it likelier that you get away. They do not teach you to flee:
    /// the level that opens Flee is asked of the legs alone.
    public static func applied(
        to statistics: CombatStatistics, worn: some Sequence<ItemID>, levelsBySkill: [Skill: Int], rules: CombatRules = .default
    ) -> CombatStatistics {
        var stamina = 0, chi = 0, escapeChance = 0, maxHit = 0
        for itemID in Set(worn) {
            if let skill = SkillCapes.skill(of: itemID), (levelsBySkill[skill] ?? LevelCurve.minimumLevel) < SkillCapes.level { continue }
            switch table[itemID] {
            case .maximumStamina(let amount): stamina += amount
            case .chi(let amount): chi += amount
            case .escapeChance(let amount): escapeChance += amount
            case .maxHit(let amount): maxHit += amount
            case nil: break
            }
        }
        guard stamina + chi + escapeChance + maxHit > 0 else { return statistics }
        let canFlee = rules.fleeIsEnduranceGamble && statistics.escape >= rules.fleeUnlockEnduranceLevel
        return CombatStatistics(
            maxHit: statistics.maxHit + maxHit, accuracy: statistics.accuracy, defence: statistics.defence,
            hitPoints: statistics.hitPoints, stamina: statistics.stamina + stamina, staminaRegen: statistics.staminaRegen,
            escape: statistics.escape + (canFlee ? escapeChance / max(1, rules.escapePerPointPercent) : 0),
            prayer: statistics.prayer, chi: statistics.chi + chi,
            maxHitByAttack: statistics.maxHitByAttack?.map { $0 + maxHit }, highestLifting: statistics.highestLifting
        )
    }

    /// What the app says of one piece. Nil for a piece that adds only defence.
    public static func fact(_ itemID: ItemID) -> String? {
        guard let bonus = table[itemID] else { return nil }
        let while99 = SkillCapes.skill(of: itemID).map { " while \($0.displayName) stands at level \(SkillCapes.level)" } ?? ""
        switch bonus {
        case .maximumStamina(let amount): return "+\(amount) Stamina\(while99)"
        case .chi(let amount): return "+\(amount) Chi\(while99)"
        case .escapeChance(let amount): return "+\(amount)% chance to flee"
        case .maxHit(let amount): return "You hit as if \(amount) levels stronger\(while99)"
        }
    }
}
