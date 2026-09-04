import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight properties")
struct FightPropertyTests {

    static let seeds: [UInt64] = Array(1...11)
    static let majority = 6

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func bestMove(_ state: FightState) -> Int {
        var best = 0
        var bestScore = -1
        for (index, move) in state.weaponMoves.enumerated() {
            let effectiveness = TypeChart.effectiveness(
                of: move.type, weakness: state.species.weakness, resistances: Set(state.species.resistances)
            )
            let score = move.power * TypeChart.multiplierPercent(effectiveness, rules: state.rules)
            if score > bestScore { best = index; bestScore = score }
        }
        return best
    }

    static func wins(species: Species, level: Int, geared: Bool) throws -> Int {
        let levels = uniform(level)
        let loadout = geared
            ? Loadout.best(levelsBySkill: levels, against: species)
            : Loadout(weapon: nil, worn: [:])
        var wins = 0
        for seed in seeds {
            let input = FightInput(
                character: CombatStatistics.project(levelsBySkill: levels),
                weapon: loadout.weapon, armourDefence: loadout.armourDefence,
                prayersUnlocked: [], bag: [], speciesID: species.id, seed: seed, rulesVersion: CombatRules.default.schemaVersion
            )
            var state = try FightState(input: input)
            let move = bestMove(state)
            while !state.isOver {
                try state.apply(.attack(move: move))
                try #require(state.round < 1_000, "\(species.id.rawValue) at level \(level) never ended")
            }
            if case .won = state.outcome { wins += 1 }
        }
        return wins
    }

    static func firstWinningLevel(species: Species, geared: Bool) throws -> Int? {
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel
        where try wins(species: species, level: level, geared: geared) >= majority {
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

    @Test("The engine's inputs carry no date, session or Energy")
    func restDayPlayer() {
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1)),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: CombatRules.default.schemaVersion
        )
        for child in Mirror(reflecting: input).children {
            #expect(!(child.value is Date), "\(child.label ?? "")")
            #expect(child.label?.lowercased().contains("energy") != true, "\(child.label ?? "")")
            #expect(child.label?.lowercased().contains("session") != true, "\(child.label ?? "")")
        }
        for child in Mirror(reflecting: input.character).children {
            #expect(child.value is Int, "\(child.label ?? "")")
        }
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
        #expect(low.weapon == "ironbound_barbell")   // crush at level one beats the barbell's power? no — see below
        for (_, itemID) in low.worn {
            #expect(ItemCatalog.canEquip(ItemCatalog.item(itemID)!, levelsBySkill: Self.uniform(1)))
        }
        let mid = Loadout.best(levelsBySkill: Self.uniform(30), against: anvil)
        #expect(mid.weapon == "iron_maul")
        #expect(mid.worn[.body] == "chain_hauberk")
        #expect(mid.armourDefence == 14 + 7 + 10)
    }
}
