import Foundation
import Testing

@testable import IronroadCore

/// `fi-former-self`: the traveller of 90 days ago as somebody to fight.
@Suite("Former self")
struct FormerSelfTests {
    static func former(
        level: Int, weapon: ItemID? = "quarry_blade", armour: Int = 14, rules: CombatRules = .default
    ) -> FormerSelf {
        FormerSelf(
            character: CombatStatistics.project(levelsBySkill: FightStateTests.uniform(level), weapon: weapon, rules: rules),
            weapon: weapon, armourDefence: armour, totalLevel: level * Skill.allCases.count,
            totalLevelNow: (level + 1) * Skill.allCases.count
        )
    }

    static func input(
        now level: Int, weapon: ItemID? = nil, armour: Int = 0, then former: FormerSelf?, seed: UInt64 = 1,
        rules: CombatRules = .default
    ) -> FightInput {
        FightInput(
            character: CombatStatistics.project(levelsBySkill: FightStateTests.uniform(level), weapon: weapon, rules: rules),
            weapon: weapon, armourDefence: armour, prayersUnlocked: [], bag: [], speciesID: FormerSelf.speciesID,
            seed: seed, rulesVersion: rules.schemaVersion, formerSelf: former
        )
    }

    // MARK: When

    @Test("It stands exactly 90 days back, and there is none until what was worn then is known")
    func day() {
        let first = FormerSelf.gearKnownFrom.addingTimeInterval(90 * 86_400)
        #expect(FormerSelf.day(before: first) == FormerSelf.gearKnownFrom)
        #expect(FormerSelf.day(before: first.addingTimeInterval(-1)) == nil)
    }

    @Test("It waits on the last leg before a region's boss that ends at neither a den nor the boss")
    func leg() {
        #expect(Journey.Constants.default.formerSelfLeg(for: "lowlands") == 10)
        #expect(Journey.Constants.default.formerSelfLeg(for: "nowhere") == nil)
        let short = Journey.Constants(
            regionLegCounts: ["short": 4],
            regionNodeKinds: ["short": [0: .waypoint, 1: .merchant, 2: .den, 3: .boss]]
        )
        #expect(short.formerSelfLeg(for: "short") == 1)
        let bare = Journey.Constants(
            regionLegCounts: ["bare": 2], regionNodeKinds: ["bare": [0: .waypoint, 1: .boss]]
        )
        #expect(bare.formerSelfLeg(for: "bare") == nil, "nowhere to wait is no former self")
    }

    // MARK: Who

    @Test("It has the numbers, the armour and the two attacks of that day")
    func opponent() throws {
        let former = Self.former(level: 40)
        let species = former.species(rules: .default)
        let blade = try #require(ItemCatalog.item("quarry_blade"))
        #expect(species.hitPoints == former.character.hitPoints)
        #expect(species.accuracy == former.character.accuracy)
        #expect(species.defence == former.character.defence)
        #expect(species.armourDefence == 14)
        #expect(species.moves.map(\.name) == blade.moves.map(\.name))
        #expect(species.moves.compactMap(\.maxHit) == former.character.maxHitByAttack)
        #expect(species.isBoss)
        #expect(species.drops.entries.isEmpty && species.drops.coinsMaximum == 0, "the margin is the reward")
    }

    /// Stamina comes back three at a time at level 40, so its one-Stamina
    /// attack lands three times over in a blow and its two-Stamina attack once.
    @Test("A blow is what its Stamina returned in a turn, and the heavy one is told")
    func blows() throws {
        let former = Self.former(level: 40)
        let moves = try #require(ItemCatalog.item("quarry_blade")).moves
        try #require(former.character.staminaRegen == 3 && moves.map(\.staminaCost) == [1, 2])
        let species = former.species(rules: .default)
        #expect(species.moves.map(\.power) == [moves[0].power * 3, moves[1].power])
        #expect(species.heaviestMoveIndex == 0)
        #expect(species.moves.map { $0.tell != nil } == [true, false])
        #expect(species.pattern == .heaviestEvery(rounds: 3))
    }

    @Test("Bare hands then are bare hands now, under every version of the rules",
          arguments: [CombatRules.v2, .v3, .v4, .v5, .v6])
    func bareHands(rules: CombatRules) throws {
        let former = Self.former(level: 20, weapon: nil, armour: 0, rules: rules)
        #expect(former.species(rules: rules).moves.map(\.name) == ["Punch", "Kick"])
        var state = try FightState(input: Self.input(now: 40, then: former, rules: rules))
        try FightStateTests.attackUntilOver(&state)
        #expect(state.isOver)
    }

