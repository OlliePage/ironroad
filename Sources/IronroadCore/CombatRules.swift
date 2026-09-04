import Foundation

/// Every constant the fight uses. Frozen as `v1`; a fight opened under v1
/// replays under v1 forever, exactly as `RecoveryEnergyRules` promises for the
/// Energy ledger. All of these are calibration, none is a mechanic.
public struct CombatRules: Sendable, Equatable {
    public let schemaVersion: Int

    // Hit points and prayer.
    public let baseHitPoints: Int
    public let hitPointsPerFitnessLevel: Int
    public let prayerPoolBase: Int
    public let prayerPoolPerLevelNumerator: Int
    public let prayerPoolPerLevelDenominator: Int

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
    public let buffDurationRounds: Int
    public let redemptionThresholdPercent: Int
    public let redemptionHealPercent: Int

    // Death.
    public let keptItemsOnDeath: Int
    public let protectItemBonus: Int
    public let pileRotIntervalDays: Int

    // Compendium.
    public let killedRepeatedlyThreshold: Int

    public init(
        schemaVersion: Int = 1,
        baseHitPoints: Int = 20,
        hitPointsPerFitnessLevel: Int = 4,
        prayerPoolBase: Int = 4,
        prayerPoolPerLevelNumerator: Int = 1,
        prayerPoolPerLevelDenominator: Int = 2,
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
        buffDurationRounds: Int = 3,
        redemptionThresholdPercent: Int = 25,
        redemptionHealPercent: Int = 50,
        keptItemsOnDeath: Int = 3,
        protectItemBonus: Int = 1,
        pileRotIntervalDays: Int = 3,
        killedRepeatedlyThreshold: Int = 5
    ) {
        precondition(schemaVersion > 0)
        precondition(baseHitPoints > 0 && hitPointsPerFitnessLevel > 0)
        precondition(prayerPoolBase >= 0 && prayerPoolPerLevelNumerator >= 0 && prayerPoolPerLevelDenominator > 0)
        precondition(0 <= minimumHitChancePercent && minimumHitChancePercent <= baseHitChancePercent)
        precondition(baseHitChancePercent <= maximumHitChancePercent && maximumHitChancePercent <= 100)
        precondition(hitChancePerPointPercent >= 0)
        precondition(critBasePercent >= 0 && critPerAccuracyPointDenominator > 0 && maximumCritChancePercent <= 100)
        precondition(critMultiplierPercent >= 100)
        precondition(maxHitScalePercent >= 0)
        precondition(1 <= varianceFloorPercent && varianceFloorPercent <= 100)
        precondition(superEffectivePercent >= 100 && notVeryEffectivePercent <= 100 && notVeryEffectivePercent > 0)
        precondition(unarmedPower > 0)
        precondition(parryReductionBasePercent >= 0 && parryReductionPerDefencePointDenominator > 0)
        precondition(maximumParryReductionPercent <= 100 && maximumBlockChancePercent <= 100)
        precondition(blockChancePerDefencePointDenominator > 0)
        precondition(0 <= minimumEscapePercent && minimumEscapePercent <= escapeBasePercent)
        precondition(escapeBasePercent <= maximumEscapePercent && maximumEscapePercent <= 100)
        precondition(escapePerPointPercent >= 0)
        precondition(buffDurationRounds > 0)
        precondition(0 < redemptionThresholdPercent && redemptionThresholdPercent < 100)
        precondition(0 < redemptionHealPercent && redemptionHealPercent <= 100)
        precondition(keptItemsOnDeath >= 0 && protectItemBonus >= 0 && pileRotIntervalDays > 0)
        precondition(killedRepeatedlyThreshold >= 1)

        self.schemaVersion = schemaVersion
        self.baseHitPoints = baseHitPoints
        self.hitPointsPerFitnessLevel = hitPointsPerFitnessLevel
        self.prayerPoolBase = prayerPoolBase
        self.prayerPoolPerLevelNumerator = prayerPoolPerLevelNumerator
        self.prayerPoolPerLevelDenominator = prayerPoolPerLevelDenominator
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
        self.buffDurationRounds = buffDurationRounds
        self.redemptionThresholdPercent = redemptionThresholdPercent
        self.redemptionHealPercent = redemptionHealPercent
        self.keptItemsOnDeath = keptItemsOnDeath
        self.protectItemBonus = protectItemBonus
        self.pileRotIntervalDays = pileRotIntervalDays
        self.killedRepeatedlyThreshold = killedRepeatedlyThreshold
    }

    /// Frozen. A fight opened under v1 replays under v1 after any later
    /// default changes.
    public static let v1 = CombatRules(schemaVersion: 1)
    public static let `default` = v1

    public static func supported(schemaVersion: Int) -> CombatRules? {
        switch schemaVersion {
        case v1.schemaVersion: v1
        default: nil
        }
    }
}
