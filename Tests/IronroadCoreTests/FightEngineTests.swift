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
    /// End Turns, which is what pins the draw order.
    static let goldenInput = FightInput(
        character: CombatStatistics.project(levelsBySkill: uniform(30)),
        weapon: nil, armourDefence: 21, prayersUnlocked: ["ward"],
        bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "anvil",
        seed: 42, rulesVersion: CombatRules.default.schemaVersion
    )

    /// Recorded from the first passing run and re-recorded only by a
    /// deliberate rules or content change that says so in its commit
    /// message. Moved on 2026-09-04 by the hand, the turn and v2's events.
    /// Moved again on 2026-09-24: Coins are retired, so `DropRoll` no
    /// longer emits the coins stack this golden fight's win drops used to
    /// include (see `DropRollTests`) — the fingerprint hashes the whole
    /// log, drops included, so removing an item from the output is exactly
    /// the kind of "deliberate content change" this comment asks for.
    static let goldenFingerprint = "556bab1f8c4dc292"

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
            rulesVersion: CombatRules.default.schemaVersion
        )
        let otherPlays = try Self.attackOnly(otherInput)
        #expect(try FightEngine.run(input: otherInput, plays: otherPlays).fingerprint() != first)
    }

    @Test("The golden fight reproduces its recorded fingerprint")
    func golden() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        #expect(try log.fingerprint() == Self.goldenFingerprint)
        #expect(log.outcome == .won(drops: [ItemStack(itemID: "stew", quantity: 3)]))
        #expect(log.turns > 1, "the golden fight must run long enough to exercise the draw order")
        #expect(plays.contains(.endTurn), "the golden fight must span more than one turn's Stamina")
    }

    @Test("The log round-trips through the API coding")
    func codable() throws {
        let plays = try Self.attackOnly(Self.goldenInput)
        let log = try FightEngine.run(input: Self.goldenInput, plays: plays)
        let data = try APIJSONCoding.encode(log)
        let decoded = try APIJSONCoding.decode(FightLog.self, from: data)
        #expect(decoded == log)
    }

    @Test("Coins are retired: a drop table's coin range is never in the output")
    func dropRoll() {
        let table = DropTable(coinsMinimum: 3, coinsMaximum: 5, entries: [
            DropEntry(itemID: "bread", minimum: 2, maximum: 2, perMille: 1_000),
            DropEntry(itemID: "pie", perMille: 0)
        ])
        for seed in 1...50 {
            var stream = SeededStream(seed: UInt64(seed), name: "drops")
            let drops = DropRoll.roll(table: table, stream: &stream)
            #expect(drops == [ItemStack(itemID: "bread", quantity: 2)])
        }
    }

    /// A species that still names a coin range (every one of them does —
    /// nothing in `SpeciesRegistry` was edited to remove the numbers, only
    /// `DropRoll` stopped emitting them) must keep drawing for it, or every
    /// entry after it would reroll onto different stream positions than
    /// before Coins retired — silently changing every species' non-coin
    /// drop odds and breaking replay for any fight left open across the
    /// deploy. `SeededStream.==` proves the position, not just the output.
    @Test("A discarded coin roll still advances the stream, so later drops never reroll")
    func dropRollDiscardsCoinsButKeepsStreamPosition() {
        let table = DropTable(coinsMinimum: 3, coinsMaximum: 5, entries: [
            DropEntry(itemID: "bread", minimum: 2, maximum: 2, perMille: 1_000),
            DropEntry(itemID: "pie", perMille: 0)
        ])
        for seed in 1...50 {
            var stream = SeededStream(seed: UInt64(seed), name: "drops")
            _ = DropRoll.roll(table: table, stream: &stream)

            var reference = SeededStream(seed: UInt64(seed), name: "drops")
            _ = reference.draw(table.coinsMinimum, table.coinsMaximum)
            _ = reference.passes(perMille: 1_000)
            _ = reference.draw(2, 2)
            _ = reference.passes(perMille: 0)
            #expect(stream == reference)
        }
    }

    @Test("A table with no coin range never draws for one, so its entries start one draw earlier")
    func dropRollSkipsTheDrawWhenThereIsNoCoinRange() {
        let table = DropTable(coinsMinimum: 0, coinsMaximum: 0, entries: [
            DropEntry(itemID: "bread", minimum: 2, maximum: 2, perMille: 1_000)
        ])
        var stream = SeededStream(seed: 7, name: "drops")
        _ = DropRoll.roll(table: table, stream: &stream)

        var reference = SeededStream(seed: 7, name: "drops")
        _ = reference.passes(perMille: 1_000)
        _ = reference.draw(2, 2)
        #expect(stream == reference)
    }
}
