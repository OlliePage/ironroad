import Foundation

/// The fight engine's damage arithmetic with the dice taken out. Up to rules v6
/// each step divides as it goes, in the engine's order, and from v7 a hit is
/// divided once, at its end (`CombatRules.damageRoundsOnce`). Either way that
/// truncation is part of the rules: `FightState.resolve` feeds this the values
/// it draws and `MaxHit` feeds it the top of the roll, so a bestiary ceiling and
/// a resolved hit can never disagree about rounding.
public struct DamageArithmetic: Sendable, Equatable {
    /// The top of the variance draw. Its floor is `CombatRules.varianceFloorPercent`.
    public static let topVariancePercent = 100

    public let rules: CombatRules

    public init(rules: CombatRules) {
        self.rules = rules
    }

    public func critChancePercent(attackerAccuracy: Int) -> Int {
        min(
            rules.maximumCritChancePercent,
            rules.critBasePercent
                + attackerAccuracy * rules.critPerAccuracyPointNumerator
                / rules.critPerAccuracyPointDenominator
        )
    }

    /// The enemy's multipliers: the player's defence potions and lit prayers
    /// cut its hits, never below nothing, and some blows land harder on
    /// somebody with no Block up.
    public func enemyMultipliersPercent(defenceBuffPercent: Int, unguardedPercent: Int = 100) -> [Int] {
        [max(0, 100 - defenceBuffPercent), unguardedPercent]
    }

    /// The character's two multipliers: the type chart against the enemy's
    /// weakness and resistances, then any strength potion or lit prayer.
    public func characterMultipliersPercent(effectivenessPercent: Int, strengthBuffPercent: Int) -> [Int] {
        [effectivenessPercent, 100 + strengthBuffPercent]
    }

    /// One landed hit, before Block.
    public func damage(
        power: Int, attackerMaxHit: Int, multipliersPercent: [Int],
        variancePercent: Int, critical: Bool, defenderRating: Int
    ) -> Int {
        var damage = power * (100 + attackerMaxHit * rules.maxHitScalePercent)
        if rules.damageRoundsOnce {
            var whole = 100
            for multiplier in multipliersPercent + [variancePercent, critical ? rules.critMultiplierPercent : 100] {
                damage *= multiplier
                whole *= 100
            }
            return max(1, damage * 100 / (whole * (100 + defenderRating)))
        }
        damage /= 100
        for multiplier in multipliersPercent {
            damage = damage * multiplier / 100
        }
        damage = damage * variancePercent / 100
        if critical {
            damage = damage * rules.critMultiplierPercent / 100
        }
        damage = damage * 100 / (100 + defenderRating)
        return max(1, damage)
    }
}

/// Max Hit as `docs/product/2026-09-08-intent-only-combat.md` defines it: the
/// most one use of a move can do at the baseline (the top of the roll, a
/// critical wherever the attacker can land one, no potion or prayer on the
/// player), before the player's defence and Block. Every real mitigation only
/// lowers a hit from here.
public struct MaxHitCeiling: Codable, Sendable, Equatable {
    /// The `CombatRules.schemaVersion` whose arithmetic produced the figures.
    public let rulesVersion: Int
    /// Max Hit itself: with a critical whenever one is possible.
    public let maximum: Int
    /// The top of an ordinary hit. Never the headline, since a critical passes it.
    public let withoutCritical: Int
    /// 1 for a single hit. Above 1 the figures total every hit of one use.
    public let hits: Int
    /// Nil at the baseline. Otherwise what must hold for these figures, shown
    /// beside them so a conditional peak is never read as the usual ceiling.
    public let condition: String?

    public init(rulesVersion: Int, maximum: Int, withoutCritical: Int, hits: Int = 1, condition: String? = nil) {
        self.rulesVersion = rulesVersion
        self.maximum = maximum
        self.withoutCritical = withoutCritical
        self.hits = hits
        self.condition = condition
    }

    /// The same figures, true only where `condition` holds as well as their own.
    func conditional(_ condition: String?) -> MaxHitCeiling {
        let all = [self.condition, condition].compactMap(\.self)
        return MaxHitCeiling(rulesVersion: rulesVersion, maximum: maximum, withoutCritical: withoutCritical,
                             hits: hits, condition: all.isEmpty ? nil : all.joined(separator: " "))
    }
}

