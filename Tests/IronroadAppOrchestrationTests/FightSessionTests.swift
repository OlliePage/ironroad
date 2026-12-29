import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Fight session")
struct FightSessionTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func ticket(
        level: Int, species: SpeciesID = "moor_bandit", weapon: ItemID? = nil,
        bag: [ItemStack] = [], prayerLevel: Int? = nil, seed: UInt64 = 4,
        rules: CombatRules = .default, overriding: [Skill: Int] = [:]
    ) -> FightTicketPayload {
        var levels = uniform(level).merging(overriding) { $1 }
        if let prayerLevel { levels[.prayer] = prayerLevel }
        let character = CombatStatistics.project(levelsBySkill: levels, weapon: weapon, rules: rules)
        let input = FightInput(
            character: character, weapon: weapon, armourDefence: 0,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer, rules: rules).map(\.id),
            bag: bag, speciesID: species, seed: seed, rulesVersion: rules.schemaVersion
        )
        return FightTicketPayload(fightID: 7, seed: SeedHex.encode(seed), input: input, species: SpeciesRegistry.species(species)!)
    }

    @Test("A session plays under the rules its ticket names, so a v2 ticket still plays after v3 became the default")
    func rulesFromTicket() throws {
        let old = try FightSession(ticket: Self.ticket(level: 40, rules: .v2), revealState: .encountered)
        #expect(old.state.rules == .v2)
        // Back and shoulders apart from the rest, so the maul's figure (their
        // mean, 60) differs from the mean of all eleven (27): a session that
        // read the single maxHit under v3 fails here.
        let new = try FightSession(
            ticket: Self.ticket(level: 20, weapon: "iron_maul", rules: .v3, overriding: [.back: 70, .shoulders: 50]),
            revealState: .encountered
        )
        #expect(new.state.rules == .v3)
        #expect(new.state.input.character.maxHit == 27)
        #expect(new.state.attackMaxHits == [60, 60])
    }

    @Test("At open, every row is derived from the ticket; a v5 one keeps its switches and has no prayer cards")
    func rows() throws {
        let rules = CombatRules.v5
        let session = try FightSession(
            ticket: Self.ticket(level: 40, bag: [ItemStack(itemID: "stew", quantity: 2)], prayerLevel: 35, rules: rules),
            revealState: .undiscovered
        )
        #expect(session.turn == 1)
        #expect(session.hand.map(\.card.id) == [.attack(0), .attack(1), .block, .catchBreath])
        let allPlayable = session.hand.allSatisfy(\.isPlayable)
        #expect(allPlayable)
        #expect(session.bagCards.map(\.card.id) == [.eat("stew")])
        #expect(session.bagCards[0].card.count == 2)
        #expect(session.prayers.map(\.id) == ["ward", "strength", "eagle_eye", "steady", "redemption"])
        #expect(session.prayers.map(\.chi) == [2, 3, 2, 2, 4])
        #expect(session.prayers.map(\.isUnlocked) == [true, true, false, false, false])
        #expect(session.prayers.map(\.isTappable) == [true, true, false, false, false])
        #expect(session.prayers.allSatisfy { !$0.isLit })
        #expect(session.prayers[0].canLight && !session.prayers[2].canLight)
        #expect(session.protectItem == FightSession.ProtectItemPerk(level: rules.protectItemPrayerLevel, isEarned: true))
        #expect(session.hitPoints == FightSession.Bar(current: session.state.input.character.hitPoints,
                                                       maximum: session.state.input.character.hitPoints))
        #expect(session.stamina.current == session.stamina.maximum)
        #expect(session.chi.current == session.chi.maximum)
        #expect(session.enemyHitPoints.maximum == SpeciesRegistry.species("moor_bandit")!.hitPoints)
        #expect(session.block == 0)
        #expect(session.traitLine.lean == FightCopy.lean(session.species.lean))
        #expect(session.traitLine.weakness == nil && session.traitLine.resistances == nil)
        #expect(session.conditions.isEmpty && session.enemyConditions.isEmpty)
        #expect(!session.isOver && session.outcome == nil)
        #expect(try session.submitRequest() == nil)
    }

    @Test("Affordability and availability follow the state")
    func availability() throws {
        // The Anvil: one turn of punches cannot end the fight.
        var session = try FightSession(ticket: Self.ticket(level: 30, species: "anvil"), revealState: .undiscovered)
        let rules = CombatRules.default
        try session.play(.block)
        #expect(session.hand.first { $0.id == .block }?.isAvailable == false)
        #expect(session.hand.first { $0.id == .catchBreath }?.isAvailable == false)
        #expect(session.block == session.state.blockValue)
        while session.stamina.current >= rules.punchStaminaCost, !session.isOver {
            try session.play(.attack(0))
        }
        try #require(!session.isOver)
        #expect(session.hand.first { $0.id == .attack(1) }?.isAffordable == false)
        try session.endTurn()
        try #require(!session.isOver)
        #expect(session.hand.first { $0.id == .catchBreath }?.isAvailable == true)
        #expect(session.block == 0)
    }

    @Test("Flee availability reflects both the level gate and the current Stamina",
          arguments: [
            (version: 4, escape: 50, stamina: 5, available: true),
            (version: 4, escape: 50, stamina: 4, available: false),
            (version: 4, escape: 49, stamina: 5, available: false),
            (version: 3, escape: 5, stamina: 0, available: true),
            (version: 2, escape: 5, stamina: 0, available: true)
          ])
    func fleeAvailability(version: Int, escape: Int, stamina: Int, available: Bool) throws {
        let character = CombatStatistics(
            maxHit: 10, accuracy: 10, defence: 10, hitPoints: 100,
            stamina: stamina, staminaRegen: 0, escape: escape, prayer: 1, chi: 4,
            maxHitByAttack: [10, 10]
        )
        let input = FightInput(character: character, weapon: nil, armourDefence: 0,
                               prayersUnlocked: [], bag: [], speciesID: "moor_bandit", seed: 7,
                               rulesVersion: version)
        let ticket = FightTicketPayload(fightID: 7, seed: SeedHex.encode(7), input: input,
                                        species: SpeciesRegistry.species("moor_bandit")!)
        let session = try FightSession(ticket: ticket, revealState: .encountered)
        #expect(session.canFlee == available)
        #expect(session.fleeStaminaCost == (version == 4 ? 5 : 0))
        if available {
            var playing = session
            try playing.flee()
            #expect(playing.state.plays == [.run])
            #expect(playing.staminaSpentFleeing == session.fleeStaminaCost)
            #expect(playing.used.isEmpty)
        }
    }

    @Test("Under v5 lighting a prayer lights its seal and names the condition, and the seal puts it out again")
    func prayers() throws {
        var session = try FightSession(
            ticket: Self.ticket(level: 30, prayerLevel: 40, rules: .v5), revealState: .undiscovered
        )
        try session.setPrayer("ward", lit: true)
        let ward = try #require(session.prayers.first { $0.id == "ward" })
        #expect(ward.isLit && ward.isTappable)
        #expect(session.conditions == ["WARDED"])
        try session.setPrayer("ward", lit: false)
        #expect(session.conditions.isEmpty)
        #expect(session.state.plays == [.pray("ward", lit: true), .pray("ward", lit: false)])
    }

    static func anvilWithEveryPrayer(level: Int = 40, prayerLevel: Int = 99) throws -> FightSession {
        try FightSession(ticket: ticket(
            level: level, species: "anvil", bag: [ItemStack(itemID: "stew", quantity: 1)], prayerLevel: prayerLevel
        ), revealState: .undiscovered)
    }

    static func windUpHeavy(_ session: inout FightSession) throws {
        while session.state.intent != session.species.heaviestMoveIndex {
            try session.endTurn()
            try #require(!session.isOver && session.turn < 60)
        }
    }

    @Test("Under v6 the unlocked prayers are cards after Catch Breath, and only the ones that would do something can be played")
    func prayerCards() throws {
        var session = try Self.anvilWithEveryPrayer()
        let attacks: [CardID] = [.attack(0), .attack(1), .block, .catchBreath]
        #expect(session.hand.map(\.id) == attacks + [
            .prayer("stone_skin"), .prayer("iron_grip"), .prayer("second_wind"), .prayer("quickening"),
            .temper(.staminaToChi), .temper(.chiToStamina)
        ])
        #expect(session.bagCards.map(\.id) == [.eat("stew")])
        // Everything full, a level body and a light move coming.
        #expect(session.hand.filter(\.isPlayable).map(\.id) == attacks + [.prayer("quickening")])
        #expect(session.hand.allSatisfy { $0.isAffordable }, "refused for doing nothing, not for want of Chi")

        try session.play(.prayer("quickening"))
        #expect(session.conditions == ["QUICKENING"])
        #expect(session.chi == FightSession.Bar(current: 45, maximum: 53))
        #expect(session.hand.first { $0.id == .prayer("quickening") }?.isAvailable == false)
        #expect(session.hand.first { $0.id == .catchBreath }?.isAvailable == true, "a prayer is not a play")
        try session.endTurn()
        #expect(session.conditions.isEmpty)
        try session.endTurn()
        try Self.windUpHeavy(&session)
        #expect(session.hand.first { $0.id == .prayer("stone_skin") }?.isPlayable == true)
        #expect(session.hand.first { $0.id == .prayer("second_wind") }?.isPlayable == true)
    }

    @Test("The state, not the cost on the card, says what Chi can pay for")
    func prayerCardsAndTheLastChi() throws {
        // Prayer 50 holds 29 Chi: two Second Winds, then nine left of the ten on the card.
        var session = try Self.anvilWithEveryPrayer(level: 80, prayerLevel: 50)
        while session.hitPoints.maximum - session.hitPoints.current < 40 { try session.endTurn() }
        try Self.windUpHeavy(&session)
        try session.play(.prayer("second_wind"))
        try session.play(.prayer("second_wind"))
        #expect(session.chi.current == 9)
        let wind = try #require(session.hand.first { $0.id == .prayer("second_wind") })
        #expect(wind.card.chiCost == 10 && wind.isPlayable)
        try session.play(.prayer("stone_skin"))
        #expect(session.chi.current == 3)
        try session.play(.prayer("second_wind"))
        #expect(session.chi.current == 0)
        for id in [CardID.prayer("second_wind"), .prayer("iron_grip"), .prayer("stone_skin")] {
            #expect(session.hand.first { $0.id == id }?.isAffordable == false, "\(id)")
            #expect(session.hand.first { $0.id == id }?.isPlayable == false, "\(id)")
        }
    }

    @Test("Under v6 a seal shows its card's cost and a tap plays the card; a held one waits, and Temper's does nothing")
    func seals() throws {
        var session = try Self.anvilWithEveryPrayer()
        #expect(session.prayers.map(\.id) == ["stone_skin", "iron_grip", "second_wind", "quickening", "temper"])
        #expect(session.prayers.map(\.chi) == [6, 2, 10, 8, 2])
        #expect(session.prayers.allSatisfy { $0.isUnlocked })
        #expect(session.prayers.map(\.isTappable) == [false, false, false, true, false])

        try session.setPrayer("quickening", lit: true)
        #expect(session.state.plays == [.play(.prayer("quickening"))])
        #expect(session.latestEvents.last == .prayerLit("quickening"))
        let held = try #require(session.prayers.first { $0.id == "quickening" })
        #expect(held.isLit && !held.isTappable)
        let before = session
        #expect(throws: FightError.prayerUseless("quickening")) { try session.setPrayer("quickening", lit: false) }
        #expect(session == before)

        // Both of Temper's cards can be played, and its one seal still cannot choose between them.
        try session.play(.attack(1))
        #expect(session.hand.filter { $0.card.name == "Temper" }.map(\.isPlayable) == [true, true])
        let tempered = session
        #expect(session.prayers.last?.isTappable == false)
        try session.setPrayer("temper", lit: true)
        #expect(session == tempered)
    }

    @Test("Below its level a prayer has a locked seal and no card")
    func lockedSeals() throws {
        let session = try Self.anvilWithEveryPrayer(prayerLevel: 35)
        #expect(session.prayers.map(\.isUnlocked) == [true, true, false, false, false])
        #expect(session.hand.map(\.id).suffix(2) == [.prayer("stone_skin"), .prayer("iron_grip")])
    }

    @Test("A Quickening that put a heavy move off says so, and the intent panel still shows that move's tell",
          arguments: SpeciesRegistry.all.map(\.id))
    func quickeningIsSaid(species: SpeciesID) throws {
        var session = try FightSession(
            ticket: Self.ticket(level: 99, species: species), revealState: .undiscovered
        )
        try Self.windUpHeavy(&session)
        let tell = try #require(session.state.pendingTell)
        try session.play(.prayer("quickening"))
        try session.endTurn()
        #expect(session.tellLine == "Quickening. You act again.")
        #expect(FightCopy.intentText(for: session.intentPanel).tell == tell)
    }

    @Test("A Stone Skin that worked says so, even when the enemy winds up another heavy move at once")
    func stoneSkinIsSaid() throws {
        var heavyAgain = 0
        for species in SpeciesRegistry.all.map(\.id) {
            for seed in UInt64(1)...10 {
                var session = try FightSession(
                    ticket: Self.ticket(level: 99, species: species, seed: seed), revealState: .undiscovered
                )
                try Self.windUpHeavy(&session)
                let heavy = session.species.moves[session.species.heaviestMoveIndex]
                try session.play(.prayer("stone_skin"))
                try session.endTurn()
                #expect(session.tellLine == "\(heavy.name) does nothing.", "\(species.rawValue), seed \(seed)")
                #expect(
                    FightCopy.intentText(for: session.intentPanel).tell == session.state.pendingTell,
                    "\(species.rawValue), seed \(seed)"
                )
                if session.state.intent == session.species.heaviestMoveIndex { heavyAgain += 1 }
            }
        }
        #expect(heavyAgain > 0, "no second heavy move followed at once, so its tell never stood in the way")
    }

    @Test("A finished v6 fight submits its plays, and they replay to the fingerprint sent")
    func submitsPrayerCards() throws {
        var session = try Self.anvilWithEveryPrayer(level: 60)
        while !session.isOver {
            let next = session.hand.last { $0.isPlayable && $0.card.kind == .chi }
                ?? session.hand.first { $0.isPlayable && $0.card.kind == .attack }
            if let next { try session.play(next.id) } else { try session.endTurn() }
            try #require(session.state.plays.count < 2_000)
        }
        let request = try #require(try session.submitRequest())
        #expect(request.plays.contains(.play(.prayer("quickening"))))
        #expect(request.plays.contains(.play(.temper(.staminaToChi))) || request.plays.contains(.play(.temper(.chiToStamina))))
        let sent = try APIJSONCoding.decode(FightSubmitRequest.self, from: APIJSONCoding.encode(request))
        let log = try FightEngine.run(input: session.state.input, plays: sent.plays)
        #expect(try log.fingerprint() == request.fingerprint)
    }

    @Test("The intent panel hides the move until the compendium has it, and reads Staggered while the enemy reels")
    func intent() throws {
        let blind = try FightSession(ticket: Self.ticket(level: 60, species: "anvil"), revealState: .encountered)
        if case .unknown = blind.intentPanel {} else { Issue.record("expected an unknown intent") }
        let read = try FightSession(ticket: Self.ticket(level: 60, species: "anvil"), revealState: .killedRepeatedly)
        guard case .revealed(_, let move, let gloss, _) = read.intentPanel else {
            Issue.record("expected a revealed intent"); return
        }
        #expect(SpeciesRegistry.species("anvil")!.moves.map(\.name).contains(move))
        #expect(!gloss.isEmpty)
        #expect(read.traitLine.weakness != nil)

        let staggered = try Self.staggeredSession()
        #expect(staggered.intentPanel == .staggered)
        #expect(staggered.enemyConditions == ["STAGGERED"])
    }

    static func staggeredSession() throws -> FightSession {
        var staggered = try FightSession(ticket: ticket(level: 99, species: "iron_golem", seed: 1), revealState: .encountered)
        var seed: UInt64 = 1
        while !staggered.state.enemyStaggered, seed < 300 {
            staggered = try FightSession(ticket: ticket(level: 99, species: "iron_golem", seed: seed), revealState: .encountered)
            try staggered.play(.attack(1))
            seed += 1
        }
        try #require(staggered.state.enemyStaggered, "Kick never staggered in 300 seeds")
        return staggered
    }

    /// Every species and reveal state, one session per turn until each of the
    /// species' moves has been the pending intent at least once. Prayer is low
    /// unless a test asks for more, so only the reveal state decides what shows.
    static func everyPendingMove(
        prayerLevel: Int = 1,
        _ body: (_ species: Species, _ state: RevealState, _ index: Int, _ session: FightSession) throws -> Void
    ) throws {
        for species in SpeciesRegistry.all {
            for state in RevealState.allCases {
                var session = try FightSession(
                    ticket: ticket(level: 99, species: species.id, prayerLevel: prayerLevel), revealState: state
                )
                var seen = Set<Int>()
                while seen.count < species.moves.count {
                    try #require(session.turn < 40, "\(species.id.rawValue) never showed every move")
                    if let intent = session.state.intent, !session.state.enemyStaggered {
                        seen.insert(intent)
                        try body(species, state, intent, session)
                    }
                    try session.endTurn()
                }
            }
        }
    }

    @Test("The attack kind reads at every reveal state; the name and gloss only once the move is learned")
    func attackKinds() throws {
        try Self.everyPendingMove { species, state, index, session in
            let kind: FightSession.AttackKind = index == species.heaviestMoveIndex ? .heavy : .strike
            let context = "\(species.id.rawValue) \(state) move \(index)"
            switch session.intentPanel {
            case .unknown(let shown, let tell):
                #expect(state != .killedRepeatedly, "\(context)")
                #expect(shown == kind, "\(context)")
                #expect(tell == species.moves[index].tell, "\(context)")
            case .revealed(let shown, let move, let gloss, _):
                #expect(state == .killedRepeatedly, "\(context)")
                #expect(shown == kind, "\(context)")
                #expect(move == species.moves[index].name, "\(context)")
                #expect(gloss == FightCopy.gloss(for: kind), "\(context)")
            case .staggered:
                Issue.record("\(context) read as staggered")
            }
        }
        for species in SpeciesRegistry.all {
            let heavy = species.moves[species.heaviestMoveIndex]
            #expect(heavy.tell != nil, "\(species.id.rawValue)'s heavy attack has no tell")
        }
    }

    @Test("Aura sight fills in the trait line before any fight: the weakness from Prayer 40, the resistances from 60",
          arguments: [
            (prayer: 39, weakness: false, resistances: false),
            (prayer: 40, weakness: true, resistances: false),
            (prayer: 59, weakness: true, resistances: false),
            (prayer: 60, weakness: true, resistances: true)
          ])
    func auraTraits(prayer: Int, weakness: Bool, resistances: Bool) throws {
        for species in SpeciesRegistry.all {
            // Every other level is 1, so only Prayer can be what shows more.
            func traitLine(_ state: RevealState) throws -> FightSession.TraitLine {
                try FightSession(
                    ticket: Self.ticket(level: 1, species: species.id, prayerLevel: prayer), revealState: state
                ).traitLine
            }
            let unmet = try traitLine(.undiscovered)
            #expect(unmet.lean == FightCopy.lean(species.lean), "\(species.id.rawValue)")
            #expect(unmet.weakness == (weakness ? species.weakness?.cardLabel : nil), "\(species.id.rawValue)")
            #expect(unmet.resistances == (resistances ? species.resistances.map(\.cardLabel) : nil),
                    "\(species.id.rawValue)")
            // One fight teaches both, and no Prayer level takes them back.
            for state in RevealState.allCases where state != .undiscovered {
                let met = try traitLine(state)
                #expect(met.weakness == species.weakness?.cardLabel, "\(species.id.rawValue) \(state)")
                #expect(met.resistances == species.resistances.map(\.cardLabel), "\(species.id.rawValue) \(state)")
            }
        }
    }

    @Test("From Prayer 80 every pending move reads as it does once learned; at 79 only fights can teach it",
          arguments: [79, 80])
    func auraMoveMeanings(prayer: Int) throws {
        var kinds = Set<FightSession.AttackKind>()
        try Self.everyPendingMove(prayerLevel: prayer) { species, state, index, session in
            let move = species.moves[index]
            let kind: FightSession.AttackKind = index == species.heaviestMoveIndex ? .heavy : .strike
            let expected: FightSession.IntentPanel = prayer >= 80 || state == .killedRepeatedly
                ? .revealed(kind: kind, move: move.name, gloss: FightCopy.gloss(for: kind), tell: move.tell)
                : .unknown(kind: kind, tell: move.tell)
            #expect(session.intentPanel == expected, "\(species.id.rawValue) \(state) move \(index)")
            kinds.insert(kind)
        }
        #expect(kinds == Set(FightSession.AttackKind.allCases))
    }

    @Test("The enemy winds up whatever it has chosen, reels while staggered and stands idle once the fight ends")
    func enemyPose() throws {
        try Self.everyPendingMove { species, _, index, session in
            let kind: FightSession.AttackKind = index == species.heaviestMoveIndex ? .heavy : .strike
            #expect(session.enemyPose == .windUp(kind), "\(species.id.rawValue) move \(index)")
        }
        #expect(try Self.staggeredSession().enemyPose == .staggered)

        var finished = try FightSession(ticket: Self.ticket(level: 99), revealState: .encountered)
        while !finished.isOver {
            if finished.stamina.current >= finished.state.attackMoves[0].staminaCost {
                try finished.play(.attack(0))
            } else {
                try finished.endTurn()
            }
        }
        #expect(finished.enemyPose == .idle)

        let poses = [FightSession.EnemyPose.idle, .windUp(.strike), .windUp(.heavy), .staggered]
            .map(FightSession.StagePose.placeholder(for:))
        #expect(Set(poses.map(\.leanDegrees)).count == poses.count, "every pose must read differently")
        #expect(FightSession.StagePose.heavyWindUp.leanDegrees > FightSession.StagePose.strikeWindUp.leanDegrees)
    }

    @Test("A finished session yields the submission the server will replay")
    func submission() throws {
        var session = try FightSession(ticket: Self.ticket(level: 99), revealState: .undiscovered)
        while !session.isOver {
            if session.stamina.current >= session.state.attackMoves[0].staminaCost {
                try session.play(.attack(0))
            } else {
                try session.endTurn()
            }
        }
        let request = try #require(try session.submitRequest())
        let log = try FightEngine.run(input: session.state.input, plays: request.plays)
        #expect(request.fingerprint == (try log.fingerprint()))
        #expect(session.tellLine == FightCopy.line(for: .ended(session.outcome!), species: session.species))
    }
}
