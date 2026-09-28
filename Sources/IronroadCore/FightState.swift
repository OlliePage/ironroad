import Foundation

/// One fight, stepped one play at a time.
///
/// A turn is any number of card plays and prayer toggles, ended by End Turn,
/// by Catch Breath (which is its own End Turn) or by a failed Run. At End
/// Turn every lit prayer drains Chi, then the enemy's one move resolves
/// against Block, then defence and armour, then hit points. The enemy's move
/// for a turn is chosen when the turn begins, before the player acts, and its
/// tell is emitted then; the hit splash is rolled on the enemy's turn and only
/// then. A staggered enemy makes no move: its intent is nil and its
/// resolution is a `.reeled` event.
public struct FightState: Sendable, Equatable {
    public let input: FightInput
    public let species: Species
    public let rules: CombatRules
    /// Punch and Kick, or the worn weapon's two.
    public let attackMoves: [WeaponMove]
    /// The max hit each attack card scales by: under v3 the snapshot's
    /// per-attack figures (decision 18), under v2 the one `maxHit` for all.
    public let attackMaxHits: [Int]

    public private(set) var turn = 0
    public private(set) var characterHitPoints: Int
    public private(set) var enemyHitPoints: Int
    public private(set) var stamina: Int
    public private(set) var chi: Int
    /// Block points raised this turn; absorbed by the enemy's hit, gone at turn end.
    public private(set) var block = 0
    /// Index into `species.moves` of the enemy's move this turn; nil while it reels.
    public private(set) var intent: Int?
    public private(set) var litPrayers: [PrayerID] = []
    /// True from the stagger until the enemy's next resolution, which it loses.
    public private(set) var enemyStaggered = false
    /// Card plays so far this turn. Catch Breath must be the first.
    public private(set) var playsThisTurn = 0
    public private(set) var outcome: FightOutcome?
    public private(set) var events: [FightEvent] = []
    public private(set) var plays: [FightPlay] = []
    public private(set) var bag: [ItemStack]

    private struct Buff: Sendable, Equatable {
        let effect: PotionEffect
        let percent: Int
        var turnsLeft: Int
    }
    private var buffs: [Buff] = []
    private var stream: SeededStream
    private var cycleIndex = 0

    /// With no rules given, the fight runs under the rules its input names,
    /// so a log replays under the version it was opened with whatever the
    /// current default.
    public init(input: FightInput, rules: CombatRules? = nil) throws {
        guard let species = SpeciesRegistry.species(input.speciesID) else {
            throw FightError.unknownSpecies(input.speciesID)
        }
        guard let rules = rules ?? CombatRules.supported(schemaVersion: input.rulesVersion),
              input.rulesVersion == rules.schemaVersion else {
            throw FightError.unsupportedRules(input.rulesVersion)
        }
        if let weaponID = input.weapon {
            guard let weapon = ItemCatalog.item(weaponID), weapon.kind == .weapon,
                  weapon.moves.count == 2 else {
                throw FightError.unknownWeapon(weaponID)
            }
        }
        attackMoves = FightHand.attackMoves(weapon: input.weapon, rules: rules)
        if rules.damageFromWeaponSkills {
            guard let figures = input.character.maxHitByAttack, figures.count == attackMoves.count else {
                throw FightError.missingMaxHitByAttack
            }
            attackMaxHits = figures
        } else {
            attackMaxHits = attackMoves.map { _ in input.character.maxHit }
        }
        self.input = input
        self.species = species
        self.rules = rules
        characterHitPoints = input.character.hitPoints
        enemyHitPoints = species.hitPoints
        stamina = input.character.stamina
        chi = input.character.chi
        bag = input.bag.filter { $0.quantity > 0 }
        stream = SeededStream(seed: input.seed, name: "fight")
        beginTurn()
    }

    public var isOver: Bool { outcome != nil }

    /// The cards the character can play now: `hand(gear, bag) → cards`.
    public var hand: [Card] { FightHand.cards(input: input, bag: bag, rules: rules) }

    public var pendingTell: String? {
        guard let intent else { return nil }
        return species.moves[intent].tell
    }

    public var blockValue: Int {
        FightHand.blockValue(defence: input.character.defence, armourDefence: input.armourDefence, rules: rules)
    }

