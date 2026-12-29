import Foundation
import Testing

@testable import IronroadCore

/// Decision 31, `docs/product/2026-09-06-grill-session-decisions.md`: five
/// prayers played as cards that change kind and timing, never magnitude. They
/// land in rules v6; the switches they replace stay in v2 to v5 and are
/// covered by `FightStateTests` and the v5 fights `FightEngineTests` records.
@Suite("Prayers played as cards (decision 31)")
struct PrayerEffectTests {

    static let five = PrayerRegistry.all(rules: .v6).map(\.id)
    static let stoneSkin = CardID.prayer(PrayerRegistry.stoneSkin)
    static let ironGrip = CardID.prayer(PrayerRegistry.ironGrip)
    static let secondWind = CardID.prayer(PrayerRegistry.secondWind)
    static let quickening = CardID.prayer(PrayerRegistry.quickening)

    /// A body built by hand, so each test names only the figures it is about.
    /// Punch reads 20, Kick 30 and the highest lifting level is 80.
    static func body(
        defence: Int = 20, hitPoints: Int = 400, stamina: Int = 12, escape: Int = 60, chi: Int = 60,
        figures: [Int] = [20, 30], highest: Int? = 80
    ) -> CombatStatistics {
        CombatStatistics(
            maxHit: 25, accuracy: 20, defence: defence, hitPoints: hitPoints,
            stamina: stamina, staminaRegen: 3, escape: escape, prayer: 99, chi: chi,
            maxHitByAttack: figures, highestLifting: highest
        )
    }

    static func fight(
        _ species: SpeciesID, _ character: CombatStatistics = body(), prayers: [PrayerID] = five,
        bag: [ItemStack] = [], seed: UInt64 = 1, rules: CombatRules = .v6
    ) throws -> FightState {
        try FightState(input: FightInput(
            character: character, weapon: nil, armourDefence: 0, prayersUnlocked: prayers,
            bag: bag, speciesID: species, seed: seed, rulesVersion: rules.schemaVersion
        ))
    }

    /// The fight's private random stream: the same before and after means that
    /// nothing was drawn.
    static func stream(_ state: FightState) throws -> SeededStream {
        try #require(Mirror(reflecting: state).children.first { $0.label == "stream" }?.value as? SeededStream)
    }

    static func windUpHeavy(_ state: inout FightState) throws {
        while state.intent != state.species.heaviestMoveIndex {
            try state.apply(.endTurn)
            try #require(!state.isOver && state.turn < 60)
        }
    }

    /// A refused card throws, says so beforehand, and leaves the fight exactly
    /// as it was: nothing spent, drawn or written down.
    static func expectRefused(
        _ card: CardID, _ error: FightError, in state: FightState, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        var trial = state
        #expect(throws: error, sourceLocation: sourceLocation) { try trial.apply(.play(card)) }
        #expect(trial == state, "a refused play changed the fight", sourceLocation: sourceLocation)
        #expect(state.prayerRefusal(card) == error, sourceLocation: sourceLocation)
    }

    static func enemyMoves(_ events: [FightEvent]) -> [FightEvent] {
        events.filter { if case .attacked(actor: .enemy, _, _, _, _, _) = $0 { true } else { false } }
    }

    static func characterHits(_ events: [FightEvent]) -> [FightEvent] {
        events.filter { if case .attacked(actor: .character, _, _, _, _, _) = $0 { true } else { false } }
    }

    // MARK: Stone Skin

