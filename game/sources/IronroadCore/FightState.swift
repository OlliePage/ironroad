import Foundation

/// One fight, stepped one play at a time.
///
/// A turn is any number of card plays and prayer toggles, ended by End Turn,
/// by Catch Breath (which is its own End Turn) or by a failed Run. At End
/// Turn every lit prayer drains Chi, then the enemy's one move resolves
/// against Block, then defence and armour, then hit points. Under rules v6
/// nothing drains, and a Quickening puts one more turn before the move. The
/// enemy's move for a turn is chosen when the turn begins, before the player
/// acts, and its tell is emitted then; the hit splash is rolled on the enemy's
/// turn and only then. A staggered enemy makes no move: its intent is nil and
/// its resolution is a `.reeled` event.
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
    /// The prayers in force: a switch while it is lit and, under rules v6, a
    /// Stone Skin, Iron Grip or Quickening from its card until it is spent.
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
    /// Turns that end in the enemy's move, so every one but a quickened turn.
    /// `heaviestEvery` counts these: Quickening delays a heavy move, never skips it.
    private var enemyTurn = 0
    /// Quickening works once per enemy move, and Temper once a turn.
    private var quickenedThisMove = false
    private var temperedThisTurn = false
    private var stoneSkinsPlayed = 0
    /// True from a boss's opening blow until its next turn: what it does then
    /// lands hard on somebody with no Block up, and nothing on the screen says so.
    private var secondBlowComes = false

    /// With no rules given, the fight runs under the rules its input names,
    /// so a log replays under the version it was opened with whatever the
    /// current default.
    public init(input: FightInput, rules: CombatRules? = nil) throws {
        guard let rules = rules ?? CombatRules.supported(schemaVersion: input.rulesVersion),
              input.rulesVersion == rules.schemaVersion else {
            throw FightError.unsupportedRules(input.rulesVersion)
        }
        guard let species = input.opponent(rules: rules) else {
            throw FightError.unknownSpecies(input.speciesID)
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
        if rules.prayersAreCards, input.character.highestLifting == nil {
            throw FightError.missingHighestLifting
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

    /// The same fight as far as these plays had taken it: one seed and the same
    /// plays always come to the same place.
    public init(input: FightInput, rules: CombatRules? = nil, replaying plays: [FightPlay]) throws {
        try self.init(input: input, rules: rules)
        for play in plays { try apply(play) }
    }

    public var isOver: Bool { outcome != nil }

    /// Nobody came back to it (`OpenFight.daysUntilLost`). Nothing is drawn
    /// for it. A fight already over keeps the end it came to.
    public mutating func loseByLeaving() {
        if !isOver { end(.knockedOut) }
    }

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
            if case .staminaRegen(let bonus)? = PrayerRegistry.prayer(id, rules: rules)?.effect {
                return total + bonus
            }
            return total
        }
    }

    /// What every lit prayer takes together at End Turn.
    public var chiDrainPerTurn: Int {
        litPrayers.reduce(0) { $0 + (PrayerRegistry.prayer($1, rules: rules)?.drain ?? 0) }
    }

    /// A prayer can be lit when it is unlocked, not already lit, and Chi can
    /// cover the total drain with it included. Never under rules v6, whose
    /// prayers are cards: `prayerRefusal` answers for those.
    public func canLight(_ prayerID: PrayerID) -> Bool {
        guard !rules.prayersAreCards, input.prayersUnlocked.contains(prayerID),
              let prayer = PrayerRegistry.prayer(prayerID, rules: rules),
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
            if case .buff(let lit, let percent)? = PrayerRegistry.prayer(id, rules: rules)?.effect, lit == effect {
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
        if let refusal = prayerRefusal(cardID) { throw refusal }
        let tempered = temperAmount(cardID)
        let staminaCost = cardID == .temper(.staminaToChi) ? tempered : card.staminaCost
        guard stamina >= staminaCost else { throw FightError.staminaUnaffordable(cardID) }
        stamina -= staminaCost
        // No prayer counts as a play, so Catch Breath can still follow one.
        if card.kind != .chi { playsThisTurn += 1 }
        events.append(.played(card: cardID, staminaCost: staminaCost, stamina: stamina))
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
        case .prayer(let prayerID):
            playPrayer(prayerID)
        case .temper(let trade):
            temper(trade, amount: tempered)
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
        // Hit or miss, this is the attack Iron Grip was waiting for.
        let figure = release(PrayerRegistry.ironGrip)
            ? input.character.highestLifting ?? attackMaxHits[index] : attackMaxHits[index]
        let effectiveness = TypeChart.effectiveness(
            of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
        )
        let result = resolve(
            power: move.power,
            attackerMaxHit: figure,
            attackerAccuracy: input.character.accuracy + activeBuffPercent(.accuracy),
            defenderDefence: species.defence,
            defenderRating: species.defence + (species.armourDefence ?? 0),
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

    // MARK: Prayers as cards (rules v6)

    /// Why a prayer's card cannot be played now; nil when it can, and nil for
    /// every other card. The cost on the card does not say: Second Wind and
    /// Temper take what there is, and a prayer that would do nothing is
    /// refused rather than wasted.
    public func prayerRefusal(_ cardID: CardID) -> FightError? {
        switch cardID {
        case .prayer(let id):
            guard let prayer = unlockedCard(id), let cost = prayer.cost else { return .cardNotInHand(cardID) }
            let useful: Bool
            switch prayer.effect {
            case .negatesHeavyMove:
                useful = !enemyStaggered && intent == species.heaviestMoveIndex
                    && stoneSkinsPlayed < rules.stoneSkinsPerFight ?? .max
            case .readsHighestLifting:
                useful = attackMaxHits.contains { $0 < input.character.highestLifting ?? 0 }
            case .restoresHitPoints:
                useful = characterHitPoints < input.character.hitPoints
            case .grantsTurn:
                useful = !enemyStaggered && !quickenedThisMove
            case .trades, .buff, .staminaRegen, .redemption:
                return .cardNotInHand(cardID)
            }
            guard chi >= (prayer.effect == .restoresHitPoints ? 1 : cost) else { return .chiUnaffordable(id) }
            return useful && !litPrayers.contains(id) ? nil : .prayerUseless(id)
        case .temper(let trade):
            guard unlockedCard(PrayerRegistry.temper) != nil else { return .cardNotInHand(cardID) }
            if trade == .staminaToChi, stamina == 0 { return .staminaUnaffordable(cardID) }
            if trade == .chiToStamina, chi == 0 { return .chiUnaffordable(PrayerRegistry.temper) }
            return temperAmount(cardID) > 0 ? nil : .prayerUseless(PrayerRegistry.temper)
        case .attack, .block, .catchBreath, .eat, .drink:
            return nil
        }
    }

    private func unlockedCard(_ prayerID: PrayerID) -> Prayer? {
        guard rules.prayersAreCards, input.prayersUnlocked.contains(prayerID) else { return nil }
        return PrayerRegistry.prayer(prayerID, rules: rules)
    }

    /// What a Temper card would move now: what there is, what there is room
    /// for and the card's own limit, whichever is least. Nothing once either
    /// card has been played this turn, and nothing for any other card.
    private func temperAmount(_ cardID: CardID) -> Int {
        guard case .temper(let trade) = cardID, !temperedThisTurn,
              let limit = unlockedCard(PrayerRegistry.temper)?.cost else { return 0 }
        switch trade {
        case .staminaToChi: return min(limit, stamina, input.character.chi - chi)
        case .chiToStamina: return min(limit, chi, input.character.stamina - stamina)
        }
    }

    /// `prayerRefusal` has already answered for the card.
    private mutating func playPrayer(_ prayerID: PrayerID) {
        guard let prayer = unlockedCard(prayerID), let cost = prayer.cost else { return }
        if prayer.effect == .restoresHitPoints {
            let healed = min(cost, chi, input.character.hitPoints - characterHitPoints)
            spendChi(healed)
            characterHitPoints += healed
            events.append(.secondWind(healed: healed))
            return
        }
        spendChi(cost)
        if prayer.effect == .grantsTurn { quickenedThisMove = true }
        if prayer.effect == .negatesHeavyMove { stoneSkinsPlayed += 1 }
        litPrayers.append(prayerID)
        events.append(.prayerLit(prayerID))
    }

    private mutating func spendChi(_ amount: Int) {
        chi -= amount
        events.append(.chiSpent(amount: amount, chi: chi))
    }

    /// The Stamina a trade takes was paid as the card's cost.
    private mutating func temper(_ trade: TemperTrade, amount: Int) {
        temperedThisTurn = true
        switch trade {
        case .staminaToChi:
            chi += amount
        case .chiToStamina:
            chi -= amount
            stamina += amount
        }
        events.append(.tempered(trade, amount: amount, stamina: stamina, chi: chi))
    }

    /// Ends a prayer held since its card was played; true if it was held.
    private mutating func release(_ prayerID: PrayerID) -> Bool {
        guard rules.prayersAreCards, let index = litPrayers.firstIndex(of: prayerID) else { return false }
        litPrayers.remove(at: index)
        return true
    }

    // MARK: Prayers as switches (rules v2 to v5)

    private mutating func setPrayer(_ prayerID: PrayerID, lit: Bool) throws {
        guard !rules.prayersAreCards, input.prayersUnlocked.contains(prayerID),
              let prayer = PrayerRegistry.prayer(prayerID, rules: rules) else {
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
            // The enemy's free turn comes now, so a Quickening is lost.
            if release(PrayerRegistry.quickening) { events.append(.prayerSnuffed(PrayerRegistry.quickening)) }
            endTurn()
        }
    }

    private mutating func endTurn() {
        events.append(.turnEnded(turn: turn))
        drainChi()
        let quickened = release(PrayerRegistry.quickening)
        if quickened {
            events.append(.quickened)
        } else if outcome == nil {
            enemyActs()
        }
        block = 0
        if outcome == nil { tickBuffs() }
        if outcome == nil { beginTurn(quickened: quickened) }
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

    /// A quickened turn comes before a move already chosen, so it chooses none.
    private mutating func beginTurn(quickened: Bool = false) {
        turn += 1
        playsThisTurn = 0
        temperedThisTurn = false
        events.append(.turnStarted(turn: turn))
        if turn > 1 {
            let regained = min(staminaRegen, input.character.stamina - stamina)
            stamina += regained
            events.append(.staminaRegained(amount: regained, stamina: stamina))
        }
        if !quickened {
            enemyTurn += 1
            quickenedThisMove = false
        }
        if enemyStaggered {
            intent = nil
            return
        }
        if !quickened { intent = chooseIntent() }
        if let tell = pendingTell {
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
            return heaviestOrOther(enemyTurn % rounds == 0)
        case .heaviestFirst:
            return heaviestOrOther(enemyTurn == 1)
        case .heaviestFirstThenEvery(let rounds):
            return heaviestOrOther((enemyTurn - 1) % rounds == 0)
        }
    }

    private mutating func heaviestOrOther(_ isHeaviest: Bool) -> Int {
        let heaviest = species.heaviestMoveIndex
        if isHeaviest { return heaviest }
        let others = species.moves.indices.filter { $0 != heaviest }
        guard !others.isEmpty else { return heaviest }
        return others[stream.draw(0, others.count - 1)]
    }

    // MARK: The enemy's turn

    private mutating func enemyActs() {
        // Held against the move that comes now, whether or not the enemy makes it.
        let stoneSkin = release(PrayerRegistry.stoneSkin)
        // An opening it was staggered out of has no second blow.
        let isSecondBlow = secondBlowComes
        secondBlowComes = false
        if enemyStaggered {
            enemyStaggered = false
            if stoneSkin { events.append(.prayerSnuffed(PrayerRegistry.stoneSkin)) }
            events.append(.reeled)
            return
        }
        guard let intent else { return }
        let move = species.moves[intent]
        let isHeavy = intent == species.heaviestMoveIndex
        secondBlowComes = species.secondBlowPercent != nil && isHeavy && enemyTurn == 1
        if stoneSkin {
            events.append(.negated(move: move.name))
            return
        }
        let arithmetic = DamageArithmetic(rules: rules)
        let unguardedPercent = isHeavy ? rules.unguardedHeavyPercent
            : isSecondBlow ? species.secondBlowPercent ?? 100 : 100
        let result = resolve(
            power: move.power,
            attackerMaxHit: move.maxHit ?? species.maxHit,
            attackerAccuracy: species.accuracy,
            defenderDefence: input.character.defence,
            defenderRating: input.character.defence + input.armourDefence,
            multipliersPercent: arithmetic.enemyMultipliersPercent(
                defenceBuffPercent: activeBuffPercent(.defence), unguardedPercent: block == 0 ? unguardedPercent : 100),
            alwaysLands: rules.heavyMoveAlwaysLands && (isHeavy || isSecondBlow)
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
    /// bestiary's Max Hit shares. A blow that always lands still takes its
    /// hit roll, so the draws keep their order.
    private mutating func resolve(
        power: Int, attackerMaxHit: Int, attackerAccuracy: Int,
        defenderDefence: Int, defenderRating: Int, multipliersPercent: [Int], alwaysLands: Bool = false
    ) -> AttackResult {
        let hitChance = alwaysLands ? 100 : clamp(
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
