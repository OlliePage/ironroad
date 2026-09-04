import Foundation
import Testing

@testable import IronroadCore

@Suite("Fight engine")
struct FightEngineTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static let goldenInput = FightInput(
        character: CombatStatistics.project(levelsBySkill: uniform(30)),
        weapon: "iron_maul", armourDefence: 21, prayersUnlocked: ["protect_item", "ward"],
        bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "quarry_ghoul",
        seed: 42, rulesVersion: CombatRules.default.schemaVersion
    )

    /// Recorded from the first passing run and re-recorded only by a
    /// deliberate rules or content change that says so in its commit
    /// message. Moved on 2026-09-04 by the v2 statistics (Stamina, Chi).
    static let goldenFingerprint = "303e475a426f907e"

    static func attackOnly(_ input: FightInput) throws -> [FightChoice] {
        var state = try FightState(input: input)
        while !state.isOver {
            try state.apply(.attack(move: 0))
            try #require(state.round < 500)
        }
        return state.choices
    }

    @Test("Folding the choices reproduces the stepped events")
    func foldMatchesStep() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, choices: choices)
        var stepped = try FightState(input: Self.goldenInput)
        for choice in choices { try stepped.apply(choice) }
        #expect(log.events == stepped.events)
        #expect(log.outcome == stepped.outcome)
        #expect(log.rounds == stepped.round)
    }

    @Test("A choice after the end and an unfinished list are both refused")
    func boundaries() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        #expect(throws: FightError.choicesAfterEnd) {
            try FightEngine.run(input: Self.goldenInput, choices: choices + [.parry])
        }
        #expect(throws: FightError.unfinished) {
            try FightEngine.run(input: Self.goldenInput, choices: Array(choices.dropLast()))
        }
    }

    @Test("The fingerprint is a function of the log and changes with the seed")
    func fingerprint() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let first = try FightEngine.run(input: Self.goldenInput, choices: choices).fingerprint()
        let second = try FightEngine.run(input: Self.goldenInput, choices: choices).fingerprint()
        #expect(first == second)
        #expect(first.count == 16)
        #expect(first.allSatisfy { $0.isHexDigit && !$0.isUppercase })

        let otherInput = FightInput(
            character: Self.goldenInput.character, weapon: Self.goldenInput.weapon,
            armourDefence: Self.goldenInput.armourDefence, prayersUnlocked: Self.goldenInput.prayersUnlocked,
            bag: Self.goldenInput.bag, speciesID: Self.goldenInput.speciesID, seed: 43, rulesVersion: CombatRules.default.schemaVersion
        )
        let otherChoices = try Self.attackOnly(otherInput)
        #expect(try FightEngine.run(input: otherInput, choices: otherChoices).fingerprint() != first)
    }

    @Test("The golden fight reproduces its recorded fingerprint")
    func golden() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, choices: choices)
        #expect(try log.fingerprint() == Self.goldenFingerprint)
        #expect(log.rounds > 1, "the golden fight must run long enough to exercise the draw order")
    }

    @Test("The log round-trips through the API coding")
    func codable() throws {
        let choices = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, choices: choices)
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