    /// Chance that a full block staggers the enemy.
    public var staggerChancePercent: Int {
        min(
            rules.maximumStaggerChancePercent,
            input.character.defence * rules.staggerChancePerDefencePointNumerator
                / rules.staggerChancePerDefencePointDenominator
        )
    }

    /// Stamina returned at the start of every turn: the projection's, plus any lit Steady.
    public var staminaRegen: Int {
        litPrayers.reduce(input.character.staminaRegen) { total, id in
            if case .staminaRegen(let bonus)? = PrayerRegistry.prayer(id)?.effect {
                return total + bonus
            }
            return total
        }
    }

    /// What every lit prayer takes together at End Turn.
    public var chiDrainPerTurn: Int {
        litPrayers.reduce(0) { $0 + (PrayerRegistry.prayer($1)?.drain ?? 0) }
    }

    /// A prayer can be lit when it is unlocked, not already lit, and Chi can
    /// cover the total drain with it included.
    public func canLight(_ prayerID: PrayerID) -> Bool {
        guard input.prayersUnlocked.contains(prayerID),
              let prayer = PrayerRegistry.prayer(prayerID),
              !litPrayers.contains(prayerID) else { return false }
        return chi >= chiDrainPerTurn + prayer.drain
    }

    public var runLocked: Bool {
        Flee.locked(escape: input.character.escape, species: species, rules: rules)
    }

    public var escapeChancePercent: Int {
        Flee.chancePercent(escape: input.character.escape, species: species, rules: rules)
    }

    /// The level the locked button quotes: v4's flat floor, or v2/v3's
    /// per-species threshold.
    public var fleeUnlockLevel: Int {
        Flee.unlockLevel(species: species, rules: rules)
    }

    /// The summed percent of every active potion buff and lit prayer of one effect.
    public func activeBuffPercent(_ effect: PotionEffect) -> Int {
        let potions = buffs.filter { $0.effect == effect }.reduce(0) { $0 + $1.percent }
        let prayers = litPrayers.reduce(0) { total, id in
            if case .buff(let lit, let percent)? = PrayerRegistry.prayer(id)?.effect, lit == effect {
                return total + percent
            }
            return total
        }
        return potions + prayers
    }

    /// Applies one play. Returns the events this play produced.
    @discardableResult
    public mutating func apply(_ play: FightPlay) throws -> [FightEvent] {
        guard !isOver else { throw FightError.fightIsOver }
        let start = events.count
        switch play {
        case .play(let card):
            try playCard(card)
        case .pray(let prayerID, let lit):
            try setPrayer(prayerID, lit: lit)
        case .endTurn:
            endTurn()
        case .run:
            try run()
        }
        plays.append(play)
        return Array(events[start...])
    }

    // MARK: Cards

    private mutating func playCard(_ cardID: CardID) throws {
        guard let card = hand.first(where: { $0.id == cardID }) else {
            throw FightError.cardNotInHand(cardID)
        }
        if cardID == .catchBreath, playsThisTurn > 0 { throw FightError.catchBreathNotFirst }
        if cardID == .block, block > 0 { throw FightError.blockAlreadyRaised }
        guard stamina >= card.staminaCost else { throw FightError.staminaUnaffordable(cardID) }
        stamina -= card.staminaCost
        playsThisTurn += 1
        events.append(.played(card: cardID, staminaCost: card.staminaCost, stamina: stamina))
        switch cardID {
        case .attack(let index):
            characterAttacks(index)
        case .block:
            block = blockValue
            events.append(.blockRaised(points: block))
        case .catchBreath:
            let restored = min(rules.catchBreathRestore, input.character.stamina - stamina)
            stamina += restored
            events.append(.caughtBreath(restored: restored, stamina: stamina))
            endTurn()
        case .eat(let itemID):
            eat(itemID)
        case .drink(let itemID):
            drink(itemID)
        }
    }

    /// Takes one unit; the card's presence in the hand guarantees the stack.
    private mutating func takeFromBag(_ itemID: ItemID) -> ItemDefinition? {
        guard let index = bag.firstIndex(where: { $0.itemID == itemID }), bag[index].quantity > 0,
              let item = ItemCatalog.item(itemID) else {
            return nil
        }
        let remaining = bag[index].quantity - 1
        if remaining == 0 {
            bag.remove(at: index)
        } else {
            bag[index] = ItemStack(itemID: itemID, quantity: remaining)
        }
        return item
    }

