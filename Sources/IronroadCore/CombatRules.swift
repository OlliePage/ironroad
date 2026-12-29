import Foundation

/// Every constant the fight uses. Frozen as `v2`, `v3` and `v4`; a fight
/// replays under the version it was opened with forever, exactly as
/// `RecoveryEnergyRules` promises for the Energy ledger. v3 is live in
/// production (27 September) and must stay byte-for-byte as shipped, so a new
/// mechanic never edits an already-frozen version's static definition — it
/// lands in a new one. All of these are calibration except
/// `damageFromWeaponSkills` (the mechanic v3 changes),
/// `fleeIsEnduranceGamble` (the mechanic v4 changes),
/// `hitPointsFromLiftingAndMass` (the mechanic v5 changes),
/// `prayersAreCards` (the mechanic v6 changes) and those under
/// "How hard a fight is" (the mechanics v7 changes).
public struct CombatRules: Sendable, Equatable {
    public let schemaVersion: Int
    /// Decision 18. When true, each attack reads the snapshot's
    /// `CombatStatistics.maxHitByAttack` (the mean of the lifting skills
    /// `DamageSkills` names for it); when false, every attack reads `maxHit`,
    /// the mean of all eleven.
    public let damageFromWeaponSkills: Bool

    // Hit points and Chi.
    public let baseHitPoints: Int
    /// Decision 19. When true, hit points read the mean lifting level scaled
    /// by √(body mass / reference), mass held to the clamp below; when false,
    /// the fitness level. Muscle absorbs damage; cardio owns Stamina and Flee.
    public let hitPointsFromLiftingAndMass: Bool
    /// The body mass at which the mass factor is exactly 1, and the figure
    /// used when no body mass is known.
    public let referenceBodyMassKilograms: Double
    public let minimumHitPointBodyMassKilograms: Double
    public let maximumHitPointBodyMassKilograms: Double
    public let hitPointsPerFitnessLevel: Int
    public let chiBase: Int
    public let chiPerLevelNumerator: Int
    public let chiPerLevelDenominator: Int

    // Hitting.
    public let baseHitChancePercent: Int
    public let hitChancePerPointPercent: Int
    public let minimumHitChancePercent: Int
    public let maximumHitChancePercent: Int
    public let critBasePercent: Int
    public let critPerAccuracyPointNumerator: Int
    public let critPerAccuracyPointDenominator: Int
    public let maximumCritChancePercent: Int
    public let critMultiplierPercent: Int

    // Damage.
    public let maxHitScalePercent: Int
    public let varianceFloorPercent: Int
    public let superEffectivePercent: Int
    public let notVeryEffectivePercent: Int
    public let unarmedPower: Int

    // Stamina: a pool for the whole fight, refilled by the regeneration at
    // each turn's start, never above the maximum. Both from the cardio levels.
    public let staminaBase: Int
    public let staminaPerLevelNumerator: Int
    public let staminaPerLevelDenominator: Int
    public let staminaRegenBase: Int
    public let staminaRegenPerLevelNumerator: Int
    public let staminaRegenPerLevelDenominator: Int
    public let catchBreathRestore: Int

    // Block: points raised for one turn, from defence and worn armour.
    public let blockBasePoints: Int
    public let blockPerDefencePointNumerator: Int
    public let blockPerDefencePointDenominator: Int
    public let blockPerArmourPointNumerator: Int
    public let blockPerArmourPointDenominator: Int
    public let blockStaminaCost: Int

    // Card costs the catalogue does not own.
    public let punchStaminaCost: Int
    public let kickStaminaCost: Int
    public let kickStaggerChancePercent: Int
    public let consumableStaminaCost: Int

    // Full block: chance of staggering the enemy.
    public let staggerChancePerDefencePointNumerator: Int
    public let staggerChancePerDefencePointDenominator: Int
    public let maximumStaggerChancePercent: Int

