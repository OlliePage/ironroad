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
    /// to, knows the turn each heavy blow comes and how big it is, has Block up
    /// for the second blow a boss does not warn of, keeps the Stamina to answer
    /// them, and finishes when it can.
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

    /// What it wears. Gear gives everything it has until it reads 0, and then
    /// it is off the body (`GearWear`), so worn is whole and broken is nothing.
    enum Kit: String, CaseIterable {
        /// The strongest the shop sells at this level: anybody can hold it.
        case shop
        /// The strongest there is, whatever luck it takes.
        case best
        /// The shop's weapon, and every piece of armour broken.
        case brokenArmour
        /// Everything broken: bare hands.
        case broken
    }

    enum Opponent {
        case creature(Species)
        /// The traveller this many levels a skill above the one who comes, in
        /// the shop's gear for it.
        case formerSelf(ahead: Int)
    }

    /// `seeds` fights at one level in every skill.
    func meets(
        _ opponent: Opponent, level: Int, seeds: ClosedRange<UInt64>, rules: CombatRules, kit: Kit = .shop
    ) throws -> Tally {
        let template = input(against: opponent, level: level, rules: rules, kit: kit)
        var tally = Tally()
        for seed in seeds {
            var state = try FightState(input: FightInput(
                character: template.character, weapon: template.weapon, armourDefence: template.armourDefence,
                prayersUnlocked: template.prayersUnlocked, bag: template.bag, speciesID: template.speciesID,
                seed: seed, rulesVersion: rules.schemaVersion, formerSelf: template.formerSelf
            ), rules: rules)
            try play(&state)
            tally.fights += 1
            tally.turns += state.turn
            if case .won = state.outcome { tally.wins += 1 }
        }
        return tally
    }

    /// The kit and five of the food usual at the level. No potions. The weapon
    /// is chosen on what this player knows: the weakness from Prayer 40,
    /// resistances from 60, or both once it has met the thing.
    func input(against opponent: Opponent, level: Int, rules: CombatRules, kit: Kit = .shop) -> FightInput {
        let levels = Self.levels(level)
        var weakness: DamageType?
        var resistances: [DamageType] = []
        var speciesID = FormerSelf.speciesID
        var former: FormerSelf?
        switch opponent {
        case .creature(let species):
            speciesID = species.id
            if self == .tenth || (self == .first && level >= 40) { weakness = species.weakness }
            if self == .tenth || (self == .first && level >= 60) { resistances = species.resistances }
        case .formerSelf(let ahead):
            let then = min(LevelCurve.maximumLevel, level + ahead)
            let weapon = Self.weapon(at: then, kit: .shop, weakness: nil, resistances: [], rules: rules)
            let worn = Self.armour(at: then, kit: .shop, with: weapon)
            former = FormerSelf(
                character: Self.character(at: then, weapon: weapon, worn: worn, rules: rules), weapon: weapon,
                armourDefence: Self.defence(of: worn), totalLevel: then * Skill.allCases.count,
                totalLevelNow: level * Skill.allCases.count)
        }
        let weapon = Self.weapon(at: level, kit: kit, weakness: weakness, resistances: resistances, rules: rules)
        let worn = Self.armour(at: level, kit: kit, with: weapon)
        return FightInput(
            character: Self.character(at: level, weapon: weapon, worn: worn, rules: rules), weapon: weapon,
            armourDefence: Self.defence(of: worn),
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: level, rules: rules).map(\.id),
            bag: [ItemStack(itemID: Self.food(at: level), quantity: Self.foodCarried)],
            speciesID: speciesID, seed: 0, rulesVersion: rules.schemaVersion, formerSelf: former
        )
    }

    private static func food(at level: Int) -> ItemID { level < 30 ? "bread" : level < 60 ? "stew" : "pie" }

    private static func levels(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    private static func character(at level: Int, weapon: ItemID?, worn: [ItemID], rules: CombatRules) -> CombatStatistics {
        WornFightBonuses.applied(
            to: CombatStatistics.project(levelsBySkill: levels(level), weapon: weapon, rules: rules),
            worn: worn, levelsBySkill: levels(level), rules: rules)
    }

    private static func holdable(at level: Int, kit: Kit) -> [ItemDefinition] {
        let levels = Self.levels(level)
        return ItemCatalog.all.filter {
            ItemCatalog.canEquip($0, levelsBySkill: levels) && (kit == .best || $0.soldInShop)
        }
    }

    private static func weapon(
        at level: Int, kit: Kit, weakness: DamageType?, resistances: [DamageType], rules: CombatRules
    ) -> ItemID? {
        guard kit != .broken else { return nil }
        var weapon: ItemID?
        var best = -1.0
        for item in holdable(at: level, kit: kit) where item.kind == .weapon && item.moves.count == 2 {
            let score = item.moves.map { move -> Double in
                let percent = move.type == weakness ? rules.superEffectivePercent
                    : resistances.contains(move.type) ? rules.notVeryEffectivePercent : 100
                return Double(move.power * percent) / Double(move.staminaCost)
            }.max() ?? 0
            if score > best { weapon = item.id; best = score }
        }
        return weapon
    }

    /// The hardest piece for each slot. No shield beside a weapon that takes
    /// both hands.
    private static func armour(at level: Int, kit: Kit, with weapon: ItemID?) -> [ItemID] {
        guard kit == .shop || kit == .best else { return [] }
        var worn: [WornSlot: ItemDefinition] = [:]
        for item in holdable(at: level, kit: kit) where item.kind == .armour {
            guard let slot = item.slot, item.defence > worn[slot]?.defence ?? -1 else { continue }
            if slot == .shield, let weapon, ItemCatalog.item(weapon)?.twoHanded == true { continue }
            worn[slot] = item
        }
        return worn.values.map(\.id).sorted { $0.rawValue < $1.rawValue }
    }

    private static func defence(of worn: [ItemID]) -> Int {
        worn.compactMap { ItemCatalog.item($0)?.defence }.reduce(0, +)
    }

    /// Everything the shop's kit is made of at one level: the armour, and the
    /// weapon this player would bring to each kind of weakness.
    static func shopKit(at level: Int, rules: CombatRules) -> [String] {
        let weaknesses: [DamageType?] = [nil] + DamageType.allCases.map { $0 }
        let weapons = weaknesses.compactMap {
            weapon(at: level, kit: .shop, weakness: $0, resistances: [], rules: rules)
        }
        return Set(weapons + armour(at: level, kit: .shop, with: nil)).map(\.rawValue).sorted()
    }

    /// Everything that makes a traveller stronger all at once, as far as one
    /// has it at `level`: the shop's kit, for each creature too, the food, the
    /// prayers and what Stamina comes back.
    private static func reach(at level: Int, rules: CombatRules) -> Set<String> {
        var reach = Set(shopKit(at: level, rules: rules))
        for species in SpeciesRegistry.all {
            let brought = Self.weapon(
                at: level, kit: .shop, weakness: species.weakness, resistances: species.resistances, rules: rules)
            if let brought { reach.insert(brought.rawValue) }
        }
        reach.insert(food(at: level).rawValue)
        for prayer in PrayerRegistry.unlocked(atLevel: level, rules: rules) { reach.insert(prayer.id.rawValue) }
        let body = character(at: level, weapon: nil, worn: [], rules: rules)
        reach.insert("\(body.staminaRegen) Stamina a turn")
        return reach
    }

    /// The levels at which a traveller is suddenly stronger, and by what. Read
    /// from the item catalogue and the rules, so a new weapon is in it at once.
    static func steps(rules: CombatRules) -> [Int: [String]] {
        var steps: [Int: [String]] = [:]
        for level in (LevelCurve.minimumLevel + 1)...LevelCurve.maximumLevel {
            let new = reach(at: level, rules: rules).subtracting(reach(at: level - 1, rules: rules))
            if !new.isEmpty { steps[level] = new.sorted() }
        }
        return steps
    }

    /// The levels a creature's numbers have to be given at: each step and the
    /// level below it, where a creature begins to rise with the traveller, and
    /// the first few, at each of which a meal is worth less of the bar.
    static func rowLevels(for strength: CreatureStrength, rules: CombatRules) -> [Int] {
        var levels: Set<Int> = [LevelCurve.minimumLevel, 2, 3, LevelCurve.maximumLevel]
        for step in steps(rules: rules).keys { levels.formUnion([step - 1, step]) }
        for own in strength.bossOwnLevels + strength.lesserOwnLevels {
            levels.formUnion([own, own + strength.levelsBelowTraveller])
        }
        return levels.sorted()
    }

    /// A fight still going after this many turns has not been won.
    private static let longest = 200

    func play(_ state: inout FightState) throws {
        switch self {
        case .careless:
            while !state.isOver, state.turn <= Self.longest {
                try Self.attack(&state, knowingTypes: false)
                if !state.isOver { try state.apply(.endTurn) }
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
        /// The most a move takes off this body with no critical, before what
        /// Block absorbs. Both players always guard a heavy one.
        func top(_ index: Int) -> Int {
            arithmetic.damage(
                power: species.moves[index].power, attackerMaxHit: species.moves[index].maxHit ?? species.maxHit,
                multipliersPercent: [100],
                variancePercent: 100, critical: false,
                defenderRating: character.defence + armour)
        }
        let heavyBlow = top(heavy)
        let ordinaryBlow = species.moves.indices.filter { $0 != heavy }.map(top).max() ?? 0
        /// Turns from one heavy blow to the next. Nil when no other ever comes.
        let rounds: Int? = switch species.pattern {
        case .heaviestEvery(let every), .heaviestFirstThenEvery(let every): every
        case .uniform, .cycle: 2
        case .heaviestFirst: nil
        }
        /// Whether Block against an ordinary blow keeps clearly more than its
        /// Stamina is worth. That Stamina would have ended the fight sooner, and
        /// an even fight turns on whether it ends before the next heavy blow, so
        /// a gain on average is not enough. A full Block may also stagger the
        /// creature out of the heavy blow it makes `beforeHeavy`.
        let block = state.blockValue
        let staggers = Double(state.staggerChancePercent) / 100
        func paysToBlock(beforeHeavy: Bool) -> Bool {
            let lands = Double(max(rules.minimumHitChancePercent, min(
                rules.maximumHitChancePercent, rules.baseHitChancePercent + species.accuracy - character.defence))) / 100
            let critical = Double(arithmetic.critChancePercent(attackerAccuracy: species.accuracy)) / 100
            let usually = Double(rules.varianceFloorPercent + DamageArithmetic.topVariancePercent) / 200
                * (1 + critical * Double(rules.critMultiplierPercent - 100) / 100)
            let light = lands * Double(ordinaryBlow) * usually
            let guarded = max(0, Double(heavyBlow) * usually - Double(block))
            /// What a turn takes from this body, with every heavy blow guarded.
            let turn = rounds.map { (light * Double($0 - 1) + guarded) / Double($0) } ?? light
            let cost = turn * Double(rules.blockStaminaCost) / Double(max(1, character.staminaRegen))
            var kept = lands * Double(min(ordinaryBlow, block))
            if beforeHeavy, ordinaryBlow <= block { kept += lands * staggers * (guarded + cost) }
            return kept > cost * 1.75
        }
        let blocksAnyTurn = paysToBlock(beforeHeavy: false)
        let blocksBeforeHeavy = paysToBlock(beforeHeavy: true)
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

        while !state.isOver, state.turn <= longest {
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
                    defenderRating: species.defence + (species.armourDefence ?? 0))
                let chance = max(rules.minimumHitChancePercent, min(
                    rules.maximumHitChancePercent, rules.baseHitChancePercent + character.accuracy - species.defence))
                let each = Double(landed * chance) / 100
                // It bets everything on a finish more warily when the answer to
                // a miss is an unguarded heavy blow.
                let odds = coming ? 0.6 : 0.8
                if Double(state.enemyHitPoints) <= each * Double(state.stamina / move.staminaCost) * odds {
                    try attack(&state, knowingTypes: true)
                }
                if state.isOver { return }
            }
            // No Quickening is played, so every turn so far was the creature's.
            let heavyNext: Bool = switch species.pattern {
            case .uniform: true
            case .cycle: !coming
            case .heaviestEvery(let rounds): (state.turn + 1) % rounds == 0
            case .heaviestFirstThenEvery(let rounds): state.turn % rounds == 0
            case .heaviestFirst: false
            }
            var blow = 0
            if coming {
                blow = heavyBlow - state.blockValue
                let needed = mealsToStand(at: Double(state.characterHitPoints), after: blow, state)
                // It saves Stone Skin for a heavy blow it could not stand, but
                // not for one that will never come: a former self has only one.
                if can(stoneSkin, state),
                   rounds == nil || needed > 1 || state.stamina < rules.blockStaminaCost + needed * rules.consumableStaminaCost {
                    try state.apply(.play(stoneSkin))
                    stoneSkins += 1
                    blow = 0
                } else if state.stamina >= rules.blockStaminaCost {
                    try state.apply(.play(.block))
                } else {
                    blow = heavyBlow * rules.unguardedHeavyPercent / 100
                }
            } else if state.intent != nil {
                // The second blow of a boss, which nothing warns of.
                let second = state.turn == 2 ? species.secondBlowPercent : nil
                // A critical of a light blow is cheap to be ready for. One of a
                // former self's, whose every blow is a turn's attacks, ends it.
                blow = ordinaryBlow * rules.critMultiplierPercent / 100
                if second != nil || (heavyNext ? blocksBeforeHeavy : blocksAnyTurn), state.stamina >= rules.blockStaminaCost {
                    try state.apply(.play(.block))
                    blow = max(0, blow - state.blockValue)
                } else if let second {
                    blow = blow * second / 100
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
