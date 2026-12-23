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

    /// Rules v5, whose five prayers are switches. No pin above lights one, and
    /// installed phones play v5. A weak body with Prayer 99 against the Anvil,
    /// so the fight outlasts the pool.
    static func goldenInputV5(seed: UInt64) -> FightInput {
        var levels = uniform(5)
        levels[.endurance] = 50
        levels[.conditioning] = 50
        levels[.flexibility] = 1
        levels[.prayer] = 99
        return FightInput(
            character: CombatStatistics.project(levelsBySkill: levels, weapon: nil, bodyMassKilograms: 90, rules: .v5),
            weapon: nil, armourDefence: 0, prayersUnlocked: ["ward", "strength", "eagle_eye", "steady", "redemption"],
            bag: [ItemStack(itemID: "stew", quantity: 2), ItemStack(itemID: "strength_draught", quantity: 1)],
            speciesID: "anvil", seed: seed, rulesVersion: CombatRules.v5.schemaVersion
        )
    }

    /// Lights every switch, puts Ward out and lights it again, tries to Flee,
    /// then fights on with the whole hand.
    static func everySwitch(_ input: FightInput) throws -> [FightPlay] {
        var state = try FightState(input: input)
        for prayer in input.prayersUnlocked { try state.apply(.pray(prayer, lit: true)) }
        try state.apply(.play(.drink("strength_draught")))
        try state.apply(.endTurn)
        try state.apply(.pray("ward", lit: false))
        try state.apply(.pray("ward", lit: true))
        try state.apply(.run)
        while !state.isOver {
            if state.playsThisTurn == 0, state.stamina < 6 {
                try state.apply(.play(.catchBreath))
            } else if state.pendingTell != nil, state.block == 0, state.stamina >= 2 {
                try state.apply(.play(.block))
            } else if state.litPrayers.isEmpty, state.characterHitPoints < input.character.hitPoints,
                      !state.bag.isEmpty, state.stamina >= 1 {
                try state.apply(.play(.eat("stew")))
            } else if state.stamina >= 2 {
                try state.apply(.play(.attack(1)))
            } else if state.stamina == 1 {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 500)
        }
        return state.plays
    }

    /// Rules v6, whose five prayers are cards. One lift far above the rest, so
    /// that Iron Grip has something to read, and a heavy move every second turn.
    static func goldenInputV6(seed: UInt64) -> FightInput {
        var levels = uniform(30)
        levels[.back] = 80
        levels[.endurance] = 50
        levels[.conditioning] = 60
        levels[.prayer] = 99
        return FightInput(
            character: CombatStatistics.project(levelsBySkill: levels, weapon: nil, bodyMassKilograms: 90, rules: .v6),
            weapon: nil, armourDefence: 0, prayersUnlocked: PrayerRegistry.all(rules: .v6).map(\.id),
            bag: [ItemStack(itemID: "stew", quantity: 2)], speciesID: "drowned_knight",
            seed: seed, rulesVersion: CombatRules.v6.schemaVersion
        )
    }

    /// Plays every prayer that would do something, first to last one turn and
    /// last to first the next so that Temper goes both ways, tries once to
    /// Flee with a Quickening held, and fights on with the whole hand.
    static func everyPrayer(_ input: FightInput) throws -> [FightPlay] {
        var state = try FightState(input: input)
        var fled = false
        while !state.isOver {
            let prayers = state.hand.filter { $0.kind == .chi && state.prayerRefusal($0.id) == nil }
            if !fled, state.litPrayers.contains(PrayerRegistry.quickening), state.stamina >= state.rules.fleeStaminaCost {
                try state.apply(.run)
                fled = true
            } else if let prayer = state.turn % 2 == 0 ? prayers.last : prayers.first {
                try state.apply(.play(prayer.id))
            } else if state.block == 0, state.pendingTell != nil, state.stamina >= 2 {
                try state.apply(.play(.block))
            } else if state.stamina >= 2 {
                try state.apply(.play(.attack(1)))
            } else if state.stamina == 1 {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 500)
        }
        return state.plays
    }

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

    /// Recorded on 22 December 2026 from the engine as it stood before rules
    /// v6: Redemption empties the pool in the first fight, the drain in the
    /// second. Installed phones open v5 fights, so neither may ever move.
    @Test("Two v5 golden fights light all five switches and reproduce their recorded fingerprints",
          arguments: [(seed: UInt64(506), redeemed: true, fingerprint: "320d2b4fbfa69a3e"),
                      (seed: 104, redeemed: false, fingerprint: "627e62d815e2251f")])
    func goldenV5(seed: UInt64, redeemed: Bool, fingerprint: String) throws {
        let input = Self.goldenInputV5(seed: seed)
        let log = try FightEngine.run(input: input, plays: try Self.everySwitch(input))
        let computed = try log.fingerprint()
        #expect(computed == fingerprint, "recorded \(computed)")

        for prayer in input.prayersUnlocked { #expect(log.events.contains(.prayerLit(prayer))) }
        #expect(log.events.contains(.prayerSnuffed("ward")))
        #expect(log.events.contains(.chiDrained(amount: 13, chi: input.character.chi - 13)), "all five drain together")
        #expect(log.events.contains(.prayersFaded))
        #expect(log.events.contains { if case .redeemed = $0 { true } else { false } } == redeemed)
        #expect(log.events.contains { if case .ranAway(false, _) = $0 { true } else { false } })
        #expect(log.events.contains(.reeled))
    }

    /// Recorded on 22 December 2026 with rules v6 themselves; v6 is frozen, so
    /// this never moves again.
    @Test("The v6 golden fight plays all five prayers and reproduces its recorded fingerprint")
    func goldenV6() throws {
        let input = Self.goldenInputV6(seed: 122)
        let log = try FightEngine.run(input: input, plays: try Self.everyPrayer(input))
        let fingerprint = try log.fingerprint()
        #expect(fingerprint == "54781b18ebf539fa", "recorded \(fingerprint)")

        #expect(input.character.highestLifting == 80)
        for prayer in ["stone_skin", "iron_grip", "quickening"] as [PrayerID] {
            #expect(log.events.contains(.prayerLit(prayer)), "\(prayer.rawValue)")
        }
        #expect(log.events.contains { if case .negated = $0 { true } else { false } })
        #expect(log.events.contains { if case .secondWind = $0 { true } else { false } })
        #expect(log.events.contains(.quickened))
        #expect(log.events.contains(.prayerSnuffed(PrayerRegistry.quickening)), "lost to the failed Flee")
        for trade in TemperTrade.allCases {
            #expect(log.events.contains { if case .tempered(trade, _, _, _) = $0 { true } else { false } }, "\(trade)")
        }
        #expect(try APIJSONCoding.decode(FightLog.self, from: APIJSONCoding.encode(log)) == log)
    }

    /// The bytes an installed phone and the server hold for one short v5 fight,
    /// recorded with the golden fights above. A key added below v6 would turn
    /// up here, and in every stored row.
    static let wireV5 = (
        input: #"""
        {"armourDefence":0,"bag":[],"character":{"accuracy":10,"chi":39,"defence":10,"escape":10,"hitPoints":60,"maxHit":10,"maxHitByAttack":[10,10],"prayer":70,"stamina":6,"staminaRegen":2},"prayersUnlocked":["ward","strength","eagle_eye","steady","redemption"],"rulesVersion":5,"seed":1,"speciesID":"moor_bandit"}
        """#,
        submission: #"""
        {"fingerprint":"bc52dff77f674d88","plays":[{"pray":{"_0":"ward","lit":true}},{"pray":{"_0":"strength","lit":true}},{"pray":{"_0":"eagle_eye","lit":true}},{"pray":{"_0":"steady","lit":true}},{"pray":{"_0":"redemption","lit":true}},{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":0}}}},{"endTurn":{}},{"play":{"_0":{"attack":{"_0":0}}}},{"play":{"_0":{"attack":{"_0":0}}}}]}
        """#
    )

    @Test("A recorded v5 fight decodes, replays and encodes to the same bytes")
    func wireV5Unchanged() throws {
        let input = try APIJSONCoding.decode(FightInput.self, from: Data(Self.wireV5.input.utf8))
        let submission = try APIJSONCoding.decode(FightSubmitRequest.self, from: Data(Self.wireV5.submission.utf8))
        let log = try FightEngine.run(input: input, plays: submission.plays)
        #expect(try log.fingerprint() == submission.fingerprint)
        guard case .won = log.outcome else { Issue.record("the recorded fight was won"); return }
        #expect(String(decoding: try APIJSONCoding.encode(input), as: UTF8.self) == Self.wireV5.input)
        #expect(String(decoding: try APIJSONCoding.encode(submission), as: UTF8.self) == Self.wireV5.submission)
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