/// Takes no stream and no fight, so it can neither draw nor see which move is
/// pending.
public enum MaxHit {
    /// An enemy move of `power` from an attacker with these statistics. Under
    /// rules v2 every enemy move is one unconditional hit: enemies carry no
    /// damage buffs and no move strikes twice. Under v7 some blows land harder on
    /// somebody with no Block up, and `unguarded` says which: a heavy move, and
    /// the blow a boss follows its opening one with.
    public static func ceiling(
        power: Int, attackerMaxHit: Int, attackerAccuracy: Int, unguardedPercent: Int = 100, unguarded: String? = nil,
        rules: CombatRules = .default
    ) -> MaxHitCeiling {
        let arithmetic = DamageArithmetic(rules: rules)
        func top(critical: Bool) -> Int {
            arithmetic.damage(
                power: power, attackerMaxHit: attackerMaxHit,
                multipliersPercent: arithmetic.enemyMultipliersPercent(
                    defenceBuffPercent: 0, unguardedPercent: unguardedPercent),
                variancePercent: DamageArithmetic.topVariancePercent,
                critical: critical, defenderRating: 0
            )
        }
        let ordinary = top(critical: false)
        let canCrit = arithmetic.critChancePercent(attackerAccuracy: attackerAccuracy) > 0
        return MaxHitCeiling(
            rulesVersion: rules.schemaVersion,
            maximum: canCrit ? top(critical: true) : ordinary,
            withoutCritical: ordinary,
            condition: unguardedPercent > 100 ? unguarded : nil
        )
    }

    /// The character's Max Hit against `species`: the best of the attack
    /// cards' ceilings (the worn weapon's two, or Punch and Kick), each from
    /// its own figure under v3 and from `maxHit` under v2, at the top of the
    /// roll with a critical where possible, no potion or prayer, before the
    /// creature's defence. A weakness or a resistance that `sight` hides counts
    /// as neutral, each on its own, so the figure cannot give either away.
    public static func playerCeiling(
        character: CombatStatistics, weapon: ItemID?, against species: Species, sight: SpeciesSight,
        rules: CombatRules = .default
    ) -> MaxHitCeiling {
        let arithmetic = DamageArithmetic(rules: rules)
        let moves = FightHand.attackMoves(weapon: weapon, rules: rules)
        let canCrit = arithmetic.critChancePercent(attackerAccuracy: character.accuracy) > 0
        let ceilings = moves.indices.map { index -> MaxHitCeiling in
            let move = moves[index]
            let effectiveness: TypeChart.Effectiveness = switch TypeChart.effectiveness(
                of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
            ) {
            case .superEffective where sight.showsWeakness: .superEffective
            case .notVeryEffective where sight.showsResistances: .notVeryEffective
            default: .neutral
            }
            func top(critical: Bool) -> Int {
                arithmetic.damage(
                    power: move.power,
                    attackerMaxHit: character.maxHitByAttack?[index] ?? character.maxHit,
                    multipliersPercent: arithmetic.characterMultipliersPercent(
                        effectivenessPercent: TypeChart.multiplierPercent(effectiveness, rules: rules),
                        strengthBuffPercent: 0
                    ),
                    variancePercent: DamageArithmetic.topVariancePercent,
                    critical: critical, defenderRating: 0
                )
            }
            let ordinary = top(critical: false)
            return MaxHitCeiling(rulesVersion: rules.schemaVersion,
                                 maximum: canCrit ? top(critical: true) : ordinary, withoutCritical: ordinary)
        }
        return ceilings.max { $0.maximum < $1.maximum }
            ?? MaxHitCeiling(rulesVersion: rules.schemaVersion, maximum: 0, withoutCritical: 0)
    }

    public static func ceiling(of move: EnemyMove, species: Species, rules: CombatRules = .default) -> MaxHitCeiling {
        let isHeavy = move == species.moves[species.heaviestMoveIndex]
        return ceiling(
            power: move.power, attackerMaxHit: move.maxHit ?? species.maxHit, attackerAccuracy: species.accuracy,
            unguardedPercent: isHeavy ? rules.unguardedHeavyPercent : species.secondBlowPercent ?? 100,
            unguarded: isHeavy ? "unguarded" : "unguarded after its opening blow", rules: rules)
    }

    /// The creature's: the highest of its moves'. A creature with no moves
    /// can do no damage.
    public static func ceiling(of species: Species, rules: CombatRules = .default) -> MaxHitCeiling {
        let moves = species.moves.map { ceiling(of: $0, species: species, rules: rules) }
        return MaxHitCeiling(
            rulesVersion: rules.schemaVersion,
            maximum: moves.map(\.maximum).max() ?? 0,
            withoutCritical: moves.map(\.withoutCritical).max() ?? 0,
            condition: moves.max { $0.maximum < $1.maximum }?.condition
        )
    }
}