    @Test("Stone Skin: the heavy move now wound up does nothing, draws nothing and staggers nobody; no other move will take it",
          arguments: SpeciesRegistry.all)
    func stoneSkinNegatesTheTelegraphedMove(species: Species) throws {
        // Defence 99 and Block up: without Stone Skin this body can stagger.
        var state = try Self.fight(species.id, Self.body(defence: 99, hitPoints: 2_000), seed: 3)
        while state.intent != species.heaviestMoveIndex {
            if !state.enemyStaggered {
                Self.expectRefused(Self.stoneSkin, .prayerUseless(PrayerRegistry.stoneSkin), in: state)
            }
            try state.apply(.endTurn)
            try #require(state.turn < 60)
        }

        let (stamina, chi) = (state.stamina, state.chi)
        var expected = try Self.stream(state)
        #expect(try state.apply(.play(Self.stoneSkin)) == [
            .played(card: Self.stoneSkin, staminaCost: 0, stamina: stamina),
            .chiSpent(amount: 6, chi: chi - 6),
            .prayerLit(PrayerRegistry.stoneSkin)
        ])
        #expect(state.litPrayers == [PrayerRegistry.stoneSkin])
        Self.expectRefused(Self.stoneSkin, .prayerUseless(PrayerRegistry.stoneSkin), in: state)
        try state.apply(.play(.block))

        let hitPoints = state.characterHitPoints
        let ending = try state.apply(.endTurn)
        #expect(ending.contains(.negated(move: species.moves[species.heaviestMoveIndex].name)))
        #expect(Self.enemyMoves(ending).isEmpty)
        #expect(!ending.contains(.staggered) && !ending.contains(.reeled))
        #expect(state.characterHitPoints == hitPoints)
        #expect(state.litPrayers.isEmpty, "it is spent on the move it was held against")
        // Only the next move was chosen, and a cycle draws nothing to do it.
        if species.pattern != .cycle { _ = expected.next() }
        #expect(try Self.stream(state) == expected)
        #expect(!state.isOver && state.intent != nil)
    }

    @Test("Stone Skin is held through a Quickening, and still meets the heavy move")
    func stoneSkinHeldThroughAQuickening() throws {
        var state = try Self.fight("anvil")
        try Self.windUpHeavy(&state)
        try state.apply(.play(Self.stoneSkin))
        try state.apply(.play(Self.quickening))
        let extra = try state.apply(.endTurn)
        #expect(extra.contains(.quickened) && !extra.contains(.negated(move: "Hammerfall")))
        #expect(state.litPrayers == [PrayerRegistry.stoneSkin])
        #expect(state.intent == state.species.heaviestMoveIndex)
        Self.expectRefused(Self.stoneSkin, .prayerUseless(PrayerRegistry.stoneSkin), in: state)
        let ending = try state.apply(.endTurn)
        #expect(ending.contains(.negated(move: "Hammerfall")) && Self.enemyMoves(ending).isEmpty)
        #expect(state.litPrayers.isEmpty)
    }

    @Test("A Kick that staggers the enemy takes the heavy move away, and the Stone Skin held against it goes too")
    func stoneSkinLostToAStagger() throws {
        for seed in UInt64(1)...300 {
            var state = try Self.fight("anvil", seed: seed)
            try Self.windUpHeavy(&state)
            try state.apply(.play(Self.stoneSkin))
            guard try state.apply(.play(.attack(1))).contains(.staggered) else { continue }
            let chi = state.chi
            let ending = try state.apply(.endTurn)
            let snuffed = try #require(ending.firstIndex(of: .prayerSnuffed(PrayerRegistry.stoneSkin)))
            #expect(ending[snuffed + 1] == .reeled)
            #expect(!ending.contains(.negated(move: "Hammerfall")) && Self.enemyMoves(ending).isEmpty)
            #expect(state.litPrayers.isEmpty)
            #expect(state.chi == chi, "the Chi is not given back")
            return
        }
        Issue.record("Kick never staggered in 300 seeds")
    }

    @Test("Against a reeling enemy Stone Skin and Quickening are refused: there is no move to meet or to get in front of")
    func staggeredEnemy() throws {
        for seed in UInt64(1)...300 {
            var state = try Self.fight("anvil", seed: seed)
            try Self.windUpHeavy(&state)
            guard try state.apply(.play(.attack(1))).contains(.staggered) else { continue }
            #expect(state.intent == state.species.heaviestMoveIndex, "the move shown is the one it is about to lose")
            Self.expectRefused(Self.stoneSkin, .prayerUseless(PrayerRegistry.stoneSkin), in: state)
            Self.expectRefused(Self.quickening, .prayerUseless(PrayerRegistry.quickening), in: state)
            try state.apply(.play(Self.ironGrip))
            #expect(try state.apply(.endTurn).contains(.reeled))
            #expect(state.litPrayers == [PrayerRegistry.ironGrip], "the others are untouched by the stagger")
            return
        }
        Issue.record("Kick never staggered in 300 seeds")
    }

    // MARK: Iron Grip

    /// The same rolls against two bodies: this one with Iron Grip on, and one
    /// whose every attack already reads that highest level.
    @Test("Iron Grip: the next attack lands exactly as if it read the highest lifting level, and the one after reads its own",
          arguments: [0, 1])
    func ironGripReadsHighestLifting(attack: Int) throws {
        var hits = 0, misses = 0
        for seed in UInt64(1)...60 {
            var gripped = try Self.fight("reeve", seed: seed)
            let (stamina, chi) = (gripped.stamina, gripped.chi)
            #expect(try gripped.apply(.play(Self.ironGrip)) == [
                .played(card: Self.ironGrip, staminaCost: 0, stamina: stamina),
                .chiSpent(amount: 2, chi: chi - 2),
                .prayerLit(PrayerRegistry.ironGrip)
            ])
            Self.expectRefused(Self.ironGrip, .prayerUseless(PrayerRegistry.ironGrip), in: gripped)
            var strongest = try Self.fight("reeve", Self.body(figures: [80, 80]), seed: seed)
            var plain = try Self.fight("reeve", seed: seed)

            let first = try gripped.apply(.play(.attack(attack)))
            #expect(Self.characterHits(first) == Self.characterHits(try strongest.apply(.play(.attack(attack)))))
            #expect(gripped.litPrayers.isEmpty, "hit or miss, it is spent")
            if case .attacked(_, _, true, _, _, _)? = Self.characterHits(first).first { hits += 1 } else { misses += 1 }

            try plain.apply(.play(.attack(attack)))
            let second = try gripped.apply(.play(.attack(attack)))
            #expect(Self.characterHits(second) == Self.characterHits(try plain.apply(.play(.attack(attack)))))
        }
        #expect(hits > 0 && misses > 0, "\(hits) hits, \(misses) misses")
    }

    @Test("Iron Grip is refused by a level body, whose attacks already read its best, and taken by a lopsided one")
    func ironGripOnALevelBody() throws {
        var levels = FightStateTests.uniform(40)
        levels[.prayer] = 99
        // Neither of these is a lifting level, however high.
        levels[.endurance] = 90
        levels[.conditioning] = 90
        func state() throws -> FightState {
            try Self.fight("anvil", CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v6))
        }
        Self.expectRefused(Self.ironGrip, .prayerUseless(PrayerRegistry.ironGrip), in: try state())
        levels[.back] = 41
        #expect(try state().prayerRefusal(Self.ironGrip) == nil)
        // Punch alone at the best level still leaves Kick something to gain.
        var kickLags = try Self.fight("anvil", Self.body(figures: [80, 30]))
        try kickLags.apply(.play(Self.ironGrip))
        Self.expectRefused(Self.ironGrip, .prayerUseless(PrayerRegistry.ironGrip), in: kickLags)
    }

    @Test("Iron Grip waits for an attack through the end of a turn, and can be played again once it is spent")
    func ironGripWaits() throws {
        var state = try Self.fight("anvil")
        try state.apply(.play(Self.ironGrip))
        try state.apply(.endTurn)
        #expect(state.litPrayers == [PrayerRegistry.ironGrip])
        try state.apply(.play(.attack(0)))
        #expect(state.litPrayers.isEmpty)
        try state.apply(.play(Self.ironGrip))
        #expect(state.litPrayers == [PrayerRegistry.ironGrip])
        #expect(state.chi == 56)
    }

    // MARK: Second Wind

    @Test("Second Wind: Chi into hit points one for one, up to ten, down to the last point of Chi")
    func secondWindConvertsChiToHitPoints() throws {
        var state = try Self.fight("reeve", Self.body(hitPoints: 2_000, chi: 23))
        Self.expectRefused(Self.secondWind, .prayerUseless(PrayerRegistry.secondWind), in: state)
        while state.characterHitPoints > 2_000 - 23 { try state.apply(.endTurn) }
        for (amount, chi) in [(10, 13), (10, 3), (3, 0)] {
            let hitPoints = state.characterHitPoints
            #expect(try state.apply(.play(Self.secondWind)) == [
                .played(card: Self.secondWind, staminaCost: 0, stamina: state.stamina),
                .chiSpent(amount: amount, chi: chi),
                .secondWind(healed: amount)
            ])
            #expect(state.characterHitPoints == hitPoints + amount)
            #expect(state.chi == chi)
        }
        Self.expectRefused(Self.secondWind, .chiUnaffordable(PrayerRegistry.secondWind), in: state)
    }

    @Test("Second Wind takes only the Chi the wound needs")
    func secondWindStopsAtFull() throws {
        for seed in UInt64(1)...50 {
            var state = try Self.fight("grove_sprite", seed: seed)
            try state.apply(.endTurn)
            let missing = 400 - state.characterHitPoints
            guard (1..<10).contains(missing) else { continue }
            #expect(try state.apply(.play(Self.secondWind)).contains(.secondWind(healed: missing)))
            #expect(state.characterHitPoints == 400 && state.chi == 60 - missing)
            Self.expectRefused(Self.secondWind, .prayerUseless(PrayerRegistry.secondWind), in: state)
            return
        }
        Issue.record("no small wound in 50 seeds")
    }

    // MARK: Quickening

    @Test("Quickening: another turn before each move, and the same moves and rolls as without it, under every pattern",
          arguments: SpeciesRegistry.all)
    func quickeningTakesTheTurn(species: Species) throws {
        let character = Self.body(hitPoints: 100_000, chi: 1_000)
        var plain = try Self.fight(species.id, character, seed: 5)
        var quick = plain
        for round in 1...12 {
            let (intent, tell, chi) = (quick.intent, quick.pendingTell, quick.chi)
            let drawn = try Self.stream(quick)
            #expect(try quick.apply(.play(Self.quickening)) == [
                .played(card: Self.quickening, staminaCost: 0, stamina: quick.stamina),
                .chiSpent(amount: 8, chi: chi - 8),
                .prayerLit(PrayerRegistry.quickening)
            ])
            Self.expectRefused(Self.quickening, .prayerUseless(PrayerRegistry.quickening), in: quick)

            let extra = try quick.apply(.endTurn)
            #expect(extra.contains(.quickened) && Self.enemyMoves(extra).isEmpty)
            #expect(extra.contains(.turnStarted(turn: 2 * round)))
            #expect(quick.intent == intent, "the move stays as shown")
            #expect(extra.last == tell.map { .tell(text: $0) } ?? .staminaRegained(amount: 0, stamina: 12))
            #expect(try Self.stream(quick) == drawn, "and is not drawn again")
            #expect(quick.litPrayers.isEmpty)
            Self.expectRefused(Self.quickening, .prayerUseless(PrayerRegistry.quickening), in: quick)

            #expect(Self.enemyMoves(try quick.apply(.endTurn)) == Self.enemyMoves(try plain.apply(.endTurn)))
            #expect(quick.intent == plain.intent, "round \(round)")
            #expect(quick.turn == 2 * plain.turn - 1)
            #expect(quick.characterHitPoints == plain.characterHitPoints)
        }
        #expect(try Self.stream(quick) == Self.stream(plain))
    }

    @Test("A Kick that staggers after a Quickening: the extra turn still comes, then the enemy reels, and no later move is lost",
          arguments: ["anvil", "pale_hart", "bog_zombie", "hart_stalker"] as [SpeciesID])
    func quickeningThenStagger(species: SpeciesID) throws {
        for seed in UInt64(1)...300 {
            let character = Self.body(hitPoints: 100_000, chi: 1_000, figures: [1, 1])
            var quick = try Self.fight(species, character, seed: seed)
            var plain = quick
            try quick.apply(.play(Self.quickening))
            guard try quick.apply(.play(.attack(1))).contains(.staggered) else { continue }
            try plain.apply(.play(.attack(1)))

            let extra = try quick.apply(.endTurn)
            #expect(extra.contains(.quickened) && !extra.contains(.reeled) && Self.enemyMoves(extra).isEmpty)
            #expect(quick.enemyStaggered && quick.intent == nil && quick.pendingTell == nil)
            #expect(try quick.apply(.endTurn).contains(.reeled))
            #expect(try plain.apply(.endTurn).contains(.reeled))
            for _ in 1...8 {
                #expect(quick.intent == plain.intent)
                #expect(Self.enemyMoves(try quick.apply(.endTurn)) == Self.enemyMoves(try plain.apply(.endTurn)))
            }
            return
        }
        Issue.record("Kick never staggered in 300 seeds")
    }

    @Test("A failed Flee gives the enemy its move at once, so a Quickening is lost; a held Stone Skin still meets it")
    func failedFleeLosesTheQuickening() throws {
        for seed in UInt64(1)...100 {
            var state = try Self.fight("anvil", seed: seed)
            try Self.windUpHeavy(&state)
            try state.apply(.play(Self.quickening))
            try state.apply(.play(Self.stoneSkin))
            let turn = state.turn
            let events = try state.apply(.run)
            guard !state.isOver else { continue }
            #expect(events.prefix(4) == [
                .ranAway(success: false, chancePercent: state.escapeChancePercent),
                .prayerSnuffed(PrayerRegistry.quickening),
                .turnEnded(turn: turn),
                .negated(move: "Hammerfall")
            ])
            #expect(!events.contains(.quickened))
            #expect(state.litPrayers.isEmpty)
            #expect(state.prayerRefusal(Self.quickening) == nil, "the next move is a new one")
            return
        }
        Issue.record("no failed Flee in 100 seeds")
    }

    @Test("Catch Breath ends a turn like any other: quickened when a Quickening is held, and the enemy acts after the extra one")
    func catchBreathEndsAQuickenedTurn() throws {
        var state = try Self.fight("anvil")
        try state.apply(.play(Self.quickening))
        let first = try state.apply(.play(.catchBreath))
        #expect(first.contains(.quickened) && Self.enemyMoves(first).isEmpty)
        #expect(state.turn == 2)
        let second = try state.apply(.play(.catchBreath))
        #expect(!second.contains(.quickened) && Self.enemyMoves(second).count == 1)
        #expect(state.turn == 3)
    }

    @Test("Block and potions run down over the extra turn as at any turn's end")
    func blockAndPotionsRunDown() throws {
        var state = try Self.fight("anvil", bag: [ItemStack(itemID: "strength_draught", quantity: 1)])
        try state.apply(.play(.drink("strength_draught")))
        try state.apply(.play(.block))
        try state.apply(.play(Self.quickening))
        try state.apply(.endTurn)
        #expect(state.block == 0, "raised last turn, gone before the move lands")
        #expect(state.activeBuffPercent(.strength) == 20)
        try state.apply(.endTurn)
        #expect(try state.apply(.endTurn).contains(.buffExpired(effect: .strength)), "three turns, one of them the extra")
    }

    // MARK: Temper

    @Test("Temper: Stamina into Chi and Chi into Stamina, one for one, two at most, once a turn between the two cards")
    func temperConvertsBothWays() throws {
        let toChi = CardID.temper(.staminaToChi), toStamina = CardID.temper(.chiToStamina)
        var state = try Self.fight("anvil")
        Self.expectRefused(toChi, .prayerUseless(PrayerRegistry.temper), in: state)
        Self.expectRefused(toStamina, .prayerUseless(PrayerRegistry.temper), in: state)

        try state.apply(.play(Self.ironGrip))
        #expect(try state.apply(.play(toChi)) == [
            .played(card: toChi, staminaCost: 2, stamina: 10),
            .tempered(.staminaToChi, amount: 2, stamina: 10, chi: 60)
        ])
        #expect(state.stamina == 10 && state.chi == 60)
        Self.expectRefused(toStamina, .prayerUseless(PrayerRegistry.temper), in: state)

        try state.apply(.play(.attack(1)))
        try state.apply(.play(.attack(1)))
        try state.apply(.play(.attack(1)))
        try state.apply(.endTurn)
        #expect(state.stamina == 7)
        #expect(try state.apply(.play(toStamina)) == [
            .played(card: toStamina, staminaCost: 0, stamina: 7),
            .tempered(.chiToStamina, amount: 2, stamina: 9, chi: 58)
        ])
        #expect(state.stamina == 9 && state.chi == 58)
        Self.expectRefused(toChi, .prayerUseless(PrayerRegistry.temper), in: state)
        Self.expectRefused(toStamina, .prayerUseless(PrayerRegistry.temper), in: state)
    }

    @Test("A quickened turn is a turn: Temper works again in it")
    func temperInAQuickenedTurn() throws {
        var state = try Self.fight("anvil")
        try state.apply(.play(Self.quickening))
        try state.apply(.play(.temper(.staminaToChi)))
        try state.apply(.endTurn)
        try state.apply(.play(.temper(.staminaToChi)))
        #expect(state.chi == 60 - 8 + 2 + 2)
    }

    @Test("Temper moves what there is and what there is room for, down to one point")
    func temperPartTrades() throws {
        let toChi = CardID.temper(.staminaToChi), toStamina = CardID.temper(.chiToStamina)
        // Room for one Stamina.
        var room = try Self.fight("anvil")
        try room.apply(.play(.attack(0)))
        #expect(try room.apply(.play(toStamina)).contains(.tempered(.chiToStamina, amount: 1, stamina: 12, chi: 59)))
        // One Chi left.
        var lastChi = try Self.fight("anvil", Self.body(chi: 3))
        try lastChi.apply(.play(Self.ironGrip))
        try lastChi.apply(.play(.attack(1)))
        #expect(try lastChi.apply(.play(toStamina)).contains(.tempered(.chiToStamina, amount: 1, stamina: 11, chi: 0)))
        // One Stamina left.
        var lastStamina = try Self.fight("anvil", Self.body(stamina: 3))
        try lastStamina.apply(.play(Self.ironGrip))
        try lastStamina.apply(.play(.attack(1)))
        #expect(try lastStamina.apply(.play(toChi)) == [
            .played(card: toChi, staminaCost: 1, stamina: 0),
            .tempered(.staminaToChi, amount: 1, stamina: 0, chi: 59)
        ])
        // None of either.
        var spent = try Self.fight("anvil", Self.body(stamina: 2, chi: 2))
        try spent.apply(.play(Self.ironGrip))
        try spent.apply(.play(.attack(1)))
        Self.expectRefused(toChi, .staminaUnaffordable(toChi), in: spent)
        Self.expectRefused(toStamina, .chiUnaffordable(PrayerRegistry.temper), in: spent)
    }

    // MARK: Cost and refusal

    /// Chi at nought, one short, exactly enough, and with one to spare.
    @Test("A fixed cost is paid in full or the card is refused", arguments: [
        (card: stoneSkin, cost: 6), (card: ironGrip, cost: 2), (card: quickening, cost: 8)
    ])
    func fixedCosts(card: CardID, cost: Int) throws {
        guard case .prayer(let id) = card else { return }
        for chi in [0, cost - 1, cost, cost + 1] {
            var state = try Self.fight("anvil", Self.body(chi: chi))
            try Self.windUpHeavy(&state)
            if chi < cost {
                Self.expectRefused(card, .chiUnaffordable(id), in: state)
            } else {
                #expect(state.prayerRefusal(card) == nil)
                #expect(try state.apply(.play(card)).contains(.chiSpent(amount: cost, chi: chi - cost)))
                #expect(state.chi == chi - cost)
            }
        }
    }

    @Test("No prayer counts as a play, so Catch Breath can still follow all five")
    func catchBreathAfterEveryPrayer() throws {
        var state = try Self.fight("anvil")
        try Self.windUpHeavy(&state)
        for card in [Self.stoneSkin, Self.ironGrip, Self.secondWind, .temper(.staminaToChi), Self.quickening] {
            let drawn = try Self.stream(state)
            try state.apply(.play(card))
            #expect(try Self.stream(state) == drawn, "no prayer draws a random number")
        }
        #expect(state.playsThisTurn == 0)
        #expect(try state.apply(.play(.catchBreath)).contains(.quickened))
    }

    @Test("Chi never drains under v6, however long a prayer is held")
    func chiDoesNotDrain() throws {
        var state = try Self.fight("anvil")
        try state.apply(.play(Self.ironGrip))
        for _ in 1...5 {
            let events = try state.apply(.endTurn)
            #expect(!events.contains { if case .chiDrained = $0 { true } else { false } })
        }
        #expect(state.chi == 58 && state.chiDrainPerTurn == 0)
        #expect(state.litPrayers == [PrayerRegistry.ironGrip])
        #expect(state.staminaRegen == state.input.character.staminaRegen)
        for effect in [PotionEffect.strength, .accuracy, .defence] { #expect(state.activeBuffPercent(effect) == 0) }
    }

    @Test("A prayer below its level has no card, and playing it anyway is refused")
    func locked() throws {
        let state = try Self.fight("anvil", prayers: PrayerRegistry.unlocked(atLevel: 34, rules: .v6).map(\.id))
        #expect(state.hand.map(\.id) == [.attack(0), .attack(1), .block, .catchBreath, Self.stoneSkin])
        for card in [Self.ironGrip, Self.secondWind, Self.quickening, .temper(.staminaToChi), .temper(.chiToStamina)] {
            Self.expectRefused(card, .cardNotInHand(card), in: state)
        }
        // Temper is its two cards, never a third.
        Self.expectRefused(.prayer(PrayerRegistry.temper), .cardNotInHand(.prayer(PrayerRegistry.temper)),
                           in: try Self.fight("anvil"))
    }

    @Test("The switches cannot be flicked under v6, nor the cards played under v5")
    func versionsDoNotMix() throws {
        var new = try Self.fight("anvil", prayers: Self.five + ["ward"])
        let before = new
        for id in Self.five + ["ward"] {
            #expect(throws: FightError.prayerLocked(id)) { try new.apply(.pray(id, lit: true)) }
            #expect(!new.canLight(id))
        }
        Self.expectRefused(.prayer("ward"), .cardNotInHand(.prayer("ward")), in: new)
        #expect(new == before)

        let old = try Self.fight("anvil", prayers: ["ward", "stone_skin", "temper"], rules: .v5)
        #expect(old.hand.map(\.id) == [.attack(0), .attack(1), .block, .catchBreath])
        for card in [Self.stoneSkin, .temper(.staminaToChi), .prayer("ward")] {
            Self.expectRefused(card, .cardNotInHand(card), in: old)
        }
    }

    @Test("Nothing can be played once the fight is over")
    func afterTheEnd() throws {
        var state = try Self.fight("anvil", Self.body(hitPoints: 1))
        while !state.isOver { try state.apply(.endTurn) }
        #expect(throws: FightError.fightIsOver) { try state.apply(.play(Self.ironGrip)) }
    }

    @Test("A v6 snapshot without the figure Iron Grip reads is refused, as a v3 one without its attacks' figures is")
    func missingHighestLifting() {
        #expect(throws: FightError.missingHighestLifting) { try Self.fight("anvil", Self.body(highest: nil)) }
    }

    @Test("Without a prayer played, a v6 fight is the v5 fight, event for event", arguments: SpeciesRegistry.all)
    func withoutPrayersV6IsV5(species: Species) throws {
        for seed in UInt64(1)...6 {
            func events(_ rules: CombatRules) throws -> [FightEvent] {
                let input = FightStateTests.input(
                    level: 45, species: species.id, seed: seed,
                    bag: [ItemStack(itemID: "stew", quantity: 1)], prayers: Self.five, rules: rules
                )
                var state = try FightState(input: input)
                var chooser = SeededStream(seed: seed, name: "policy")
                try state.apply(.play(.eat("stew")))
                while !state.isOver, state.turn < 200 {
                    try state.apply(FightPropertyTests.nextPlay(state, policy: .competent, chooser: &chooser))
                }
                return state.events
            }
            #expect(try events(.v6) == events(.v5))
        }
    }
}