    // Running. Decision 10a, fi-flee. `escapeBasePercent`/
    // `escapePerPointPercent`/`minimumEscapePercent`/`maximumEscapePercent`
    // are `Flee.chancePercent`'s clamp; each version sets its own.
    // `fleeIsEnduranceGamble` is the mechanic v4 changes: true moves the lock
    // to a flat `fleeUnlockEnduranceLevel` and the roll's pivot to the
    // species' `pursuitRating`, and charges `fleeStaminaCost` Stamina on
    // every attempt. False (v2 and the frozen v3) keeps the older
    // per-species `escapeThreshold` doing both jobs, free.
    public let escapeBasePercent: Int
    public let escapePerPointPercent: Int
    public let minimumEscapePercent: Int
    public let maximumEscapePercent: Int
    public let fleeIsEnduranceGamble: Bool
    /// v4 only. Ollie, 28 September 2026: unlock at Endurance 50 (grill-
    /// session-decisions.md's decision 10a amendment; closes what had been
    /// the "Still open" list's flee-unlock item).
    public let fleeUnlockEnduranceLevel: Int
    /// v4 only. Ollie, 28 September 2026: 5 Stamina. Spent on every Flee
    /// attempt, success or failure, so repeated attempts are self-limiting
    /// (decision 10a). Zero under v2 and v3, unchanged.
    public let fleeStaminaCost: Int

    // Buffs and prayers.
    /// Decision 31. When true, the five prayers are cards paid for in Chi and
    /// none of them changes a number; when false, they are the older five
    /// switches, which raise numbers and drain Chi every turn.
    public let prayersAreCards: Bool
    public let buffDurationTurns: Int
    public let redemptionThresholdPercent: Int
    public let redemptionHealPercent: Int
    /// At and above this prayer level a fourth item is always kept on death.
    public let protectItemPrayerLevel: Int

    // How hard a fight is (docs/product/2026-12-29-how-hard-a-fight-is.md).
    /// How strong a creature is against the traveller it meets. Nil leaves
    /// every creature as the registry has it, whoever comes.
    public let creatureStrength: CreatureStrength?
    /// A creature's heavy move cannot miss: it is answered or it is taken.
    public let heavyMoveAlwaysLands: Bool
    /// What a creature's heavy move does to somebody with no Block up, as a
    /// share of what it does to somebody who guards. Answer it or fall.
    public let unguardedHeavyPercent: Int
    /// How often Stone Skin can be played in one fight. Nil is no limit.
    public let stoneSkinsPerFight: Int?
    /// When true, a hit is cut to a whole number once, at its end; when false,
    /// at every step on the way. Cut at every step, a weapon that should do 11.9
    /// did 11 until a level made it 12, so fights grew harder for three levels
    /// and easier at the fourth.
    public let damageRoundsOnce: Bool

    // Death.
    public let keptItemsOnDeath: Int
    public let protectItemBonus: Int
    public let pileRotIntervalDays: Int

    // Compendium.
    public let killedRepeatedlyThreshold: Int
    /// The first reveal state whose card carries the creature's Max Hit.
    public let creatureMaxHitRevealState: RevealState
    /// The first reveal state whose card carries each move's Max Hit.
    public let moveMaxHitRevealState: RevealState

