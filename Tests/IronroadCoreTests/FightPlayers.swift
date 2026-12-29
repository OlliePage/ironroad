import Foundation

@testable import IronroadCore

/// The two players a fight's difficulty is measured with
/// (docs/product/2026-12-29-how-hard-a-fight-is.md). They read only what the
/// fight screen shows a player, never a roll to come.
enum FightPlayer: String, CaseIterable {
    /// The strongest thing it owns and every point of Stamina into attacks.
    /// Never blocks, eats, prays, breathes or reads what is wound up.
    case careless
    /// Meeting this creature for the first time. Answers a wound-up blow with
    /// Stone Skin if it can and Block if not, eats below half, prays, and
    /// attacks with the rest.
    case first
    /// The same player ten meetings later: brings what the creature is weak
    /// to, knows the turn each heavy blow comes and how big it is, keeps the
    /// Stamina to answer it, and finishes when it can.
    case tenth

    static let foodCarried = 5

    struct Tally: Equatable {
        var fights = 0, wins = 0, turns = 0
        var share: Double { fights == 0 ? 0 : Double(wins) / Double(fights) }
        var averageTurns: Double { fights == 0 ? 0 : Double(turns) / Double(fights) }
        static func + (a: Tally, b: Tally) -> Tally {
            Tally(fights: a.fights + b.fights, wins: a.wins + b.wins, turns: a.turns + b.turns)
        }
    }

    /// `seeds` fights at one level in every skill, with the kit usual for it.
    func meets(_ species: Species, level: Int, seeds: ClosedRange<UInt64>, rules: CombatRules) throws -> Tally {
        let template = input(against: species, level: level, rules: rules)
        var tally = Tally()
        for seed in seeds {
            var state = try FightState(input: FightInput(
                character: template.character, weapon: template.weapon, armourDefence: template.armourDefence,
                prayersUnlocked: template.prayersUnlocked, bag: template.bag, speciesID: species.id,
                seed: seed, rulesVersion: rules.schemaVersion
            ))
            try play(&state)
            tally.fights += 1
            tally.turns += state.turn
            if case .won = state.outcome { tally.wins += 1 }
        }
        return tally
    }

