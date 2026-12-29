import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight properties")
struct FightPropertyTests {

    static let seeds: [UInt64] = Array(1...11)
    static let majority = 6
    /// How many naked levels play may buy. Play matters; it cannot stand in for the body.
    static let maximumPlayGapLevels = 20

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    /// The affordable attack with the best power times effectiveness per point of Stamina.
    static func bestAffordableMove(_ state: FightState) -> Int? {
        var best: Int?
        var bestScore = -1
        for (index, move) in state.attackMoves.enumerated() where state.stamina >= move.staminaCost {
            let effectiveness = TypeChart.effectiveness(
                of: move.type, weakness: state.species.weakness, resistances: Set(state.species.resistances)
            )
            let score = move.power * TypeChart.multiplierPercent(effectiveness, rules: state.rules)
                / max(1, move.staminaCost)
            if score > bestScore { best = index; bestScore = score }
        }
        return best
    }

    enum Policy {
        /// Attack with the best affordable move; End Turn when none is affordable.
        case attackOnly
        /// Block a telegraphed move first, attack with the best affordable move,
        /// Catch Breath when nothing is affordable and no blow is coming.
        case competent
        /// A uniform draw among the affordable attacks and Block; End Turn when
        /// nothing is affordable.
        case random
        /// `competent` at Prayer 99, with the prayers that pay best there:
        /// Stone Skin for every heavy move, Chi into Stamina every turn, and
        /// Second Wind once hit points are under a quarter.
        case prayerful
    }

    static func nextPlay(_ state: FightState, policy: Policy, chooser: inout SeededStream) -> FightPlay {
        let rules = state.rules
        switch policy {
        case .attackOnly:
            if let move = bestAffordableMove(state) { return .play(.attack(move)) }
            return .endTurn
        case .competent:
            if state.pendingTell != nil, state.block == 0, state.stamina >= rules.blockStaminaCost {
                return .play(.block)
            }
            if let move = bestAffordableMove(state) { return .play(.attack(move)) }
            if state.playsThisTurn == 0, state.pendingTell == nil { return .play(.catchBreath) }
            return .endTurn
        case .random:
            var legal: [FightPlay] = state.attackMoves.indices
                .filter { state.stamina >= state.attackMoves[$0].staminaCost }
                .map { .play(.attack($0)) }
            if state.block == 0, state.stamina >= rules.blockStaminaCost { legal.append(.play(.block)) }
            guard !legal.isEmpty else { return .endTurn }
            return legal[chooser.draw(0, legal.count - 1)]
        case .prayerful:
            let character = state.input.character
            var prayers = [PrayerEffectTests.stoneSkin]
            if state.characterHitPoints * 4 < character.hitPoints { prayers.append(PrayerEffectTests.secondWind) }
            if character.stamina - state.stamina >= 2 { prayers.append(.temper(.chiToStamina)) }
            if let prayer = prayers.first(where: { state.prayerRefusal($0) == nil }) { return .play(prayer) }
            // Nothing is left to Block once Stone Skin is held.
            return nextPlay(state, policy: state.litPrayers.isEmpty ? .competent : .attackOnly, chooser: &chooser)
        }
    }