    public init(
        schemaVersion: Int = 2,
        damageFromWeaponSkills: Bool = false,
        baseHitPoints: Int = 20,
        hitPointsPerFitnessLevel: Int = 4,
        chiBase: Int = 4,
        chiPerLevelNumerator: Int = 1,
        chiPerLevelDenominator: Int = 2,
        baseHitChancePercent: Int = 70,
        hitChancePerPointPercent: Int = 1,
        minimumHitChancePercent: Int = 10,
        maximumHitChancePercent: Int = 95,
        critBasePercent: Int = 5,
        critPerAccuracyPointNumerator: Int = 1,
        critPerAccuracyPointDenominator: Int = 5,
        maximumCritChancePercent: Int = 30,
        critMultiplierPercent: Int = 150,
        maxHitScalePercent: Int = 3,
        varianceFloorPercent: Int = 85,
        superEffectivePercent: Int = 150,
        notVeryEffectivePercent: Int = 50,
        unarmedPower: Int = 4,
        staminaBase: Int = 5,
        staminaPerLevelNumerator: Int = 1,
        staminaPerLevelDenominator: Int = 10,
        staminaRegenBase: Int = 2,
        staminaRegenPerLevelNumerator: Int = 1,
        staminaRegenPerLevelDenominator: Int = 33,
        catchBreathRestore: Int = 3,
        blockBasePoints: Int = 2,
        blockPerDefencePointNumerator: Int = 1,
        blockPerDefencePointDenominator: Int = 2,
        blockPerArmourPointNumerator: Int = 1,
        blockPerArmourPointDenominator: Int = 2,
        blockStaminaCost: Int = 2,
        punchStaminaCost: Int = 1,
        kickStaminaCost: Int = 2,
        kickStaggerChancePercent: Int = 20,
        consumableStaminaCost: Int = 1,
        staggerChancePerDefencePointNumerator: Int = 1,
        staggerChancePerDefencePointDenominator: Int = 2,
        maximumStaggerChancePercent: Int = 50,
        escapeBasePercent: Int = 50,
        escapePerPointPercent: Int = 2,
        minimumEscapePercent: Int = 10,
        maximumEscapePercent: Int = 95,
        fleeIsEnduranceGamble: Bool = false,
        fleeUnlockEnduranceLevel: Int = 50,
        fleeStaminaCost: Int = 0,
        hitPointsFromLiftingAndMass: Bool = false,
        referenceBodyMassKilograms: Double = 80,
        minimumHitPointBodyMassKilograms: Double = 40,
        maximumHitPointBodyMassKilograms: Double = 160,
        prayersAreCards: Bool = false,
        buffDurationTurns: Int = 3,
        redemptionThresholdPercent: Int = 25,
        redemptionHealPercent: Int = 50,
        protectItemPrayerLevel: Int = 30,
        creatureStrength: CreatureStrength? = nil,
        heavyMoveAlwaysLands: Bool = false,
        unguardedHeavyPercent: Int = 100,
        stoneSkinsPerFight: Int? = nil,
        damageRoundsOnce: Bool = false,
        keptItemsOnDeath: Int = 3,
        protectItemBonus: Int = 1,
        pileRotIntervalDays: Int = 3,
        killedRepeatedlyThreshold: Int = 5,
        // [ASSUMPTION] The creature's Max Hit takes the card's old raw-stat
        // slot, shown from the first encounter; a move's waits until the move
        // is learned, because the fights design keeps "how hard the move
        // hits" back until the killed-n-times state.
        creatureMaxHitRevealState: RevealState = .encountered,
        moveMaxHitRevealState: RevealState = .killedRepeatedly
    ) {
        precondition(schemaVersion > 0)
        precondition(baseHitPoints > 0 && hitPointsPerFitnessLevel > 0)
        precondition(referenceBodyMassKilograms > 0 && minimumHitPointBodyMassKilograms > 0)
        precondition(minimumHitPointBodyMassKilograms <= maximumHitPointBodyMassKilograms)
        precondition(chiBase >= 0 && chiPerLevelNumerator >= 0 && chiPerLevelDenominator > 0)
        precondition(0 <= minimumHitChancePercent && minimumHitChancePercent <= baseHitChancePercent)
        precondition(baseHitChancePercent <= maximumHitChancePercent && maximumHitChancePercent <= 100)
        precondition(hitChancePerPointPercent >= 0)
        precondition(critBasePercent >= 0 && critPerAccuracyPointDenominator > 0 && maximumCritChancePercent <= 100)
        precondition(critMultiplierPercent >= 100)
        precondition(maxHitScalePercent >= 0)
        precondition(1 <= varianceFloorPercent && varianceFloorPercent <= 100)
        precondition(superEffectivePercent >= 100 && notVeryEffectivePercent <= 100 && notVeryEffectivePercent > 0)
        precondition(unarmedPower > 0)
        precondition(staminaBase > 0 && staminaPerLevelNumerator >= 0 && staminaPerLevelDenominator > 0)
        precondition(staminaRegenBase > 0 && staminaRegenPerLevelNumerator >= 0 && staminaRegenPerLevelDenominator > 0)
        precondition(catchBreathRestore > 0)
        precondition(blockBasePoints >= 0 && blockPerDefencePointDenominator > 0 && blockPerArmourPointDenominator > 0)
        precondition(blockPerDefencePointNumerator >= 0 && blockPerArmourPointNumerator >= 0)
        precondition(blockStaminaCost >= 0 && punchStaminaCost >= 0 && kickStaminaCost >= punchStaminaCost)
        precondition(0 <= kickStaggerChancePercent && kickStaggerChancePercent <= 100)
        precondition(consumableStaminaCost >= 0)
        precondition(protectItemPrayerLevel >= LevelCurve.minimumLevel)
        precondition(staggerChancePerDefencePointDenominator > 0 && maximumStaggerChancePercent <= 100)
        precondition(0 <= minimumEscapePercent && minimumEscapePercent <= escapeBasePercent)
        precondition(escapeBasePercent <= maximumEscapePercent && maximumEscapePercent <= 100)
        precondition(escapePerPointPercent >= 0)
        precondition(fleeUnlockEnduranceLevel >= 0 && fleeStaminaCost >= 0)
        precondition(buffDurationTurns > 0)
        precondition(0 < redemptionThresholdPercent && redemptionThresholdPercent < 100)
        precondition(0 < redemptionHealPercent && redemptionHealPercent <= 100)
        precondition(unguardedHeavyPercent >= 100)
        precondition((stoneSkinsPerFight ?? 0) >= 0)
        precondition(keptItemsOnDeath >= 0 && protectItemBonus >= 0 && pileRotIntervalDays > 0)
        precondition(killedRepeatedlyThreshold >= 1)

        self.schemaVersion = schemaVersion
        self.damageFromWeaponSkills = damageFromWeaponSkills
        self.baseHitPoints = baseHitPoints
        self.hitPointsPerFitnessLevel = hitPointsPerFitnessLevel
        self.hitPointsFromLiftingAndMass = hitPointsFromLiftingAndMass
        self.referenceBodyMassKilograms = referenceBodyMassKilograms
        self.minimumHitPointBodyMassKilograms = minimumHitPointBodyMassKilograms
        self.maximumHitPointBodyMassKilograms = maximumHitPointBodyMassKilograms
        self.chiBase = chiBase
        self.chiPerLevelNumerator = chiPerLevelNumerator
        self.chiPerLevelDenominator = chiPerLevelDenominator
        self.baseHitChancePercent = baseHitChancePercent
        self.hitChancePerPointPercent = hitChancePerPointPercent
        self.minimumHitChancePercent = minimumHitChancePercent
        self.maximumHitChancePercent = maximumHitChancePercent
        self.critBasePercent = critBasePercent
        self.critPerAccuracyPointNumerator = critPerAccuracyPointNumerator
        self.critPerAccuracyPointDenominator = critPerAccuracyPointDenominator
        self.maximumCritChancePercent = maximumCritChancePercent
        self.critMultiplierPercent = critMultiplierPercent
        self.maxHitScalePercent = maxHitScalePercent
        self.varianceFloorPercent = varianceFloorPercent
        self.superEffectivePercent = superEffectivePercent
        self.notVeryEffectivePercent = notVeryEffectivePercent
        self.unarmedPower = unarmedPower
        self.staminaBase = staminaBase
        self.staminaPerLevelNumerator = staminaPerLevelNumerator
        self.staminaPerLevelDenominator = staminaPerLevelDenominator
        self.staminaRegenBase = staminaRegenBase
        self.staminaRegenPerLevelNumerator = staminaRegenPerLevelNumerator
        self.staminaRegenPerLevelDenominator = staminaRegenPerLevelDenominator
        self.catchBreathRestore = catchBreathRestore
        self.blockBasePoints = blockBasePoints
        self.blockPerDefencePointNumerator = blockPerDefencePointNumerator
        self.blockPerDefencePointDenominator = blockPerDefencePointDenominator
        self.blockPerArmourPointNumerator = blockPerArmourPointNumerator
        self.blockPerArmourPointDenominator = blockPerArmourPointDenominator
        self.blockStaminaCost = blockStaminaCost
        self.punchStaminaCost = punchStaminaCost
        self.kickStaminaCost = kickStaminaCost
        self.kickStaggerChancePercent = kickStaggerChancePercent
        self.consumableStaminaCost = consumableStaminaCost
        self.staggerChancePerDefencePointNumerator = staggerChancePerDefencePointNumerator
        self.staggerChancePerDefencePointDenominator = staggerChancePerDefencePointDenominator
        self.maximumStaggerChancePercent = maximumStaggerChancePercent
        self.escapeBasePercent = escapeBasePercent
        self.escapePerPointPercent = escapePerPointPercent
        self.minimumEscapePercent = minimumEscapePercent
        self.maximumEscapePercent = maximumEscapePercent
        self.fleeIsEnduranceGamble = fleeIsEnduranceGamble
        self.fleeUnlockEnduranceLevel = fleeUnlockEnduranceLevel
        self.fleeStaminaCost = fleeStaminaCost
        self.prayersAreCards = prayersAreCards
        self.buffDurationTurns = buffDurationTurns
        self.redemptionThresholdPercent = redemptionThresholdPercent
        self.redemptionHealPercent = redemptionHealPercent
        self.protectItemPrayerLevel = protectItemPrayerLevel
        self.creatureStrength = creatureStrength
        self.heavyMoveAlwaysLands = heavyMoveAlwaysLands
        self.unguardedHeavyPercent = unguardedHeavyPercent
        self.stoneSkinsPerFight = stoneSkinsPerFight
        self.damageRoundsOnce = damageRoundsOnce
        self.keptItemsOnDeath = keptItemsOnDeath
        self.protectItemBonus = protectItemBonus
        self.pileRotIntervalDays = pileRotIntervalDays
        self.killedRepeatedlyThreshold = killedRepeatedlyThreshold
        self.creatureMaxHitRevealState = creatureMaxHitRevealState
        self.moveMaxHitRevealState = moveMaxHitRevealState
    }