    @Test("No type is worth more or less against it")
    func neutral() {
        let species = Self.former(level: 40).species(rules: .default)
        for type in DamageType.allCases {
            #expect(TypeChart.effectiveness(
                of: type, weakness: species.weakness, resistances: Set(species.resistances)
            ) == .neutral)
        }
    }

    // MARK: The fight

    @Test("Its armour softens a hit and never makes one likelier to miss")
    func armour() throws {
        func firstBlow(armour: Int, seed: UInt64) throws -> Int {
            let former = Self.former(level: 40, armour: armour)
            var state = try FightState(input: Self.input(now: 40, then: former, seed: seed))
            for event in try state.apply(.play(.attack(0))) {
                if case .attacked(_, _, _, let damage, _, _) = event { return damage }
            }
            return 0
        }
        var landed = 0
        for seed in UInt64(1)...11 {
            let bare = try firstBlow(armour: 0, seed: seed)
            let armoured = try firstBlow(armour: 60, seed: seed)
            #expect((bare == 0) == (armoured == 0), "seed \(seed)")
            if bare > 0 {
                landed += 1
                #expect(armoured < bare, "seed \(seed)")
            }
        }
        #expect(landed > 0)
    }

    @Test("A player who has grown beats it, and a phone and the server agree on every blow")
    func outgrown() throws {
        var wins = 0
        for seed in UInt64(1)...11 {
            let input = Self.input(now: 43, weapon: "quarry_blade", armour: 14, then: Self.former(level: 40), seed: seed)
            var state = try FightState(input: input)
            try FightStateTests.attackUntilOver(&state)
            if case .won(let drops)? = state.outcome {
                wins += 1
                #expect(drops.isEmpty)
            }
            // The server replays from the input it stored, not from the history.
            let stored = try APIJSONCoding.decode(FightInput.self, from: try APIJSONCoding.encode(input))
            #expect(stored == input)
            let phone = try FightEngine.run(input: input, plays: state.plays).fingerprint()
            let server = try FightEngine.run(input: stored, plays: state.plays).fingerprint()
            #expect(phone == server)
        }
        #expect(wins >= 9, "\(wins) of 11")
    }

    @Test("Without its snapshot there is nobody to fight")
    func missing() {
        #expect(throws: FightError.unknownSpecies(FormerSelf.speciesID)) {
            try FightState(input: Self.input(now: 40, then: nil))
        }
        #expect(SpeciesRegistry.species(FormerSelf.speciesID) == nil)
    }

    // MARK: What it changes for every other fight

    @Test("Every other fight's input and creature are written exactly as before")
    func otherFightsUnchanged() throws {
        let input = String(decoding: try APIJSONCoding.encode(
            FightStateTests.input(level: 40, species: "anvil")), as: UTF8.self)
        #expect(!input.contains("formerSelf"))
        let anvil = try #require(SpeciesRegistry.species("anvil"))
        let written = try #require(
            try JSONSerialization.jsonObject(with: try APIJSONCoding.encode(anvil)) as? [String: Any])
        #expect(written["armourDefence"] == nil)
        let moves = try #require(written["moves"] as? [[String: Any]])
        #expect(moves.allSatisfy { $0["maxHit"] == nil })
    }

    @Test("It carries no date: a fight's inputs stay what levels and gear came to")
    func noDate() {
        for child in Mirror(reflecting: Self.former(level: 40)).children {
            #expect(!(child.value is Date), "\(child.label ?? "")")
        }
    }

    @Test("The bestiary keeps the margins apart from the creatures, and says nothing before the first")
    func bestiary() {
        #expect(Compendium.build(records: []).formerSelves == nil)
        let beaten = FormerSelfRecordPayload(totalLevel: 512, totalLevelNow: 553, beatenAt: Date(timeIntervalSince1970: 0))
        let book = Compendium.build(
            records: [SpeciesRecordCounts(speciesID: FormerSelf.speciesID, fought: 1, killed: 1, killedYou: 0, dropsSeen: [])],
            formerSelves: [beaten]
        )
        #expect(book.formerSelves == [beaten])
        #expect(book.records.count == SpeciesRegistry.all.count && book.encounteredCount == 0)
    }
}