    private mutating func eat(_ itemID: ItemID) {
        guard let item = takeFromBag(itemID) else { return }
        let healed = min(item.heals, input.character.hitPoints - characterHitPoints)
        characterHitPoints += healed
        events.append(.ate(item: itemID, healed: healed))
    }

    private mutating func drink(_ itemID: ItemID) {
        guard let item = takeFromBag(itemID), let effect = item.potion else { return }
        buffs.append(Buff(effect: effect, percent: item.potionPercent, turnsLeft: rules.buffDurationTurns))
        events.append(.drank(item: itemID, effect: effect, percent: item.potionPercent,
                             turns: rules.buffDurationTurns))
    }

    private mutating func characterAttacks(_ index: Int) {
        let move = attackMoves[index]
        let effectiveness = TypeChart.effectiveness(
            of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
        )
        let result = resolve(
            power: move.power,
            attackerMaxHit: attackMaxHits[index],
            attackerAccuracy: input.character.accuracy + activeBuffPercent(.accuracy),
            defenderDefence: species.defence,
            defenderRating: species.defence,
            multipliersPercent: DamageArithmetic(rules: rules).characterMultipliersPercent(
                effectivenessPercent: TypeChart.multiplierPercent(effectiveness, rules: rules),
                strengthBuffPercent: activeBuffPercent(.strength)
            )
        )
        events.append(.attacked(
            actor: .character, move: move.name, hit: result.hit,
            damage: result.damage, critical: result.critical,
            effectiveness: result.hit ? effectiveness : nil
        ))
        enemyHitPoints = max(0, enemyHitPoints - result.damage)
        if enemyHitPoints == 0 {
            let drops = DropRoll.roll(table: species.drops, stream: &stream)
            end(.won(drops: drops))
            return
        }
        if result.hit, move.staggerPercent > 0, !enemyStaggered, stream.passes(percent: move.staggerPercent) {
            enemyStaggered = true
            events.append(.staggered)
        }
    }

    // MARK: Prayers

    private mutating func setPrayer(_ prayerID: PrayerID, lit: Bool) throws {
        guard input.prayersUnlocked.contains(prayerID), let prayer = PrayerRegistry.prayer(prayerID) else {
            throw FightError.prayerLocked(prayerID)
        }
        if lit {
            guard !litPrayers.contains(prayerID) else { throw FightError.prayerAlreadyLit(prayerID) }
            guard chi >= chiDrainPerTurn + prayer.drain else { throw FightError.chiUnaffordable(prayerID) }
            litPrayers.append(prayerID)
            events.append(.prayerLit(prayerID))
        } else {
            guard let index = litPrayers.firstIndex(of: prayerID) else { throw FightError.prayerNotLit(prayerID) }
            litPrayers.remove(at: index)
            events.append(.prayerSnuffed(prayerID))
        }
    }

    private mutating func drainChi() {
        let total = chiDrainPerTurn
        guard total > 0 else { return }
        if chi >= total {
            chi -= total
            events.append(.chiDrained(amount: total, chi: chi))
        } else {
            chi = 0
            litPrayers = []
            events.append(.prayersFaded)
        }
    }

    // MARK: Turns

    /// Decision 10a: every attempt spends Stamina before the roll, whether it
    /// succeeds or fails, so repeated attempts are self-limiting. Zero under
    /// v2 and the frozen v3, where Flee stays free.
    private mutating func run() throws {
        guard !runLocked else { throw FightError.runLocked }
        guard stamina >= rules.fleeStaminaCost else { throw FightError.runUnaffordable }
        if rules.fleeStaminaCost > 0 {
            stamina -= rules.fleeStaminaCost
        }
        let chance = escapeChancePercent
        let success = stream.passes(percent: chance)
        events.append(.ranAway(success: success, chancePercent: chance))
        if success {
            end(.fled)
        } else {
            endTurn()
        }
    }