    /// Frozen. A fight opened under v2 replays under v2 after any later
    /// default changes. v1, the menu-and-parry engine, is retired: its play
    /// model no longer exists, so no v1 log can replay and none is kept.
    public static let v2 = CombatRules(schemaVersion: 2)
    /// Frozen. v2 with damage from the wielded weapon's lifting skills
    /// (decision 18), shipped on its own. Live in production since 27
    /// September ("Fight damage now comes from your wielded weapon's lifting
    /// skills") — untouched by any later mechanic, including Flee's. A real
    /// fight already open under this exact definition must keep replaying to
    /// the same result, so nothing here may change again.
    public static let v3 = CombatRules(schemaVersion: 3, damageFromWeaponSkills: true)
    /// Frozen. v3 plus Flee as an endurance gamble (decision 10a, fi-flee): a
    /// flat 50-endurance unlock floor, escape 1 percentage point per
    /// endurance point over the species' pursuit rating clamped to
    /// 15–90 percent, and 5 Stamina spent on every attempt. Both figures are
    /// Ollie's decision, 28 September 2026 (grill-session-decisions.md's
    /// decision 10a amendment), named as their own `CombatRules` fields above
    /// rather than inlined here.
    public static let v4 = CombatRules(
        schemaVersion: 4,
        damageFromWeaponSkills: true,
        escapePerPointPercent: 1,
        minimumEscapePercent: 15,
        maximumEscapePercent: 90,
        fleeIsEnduranceGamble: true,
        fleeUnlockEnduranceLevel: 50,
        fleeStaminaCost: 5
    )
    /// Frozen. v4 plus hit points from lifting and body mass (decision 19,
    /// fi-hit-points): 20 + floor(4 × mean lifting × √(mass / 80 kg)), mass
    /// the seven-day average (decision 35) held to 40–160 kg. The 20 and 4
    /// are Assumption A7, kept after the 14 October balance check
    /// (docs/superpowers/specs/2026-10-14-fi-hit-points-balance.md). Hit
    /// points live in each fight's snapshot, so the engine itself is unchanged.
    public static let v5 = CombatRules(
        schemaVersion: 5,
        damageFromWeaponSkills: true,
        escapePerPointPercent: 1,
        minimumEscapePercent: 15,
        maximumEscapePercent: 90,
        fleeIsEnduranceGamble: true,
        fleeUnlockEnduranceLevel: 50,
        fleeStaminaCost: 5,
        hitPointsFromLiftingAndMass: true
    )
    /// Frozen. v5 plus the prayers as cards (decision 31, fi-prayer-effects):
    /// five new prayers, none of which changes a number, in place of the five
    /// switches. Their levels, Chi and limits are `PrayerRegistry`'s table.
    public static let v6 = CombatRules(
        schemaVersion: 6,
        damageFromWeaponSkills: true,
        escapePerPointPercent: 1,
        minimumEscapePercent: 15,
        maximumEscapePercent: 90,
        fleeIsEnduranceGamble: true,
        fleeUnlockEnduranceLevel: 50,
        fleeStaminaCost: 5,
        hitPointsFromLiftingAndMass: true,
        prayersAreCards: true
    )
    /// v6 made hard (qa-fights-hard, fi-fights-souls): creatures rise
    /// with the traveller and open with their heavy move, that move always lands,
    /// three times as hard on somebody with no Block up, a boss below 70 follows it
    /// with a second blow it does not warn of, Stone Skin works once a fight, and a hit
    /// is cut to a whole number once. `FightDifficultyTests` holds how often it is
    /// won. Not frozen yet: no fight has been opened under it.
    public static let v7 = hard(.v7)
    /// v7 with other numbers, for a test that looks for them. Nothing else
    /// calls it: the numbers a fight is played by are `v7`'s.
    static func hard(
        _ strength: CreatureStrength, superEffectivePercent: Int = 150, notVeryEffectivePercent: Int = 50,
        unguardedHeavyPercent: Int = 300, stoneSkinsPerFight: Int = 1
    ) -> CombatRules {
        CombatRules(
            schemaVersion: 7,
            damageFromWeaponSkills: true,
            superEffectivePercent: superEffectivePercent,
            notVeryEffectivePercent: notVeryEffectivePercent,
            escapePerPointPercent: 1,
            minimumEscapePercent: 15,
            maximumEscapePercent: 90,
            fleeIsEnduranceGamble: true,
            fleeUnlockEnduranceLevel: 50,
            fleeStaminaCost: 5,
            hitPointsFromLiftingAndMass: true,
            prayersAreCards: true,
            creatureStrength: strength,
            heavyMoveAlwaysLands: true,
            unguardedHeavyPercent: unguardedHeavyPercent,
            stoneSkinsPerFight: stoneSkinsPerFight,
            damageRoundsOnce: true
        )
    }
    /// The rules a new fight opens under, for a client that can play them.
    public static let `default` = v7
    /// What every phone built before v3 could play: those phones name no
    /// version when they open a fight.
    public static let legacyClientMaximumVersion = 2
    /// What a phone that names no version when it asks for its open fight can
    /// play. Every build before v6 left the header off that one request, so a
    /// phone that is silent there may still be playing v5.
    public static let legacyResumeMaximumVersion = 5
    /// The request header in which a phone names the newest rules version
    /// its engine can play, when it opens or previews a fight.
    public static let clientVersionHeader = "X-Ironroad-Fight-Rules"

    public static func supported(schemaVersion: Int) -> CombatRules? {
        switch schemaVersion {
        case v2.schemaVersion: v2
        case v3.schemaVersion: v3
        case v4.schemaVersion: v4
        case v5.schemaVersion: v5
        case v6.schemaVersion: v6
        case v7.schemaVersion: v7
        default: nil
        }
    }

    /// The newest supported rules at or below the version a client says it
    /// can play; nil when it can play none of them. A new server must never
    /// open a fight an installed phone's engine would refuse.
    public static func forClient(maximumVersion: Int?) -> CombatRules? {
        let ceiling = min(maximumVersion ?? legacyClientMaximumVersion, `default`.schemaVersion)
        guard ceiling >= v2.schemaVersion else { return nil }
        return (v2.schemaVersion...ceiling).reversed().lazy.compactMap(supported(schemaVersion:)).first
    }
}
