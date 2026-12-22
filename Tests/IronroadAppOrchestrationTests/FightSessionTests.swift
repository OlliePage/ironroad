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
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer).map(\.id),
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

    @Test("At open, every row is derived from the ticket")
    func rows() throws {
        let rules = CombatRules.default
        let session = try FightSession(
            ticket: Self.ticket(level: 40, bag: [ItemStack(itemID: "stew", quantity: 2)], prayerLevel: 35),
            revealState: .undiscovered
        )
        #expect(session.turn == 1)
        #expect(session.hand.map(\.card.id) == [.attack(0), .attack(1), .block, .catchBreath])
        let allPlayable = session.hand.allSatisfy(\.isPlayable)
        #expect(allPlayable)
        #expect(session.bagCards.map(\.card.id) == [.eat("stew")])
        #expect(session.bagCards[0].card.count == 2)
        #expect(session.prayers.map(\.id) == PrayerRegistry.all.map(\.id))
        #expect(session.prayers.map(\.isUnlocked) == [true, true, false, false, false])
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
        }
    }

    @Test("Lighting a prayer lights its seal and names the condition")
    func prayers() throws {
        var session = try FightSession(ticket: Self.ticket(level: 30, prayerLevel: 40), revealState: .undiscovered)
        try session.setPrayer("ward", lit: true)
        #expect(session.prayers.first { $0.id == "ward" }?.isLit == true)
        #expect(session.conditions == ["WARDED"])
        try session.setPrayer("ward", lit: false)
        #expect(session.conditions.isEmpty)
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
            #expect(unmet.weakness == (weakness ? species.weakness.cardLabel : nil), "\(species.id.rawValue)")
            #expect(unmet.resistances == (resistances ? species.resistances.map(\.cardLabel) : nil),
                    "\(species.id.rawValue)")
            // One fight teaches both, and no Prayer level takes them back.
            for state in RevealState.allCases where state != .undiscovered {
                let met = try traitLine(state)
                #expect(met.weakness == species.weakness.cardLabel, "\(species.id.rawValue) \(state)")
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
