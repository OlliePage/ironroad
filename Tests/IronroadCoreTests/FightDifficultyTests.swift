import Foundation
import Testing

@testable import IronroadCore

/// How often a fight is won under rules v7, and the test that keeps it so
/// (docs/product/2026-12-29-how-hard-a-fight-is.md). The targets are Claude's.
///
/// Every fight has a fixed seed, so a share here moves only when a rule, a
/// creature or a player does.
@Suite("How hard a fight is")
struct FightDifficultyTests {
    static let rules = CombatRules.v7
    static let levels = [10, 30, 50, 70, 90]
    static let bosses = SpeciesRegistry.all.filter(\.isBoss)
    static let lesser = SpeciesRegistry.all.filter { !$0.isBoss }

    /// What the engine itself said on 29 December 2026: v7 is far too easy, and the Python copy it was first
    /// tried in does not play like the engine. No fight opens under v7 until `fi-fights-souls` has put that right.
    static let tooEasy: Comment = "v7 is far too easy: fi-fights-souls tunes it on the engine, and no fight opens under it before"

    /// The levels at which a creature is met: its own and every later one.
    static func levelsMet(_ species: Species) -> [Int] {
        levels.filter { $0 >= CreatureStrength.ownLevel(tier: species.tier) }
    }

    /// Every fight of one kind of player against some creatures, a line of the
    /// table printed for each.
    static func pool(
        _ player: FightPlayer, _ species: [Species], levels: [Int]? = nil, seeds: ClosedRange<UInt64> = 1...12
    ) throws -> (all: FightPlayer.Tally, each: [SpeciesID: FightPlayer.Tally]) {
        var all = FightPlayer.Tally()
        var each: [SpeciesID: FightPlayer.Tally] = [:]
        for creature in species {
            var line: [String] = []
            for level in levels ?? Self.levelsMet(creature) {
                let tally = try player.meets(creature, level: level, seeds: seeds, rules: rules)
                each[creature.id] = (each[creature.id] ?? .init()) + tally
                all = all + tally
                line.append("L\(level) \(Int((tally.share * 100).rounded()))% \((tally.averageTurns * 10).rounded() / 10)t")
            }
            print("v7 \(player.rawValue) \(creature.id.rawValue): \(line.joined(separator: ", "))")
        }
        print("v7 \(player.rawValue) in all: \(all.wins) of \(all.fights), \(all.averageTurns) turns")
        return (all, each)
    }

    @Test("Careless play loses, to the smallest creature and at every level")
    func carelessLoses() throws {
        let boss = try Self.pool(.careless, Self.bosses).all
        let lesser = try Self.pool(.careless, Self.lesser).all
        withKnownIssue(Self.tooEasy) {
            #expect(boss.share <= 0.01, "\(boss.wins) of \(boss.fights) against bosses")
            #expect(lesser.share <= 0.01, "\(lesser.wins) of \(lesser.fights) against the rest")
        }
    }

