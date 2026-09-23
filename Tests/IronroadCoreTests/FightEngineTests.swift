import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight engine")
struct FightEngineTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    /// Naked against the Anvil: a turn of punches takes a fraction of its 120
    /// hit points, so the golden fight spans several turns and several
    /// End Turns, which is what pins the draw order. Pinned to rules v2, which
    /// is frozen: this input and its fingerprint never change again.
    static let goldenInput = FightInput(
        character: CombatStatistics.project(levelsBySkill: uniform(30), weapon: nil, rules: .v2),
        weapon: nil, armourDefence: 21, prayersUnlocked: ["ward"],
        bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "anvil",
        seed: 42, rulesVersion: CombatRules.v2.schemaVersion
    )

    /// The same fight under rules v3, with levels uneven enough that Punch
    /// (chest and triceps) and Kick (quads and glutes) read different figures
    /// from each other and from the mean of all eleven.
    static let goldenInputV3: FightInput = {
        var levels = uniform(30)
        levels[.chest] = 52
        levels[.triceps] = 44
        levels[.quads] = 18
        levels[.glutes] = 24
        return FightInput(
            character: CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v3),
            weapon: nil, armourDefence: 21, prayersUnlocked: ["ward"],
            bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "anvil",
            seed: 42, rulesVersion: CombatRules.v3.schemaVersion
        )
    }()

    /// Recorded from the first passing run and re-recorded only by a
    /// deliberate rules or content change that says so in its commit
    /// message. Moved on 2026-09-04 by the hand, the turn and v2's events.
    static let goldenFingerprint = "ce361afe81335e0c"

    /// Recorded from the first passing run of `goldenInputV3`, the first v3
    /// pin; re-recorded only by a deliberate v3 rules or content change.
    static let goldenFingerprintV3 = "7d1e8d5178f586b7"

    /// Attacks with the first move while Stamina allows, ends the turn otherwise.
    static func attackOnly(_ input: FightInput) throws -> [FightPlay] {
        var state = try FightState(input: input)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 500)
        }
        return state.plays
    }

    @Test("Folding the plays reproduces the stepped events")
    func foldMatchesStep() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        var stepped = try FightState(input: Self.goldenInput)
        for play in plays { try stepped.apply(play) }
        #expect(log.events == stepped.events)
        #expect(log.outcome == stepped.outcome)
        #expect(log.turns == stepped.turn)
    }

    @Test("A play after the end and an unfinished list are both refused")
    func boundaries() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        #expect(throws: FightError.playsAfterEnd) {
            try FightEngine.run(input: Self.goldenInput, plays: plays + [.endTurn])
        }
        #expect(throws: FightError.unfinished) {
            try FightEngine.run(input: Self.goldenInput, plays: Array(plays.dropLast()))
        }
    }

    @Test("The fingerprint is a function of the log and changes with the seed")
    func fingerprint() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let first = try FightEngine.run(input: Self.goldenInput, plays: plays).fingerprint()
        let second = try FightEngine.run(input: Self.goldenInput, plays: plays).fingerprint()
        #expect(first == second)
        #expect(first.count == 16)
        #expect(first.allSatisfy { $0.isHexDigit && !$0.isUppercase })

        let otherInput = FightInput(
            character: Self.goldenInput.character, weapon: Self.goldenInput.weapon,
            armourDefence: Self.goldenInput.armourDefence, prayersUnlocked: Self.goldenInput.prayersUnlocked,
            bag: Self.goldenInput.bag, speciesID: Self.goldenInput.speciesID, seed: 43,
            rulesVersion: Self.goldenInput.rulesVersion
        )
        let otherPlays = try Self.attackOnly(otherInput)
        #expect(try FightEngine.run(input: otherInput, plays: otherPlays).fingerprint() != first)
    }

    @Test("The golden fight reproduces its recorded fingerprint")
    func golden() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        #expect(try log.fingerprint() == Self.goldenFingerprint)
        #expect(log.turns > 1, "the golden fight must run long enough to exercise the draw order")
        #expect(plays.contains(.endTurn), "the golden fight must span more than one turn's Stamina")
    }

    @Test("The v3 golden fight reproduces its recorded fingerprint")
    func goldenV3() throws {
        let plays = try Self.attackOnly(Self.goldenInputV3)
        let log = try FightEngine.run(input: Self.goldenInputV3, plays: plays)
        #expect(Self.goldenInputV3.character.maxHitByAttack == [48, 21])
        let fingerprint = try log.fingerprint()
        #expect(fingerprint == Self.goldenFingerprintV3, "recorded \(fingerprint)")
        #expect(log.turns > 1)
    }

    @Test("A fight given no rules replays under the rules its input names, whatever the default")
    func rulesFromInput() throws {
        #expect(try FightState(input: Self.goldenInput).rules == .v2)
        #expect(try FightState(input: Self.goldenInputV3).rules == .v3)
        #expect(CombatRules.default != .v2)
    }

    @Test("The log round-trips through the API coding")
    func codable() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        let data = try APIJSONCoding.encode(log)
        let decoded = try APIJSONCoding.decode(FightLog.self, from: data)
        #expect(decoded == log)
    }

    @Test("Drops roll every entry at its rate and coins in range")
    func dropRoll() {
        let table = DropTable(coinsMinimum: 3, coinsMaximum: 5, entries: [
            DropEntry(itemID: "bread", minimum: 2, maximum: 2, perMille: 1_000),
            DropEntry(itemID: "pie", perMille: 0)
        ])
        for seed in 1...50 {
            var stream = SeededStream(seed: UInt64(seed), name: "drops")
            let drops = DropRoll.roll(table: table, stream: &stream)
            #expect(drops.count == 2)
            #expect(drops[0].itemID == ItemCatalog.coins && (3...5).contains(drops[0].quantity))
            #expect(drops[1] == ItemStack(itemID: "bread", quantity: 2))
        }
    }
}
