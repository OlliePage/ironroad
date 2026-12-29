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

    @Test("It waits on the last leg before a region's boss that ends at neither a den nor the boss, and once owed on the next")
    func leg() {
        let road = Journey.Constants.default
        #expect(road.formerSelfLeg(for: "lowlands") == 10)
        #expect(road.formerSelfLeg(for: "lowlands", after: 9) == 10)
        #expect(road.formerSelfLeg(for: "lowlands", after: 10) == nil)
        #expect(road.formerSelfLeg(for: "lowlands", isOwed: true) == 1)
        #expect(road.formerSelfLeg(for: "lowlands", after: 7, isOwed: true) == 9, "8 is the road to a den")
        #expect(road.formerSelfLeg(for: "lowlands", after: 10, isOwed: true) == nil, "11 is the road to the boss")
        #expect(road.formerSelfLeg(for: "nowhere") == nil)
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

    @Test("It has the numbers, the armour and the best attack of that day")
    func opponent() throws {
        let former = Self.former(level: 40)
        let species = former.species(rules: .default)
        let blade = try #require(ItemCatalog.item("quarry_blade"))
        #expect(species.hitPoints == former.character.hitPoints)
        #expect(species.accuracy == former.character.accuracy)
        #expect(species.defence == former.character.defence)
        #expect(species.armourDefence == 14)
        #expect(species.moves.map(\.name) == [blade.moves[0].name, blade.moves[0].name])
        let figure = try #require(former.character.maxHitByAttack?.first)
        #expect(species.moves.map(\.maxHit) == [figure, figure])
        #expect(species.isBoss)
        #expect(species.drops.entries.isEmpty && species.drops.coinsMaximum == 0, "the margin is the reward")
    }

    /// At level 40 there are nine Stamina to open with, and three come back
    /// each turn. A slash takes one.
    @Test("It opens with all its Stamina at once, told, and strikes with what comes back from then on")
    func blows() throws {
        let former = Self.former(level: 40)
        let slash = try #require(ItemCatalog.item("quarry_blade")).moves[0]
        try #require(former.character.stamina == 9 && former.character.staminaRegen == 3 && slash.staminaCost == 1)
        let species = former.species(rules: .default)
        #expect(species.moves.map(\.power) == [slash.power * 9, slash.power * 3])
        #expect(species.moves.map { $0.tell != nil } == [true, false])

        var state = try FightState(input: Self.input(now: 99, then: former))
        var intents: [Int?] = []
        while state.turn < 6 {
            intents.append(state.intent)
            try state.apply(.endTurn)
        }
        #expect(intents == [0, 1, 1, 1, 1])
    }

    @Test("Bare hands then are bare hands now, under every version of the rules",
          arguments: [CombatRules.v2, .v3, .v4, .v5, .v6])
    func bareHands(rules: CombatRules) throws {
        let former = Self.former(level: 20, weapon: nil, armour: 0, rules: rules)
        #expect(former.species(rules: rules).moves.map(\.name) == ["Punch", "Punch"])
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

    /// Every skill at `level`, with `change` levels shared out among them one
    /// at a time.
    private static func levels(_ level: Int, changedBy change: Int) -> [Skill: Int] {
        var levels = FightStateTests.uniform(level)
        for index in 0..<abs(change) {
            levels[Skill.allCases[index % Skill.allCases.count], default: level] += change.signum()
        }
        return levels
    }

    /// Out of a hundred fights in the same weapon and armour, all Stamina spent
    /// every turn on both sides.
    private static func wins(changedBy change: Int) throws -> Int {
        let character = CombatStatistics.project(
            levelsBySkill: levels(40, changedBy: change), weapon: "quarry_blade", rules: .default)
        let opponent = Self.former(level: 40)
        var wins = 0
        for seed in UInt64(1)...100 {
            var state = try FightState(input: FightInput(
                character: character, weapon: "quarry_blade", armourDefence: 14, prayersUnlocked: [], bag: [],
                speciesID: FormerSelf.speciesID, seed: seed, rulesVersion: CombatRules.default.schemaVersion,
                formerSelf: opponent
            ))
            try FightStateTests.attackUntilOver(&state)
            if case .won? = state.outcome { wins += 1 }
        }
        return wins
    }

    @Test("A player 41 total levels down loses to it most times, one 41 up beats it most times, and an equal is an even fight")
    func fullStrength() throws {
        let down = try Self.wins(changedBy: -41)
        let level = try Self.wins(changedBy: 0)
        let up = try Self.wins(changedBy: 41)
        #expect(down < 50, "\(down) of 100")
        #expect((30...70).contains(level), "\(level) of 100")
        #expect(up > 50, "\(up) of 100")
        #expect(down < level && level < up, "\(down), \(level), \(up)")
    }

    @Test("A phone and the server agree on every blow, and a win drops nothing")
    func replays() throws {
        for seed in UInt64(1)...11 {
            let input = Self.input(now: 43, weapon: "quarry_blade", armour: 14, then: Self.former(level: 40), seed: seed)
            var state = try FightState(input: input)
            try FightStateTests.attackUntilOver(&state)
            if case .won(let drops)? = state.outcome { #expect(drops.isEmpty) }
            // The server replays from the input it stored, not from the history.
            let stored = try APIJSONCoding.decode(FightInput.self, from: try APIJSONCoding.encode(input))
            #expect(stored == input)
            let phone = try FightEngine.run(input: input, plays: state.plays).fingerprint()
            let server = try FightEngine.run(input: stored, plays: state.plays).fingerprint()
            #expect(phone == server)
        }
    }

    @Test("Without its snapshot there is nobody to fight")
    func missing() {
        #expect(throws: FightError.unknownSpecies(FormerSelf.speciesID)) {
            try FightState(input: Self.input(now: 40, then: nil))
        }
        #expect(SpeciesRegistry.species(FormerSelf.speciesID) == nil)
    }

    // MARK: What it is drawn from

    @Test("It keeps the body and the kit of that day, both ends write them alike, and the fight reads neither")
    func looks() throws {
        let plain = Self.former(level: 40)
        #expect(plain.body == nil && plain.kit == nil)
        var levels = FightStateTests.uniform(30)
        levels[.chest] = 80
        let former = FormerSelf(
            character: plain.character, weapon: plain.weapon, armourDefence: plain.armourDefence,
            totalLevel: plain.totalLevel, totalLevelNow: plain.totalLevelNow,
            armour: ["legs": "leather_leggings", "body": "chain_hauberk", "feet": "wayfarer_boots", "head": "chain_coif"],
            levels: Dictionary(uniqueKeysWithValues: levels.map { ($0.key.rawValue, $0.value) })
        )
        #expect(former.body == AvatarChannels(levels: levels))
        #expect(former.kit == ["chain_hauberk", "wayfarer_boots", "chain_coif", "leather_leggings", "quarry_blade"])
        #expect(former.species(rules: .default) == plain.species(rules: .default))

        let input = Self.input(now: 43, then: former), written = try APIJSONCoding.encode(input)
        let stored = try APIJSONCoding.decode(FightInput.self, from: written)
        #expect(stored == input)
        #expect(try APIJSONCoding.encode(stored) == written)
        var state = try FightState(input: input)
        try FightStateTests.attackUntilOver(&state)
        let phone = try FightEngine.run(input: input, plays: state.plays).fingerprint()
        #expect(try FightEngine.run(input: stored, plays: state.plays).fingerprint() == phone)
    }

    @Test("One from before that was kept is still read, and says it has no looks")
    func withoutLooks() throws {
        let plain = Self.former(level: 40)
        let written = try APIJSONCoding.encode(plain)
        let keys = try #require(try JSONSerialization.jsonObject(with: written) as? [String: Any]).keys
        #expect(!keys.contains("armour") && !keys.contains("levels"))
        #expect(try APIJSONCoding.decode(FormerSelf.self, from: written) == plain)
    }

    // MARK: What it changes for every other fight

    @Test("The further apart the two stood, the bigger the winner's party, whichever of them it was")
    func joy() {
        func joy(_ then: Int, _ now: Int) -> Double {
            FormerSelf(character: CombatStatistics.project(levelsBySkill: [:], weapon: nil), weapon: nil, armourDefence: 0,
                       totalLevel: then, totalLevelNow: now).joy
        }
        #expect(joy(512, 512) == 0.25)
        #expect(abs(joy(530, 512) - 0.55) < 1e-9 && joy(530, 512) == joy(512, 530))
        #expect(joy(557, 512) == 1 && joy(900, 512) == 1)
    }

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

    @Test("The bestiary keeps them apart from the creatures, and says nothing before the first")
    func bestiary() {
        #expect(Compendium.build(records: []).formerSelves == nil)
        let lost = FormerSelfRecordPayload(
            ending: .lost, totalLevel: 553, totalLevelNow: 512, date: Date(timeIntervalSince1970: 0))
        let book = Compendium.build(
            records: [SpeciesRecordCounts(speciesID: FormerSelf.speciesID, fought: 1, killed: 0, killedYou: 1, dropsSeen: [])],
            formerSelves: [lost]
        )
        #expect(book.formerSelves == [lost])
        #expect(book.records.count == SpeciesRegistry.all.count && book.encounteredCount == 0)
    }
}
