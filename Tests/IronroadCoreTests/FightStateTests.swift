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

    @Test("Food heals up to the maximum and is consumed")
    func eat() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, bag: [ItemStack(itemID: "stew", quantity: 2)]
        ))
        while state.characterHitPoints == state.input.character.hitPoints {
            try state.apply(.parry)
        }
        let events = try state.apply(.eat("stew"))
        guard case .ate(item: "stew", healed: let healed)? = events.first else {
            Issue.record("expected an ate event"); return
        }
        #expect(healed > 0 && healed <= 30)
        #expect(state.bag == [ItemStack(itemID: "stew", quantity: 1)])
        #expect(throws: FightError.itemNotInBag("pie")) { try state.apply(.eat("pie")) }
        #expect(throws: FightError.itemNotEdible("strength_draught")) {
            var other = try FightState(input: Self.input(
                level: 30, species: "moor_bandit", bag: [ItemStack(itemID: "strength_draught", quantity: 1)]
            ))
            try other.apply(.eat("strength_draught"))
        }
    }

    @Test("A potion buffs for the rules' duration and then expires")
    func drink() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4,
            bag: [ItemStack(itemID: "strength_draught", quantity: 1)]
        ))
        let events = try state.apply(.drink("strength_draught"))
        #expect(events.first == .drank(item: "strength_draught", effect: .strength, percent: 20,
                                        rounds: CombatRules.default.buffDurationRounds))
        #expect(state.activeBuffPercent(.strength) == 20)
        #expect(state.bag.isEmpty)
        // The potion is live for the drinking round's enemy turn and the next
        // buffDurationRounds - 1 rounds, so it expires at the end of that many parries.
        var expiredAfterParries: Int?
        for parry in 1...CombatRules.default.buffDurationRounds where !state.isOver {
            let roundEvents = try state.apply(.parry)
            if roundEvents.contains(.buffExpired(effect: .strength)) {
                expiredAfterParries = parry
                break
            }
        }
        #expect(expiredAfterParries == CombatRules.default.buffDurationRounds - 1)
        #expect(state.activeBuffPercent(.strength) == 0)
    }

    @Test("Prayers need the unlock and the pool, and Protect Item lasts the fight")
    func pray() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, prayers: ["protect_item", "ward"]
        ))
        let pool = state.prayerPool
        #expect(throws: FightError.prayerLocked("strength")) { try state.apply(.pray("strength")) }
        let events = try state.apply(.pray("protect_item"))
        #expect(events.first == .prayed(prayer: "protect_item", cost: 5))
        #expect(state.prayerPool == pool - 5)
        #expect(state.protectItemActive)
        while state.prayerPool >= 6 && !state.isOver {
            try state.apply(.pray("ward"))
        }
        if !state.isOver {
            #expect(throws: FightError.prayerUnaffordable("ward")) { try state.apply(.pray("ward")) }
        }
    }

    @Test("Run is locked below the threshold, rolls above it, and never gains ground")
    func run() throws {
        var locked = try FightState(input: Self.input(level: 1, species: "anvil"))
        #expect(locked.runLocked)
        #expect(throws: FightError.runLocked) { try locked.apply(.run) }

        var fled = false
        var seed: UInt64 = 1
        while !fled && seed < 100 {
            var state = try FightState(input: Self.input(level: 60, species: "moor_bandit", seed: seed))
            #expect(!state.runLocked)
            let events = try state.apply(.run)
            if state.outcome == .fled {
                fled = true
                #expect(events.contains(.ranAway(success: true, chancePercent: state.escapeChancePercent)))
                #expect(events.last == .ended(.fled))
            } else {
                #expect(events.first == .ranAway(success: false, chancePercent: state.escapeChancePercent))
            }
            seed += 1
        }
        #expect(fled)
    }

    @Test("Escape chance rises with the escape statistic")
    func escapeMonotone() throws {
        var previous = 0
        for level in 1...99 {
            let state = try FightState(input: Self.input(level: level, species: "moor_bandit"))
            #expect(state.escapeChancePercent >= previous)
            previous = state.escapeChancePercent
        }
    }

    @Test("Redemption heals once when hit points fall below the threshold, never twice")
    func redemption() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 6, prayers: ["redemption"]
        ))
        try state.apply(.pray("redemption"))
        var healed: [Int] = []
        while !state.isOver && healed.isEmpty {
            for event in try state.apply(.parry) {
                if case .redeemed(let amount) = event { healed.append(amount) }
            }
        }
        let rules = CombatRules.default
        let maximum = state.input.character.hitPoints
        #expect(healed.count == 1, "redeemed \(healed)")
        #expect((healed.first ?? 0) > 0)
        #expect((healed.first ?? 0) <= maximum * rules.redemptionHealPercent / 100)
        #expect(state.characterHitPoints > 0)
        while !state.isOver {
            let events = try state.apply(.parry)
            #expect(!events.contains { if case .redeemed = $0 { true } else { false } })
        }
        #expect(state.outcome == .knockedOut)
    }

    @Test("Strength, accuracy and defence buffs move the resolved numbers")
    func buffsChangeOutcomes() throws {
        func fight(seed: UInt64, first: FightChoice) throws -> FightState {
            var state = try FightState(input: Self.input(
                level: 30, weapon: "iron_maul", species: "iron_golem", seed: seed,
                bag: [
                    ItemStack(itemID: "bread", quantity: 1),
                    ItemStack(itemID: "strength_draught", quantity: 1),
                    ItemStack(itemID: "hawkeye_tonic", quantity: 1),
                    ItemStack(itemID: "stoneskin_draught", quantity: 1)
                ]
            ))
            try state.apply(first)
            if !state.isOver { try state.apply(.attack(move: 0)) }
            return state
        }
        func characterAttack(_ state: FightState) -> (hit: Bool, damage: Int)? {
            for event in state.events {
                if case .attacked(actor: .character, _, hit: let hit, damage: let damage, _, _) = event {
                    return (hit, damage)
                }
            }
            return nil
        }
        func enemyHit(_ state: FightState) -> Int? {
            for event in state.events {
                if case .attacked(actor: .enemy, _, hit: true, damage: let damage, _, _) = event {
                    return damage
                }
            }
            return nil
        }
        var strengthStrictly = 0
        var accuracyStrictly = 0
        var defenceStrictly = 0
        for seed in UInt64(1)...60 {
            // Eating bread at full hit points is the control: it costs the turn and draws nothing.
            let control = try fight(seed: seed, first: .eat("bread"))
            let strength = try fight(seed: seed, first: .drink("strength_draught"))
            let accuracy = try fight(seed: seed, first: .drink("hawkeye_tonic"))
            let defence = try fight(seed: seed, first: .drink("stoneskin_draught"))
            if let c = characterAttack(control), let s = characterAttack(strength), c.hit, s.hit {
                #expect(s.damage >= c.damage, "seed \(seed): strength lowered damage")
                if s.damage > c.damage { strengthStrictly += 1 }
            }
            if let c = characterAttack(control), let a = characterAttack(accuracy) {
                #expect(!(c.hit && !a.hit), "seed \(seed): the buffed attack missed where the control hit")
                if a.hit && !c.hit { accuracyStrictly += 1 }
            }
            if let c = enemyHit(control), let d = enemyHit(defence) {
                #expect(d <= c, "seed \(seed): the ward raised incoming damage")
                if d < c { defenceStrictly += 1 }
            }
        }
        #expect(strengthStrictly > 0, "strength never moved damage in 60 seeds")
        #expect(accuracyStrictly > 0, "accuracy never turned a miss into a hit in 60 seeds")
        #expect(defenceStrictly > 0, "defence never lowered a hit in 60 seeds")
    }
}
