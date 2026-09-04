import Testing

@testable import IronroadCore

@Suite("Fight state")
struct FightStateTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func input(
        level: Int, weapon: ItemID? = nil, armourDefence: Int = 0,
        species: SpeciesID, seed: UInt64 = 1, bag: [ItemStack] = [],
        prayers: [PrayerID] = []
    ) -> FightInput {
        FightInput(
            character: CombatStatistics.project(levelsBySkill: uniform(level)),
            weapon: weapon, armourDefence: armourDefence, prayersUnlocked: prayers,
            bag: bag, speciesID: species, seed: seed, rulesVersion: CombatRules.default.schemaVersion
        )
    }

    static func attackUntilOver(_ state: inout FightState, limit: Int = 500) throws {
        var guardCount = 0
        while !state.isOver {
            try state.apply(.attack(move: 0))
            guardCount += 1
            try #require(guardCount < limit, "the fight did not end")
        }
    }

    @Test("A fight opens on round one with the enemy's intent chosen")
    func opens() throws {
        let state = try FightState(input: Self.input(level: 30, species: "moor_bandit"))
        #expect(state.round == 1)
        #expect(state.events.first == .roundStarted(round: 1))
        #expect(state.characterHitPoints == state.input.character.hitPoints)
        #expect(state.enemyHitPoints == SpeciesRegistry.species("moor_bandit")!.hitPoints)
        #expect((0..<2).contains(state.intent))
        #expect(!state.isOver)
    }

    @Test("Unknown species, unknown weapons and foreign rules are refused")
    func refusals() {
        #expect(throws: FightError.unknownSpecies("nobody")) {
            try FightState(input: Self.input(level: 1, species: "nobody"))
        }
        #expect(throws: FightError.unknownWeapon("bread")) {
            try FightState(input: Self.input(level: 1, weapon: "bread", species: "moor_bandit"))
        }
        let foreign = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1)),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: 99
        )
        #expect(throws: FightError.unsupportedRules(99)) { try FightState(input: foreign) }
    }

    @Test("Same input, same events")
    func deterministic() throws {
        var a = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 77))
        var b = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 77))
        try Self.attackUntilOver(&a)
        try Self.attackUntilOver(&b)
        #expect(a.events == b.events)
        #expect(a.outcome == b.outcome)
    }

    @Test("A fight ends in a win or a knock-out and refuses further choices")
    func ends() throws {
        var state = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 3))
        try Self.attackUntilOver(&state)
        let ended = state.events.last
        switch state.outcome {
        case .won: #expect(ended == .ended(state.outcome!))
        case .knockedOut: #expect(state.characterHitPoints == 0)
        default: Issue.record("unexpected outcome \(String(describing: state.outcome))")
        }
        #expect(throws: FightError.fightIsOver) { try state.apply(.attack(move: 0)) }
    }

    @Test("An out-of-range move is refused and not recorded")
    func invalidMove() throws {
        var state = try FightState(input: Self.input(level: 20, species: "moor_bandit"))
        #expect(throws: FightError.invalidMove(2)) { try state.apply(.attack(move: 2)) }
        #expect(state.choices.isEmpty)
        #expect(state.round == 1)
    }

    @Test("A maxed character beats a bandit and a level-one character loses to the Reeve")
    func extremes() throws {
        var strong = try FightState(input: Self.input(level: 99, species: "moor_bandit", seed: 5))
        try Self.attackUntilOver(&strong)
        if case .won = strong.outcome {} else { Issue.record("expected a win") }

        var weak = try FightState(input: Self.input(level: 1, species: "reeve", seed: 5))
        try Self.attackUntilOver(&weak)
        #expect(weak.outcome == .knockedOut)
    }

    @Test("A cycling species alternates its moves, so its tell lands on even rounds")
    func cyclePattern() throws {
        var state = try FightState(input: Self.input(level: 60, species: "bog_zombie", seed: 11))
        var tellRounds: [Int] = []
        var current = 0
        for event in state.events {
            if case .roundStarted(let round) = event { current = round }
            if case .tell = event { tellRounds.append(current) }
        }
        #expect(tellRounds.isEmpty)   // round 1 is the first move, which has no tell
        try state.apply(.parry)
        for event in state.events {
            if case .roundStarted(let round) = event { current = round }
            if case .tell = event, current == 2 { tellRounds.append(2) }
        }
        #expect(tellRounds == [2])
    }

    @Test("A boss winds up on every third round and the tell precedes the heavy move")
    func heaviestEvery() throws {
        var state = try FightState(input: Self.input(level: 60, species: "anvil", seed: 2))
        var tellRounds: [Int] = []
        var heavyRounds: [Int] = []
        // Attack rather than parry: a block would stagger the Anvil and
        // swallow the very Hammerfall this test is counting.
        while state.round < 7 && !state.isOver {
            try state.apply(.attack(move: 0))
        }
        var current = 0
        for event in state.events {
            switch event {
            case .roundStarted(let round): current = round
            case .tell: tellRounds.append(current)
            case .attacked(actor: .enemy, move: "Hammerfall", _, _, _, _): heavyRounds.append(current)
            default: break
            }
        }
        #expect(tellRounds.filter { $0 <= 6 } == [3, 6])
        #expect(heavyRounds.filter { $0 <= 6 } == [3, 6])
    }

    @Test("Parry reduces the enemy's next hit and can block and stagger")
    func parry() throws {
        let state = try FightState(input: Self.input(level: 40, species: "moor_bandit"))
        let rules = CombatRules.default
        #expect(state.parryReductionPercent == min(rules.maximumParryReductionPercent,
            rules.parryReductionBasePercent + 40 / 2))
        #expect(state.blockChancePercent == min(rules.maximumBlockChancePercent, 40 / 2))

        var blocked = false
        var seed: UInt64 = 1
        while !blocked && seed < 200 {
            var trial = try FightState(input: Self.input(level: 99, species: "moor_bandit", seed: seed))
            let events = try trial.apply(.parry)
            #expect(events.first == .parried(reductionPercent: trial.parryReductionPercent))
            for (index, event) in events.enumerated() {
                if case .attacked(actor: .enemy, _, hit: true, damage: let damage, _, _) = event {
                    let blockedNext = index + 1 < events.count && events[index + 1] == .blocked
                    #expect(blockedNext || damage >= 1, "an unblocked parried hit dealt \(damage)")
                }
            }
            if events.contains(.blocked) {
                blocked = true
                let afterBlock = try trial.apply(.parry)
                #expect(afterBlock.contains(.staggered))
                #expect(!afterBlock.contains { if case .attacked(actor: .enemy, _, _, _, _, _) = $0 { true } else { false } })
            }
            seed += 1
        }
        #expect(blocked, "a level-99 character never blocked in 200 seeds")
    }
}
