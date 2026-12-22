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
        }
    }

    static func wins(species: Species, level: Int, geared: Bool, policy: Policy) throws -> Int {
        let levels = uniform(level)
        let loadout = geared
            ? Loadout.best(levelsBySkill: levels, against: species)
            : Loadout(weapon: nil, worn: [:])
        var wins = 0
        for seed in seeds {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levels, weapon: loadout.weapon),
                weapon: loadout.weapon, armourDefence: loadout.armourDefence,
                prayersUnlocked: [], bag: [], speciesID: species.id, seed: seed,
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

    @Test("Play matters and cannot stand in for the body", arguments: SpeciesRegistry.all)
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
        #expect(mid.worn[.shield] == "wayfarer_shield")
        #expect(mid.worn[.neck] == "road_amulet")
        #expect(mid.worn[.hands] == "knurled_gauntlets")
        // The three pilot pieces and the gauntlets occupy new slots; canonical
        // Loadout counts their defence alongside the chain body, head and legs.
        #expect(mid.armourDefence == 14 + 7 + 10 + 2 + 5 + 2 + 4)
    }
}