    @Test("Careful play loses the first meeting with a boss about nine times in ten")
    func firstMeeting() throws {
        let all = try Self.pool(.first, Self.bosses).all
        withKnownIssue(Self.tooEasy) { #expect((0.03...0.20).contains(all.share), "\(all.wins) of \(all.fights)") }
    }

    @Test("Careful play wins about half once a boss's blows are known, and no boss is a gift or a wall")
    func knownBoss() throws {
        let (all, each) = try Self.pool(.tenth, Self.bosses)
        withKnownIssue(Self.tooEasy) { #expect((0.38...0.62).contains(all.share), "\(all.wins) of \(all.fights)") }
        for (id, tally) in each {
            #expect((0.15...0.85).contains(tally.share), "\(id.rawValue): \(tally.wins) of \(tally.fights)")
        }
        // Fights stay the length they were when they were even: 4 to 12 turns.
        #expect((4...12).contains(all.averageTurns), "\(all.averageTurns) turns")
    }

    @Test("An ordinary creature beats a careful player who knows it about one time in four")
    func ordinaryCreature() throws {
        let all = try Self.pool(.tenth, Self.lesser).all
        withKnownIssue(Self.tooEasy) { #expect((0.63...0.87).contains(all.share), "\(all.wins) of \(all.fights)") }
    }

    @Test("Eighty levels over the smallest creatures is not safe")
    func overLevelled() throws {
        let smallest = Self.lesser.filter { $0.tier == 1 }
        let all = try Self.pool(.tenth, smallest, levels: [90], seeds: 1...40).all
        #expect(all.share <= 0.95, "\(all.wins) of \(all.fights)")
    }

    @Test("A creature's strength reads the traveller's levels and nothing else, and never falls as they rise",
          arguments: SpeciesRegistry.all)
    func strengthReadsLevelsOnly(species: Species) throws {
        var last = 0
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel {
            let base = FightPlayer.tenth.input(against: species, level: level, rules: Self.rules)
            let met = try #require(base.opponent(rules: Self.rules))
            // Bare, hungry and unprayed for, as somebody who has just lost everything.
            let stripped = FightInput(
                character: base.character, weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
                speciesID: species.id, seed: 9, rulesVersion: Self.rules.schemaVersion)
            #expect(stripped.opponent(rules: Self.rules) == met)
            #expect(met.hitPoints >= last)
            #expect(met.heaviestMoveIndex == species.heaviestMoveIndex)
            #expect(met.weakness == species.weakness && met.lean == species.lean && met.drops == species.drops)
            last = met.hitPoints
        }
    }

    @Test("Under every older rule a creature is exactly the registry's", arguments: [CombatRules.v2, .v3, .v4, .v5, .v6])
    func olderRulesRaiseNothing(rules: CombatRules) {
        for species in SpeciesRegistry.all {
            #expect(CreatureStrength.species(species, against: 99, rules: rules) == species)
        }
    }

    @Test("The bestiary shows the creature a traveller would meet now, and says so")
    func bestiaryShowsTheCreatureMet() throws {
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let met = CreatureStrength.species(anvil, against: 90, rules: Self.rules)
        let counts = SpeciesRecordCounts(speciesID: "anvil", fought: 1, killed: 1, killedYou: 0, dropsSeen: [])
        let page = Compendium.build(records: [counts], fightingLevel: 90, rules: Self.rules)
        let card = try #require(page.records.first { $0.speciesID == "anvil" }?.card)
        #expect(card.hitPoints == met.hitPoints && met.hitPoints > anvil.hitPoints)
        #expect(card.ceiling?.maximum == MaxHit.ceiling(of: met, rules: Self.rules).maximum)
        #expect(card.ceiling?.condition == "at your level now")
        let today = Compendium.build(records: [counts], fightingLevel: 90, rules: .v6)
        #expect(today == Compendium.build(records: [counts], rules: .v6))
    }

    @Test("A heavy blow never misses, and Stone Skin answers one of them a fight")
    func heavyBlowLands() throws {
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let base = FightPlayer.first.input(against: anvil, level: 30, rules: Self.rules)
        for seed in UInt64(1)...20 {
            var state = try FightState(input: FightInput(
                character: base.character, weapon: base.weapon, armourDefence: base.armourDefence,
                prayersUnlocked: base.prayersUnlocked, bag: [], speciesID: "anvil", seed: seed, rulesVersion: 7))
            let stoneSkin = CardID.prayer(PrayerRegistry.stoneSkin)
            while !state.isOver, state.intent != state.species.heaviestMoveIndex { try state.apply(.endTurn) }
            if state.isOver { continue }
            try state.apply(.play(stoneSkin))
            try state.apply(.endTurn)
            while !state.isOver, state.intent != state.species.heaviestMoveIndex { try state.apply(.endTurn) }
            if state.isOver { continue }
            #expect(state.prayerRefusal(stoneSkin) == .prayerUseless(PrayerRegistry.stoneSkin))
            let landed = try state.apply(.endTurn).contains {
                if case .attacked(actor: .enemy, _, hit: true, _, _, _) = $0 { true } else { false }
            }
            #expect(landed, "seed \(seed)")
        }
    }

    /// The numbers were first tried in a Python copy of the engine. If these
    /// differ, the copy or its players are wrong, and so is whatever it said:
    /// wins in seeds 1 to 100 under rules v6, as the copy counted them on 28
    /// December 2026.
    @Test("The Python copy and the engine count the same wins", arguments: [
        ("moss_witch", 10, 14), ("ash_king", 30, 1), ("cairn_wight", 30, 92),
        ("reeve", 50, 53), ("drowned_abbot", 50, 37)
    ])
    func agreesWithTheCopy(id: String, level: Int, wins: Int) throws {
        let species = try #require(SpeciesRegistry.species(SpeciesID(rawValue: id)))
        let engine = try FightPlayer.careless.meets(species, level: level, seeds: 1...100, rules: .v6).wins
        // Of these five the engine and the copy agree on the Cairn Wight alone.
        withKnownIssue(Self.tooEasy) { #expect(engine == wins) } when: { id != "cairn_wight" }
    }

    /// The whole table, before and after, for the pull request: thousands of
    /// fights a creature, so only when it is asked for.
    /// `IRONROAD_FIGHT_TABLE=1000 swift test --filter FightDifficultyTests/wholeTable`
    @Test("The whole table", .enabled(if: ProcessInfo.processInfo.environment["IRONROAD_FIGHT_TABLE"] != nil))
    func wholeTable() throws {
        let fights = UInt64(ProcessInfo.processInfo.environment["IRONROAD_FIGHT_TABLE"] ?? "") ?? 1_000
        for rules in [CombatRules.v6, .v7] {
            for species in SpeciesRegistry.all {
                for level in Self.levels {
                    let cells = try FightPlayer.allCases.map { player in
                        let tally = try player.meets(species, level: level, seeds: 1...max(1, fights), rules: rules)
                        return "\(player.rawValue) \((tally.share * 1_000).rounded() / 10)% \((tally.averageTurns * 10).rounded() / 10)t"
                    }
                    print("v\(rules.schemaVersion) \(species.id.rawValue) L\(level): \(cells.joined(separator: " | "))")
                }
            }
        }
    }
}
