import Foundation

/// Every constant the fight uses. Frozen as `v1`; a fight opened under v1
/// replays under v1 forever, exactly as `RecoveryEnergyRules` promises for the
/// Energy ledger. All of these are calibration, none is a mechanic.
public struct CombatRules: Sendable, Equatable {
    public let schemaVersion: Int

    // Hit points and Chi.
    public let baseHitPoints: Int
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

    // Parry.
    public let parryReductionBasePercent: Int
    public let parryReductionPerDefencePointNumerator: Int
    public let parryReductionPerDefencePointDenominator: Int
    public let maximumParryReductionPercent: Int
    public let blockChancePerDefencePointNumerator: Int
    public let blockChancePerDefencePointDenominator: Int
    public let maximumBlockChancePercent: Int

    // Running.
    public let escapeBasePercent: Int
    public let escapePerPointPercent: Int
    public let minimumEscapePercent: Int
    public let maximumEscapePercent: Int

    // Buffs and prayers.
    public let buffDurationTurns: Int
    public let redemptionThresholdPercent: Int
    public let redemptionHealPercent: Int
    /// At and above this prayer level a fourth item is always kept on death.
    public let protectItemPrayerLevel: Int

    // Death.
    public let keptItemsOnDeath: Int
    public let protectItemBonus: Int
    public let pileRotIntervalDays: Int

    // Compendium.
    public let killedRepeatedlyThreshold: Int

    public init(
        schemaVersion: Int = 2,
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
        blockBasePoints: Int = 4,
        blockPerDefencePointNumerator: Int = 1,
        blockPerDefencePointDenominator: Int = 2,
        blockPerArmourPointNumerator: Int = 1,
        blockPerArmourPointDenominator: Int = 2,
        blockStaminaCost: Int = 1,
        punchStaminaCost: Int = 1,
        kickStaminaCost: Int = 2,
        kickStaggerChancePercent: Int = 20,
        consumableStaminaCost: Int = 1,
        parryReductionBasePercent: Int = 30,
        parryReductionPerDefencePointNumerator: Int = 1,
        parryReductionPerDefencePointDenominator: Int = 2,
        maximumParryReductionPercent: Int = 80,
        blockChancePerDefencePointNumerator: Int = 1,
        blockChancePerDefencePointDenominator: Int = 2,
        maximumBlockChancePercent: Int = 50,
        escapeBasePercent: Int = 50,
        escapePerPointPercent: Int = 2,
        minimumEscapePercent: Int = 10,
        maximumEscapePercent: Int = 95,
        buffDurationTurns: Int = 3,
        redemptionThresholdPercent: Int = 25,
        redemptionHealPercent: Int = 50,
        protectItemPrayerLevel: Int = 30,
        keptItemsOnDeath: Int = 3,
        protectItemBonus: Int = 1,
        pileRotIntervalDays: Int = 3,
        killedRepeatedlyThreshold: Int = 5
    ) {
        precondition(schemaVersion > 0)
        precondition(baseHitPoints > 0 && hitPointsPerFitnessLevel > 0)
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
        precondition(parryReductionBasePercent >= 0 && parryReductionPerDefencePointDenominator > 0)
        precondition(maximumParryReductionPercent <= 100 && maximumBlockChancePercent <= 100)
        precondition(blockChancePerDefencePointDenominator > 0)
        precondition(0 <= minimumEscapePercent && minimumEscapePercent <= escapeBasePercent)
        precondition(escapeBasePercent <= maximumEscapePercent && maximumEscapePercent <= 100)
        precondition(escapePerPointPercent >= 0)
        precondition(buffDurationTurns > 0)
        precondition(0 < redemptionThresholdPercent && redemptionThresholdPercent < 100)
        precondition(0 < redemptionHealPercent && redemptionHealPercent <= 100)
        precondition(keptItemsOnDeath >= 0 && protectItemBonus >= 0 && pileRotIntervalDays > 0)
        precondition(killedRepeatedlyThreshold >= 1)

        self.schemaVersion = schemaVersion
        self.baseHitPoints = baseHitPoints
        self.hitPointsPerFitnessLevel = hitPointsPerFitnessLevel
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
        self.parryReductionBasePercent = parryReductionBasePercent
        self.parryReductionPerDefencePointNumerator = parryReductionPerDefencePointNumerator
        self.parryReductionPerDefencePointDenominator = parryReductionPerDefencePointDenominator
        self.maximumParryReductionPercent = maximumParryReductionPercent
        self.blockChancePerDefencePointNumerator = blockChancePerDefencePointNumerator
        self.blockChancePerDefencePointDenominator = blockChancePerDefencePointDenominator
        self.maximumBlockChancePercent = maximumBlockChancePercent
        self.escapeBasePercent = escapeBasePercent
        self.escapePerPointPercent = escapePerPointPercent
        self.minimumEscapePercent = minimumEscapePercent
        self.maximumEscapePercent = maximumEscapePercent
        self.buffDurationTurns = buffDurationTurns
        self.redemptionThresholdPercent = redemptionThresholdPercent
        self.redemptionHealPercent = redemptionHealPercent
        self.protectItemPrayerLevel = protectItemPrayerLevel
        self.keptItemsOnDeath = keptItemsOnDeath
        self.protectItemBonus = protectItemBonus
        self.pileRotIntervalDays = pileRotIntervalDays
        self.killedRepeatedlyThreshold = killedRepeatedlyThreshold
    }

    /// Frozen. A fight opened under v2 replays under v2 after any later
    /// default changes. v1, the menu-and-parry engine, is retired: its play
    /// model no longer exists, so no v1 log can replay and none is kept.
    public static let v2 = CombatRules(schemaVersion: 2)
    public static let `default` = v2

    public static func supported(schemaVersion: Int) -> CombatRules? {
        switch schemaVersion {
        case v2.schemaVersion: v2
        default: nil
        }
    }
}
