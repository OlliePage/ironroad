import Foundation

/// The numbers a character brings to a fight, read from levels and nothing
/// else. Never trained directly; never stored. Hit points, Stamina and Chi
/// are the three bars; the rest are the legible statistics behind them.
public struct CombatStatistics: Codable, Sendable, Equatable {
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    /// Maximum Stamina, full at every fight's start.
    public let stamina: Int
    /// Stamina returned at the start of every turn after the first.
    public let staminaRegen: Int
    /// What Flee is measured against. Under v2 and v3, the mean of the two
    /// cardio skills, same as Stamina. Under v4 (decision 10a), endurance
    /// alone — conditioning already feeds Stamina, so this gives the two
    /// cardio skills distinct jobs.
    public let escape: Int
    public let prayer: Int
    /// The Chi pool, full at every fight's start. Only Temper (rules v6) puts
    /// any back during it.
    public let chi: Int
    /// Rules v3 only: one figure per attack card, in card order, each the mean
    /// of the lifting skills `DamageSkills` names for that attack. Snapshotted
    /// when the fight opens, so a later edit to the table never changes a fight
    /// in progress. Absent under v2, whose attacks all read `maxHit`, which
    /// keeps every v2 snapshot's JSON byte-identical.
    public let maxHitByAttack: [Int]?
    /// Rules v6 on: the highest lifting level, which Iron Grip reads in place
    /// of an attack's own figure. Absent below v6, as `maxHitByAttack` is
    /// below v3, so every older snapshot's JSON stays byte-identical.
    public let highestLifting: Int?

    public init(
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        stamina: Int, staminaRegen: Int, escape: Int, prayer: Int, chi: Int,
        maxHitByAttack: [Int]? = nil, highestLifting: Int? = nil
    ) {
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.stamina = stamina
        self.staminaRegen = staminaRegen
        self.escape = escape
        self.prayer = prayer
        self.chi = chi
        self.maxHitByAttack = maxHitByAttack
        self.highestLifting = highestLifting
    }

    /// The one level a creature measures a traveller by under rules v7: the mean
    /// of the three figures it has too. Levels alone set them, so gear taken
    /// off, food left behind or a fight lost never makes a creature weaker.
    public var fightingLevel: Int { (maxHit + accuracy + defence) / 3 }

    /// `weapon` has no default: under v3 it decides every attack's figure, and
    /// a caller that forgot it would silently get Punch and Kick's. Pass nil
    /// only for a character who really is bare-handed. `bodyMassKilograms` is
    /// the seven-day average; v5 reads it for hit points, earlier rules
    /// ignore it, and nil means the rules' reference mass.
    public static func project(
        levelsBySkill: [Skill: Int],
        weapon: ItemID?,
        bodyMassKilograms: Double? = nil,
        rules: CombatRules = .default
    ) -> CombatStatistics {
        func level(_ skill: Skill) -> Int {
            max(LevelCurve.minimumLevel,
                min(LevelCurve.maximumLevel, levelsBySkill[skill] ?? LevelCurve.minimumLevel))
        }
        func mean(_ skills: [Skill]) -> Int {
            skills.reduce(0) { $0 + level($1) } / skills.count
        }

        let prayer = level(.prayer)
        let cardio = mean([.endurance, .conditioning])
        let clampedLevels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level($0)) })
        let hitPoints: Int
        if rules.hitPointsFromLiftingAndMass {
            let mass = min(rules.maximumHitPointBodyMassKilograms, max(rules.minimumHitPointBodyMassKilograms,
                bodyMassKilograms ?? rules.referenceBodyMassKilograms))
            let scaled = Double(rules.hitPointsPerFitnessLevel * mean(Skill.lifting))
                * (mass / rules.referenceBodyMassKilograms).squareRoot()
            hitPoints = rules.baseHitPoints + Int(scaled.rounded(.down))
        } else {
            let fitness = HeadlineNumbers.legacyCombatLevel(levelsBySkill: clampedLevels)
            hitPoints = rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness
        }

        return CombatStatistics(
            maxHit: mean(Skill.lifting),
            accuracy: mean([.core, .forearms, .conditioning]),
            defence: mean([.endurance, .flexibility]),
            hitPoints: hitPoints,
            stamina: rules.staminaBase
                + cardio * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator,
            staminaRegen: rules.staminaRegenBase
                + cardio * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator,
            escape: rules.fleeIsEnduranceGamble ? level(.endurance) : cardio,
            prayer: prayer,
            chi: rules.chiBase + prayer * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator,
            maxHitByAttack: rules.damageFromWeaponSkills
                ? DamageSkills.forAttacks(weapon: weapon)?.map(mean) : nil,
            highestLifting: rules.prayersAreCards ? Skill.lifting.map(level).max() : nil
        )
    }
}
