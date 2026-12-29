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
        prayers: [PrayerID] = [], rules: CombatRules = .default
    ) -> FightInput {
        FightInput(
            character: CombatStatistics.project(levelsBySkill: uniform(level), weapon: weapon, rules: rules),
            weapon: weapon, armourDefence: armourDefence, prayersUnlocked: prayers,
            bag: bag, speciesID: species, seed: seed, rulesVersion: rules.schemaVersion
        )
    }

    /// Attacks with one move while Stamina allows, ends the turn otherwise.
    static func attackUntilOver(_ state: inout FightState, move: Int = 0, limit: Int = 2_000) throws {
        var guardCount = 0
        while !state.isOver {
            if state.stamina >= state.attackMoves[move].staminaCost {
                try state.apply(.play(.attack(move)))
            } else {
                try state.apply(.endTurn)
            }
            guardCount += 1
            try #require(guardCount < limit, "the fight did not end")
        }
    }

    static func enemyAttacks(_ events: [FightEvent]) -> [(hit: Bool, damage: Int)] {
        events.compactMap { event in
            if case .attacked(actor: .enemy, _, hit: let hit, damage: let damage, _, _) = event {
                return (hit, damage)
            }
            return nil
        }
    }

    @Test("A fight opens on turn one, full in every bar, with the enemy's intent chosen")
    func opens() throws {
        let state = try FightState(input: Self.input(level: 30, species: "moor_bandit"))
        #expect(state.turn == 1)
        #expect(state.events.first == .turnStarted(turn: 1))
        #expect(!state.events.contains { if case .staminaRegained = $0 { true } else { false } })
        #expect(state.characterHitPoints == state.input.character.hitPoints)
        #expect(state.stamina == state.input.character.stamina)
        #expect(state.chi == state.input.character.chi)
        #expect(state.block == 0)
        #expect(state.enemyHitPoints == SpeciesRegistry.species("moor_bandit")!.hitPoints)
        #expect(state.intent.map { (0..<2).contains($0) } == true)
        #expect(state.hand.map(\.id) == [.attack(0), .attack(1), .block, .catchBreath])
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
            character: CombatStatistics.project(levelsBySkill: Self.uniform(1), weapon: nil),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: 99
        )
        #expect(throws: FightError.unsupportedRules(99)) { try FightState(input: foreign) }

        let noFigures = FightInput(
            character: CombatStatistics.project(levelsBySkill: Self.uniform(30), weapon: nil, rules: .v2),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [],
            speciesID: "moor_bandit", seed: 1, rulesVersion: CombatRules.v3.schemaVersion
        )
        #expect(throws: FightError.missingMaxHitByAttack) { try FightState(input: noFigures) }
    }

    static func character(punch: Int, kick: Int) -> CombatStatistics {
        let base = CombatStatistics.project(levelsBySkill: uniform(40), weapon: nil, rules: .v2)
        return CombatStatistics(
            maxHit: base.maxHit, accuracy: base.accuracy, defence: base.defence,
            hitPoints: base.hitPoints, stamina: base.stamina, staminaRegen: base.staminaRegen,
            escape: base.escape, prayer: base.prayer, chi: base.chi, maxHitByAttack: [punch, kick]
        )
    }

    @Test("Under v3 each attack reads its own figure: Punch's moves only Punch, draw for draw")
    func perAttackFigures() throws {
        func fight(punch: Int) throws -> [FightEvent] {
            let input = FightInput(
                character: Self.character(punch: punch, kick: 20), weapon: nil, armourDefence: 0,
                prayersUnlocked: [], bag: [], speciesID: "iron_golem", seed: 9,
                rulesVersion: CombatRules.v3.schemaVersion
            )
            var state = try FightState(input: input)
            for _ in 0..<6 {
                guard !state.isOver else { break }
                for card in [CardID.attack(0), .attack(1)] where !state.isOver {
                    if state.stamina >= state.hand.first(where: { $0.id == card })!.staminaCost {
                        try state.apply(.play(card))
                    }
                }
                if !state.isOver { try state.apply(.endTurn) }
            }
            return state.events
        }
        func attacks(_ events: [FightEvent], _ move: String) -> [(hit: Bool, damage: Int, critical: Bool)] {
            events.compactMap {
                guard case .attacked(.character, let name, let hit, let damage, let critical, _) = $0,
                      name == move else { return nil }
                return (hit, damage, critical)
            }
        }
        let weak = try fight(punch: 10)
        let strong = try fight(punch: 70)
        let weakPunches = attacks(weak, "Punch")
        let strongPunches = attacks(strong, "Punch")
        try #require(weakPunches.count == strongPunches.count && weakPunches.contains { $0.hit })
        for (a, b) in zip(weakPunches, strongPunches) {
            #expect(a.hit == b.hit && a.critical == b.critical)
            #expect(b.damage >= a.damage)
        }
        #expect(zip(weakPunches, strongPunches).contains { $0.damage < $1.damage })
        #expect(attacks(weak, "Kick").map(\.damage) == attacks(strong, "Kick").map(\.damage))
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

    @Test("A fight taken up again draws the same numbers from where it was, and nothing is drawn to lose it by leaving")
    func takenUpAgain() throws {
        let input = Self.input(level: 40, species: "moor_bandit", seed: 12)
        var whole = try FightState(input: input)
        try Self.attackUntilOver(&whole)
        for count in [0, 1, whole.plays.count / 2, whole.plays.count] {
            var state = try FightState(input: input, replaying: Array(whole.plays.prefix(count)))
            var left = state
            let before = left.events
            left.loseByLeaving()
            #expect(left.outcome == (count == whole.plays.count ? whole.outcome : .knockedOut))
            #expect(left.events == before + (state.isOver ? [] : [.ended(.knockedOut)]))
            for play in whole.plays.dropFirst(count) { try state.apply(play) }
            #expect(state == whole)
        }
    }

    @Test("A fight ends in a win or a knock-out and refuses further plays")
    func ends() throws {
        var state = try FightState(input: Self.input(level: 20, species: "moor_bandit", seed: 3))
        try Self.attackUntilOver(&state)
        switch state.outcome {
        case .won: #expect(state.events.last == .ended(state.outcome!))
        case .knockedOut: #expect(state.characterHitPoints == 0)
        default: Issue.record("unexpected outcome \(String(describing: state.outcome))")
        }
        #expect(throws: FightError.fightIsOver) { try state.apply(.endTurn) }
    }

    @Test("Cards cost Stamina, an unaffordable card is refused and not recorded, and regeneration refills at the turn's start")
    func stamina() throws {
        // The Anvil has 120 hit points, so one turn of punches cannot end the fight.
        var state = try FightState(input: Self.input(level: 30, species: "anvil", seed: 4))
        let rules = CombatRules.default
        let maximum = state.input.character.stamina
        var spent = 0
        while state.stamina >= rules.punchStaminaCost, !state.isOver {
            let before = state.stamina
            let events = try state.apply(.play(.attack(0)))
            spent += 1
            #expect(events.first == .played(card: .attack(0), staminaCost: rules.punchStaminaCost, stamina: before - rules.punchStaminaCost))
        }
        try #require(!state.isOver, "a level-30 character should not end an Anvil fight in one turn's punches")
        #expect(spent == maximum / rules.punchStaminaCost)
        #expect(throws: FightError.staminaUnaffordable(.attack(0))) { try state.apply(.play(.attack(0))) }
        #expect(state.plays.count == spent, "a refused play is not recorded")
        let events = try state.apply(.endTurn)
        #expect(events.first == .turnEnded(turn: 1))
        let regained = events.compactMap { event -> Int? in
            if case .staminaRegained(let amount, let stamina) = event {
                #expect(stamina <= maximum)
                return amount
            }
            return nil
        }
        if !state.isOver {
            #expect(regained == [min(state.staminaRegen, maximum)])
            #expect(state.turn == 2 && state.playsThisTurn == 0)
        }
    }

    @Test("Several plays a turn: the enemy swings once per End Turn, never per card")
    func onePlayerTurnOneEnemySwing() throws {
        var state = try FightState(input: Self.input(level: 40, species: "moor_bandit", seed: 9))
        var turnEvents: [FightEvent] = []
        while state.stamina >= state.attackMoves[0].staminaCost, !state.isOver {
            turnEvents += try state.apply(.play(.attack(0)))
        }
        #expect(Self.enemyAttacks(turnEvents).isEmpty, "the enemy acted before End Turn")
        if !state.isOver {
            let ending = try state.apply(.endTurn)
            #expect(Self.enemyAttacks(ending).count + ending.filter { $0 == .reeled }.count == 1)
        }
    }

    @Test("Block absorbs the enemy's next hit, can only be raised once a turn, and a full block can stagger")
    func block() throws {
        let state = try FightState(input: Self.input(level: 40, species: "moor_bandit"))
        let rules = CombatRules.default
        #expect(state.blockValue == FightHand.blockValue(defence: 40, armourDefence: 0, rules: rules))
        #expect(state.staggerChancePercent == min(rules.maximumStaggerChancePercent, 40 / 2))

        var staggered = false
        var seed: UInt64 = 1
        while !staggered && seed < 300 {
            var trial = try FightState(input: Self.input(level: 99, species: "moor_bandit", seed: seed))
            let raised = try trial.apply(.play(.block))
            #expect(raised.contains(.blockRaised(points: trial.blockValue)))
            #expect(throws: FightError.blockAlreadyRaised) { try trial.apply(.play(.block)) }
            let events = try trial.apply(.endTurn)
            for (index, event) in events.enumerated() {
                if case .attacked(actor: .enemy, _, hit: true, damage: let damage, _, _) = event {
                    let next = index + 1 < events.count ? events[index + 1] : nil
                    if case .blocked(let absorbed)? = next {
                        #expect(absorbed > 0 && absorbed <= trial.blockValue)
                        #expect(damage >= 0)
                    } else {
                        #expect(damage >= 1, "an unblocked hit dealt \(damage)")
                    }
                }
            }
            #expect(trial.block == 0, "Block is gone at the turn's end")
            if events.contains(.staggered) {
                staggered = true
                #expect(trial.enemyStaggered && trial.intent == nil && trial.pendingTell == nil)
                let reeling = try trial.apply(.endTurn)
                #expect(reeling.contains(.reeled))
                #expect(Self.enemyAttacks(reeling).isEmpty)
                #expect(!trial.enemyStaggered)
            }
            seed += 1
        }
        #expect(staggered, "a level-99 character never full-blocked and staggered in 300 seeds")
    }

    @Test("Kick can stagger, and the staggered enemy loses the move it was winding up")
    func kick() throws {
        var staggered = false
        var seed: UInt64 = 1
        while !staggered && seed < 300 {
            var trial = try FightState(input: Self.input(level: 99, species: "iron_golem", seed: seed))
            let events = try trial.apply(.play(.attack(1)))
            if events.contains(.staggered) {
                staggered = true
                #expect(trial.enemyStaggered)
                let ending = try trial.apply(.endTurn)
                #expect(ending.contains(.reeled))
                #expect(Self.enemyAttacks(ending).isEmpty)
                if !trial.isOver {
                    #expect(trial.intent != nil, "the turn after the lost move is chosen normally")
                }
            }
            seed += 1
        }
        #expect(staggered, "Kick never staggered in 300 seeds")
    }

    @Test("Catch Breath must be the first play of a turn, restores Stamina and ends the turn")
    func catchBreath() throws {
        // Against the Anvil so that spending every punch cannot end the fight.
        var state = try FightState(input: Self.input(level: 30, species: "anvil", seed: 4))
        let rules = CombatRules.default
        try state.apply(.play(.attack(0)))
        #expect(throws: FightError.catchBreathNotFirst) { try state.apply(.play(.catchBreath)) }
        try state.apply(.endTurn)
        try #require(!state.isOver)
        // Spend down so there is room to restore.
        while state.stamina >= rules.punchStaminaCost, !state.isOver {
            try state.apply(.play(.attack(0)))
        }
        try state.apply(.endTurn)
        try #require(!state.isOver)
        let before = state.stamina
        let events = try state.apply(.play(.catchBreath))
        #expect(events.contains { if case .caughtBreath = $0 { true } else { false } })
        #expect(events.contains { if case .turnEnded = $0 { true } else { false } }, "Catch Breath ends the turn")
        let restored = events.compactMap { event -> Int? in
            if case .caughtBreath(let restored, _) = event { return restored }
            return nil
        }
        #expect(restored == [min(rules.catchBreathRestore, state.input.character.stamina - before)])
        // In every log, a Catch Breath is both the first and the last play of its turn.
        var playsInTurn = 0
        for play in state.plays {
            switch play {
            case .play(.catchBreath):
                #expect(playsInTurn == 0)
                playsInTurn = 0
            case .endTurn, .run:
                playsInTurn = 0
            case .play:
                playsInTurn += 1
            case .pray:
                break
            }
        }
    }

    @Test("Food heals up to the maximum, costs Stamina, and the card goes when the stack does")
    func eat() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, bag: [ItemStack(itemID: "stew", quantity: 1)]
        ))
        let rules = CombatRules.default
        while state.characterHitPoints == state.input.character.hitPoints, !state.isOver {
            try state.apply(.endTurn)
        }
        try #require(!state.isOver)
        #expect(state.hand.contains { $0.id == .eat("stew") })
        let events = try state.apply(.play(.eat("stew")))
        #expect(events.first == .played(card: .eat("stew"), staminaCost: rules.consumableStaminaCost,
                                        stamina: state.stamina))
        guard case .ate(item: "stew", healed: let healed)? = events.dropFirst().first else {
            Issue.record("expected an ate event"); return
        }
        #expect(healed > 0 && healed <= 30)
        #expect(state.bag.isEmpty)
        #expect(!state.hand.contains { $0.id == .eat("stew") })
        #expect(throws: FightError.cardNotInHand(.eat("stew"))) { try state.apply(.play(.eat("stew"))) }
        #expect(throws: FightError.cardNotInHand(.eat("pie"))) { try state.apply(.play(.eat("pie"))) }
    }

    @Test("A potion buffs for the rules' duration and then expires")
    func drink() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4,
            bag: [ItemStack(itemID: "strength_draught", quantity: 1)]
        ))
        let turns = CombatRules.default.buffDurationTurns
        let events = try state.apply(.play(.drink("strength_draught")))
        #expect(events.contains(.drank(item: "strength_draught", effect: .strength, percent: 20, turns: turns)))
        #expect(state.activeBuffPercent(.strength) == 20)
        #expect(state.bag.isEmpty)
        var expiredAfterTurns: Int?
        for ended in 1...turns where !state.isOver {
            if try state.apply(.endTurn).contains(.buffExpired(effect: .strength)) {
                expiredAfterTurns = ended
                break
            }
        }
        #expect(expiredAfterTurns == turns)
        #expect(state.activeBuffPercent(.strength) == 0)
    }

    @Test("Under v5 a lit prayer drains Chi at every End Turn, cannot light beyond the pool, and every prayer goes out when Chi runs dry")
    func prayers() throws {
        var state = try FightState(input: Self.input(
            level: 30, species: "moor_bandit", seed: 4, prayers: ["ward", "strength"], rules: .v5
        ))
        let ward = PrayerRegistry.prayer("ward", rules: .v5)!
        let pool = state.chi
        #expect(throws: FightError.prayerLocked("eagle_eye")) { try state.apply(.pray("eagle_eye", lit: true)) }
        #expect(throws: FightError.prayerNotLit("ward")) { try state.apply(.pray("ward", lit: false)) }
        #expect(state.canLight("ward"))
        #expect(try state.apply(.pray("ward", lit: true)) == [.prayerLit("ward")])
        #expect(throws: FightError.prayerAlreadyLit("ward")) { try state.apply(.pray("ward", lit: true)) }
        #expect(state.activeBuffPercent(.defence) == 30)
        #expect(state.chi == pool, "lighting is free; the drain comes at End Turn")
        let ending = try state.apply(.endTurn)
        #expect(ending.contains(.chiDrained(amount: ward.drain, chi: pool - ward.drain)))
        #expect(state.chi == pool - ward.drain)
        #expect(try state.apply(.pray("ward", lit: false)) == [.prayerSnuffed("ward")])
        #expect(state.activeBuffPercent(.defence) == 0)
        #expect(try state.apply(.endTurn).contains { if case .chiDrained = $0 { true } else { false } } == false)

        // Light both and end turns until the pool cannot cover the drain.
        try state.apply(.pray("ward", lit: true))
        try state.apply(.pray("strength", lit: true))
        var faded = false
        var previous = state.chi
        while !faded && !state.isOver {
            let events = try state.apply(.endTurn)
            #expect(state.chi <= previous, "Chi never rises during a fight")
            previous = state.chi
            if events.contains(.prayersFaded) {
                faded = true
                #expect(state.chi == 0 && state.litPrayers.isEmpty)
                #expect(!state.canLight("ward"))
                #expect(throws: FightError.chiUnaffordable("ward")) { try state.apply(.pray("ward", lit: true)) }
            }
        }
        #expect(faded || state.isOver)
    }

    @Test("Under v5 Steady raises the Stamina regeneration while lit")
    func steady() throws {
        var state = try FightState(input: Self.input(
            level: 60, species: "moor_bandit", seed: 4, prayers: ["steady"], rules: .v5
        ))
        let base = state.staminaRegen
        try state.apply(.pray("steady", lit: true))
        #expect(state.staminaRegen == base + 2)
        try state.apply(.pray("steady", lit: false))
        #expect(state.staminaRegen == base)
    }

    @Test("Under v5 Redemption, lit, heals once when hit points fall below the threshold and spends the pool")
    func redemption() throws {
        var state = try FightState(input: Self.input(
            level: 1, species: "anvil", seed: 11, prayers: ["redemption"], rules: .v5
        ))
        try state.apply(.pray("redemption", lit: true))
        var healed: [Int] = []
        while !state.isOver && healed.isEmpty {
            for event in try state.apply(.endTurn) {
                if case .redeemed(let amount) = event { healed.append(amount) }
            }
        }
        let rules = CombatRules.v5
        let maximum = state.input.character.hitPoints
        #expect(healed.count == 1, "redeemed \(healed)")
        #expect((healed.first ?? 0) > 0)
        #expect((healed.first ?? 0) <= maximum * rules.redemptionHealPercent / 100)
        #expect(state.chi == 0 && state.litPrayers.isEmpty)
        while !state.isOver {
            let events = try state.apply(.endTurn)
            #expect(!events.contains { if case .redeemed = $0 { true } else { false } })
        }
        #expect(state.outcome == .knockedOut)
    }

    @Test("Run is locked below the threshold, rolls above it, and a failed Run ends the turn")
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
                #expect(events.contains { if case .turnEnded = $0 { true } else { false } })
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

    @Test("A cycling species alternates its moves, so its tell lands on even turns")
    func cyclePattern() throws {
        var state = try FightState(input: Self.input(level: 60, species: "bog_zombie", seed: 11))
        func tellTurns(_ events: [FightEvent]) -> [Int] {
            var current = 0
            var turns: [Int] = []
            for event in events {
                if case .turnStarted(let turn) = event { current = turn }
                if case .tell = event { turns.append(current) }
            }
            return turns
        }
        #expect(tellTurns(state.events).isEmpty)   // turn 1 is the first move, which has no tell
        try state.apply(.endTurn)
        #expect(tellTurns(state.events) == [2])
    }

    @Test("A boss winds up on every third turn and the tell precedes the heavy move")
    func heaviestEvery() throws {
        var state = try FightState(input: Self.input(level: 60, species: "anvil", seed: 2))
        // End turns without attacking or blocking, so nothing staggers the Anvil
        // and swallows the very Hammerfall this test is counting.
        while state.turn < 7 && !state.isOver {
            try state.apply(.endTurn)
        }
        var current = 0
        var tellTurns: [Int] = []
        var heavyTurns: [Int] = []
        for event in state.events {
            switch event {
            case .turnStarted(let turn): current = turn
            case .tell: tellTurns.append(current)
            case .attacked(actor: .enemy, move: "Hammerfall", _, _, _, _): heavyTurns.append(current)
            default: break
            }
        }
        #expect(tellTurns.filter { $0 <= 6 } == [3, 6])
        #expect(heavyTurns.filter { $0 <= 6 } == [3, 6])
    }

    @Test("The move a species schedules as its heaviest is the one Species.heaviestMoveIndex names")
    func heaviestMoveIsShared() throws {
        for species in SpeciesRegistry.all {
            guard case .heaviestEvery(let rounds) = species.pattern else { continue }
            var state = try FightState(input: Self.input(level: 60, species: species.id, seed: 3))
            while state.turn < rounds * 3 && !state.isOver {
                if state.turn % rounds == 0 {
                    #expect(state.intent == species.heaviestMoveIndex, "\(species.id.rawValue) turn \(state.turn)")
                }
                try state.apply(.endTurn)
            }
        }
    }

    @Test("Strength, accuracy and defence buffs move the resolved numbers")
    func buffsChangeOutcomes() throws {
        func fight(seed: UInt64, first: FightPlay) throws -> FightState {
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
            if !state.isOver { try state.apply(.play(.attack(0))) }
            if !state.isOver { try state.apply(.endTurn) }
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
            Self.enemyAttacks(state.events).first { $0.hit }?.damage
        }
        var strengthStrictly = 0
        var accuracyStrictly = 0
        var defenceStrictly = 0
        for seed in UInt64(1)...60 {
            // Eating bread at full hit points is the control: same cost, no draw.
            let control = try fight(seed: seed, first: .play(.eat("bread")))
            let strength = try fight(seed: seed, first: .play(.drink("strength_draught")))
            let accuracy = try fight(seed: seed, first: .play(.drink("hawkeye_tonic")))
            let defence = try fight(seed: seed, first: .play(.drink("stoneskin_draught")))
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