    /// The best weapon and armour the level allows and five of its food. No
    /// potions. The weapon is chosen on what this player knows: the weakness
    /// from Prayer 40, resistances from 60, or both once it has met the thing.
    func input(against species: Species, level: Int, rules: CombatRules) -> FightInput {
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
        let weakness = self == .tenth || (self == .first && level >= 40)
        let resistances = self == .tenth || (self == .first && level >= 60)
        var weapon: ItemID?
        var best = -1.0
        for item in ItemCatalog.all
        where item.kind == .weapon && item.moves.count == 2 && ItemCatalog.canEquip(item, levelsBySkill: levels) {
            let score = item.moves.map { move -> Double in
                var percent = 100
                if weakness, move.type == species.weakness {
                    percent = rules.superEffectivePercent
                } else if resistances, species.resistances.contains(move.type) {
                    percent = rules.notVeryEffectivePercent
                }
                return Double(move.power * percent) / Double(move.staminaCost)
            }.max() ?? 0
            if score > best { weapon = item.id; best = score }
        }
        let food: ItemID = level < 30 ? "bread" : level < 60 ? "stew" : "pie"
        return FightInput(
            character: CombatStatistics.project(levelsBySkill: levels, weapon: weapon, rules: rules),
            weapon: weapon,
            armourDefence: Loadout.best(levelsBySkill: levels, against: species, rules: rules).armourDefence,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: level, rules: rules).map(\.id),
            bag: [ItemStack(itemID: food, quantity: Self.foodCarried)],
            speciesID: species.id, seed: 0, rulesVersion: rules.schemaVersion
        )
    }

    struct NeverEnded: Error {}

    func play(_ state: inout FightState) throws {
        switch self {
        case .careless:
            while !state.isOver {
                try Self.attack(&state, knowingTypes: false)
                if !state.isOver { try state.apply(.endTurn) }
                if state.turn > 1_000 { throw NeverEnded() }
            }
        case .first: try Self.careful(&state, known: false)
        case .tenth: try Self.careful(&state, known: true)
        }
    }

    // MARK: What they do

    private static let stoneSkin = CardID.prayer(PrayerRegistry.stoneSkin)
    private static let secondWind = CardID.prayer(PrayerRegistry.secondWind)
    private static let chiToStamina = CardID.temper(.chiToStamina)

    private static func effectiveness(_ index: Int, _ state: FightState) -> Int {
        TypeChart.multiplierPercent(TypeChart.effectiveness(
            of: state.attackMoves[index].type, weakness: state.species.weakness,
            resistances: Set(state.species.resistances)
        ), rules: state.rules)
    }

    /// The affordable attack worth most for each point of Stamina.
    private static func bestAttack(_ state: FightState, knowingTypes: Bool) -> Int? {
        var best: Int?
        var bestScore = -1.0
        for (index, move) in state.attackMoves.enumerated() where move.staminaCost <= state.stamina {
            let score = Double(move.power * (knowingTypes ? effectiveness(index, state) : 100)) / Double(move.staminaCost)
            if score > bestScore { best = index; bestScore = score }
        }
        return best
    }

    /// Attacks for as long as `keeping` Stamina is left afterwards.
    private static func attack(_ state: inout FightState, knowingTypes: Bool, keeping: Int = 0) throws {
        while !state.isOver, let index = bestAttack(state, knowingTypes: knowingTypes),
              state.stamina - state.attackMoves[index].staminaCost >= keeping {
            try state.apply(.play(.attack(index)))
        }
    }

    private static func can(_ card: CardID, _ state: FightState) -> Bool { state.prayerRefusal(card) == nil }

    private static func careful(_ state: inout FightState, known: Bool) throws {
        let rules = state.rules
        let arithmetic = DamageArithmetic(rules: rules)
        let species = state.species
        let character = state.input.character
        let armour = state.input.armourDefence
        let full = character.hitPoints
        let heavy = species.heaviestMoveIndex
        /// The most a move takes off this body with no Block and no critical.
        func top(_ index: Int) -> Int {
            arithmetic.damage(
                power: species.moves[index].power, attackerMaxHit: species.maxHit, multipliersPercent: [100],
                variancePercent: 100, critical: false,
                defenderRating: character.defence + armour)
        }
        let heavyBlow = top(heavy)
        let ordinaryBlow = species.moves.indices.filter { $0 != heavy }.map(top).max() ?? 0
        let stoneSkinChi = PrayerRegistry.prayer(PrayerRegistry.stoneSkin, rules: rules)?.cost ?? 0
        let knowsStoneSkin = state.input.prayersUnlocked.contains(PrayerRegistry.stoneSkin)
        var stoneSkins = 0

        func heal(_ state: FightState) -> Int {
            state.bag.first.flatMap { ItemCatalog.item($0.itemID)?.heals } ?? 0
        }
        func meals(_ state: FightState) -> Int { state.bag.first?.quantity ?? 0 }
        /// Chi kept back for a Stone Skin still to come.
        func held() -> Int {
            guard stoneSkins < rules.stoneSkinsPerFight ?? .max, knowsStoneSkin else { return 0 }
            return stoneSkinChi
        }
        /// How many meals leave it standing after `blow`; 99 when none do.
        func mealsToStand(at hitPoints: Double, after blow: Int, _ state: FightState) -> Int {
            if hitPoints > Double(blow) { return 0 }
            let each = heal(state)
            guard each > 0 else { return 99 }
            let needed = Int(((Double(blow + 1) - hitPoints) / Double(each)).rounded(.up))
            return needed <= meals(state) && blow < full ? needed : 99
        }
        func eat(_ state: inout FightState, until hitPoints: Int) throws {
            while state.characterHitPoints <= hitPoints, state.characterHitPoints < full,
                  let food = state.bag.first?.itemID, state.stamina >= rules.consumableStaminaCost {
                try state.apply(.play(.eat(food)))
            }
            while state.characterHitPoints <= hitPoints, state.chi - held() > 0, can(secondWind, state) {
                try state.apply(.play(secondWind))
            }
        }

        while !state.isOver {
            if state.turn > 1_000 { throw NeverEnded() }
            let coming = state.intent == heavy
            if state.chi - held() >= 2, can(chiToStamina, state) { try state.apply(.play(chiToStamina)) }

            guard known else {
                if coming {
                    if can(stoneSkin, state) {
                        try state.apply(.play(stoneSkin))
                        stoneSkins += 1
                    } else if state.stamina >= rules.blockStaminaCost {
                        try state.apply(.play(.block))
                    }
                }
                try eat(&state, until: full / 2 - 1)
                try attack(&state, knowingTypes: false)
                if state.isOver { return }
                let rests = state.playsThisTurn == 0 && state.intent != nil && !coming
                    && state.litPrayers.isEmpty && state.stamina < character.stamina
                try state.apply(rests ? .play(.catchBreath) : .endTurn)
                continue
            }

            if let index = bestAttack(state, knowingTypes: true) {
                let move = state.attackMoves[index]
                let landed = arithmetic.damage(
                    power: move.power, attackerMaxHit: state.attackMaxHits[index],
                    multipliersPercent: [effectiveness(index, state)], variancePercent: 92, critical: false,
                    defenderRating: species.defence)
                let chance = max(rules.minimumHitChancePercent, min(
                    rules.maximumHitChancePercent, rules.baseHitChancePercent + character.accuracy - species.defence))
                let each = Double(landed * chance) / 100
                if Double(state.enemyHitPoints) <= each * Double(state.stamina / move.staminaCost) * 0.8 {
                    try attack(&state, knowingTypes: true)
                }
                if state.isOver { return }
            }
            // No Quickening is played, so every turn so far was the creature's.
            let heavyNext: Bool = switch species.pattern {
            case .uniform: true
            case .cycle: !coming
            case .heaviestEvery(let rounds): (state.turn + 1) % rounds == 0
            case .heaviestFirst: false
            }
            var blow = 0
            if coming {
                blow = heavyBlow - state.blockValue
                let needed = mealsToStand(at: Double(state.characterHitPoints), after: blow, state)
                if can(stoneSkin, state),
                   needed > 1 || state.stamina < rules.blockStaminaCost + needed * rules.consumableStaminaCost {
                    try state.apply(.play(stoneSkin))
                    stoneSkins += 1
                    blow = 0
                } else if state.stamina >= rules.blockStaminaCost {
                    try state.apply(.play(.block))
                } else {
                    blow = heavyBlow
                }
            } else if state.intent != nil {
                blow = ordinaryBlow
                if heavyNext, ordinaryBlow <= state.blockValue, character.defence >= 50,
                   state.stamina >= rules.blockStaminaCost {
                    try state.apply(.play(.block))
                    blow = 0
                }
            }
            try eat(&state, until: blow)
            var keeping = 0
            if heavyNext {
                let after = Double(state.characterHitPoints) - Double(blow) * 0.65
                let needed = mealsToStand(at: after, after: heavyBlow - state.blockValue, state)
                let prays = held() > 0 && state.chi >= held() && needed > 1
                keeping = prays ? 0 : max(0, rules.blockStaminaCost
                    + rules.consumableStaminaCost * min(needed, meals(state)) - character.staminaRegen)
            }
            try attack(&state, knowingTypes: true, keeping: keeping)
            if !state.isOver { try state.apply(.endTurn) }
        }
    }
}