    private mutating func endTurn() {
        events.append(.turnEnded(turn: turn))
        drainChi()
        if outcome == nil { enemyActs() }
        block = 0
        if outcome == nil { tickBuffs() }
        if outcome == nil { beginTurn() }
    }

    private mutating func tickBuffs() {
        var remaining: [Buff] = []
        for var buff in buffs {
            buff.turnsLeft -= 1
            if buff.turnsLeft > 0 {
                remaining.append(buff)
            } else {
                events.append(.buffExpired(effect: buff.effect))
            }
        }
        buffs = remaining
    }

    private mutating func beginTurn() {
        turn += 1
        playsThisTurn = 0
        events.append(.turnStarted(turn: turn))
        if turn > 1 {
            let regained = min(staminaRegen, input.character.stamina - stamina)
            stamina += regained
            events.append(.staminaRegained(amount: regained, stamina: stamina))
        }
        if enemyStaggered {
            intent = nil
            return
        }
        let chosen = chooseIntent()
        intent = chosen
        if let tell = species.moves[chosen].tell {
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
            let heaviest = species.heaviestMoveIndex
            if turn % rounds == 0 { return heaviest }
            let others = species.moves.indices.filter { $0 != heaviest }
            guard !others.isEmpty else { return heaviest }
            return others[stream.draw(0, others.count - 1)]
        }
    }

    // MARK: The enemy's turn

    private mutating func enemyActs() {
        if enemyStaggered {
            enemyStaggered = false
            events.append(.reeled)
            return
        }
        guard let intent else { return }
        let move = species.moves[intent]
        let result = resolve(
            power: move.power,
            attackerMaxHit: species.maxHit,
            attackerAccuracy: species.accuracy,
            defenderDefence: input.character.defence,
            defenderRating: input.character.defence + input.armourDefence,
            multipliersPercent: DamageArithmetic(rules: rules)
                .enemyMultipliersPercent(defenceBuffPercent: activeBuffPercent(.defence))
        )
        var damage = result.damage
        var absorbed = 0
        if result.hit, block > 0 {
            absorbed = min(block, damage)
            damage -= absorbed
        }
        events.append(.attacked(
            actor: .enemy, move: move.name, hit: result.hit, damage: damage,
            critical: result.critical, effectiveness: nil
        ))
        if absorbed > 0 {
            events.append(.blocked(absorbed: absorbed))
            if damage == 0, stream.passes(percent: staggerChancePercent) {
                enemyStaggered = true
                events.append(.staggered)
            }
        }
        characterHitPoints = max(0, characterHitPoints - damage)
        if characterHitPoints == 0 {
            end(.knockedOut)
            return
        }
        let maximum = input.character.hitPoints
        if litPrayers.contains(PrayerRegistry.redemption),
           characterHitPoints * 100 < maximum * rules.redemptionThresholdPercent {
            let healed = min(maximum * rules.redemptionHealPercent / 100, maximum - characterHitPoints)
            characterHitPoints += healed
            chi = 0
            litPrayers = []
            events.append(.redeemed(healed: healed))
            events.append(.prayersFaded)
        }
    }

    private struct AttackResult {
        let hit: Bool
        let damage: Int
        let critical: Bool
    }

    /// Draw order is contract: hit roll, then on a hit the variance draw,
    /// then the crit roll. `FightEngineTests` pins it with a fingerprint.
    /// The arithmetic between the draws is `DamageArithmetic`, which the
    /// bestiary's Max Hit shares.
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
        let arithmetic = DamageArithmetic(rules: rules)
        let variancePercent = stream.draw(rules.varianceFloorPercent, DamageArithmetic.topVariancePercent)
        let critical = stream.passes(percent: arithmetic.critChancePercent(attackerAccuracy: attackerAccuracy))
        let damage = arithmetic.damage(
            power: power, attackerMaxHit: attackerMaxHit, multipliersPercent: multipliersPercent,
            variancePercent: variancePercent, critical: critical, defenderRating: defenderRating
        )
        return AttackResult(hit: true, damage: damage, critical: critical)
    }

    private mutating func end(_ outcome: FightOutcome) {
        self.outcome = outcome
        events.append(.ended(outcome))
    }

    private func clamp(_ value: Int, _ lo: Int, _ hi: Int) -> Int {
        max(lo, min(hi, value))
    }
}
