import Foundation

/// One fight, stepped one choice at a time. The character always leads a
/// round; the enemy's move for the round is chosen before the character
/// acts and its tell is emitted then; the hit splash is rolled on the
/// enemy's turn and only then.
public struct FightState: Sendable, Equatable {
    public let input: FightInput
    public let species: Species
    public let rules: CombatRules
    public let weaponMoves: [WeaponMove]

    public private(set) var round = 0
    public private(set) var characterHitPoints: Int
    public private(set) var enemyHitPoints: Int
    /// Index into `species.moves` of the enemy's move this round.
    public private(set) var intent = 0
    public private(set) var outcome: FightOutcome?
    public private(set) var events: [FightEvent] = []
    public private(set) var choices: [FightChoice] = []

    private var stream: SeededStream
    private var parryArmed = false
    private var enemyStaggered = false
    private var cycleIndex = 0

    public init(input: FightInput, rules: CombatRules = .default) throws {
        guard let species = SpeciesRegistry.species(input.speciesID) else {
            throw FightError.unknownSpecies(input.speciesID)
        }
        guard input.rulesVersion == rules.schemaVersion else {
            throw FightError.unsupportedRules(input.rulesVersion)
        }
        if let weaponID = input.weapon {
            guard let weapon = ItemCatalog.item(weaponID), weapon.kind == .weapon,
                  weapon.moves.count == 2 else {
                throw FightError.unknownWeapon(weaponID)
            }
            weaponMoves = weapon.moves
        } else {
            weaponMoves = ItemCatalog.unarmedMoves(rules: rules)
        }
        self.input = input
        self.species = species
        self.rules = rules
        characterHitPoints = input.character.hitPoints
        enemyHitPoints = species.hitPoints
        stream = SeededStream(seed: input.seed, name: "fight")
        beginRound()
    }

    public var isOver: Bool { outcome != nil }

    public var pendingTell: String? { species.moves[intent].tell }

    public var parryReductionPercent: Int {
        min(
            rules.maximumParryReductionPercent,
            rules.parryReductionBasePercent
                + input.character.defence * rules.parryReductionPerDefencePointNumerator
                / rules.parryReductionPerDefencePointDenominator
        )
    }

    public var blockChancePercent: Int {
        min(
            rules.maximumBlockChancePercent,
            input.character.defence * rules.blockChancePerDefencePointNumerator
                / rules.blockChancePerDefencePointDenominator
        )
    }

    /// Applies one choice: the character's action, then the enemy's turn,
    /// then the next round begins. Returns the events this choice produced.
    @discardableResult
    public mutating func apply(_ choice: FightChoice) throws -> [FightEvent] {
        guard !isOver else { throw FightError.fightIsOver }
        let start = events.count
        switch choice {
        case .attack(let move):
            try characterAttacks(move)
        case .parry:
            parryArmed = true
            events.append(.parried(reductionPercent: parryReductionPercent))
        }
        choices.append(choice)
        if outcome == nil { enemyActs() }
        if outcome == nil { beginRound() }
        return Array(events[start...])
    }

    // MARK: Rounds

    private mutating func beginRound() {
        round += 1
        intent = chooseIntent()
        events.append(.roundStarted(round: round))
        if let tell = species.moves[intent].tell {
            events.append(.tell(text: tell))
        }
    }

    private mutating func chooseIntent() -> Int {
        let count = species.moves.count
        switch species.pattern {
        case .uniform:
            return stream.draw(0, count - 1)
        case .cycle:
            defer { cycleIndex += 1 }
            return cycleIndex % count
        case .heaviestEvery(let rounds):
            let heaviest = heaviestMoveIndex
            if round % rounds == 0 { return heaviest }
            let others = species.moves.indices.filter { $0 != heaviest }
            guard !others.isEmpty else { return heaviest }
            return others[stream.draw(0, others.count - 1)]
        }
    }

    /// The first move with the greatest power.
    private var heaviestMoveIndex: Int {
        var best = 0
        for index in species.moves.indices where species.moves[index].power > species.moves[best].power {
            best = index
        }
        return best
    }