    static func wins(species: Species, level: Int, geared: Bool, policy: Policy) throws -> Int {
        var levels = uniform(level)
        if policy == .prayerful { levels[.prayer] = 99 }
        let loadout = geared
            ? Loadout.best(levelsBySkill: levels, against: species)
            : Loadout(weapon: nil, worn: [:])
        var wins = 0
        for seed in seeds {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levels, weapon: loadout.weapon),
                weapon: loadout.weapon, armourDefence: loadout.armourDefence,
                prayersUnlocked: policy == .prayerful ? PrayerRegistry.all(rules: .default).map(\.id) : [],
                bag: [], speciesID: species.id, seed: seed,
                rulesVersion: CombatRules.default.schemaVersion
            )
            var state = try FightState(input: input)
            var chooser = SeededStream(seed: seed, name: "policy")
            while !state.isOver {
                try state.apply(nextPlay(state, policy: policy, chooser: &chooser))
                try #require(state.turn < 1_000, "\(species.id.rawValue) at level \(level) never ended")
            }
            if case .won = state.outcome { wins += 1 }
        }
        return wins
    }

    static func firstWinningLevel(species: Species, geared: Bool, policy: Policy = .attackOnly) throws -> Int? {
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel
        where try wins(species: species, level: level, geared: geared, policy: policy) >= majority {
            return level
        }
        return nil
    }

    @Test("Two routes to every win, and the geared route is lower", arguments: SpeciesRegistry.all)
    func twoRoutes(species: Species) throws {
        let naked = try #require(
            try Self.firstWinningLevel(species: species, geared: false),
            "\(species.id.rawValue) has no naked route"
        )
        let geared = try #require(
            try Self.firstWinningLevel(species: species, geared: true),
            "\(species.id.rawValue) has no geared route"
        )
        #expect(geared < naked, "\(species.id.rawValue): geared \(geared), naked \(naked)")
    }

    @Test("Play matters and cannot stand in for the body, with Prayer 99 or without", arguments: SpeciesRegistry.all)
    func playGap(species: Species) throws {
        let competent = try #require(
            try Self.firstWinningLevel(species: species, geared: false, policy: .competent),
            "\(species.id.rawValue): competent play never wins"
        )
        let random = try #require(
            try Self.firstWinningLevel(species: species, geared: false, policy: .random),
            "\(species.id.rawValue): random play never wins"
        )
        #expect(competent <= random, "\(species.id.rawValue): competent \(competent), random \(random)")
        #expect(random - competent <= Self.maximumPlayGapLevels,
                "\(species.id.rawValue): play bought \(random - competent) levels")
        #expect(try Self.wins(species: species, level: random, geared: false, policy: .competent)
            >= Self.wins(species: species, level: random, geared: false, policy: .random))
        let prayerful = try #require(
            try Self.firstWinningLevel(species: species, geared: false, policy: .prayerful),
            "\(species.id.rawValue): prayers never win"
        )
        #expect(prayerful <= competent, "\(species.id.rawValue): prayerful \(prayerful), competent \(competent)")
        #expect(random - prayerful <= Self.maximumPlayGapLevels,
                "\(species.id.rawValue): play and prayers bought \(random - prayerful) levels")
    }

    // MARK: Prayers change no number (decision 31)

    /// A level body, then three with one lift far above the rest: one that no
    /// attack reads, one that Punch reads, and one under a weapon.
    static let bodies: [(levels: [Skill: Int], weapon: ItemID?, armourDefence: Int)] = [
        (uniform(60).merging([.prayer: 99]) { $1 }, nil, 0),
        (uniform(40).merging([.prayer: 99, .back: 99]) { $1 }, nil, 21),
        (uniform(40).merging([.prayer: 80, .chest: 90, .triceps: 90]) { $1 }, nil, 0),
        (uniform(50).merging([.prayer: 70, .calves: 95]) { $1 }, "iron_maul", 14)
    ]

    /// Everything the screen would let the player do now.
    static func legalPlays(_ state: FightState) -> [FightPlay] {
        var plays: [FightPlay] = state.hand.filter { card in
            switch card.id {
            case .prayer, .temper: state.prayerRefusal(card.id) == nil
            case .catchBreath: state.playsThisTurn == 0
            case .block: state.block == 0 && state.stamina >= card.staminaCost
            case .attack, .eat, .drink: state.stamina >= card.staminaCost
            }
        }.map { .play($0.id) }
        plays.append(.endTurn)
        if !state.runLocked, state.stamina >= state.rules.fleeStaminaCost { plays.append(.run) }
        return plays
    }

    struct Blow: Equatable {
        var hit = false
        var damage = 0
        var critical = false
    }

    /// One attack worked out afresh from the fight's next rolls, with nothing
    /// in it but the figure, the type chart and the defence.
    static func plainBlow(
        _ stream: inout SeededStream, rules: CombatRules, power: Int, figure: Int,
        effectivenessPercent: Int = 100, accuracy: Int, defence: Int, rating: Int
    ) -> Blow {
        let chance = rules.baseHitChancePercent + (accuracy - defence) * rules.hitChancePerPointPercent
        guard stream.passes(percent: max(rules.minimumHitChancePercent, min(chance, rules.maximumHitChancePercent)))
        else { return Blow() }
        let arithmetic = DamageArithmetic(rules: rules)
        let variance = stream.draw(rules.varianceFloorPercent, DamageArithmetic.topVariancePercent)
        let critical = stream.passes(percent: arithmetic.critChancePercent(attackerAccuracy: accuracy))
        return Blow(hit: true, damage: arithmetic.damage(
            power: power, attackerMaxHit: figure, multipliersPercent: [effectivenessPercent],
            variancePercent: variance, critical: critical, defenderRating: rating
        ), critical: critical)
    }

    @Test("Under random play with every prayer, each hit is the plain arithmetic for one of the body's own two figures, no pool leaves its limits, and no enemy move is skipped or put off twice",
          arguments: SpeciesRegistry.all)
    func prayersChangeNoNumber(species: Species) throws {
        var prayersPlayed: Set<CardID> = []
        for (body, seed) in Self.bodies.indices.flatMap({ body in (UInt64(1)...8).map { (body, $0) } }) {
            let (levels, weapon, armourDefence) = Self.bodies[body]
            let character = CombatStatistics.project(levelsBySkill: levels, weapon: weapon, rules: .v6)
            var state = try FightState(input: FightInput(
                character: character, weapon: weapon, armourDefence: armourDefence,
                prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer, rules: .v6).map(\.id),
                bag: [], speciesID: species.id, seed: seed, rulesVersion: CombatRules.v6.schemaVersion
            ))
            var chooser = SeededStream(seed: seed, name: "policy")
            var gripped = false, turnsSinceEnemy = 0, enemyTurns = 0
            while !state.isOver {
                let legal = Self.legalPlays(state)
                let play = legal[chooser.draw(0, legal.count - 1)]
                var stream = try PrayerEffectTests.stream(state)
                let intent = state.intent
                let escape = state.escapeChancePercent
                let events = try state.apply(play)
                let context = Comment("body \(body), seed \(seed), turn \(state.turn), \(play)")

                switch play {
                case .play(.attack(let index)):
                    let move = state.attackMoves[index]
                    let effectiveness = TypeChart.effectiveness(
                        of: move.type, weakness: species.weakness, resistances: Set(species.resistances)
                    )
                    let blow = Self.plainBlow(
                        &stream, rules: .v6, power: move.power,
                        figure: gripped ? levels.filter { Skill.lifting.contains($0.key) }.values.max()! : state.attackMaxHits[index],
                        effectivenessPercent: TypeChart.multiplierPercent(effectiveness, rules: .v6),
                        accuracy: character.accuracy, defence: species.defence, rating: species.defence
                    )
                    #expect(events.contains(.attacked(
                        actor: .character, move: move.name, hit: blow.hit, damage: blow.damage,
                        critical: blow.critical, effectiveness: blow.hit ? effectiveness : nil
                    )), context)
                    gripped = false
                case .play(let card):
                    if card == PrayerEffectTests.ironGrip { gripped = true }
                    if state.hand.contains(where: { $0.id == card && $0.kind == .chi }) { prayersPlayed.insert(card) }
                case .run:
                    _ = stream.passes(percent: escape)
                case .endTurn, .pray:
                    break
                }

                var enemyBlow: Blow?, absorbed = 0, resolved: String?
                for event in events {
                    switch event {
                    case .turnEnded:
                        turnsSinceEnemy += 1
                    case .attacked(actor: .enemy, let move, let hit, let damage, let critical, _):
                        enemyBlow = Blow(hit: hit, damage: damage, critical: critical)
                        resolved = move
                    case .blocked(let points):
                        absorbed = points
                    case .negated(let move):
                        resolved = move
                    case .reeled:
                        resolved = ""
                    default:
                        break
                    }
                }
                #expect(turnsSinceEnemy <= 2, context)
                if let resolved {
                    turnsSinceEnemy = 0
                    enemyTurns += 1
                    if !resolved.isEmpty {
                        #expect(resolved == intent.map { species.moves[$0].name }, context)
                        if case .heaviestEvery(let rounds) = species.pattern {
                            #expect((intent == species.heaviestMoveIndex) == (enemyTurns % rounds == 0), context)
                        }
                    }
                }
                if var blow = enemyBlow, let intent {
                    blow.damage += absorbed
                    #expect(blow == Self.plainBlow(
                        &stream, rules: .v6, power: species.moves[intent].power, figure: species.maxHit,
                        accuracy: species.accuracy, defence: character.defence, rating: character.defence + armourDefence
                    ), context)
                }
                #expect((0...character.chi).contains(state.chi) && (0...character.stamina).contains(state.stamina)
                    && (0...character.hitPoints).contains(state.characterHitPoints)
                    && (0...species.hitPoints).contains(state.enemyHitPoints), context)
                try #require(state.turn < 1_000, context)
            }
        }
        #expect(prayersPlayed.count == 6, "\(species.id.rawValue): \(prayersPlayed)")
    }

    @Test("The engine's inputs carry no date, session or Energy, and Stamina and Chi are levels' numbers")
    func restDayPlayer() {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1), weapon: nil),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: CombatRules.default.schemaVersion
        )
        for child in Mirror(reflecting: input).children {
            #expect(!(child.value is Date), "\(child.label ?? "")")
            #expect(child.label?.lowercased().contains("energy") != true, "\(child.label ?? "")")
            #expect(child.label?.lowercased().contains("session") != true, "\(child.label ?? "")")
        }
        var labels: Set<String> = []
        // Every statistic is a number read from levels; rules v3 adds one
        // such number per attack card (`maxHitByAttack`).
        for child in Mirror(reflecting: input.character).children {
            #expect(child.value is Int || child.value is [Int]?, "\(child.label ?? "")")
            if let label = child.label { labels.insert(label) }
        }
        #expect(labels.isSuperset(of: ["stamina", "staminaRegen", "chi"]))
    }

    @Test("No species drops anything ledger-side or unknown", arguments: SpeciesRegistry.all)
    func routeDisjointness(species: Species) throws {
        for entry in species.drops.entries {
            let item = try #require(ItemCatalog.item(entry.itemID), "\(entry.itemID.rawValue)")
            #expect(!item.ledgerSide, "\(species.id.rawValue) drops \(item.id.rawValue)")
        }
    }

    @Test("The best loadout only wears what the level allows and prefers the weakness")
    func loadoutRespectsRequirements() {
        let anvil = SpeciesRegistry.species("anvil")!
        let low = Loadout.best(levelsBySkill: Self.uniform(1), against: anvil)
        #expect(low.weapon == "ironbound_barbell")
        for (_, itemID) in low.worn {
            #expect(ItemCatalog.canEquip(ItemCatalog.item(itemID)!, levelsBySkill: Self.uniform(1)))
        }
        let mid = Loadout.best(levelsBySkill: Self.uniform(30), against: anvil)
        // The Braemar Hammer (triceps 30, crush, Release 19) out-hits the Maul's 16 on a crush-weak Anvil.
        #expect(mid.weapon == "braemar_hammer")
        #expect(mid.worn[.body] == "chain_hauberk")
        #expect(mid.worn[.feet] == "wayfarer_boots")
        // The Iron Plate Targe (Endurance 30, defence 10) stops twice what the Wayfarer's Shield does.
        #expect(mid.worn[.shield] == "iron_plate_targe")
        #expect(mid.worn[.neck] == "road_amulet")
        #expect(mid.worn[.hands] == "knurled_gauntlets")
        // The three pilot pieces and the gauntlets occupy new slots; canonical
        // Loadout counts their defence alongside the chain body, head and legs.
        #expect(mid.armourDefence == 14 + 7 + 10 + 2 + 10 + 2 + 4)
    }
}