    // MARK: Attacks

    private mutating func characterAttacks(_ move: Int) throws {
        guard weaponMoves.indices.contains(move) else { throw FightError.invalidMove(move) }
        let weaponMove = weaponMoves[move]
        let effectiveness = TypeChart.effectiveness(
            of: weaponMove.type, weakness: species.weakness, resistances: Set(species.resistances)
        )
        let result = resolve(
            power: weaponMove.power,
            attackerMaxHit: input.character.maxHit,
            attackerAccuracy: input.character.accuracy,
            defenderDefence: species.defence,
            defenderRating: species.defence,
            multipliersPercent: [TypeChart.multiplierPercent(effectiveness, rules: rules)]
        )
        events.append(.attacked(
            actor: .character, move: weaponMove.name, hit: result.hit,
            damage: result.damage, critical: result.critical,
            effectiveness: result.hit ? effectiveness : nil
        ))
        enemyHitPoints = max(0, enemyHitPoints - result.damage)
        if enemyHitPoints == 0 {
            let drops = DropRoll.roll(table: species.drops, stream: &stream)
            end(.won(drops: drops))
        }
    }

    private mutating func enemyActs() {
        defer { parryArmed = false }
        if enemyStaggered {
            enemyStaggered = false
            events.append(.staggered)
            return
        }
        let move = species.moves[intent]
        let result = resolve(
            power: move.power,
            attackerMaxHit: species.maxHit,
            attackerAccuracy: species.accuracy,
            defenderDefence: input.character.defence,
            defenderRating: input.character.defence + input.armourDefence,
            multipliersPercent: []
        )
        var damage = result.damage
        var blocked = false
        if result.hit, parryArmed {
            if stream.passes(percent: blockChancePercent) {
                damage = 0
                blocked = true
                enemyStaggered = true
            } else {
                damage = max(1, damage * (100 - parryReductionPercent) / 100)
            }
        }
        events.append(.attacked(
            actor: .enemy, move: move.name, hit: result.hit, damage: damage,
            critical: result.critical, effectiveness: nil
        ))
        if blocked { events.append(.blocked) }
        characterHitPoints = max(0, characterHitPoints - damage)
        if characterHitPoints == 0 {
            end(.knockedOut)
        }
    }

    private struct AttackResult {
        let hit: Bool
        let damage: Int
        let critical: Bool
    }

    /// Draw order is contract: hit roll, then on a hit the variance draw,
    /// then the crit roll. `FightEngineTests` pins it with a fingerprint.
    private mutating func resolve(
        power: Int, attackerMaxHit: Int, attackerAccuracy: Int,
        defenderDefence: Int, defenderRating: Int, multipliersPercent: [Int]
    ) -> AttackResult {
        let hitChance = clamp(
            rules.baseHitChancePercent
                + (attackerAccuracy - defenderDefence) * rules.hitChancePerPointPercent,
            rules.minimumHitChancePercent, rules.maximumHitChancePercent
        )
        guard stream.passes(percent: hitChance) else {
            return AttackResult(hit: false, damage: 0, critical: false)
        }
        var damage = power * (100 + attackerMaxHit * rules.maxHitScalePercent) / 100
        for multiplier in multipliersPercent {
            damage = damage * multiplier / 100
        }
        damage = damage * stream.draw(rules.varianceFloorPercent, 100) / 100
        let critChance = min(
            rules.maximumCritChancePercent,
            rules.critBasePercent
                + attackerAccuracy * rules.critPerAccuracyPointNumerator
                / rules.critPerAccuracyPointDenominator
        )
        let critical = stream.passes(percent: critChance)
        if critical {
            damage = damage * rules.critMultiplierPercent / 100
        }
        damage = damage * 100 / (100 + defenderRating)
        return AttackResult(hit: true, damage: max(1, damage), critical: critical)
    }

    private mutating func end(_ outcome: FightOutcome) {
        self.outcome = outcome
        events.append(.ended(outcome))
    }

    private func clamp(_ value: Int, _ lo: Int, _ hi: Int) -> Int {
        max(lo, min(hi, value))
    }
}
