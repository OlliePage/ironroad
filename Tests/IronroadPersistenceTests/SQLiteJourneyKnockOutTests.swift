import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `wd-region-lifecycle`'s first piece: a knock-out sends the traveller back
/// to the last campfire rested at, or to the entrance
/// (`docs/product/2026-09-03-fights-monsters-and-loot.md`, *The pile and the
/// walk back*). Every fight here is a real one, opened, played and submitted
/// through `SQLiteFightStore`, so the suite also proves the journey reads the
/// rows a fight really writes.
@Suite("SQLite journey knock-outs")
struct SQLiteJourneyKnockOutTests {
    private struct World {
        let database: IronroadDatabase
        let journey: SQLiteJourneyStore
        let fights: SQLiteFightStore
    }

    private struct UnexpectedAnswer: Error { let answer: String }

    private static func minute(_ minutes: Double) -> Date {
        Date(timeIntervalSince1970: 1_788_270_000 + minutes * 60)
    }

    // MARK: Where the traveller wakes

    @Test("Knocked out before any campfire, the traveller is back at the entrance")
    func beforeAnyRest() async throws {
        let world = try await makeWorld()
        // Leg 1 (banner) is the only leg short of the first campfire.
        try await walk(world, to: 1, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))

        let state = try await world.journey.state(for: .owner)
        #expect(state.position == 0)
        #expect(state.respawnLeg == nil)
        #expect(state.nodeKind == "waypoint")

        let back = try await walk(world, to: 1, ordinal: 2, at: Self.minute(3))
        #expect(back.arrivals.map(\.leg) == [1])
    }

    @Test("Knocked out after a rest, the traveller wakes at the latest campfire")
    func afterARest() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))

        let atTheHearth = try await world.journey.state(for: .owner)
        #expect(atTheHearth.position == 2)
        #expect(atTheHearth.respawnLeg == 2)
        #expect(atTheHearth.nodeKind == "campfire")

        // On past the second campfire (leg 9), which moves the save forward.
        let onward = try await walk(world, to: 11, ordinal: 2, at: Self.minute(3))
        #expect(onward.arrivals.map(\.leg) == Array(3...11))
        try await knockOut(world, at: Self.minute(4))
        let atTheShallows = try await world.journey.state(for: .owner)
        #expect(atTheShallows.position == 9)
        #expect(atTheShallows.respawnLeg == 9)
    }

    @Test("Knocked out on a campfire, the traveller wakes where they stood", arguments: [2, 9])
    func onACampfire(leg: Int) async throws {
        let world = try await makeWorld()
        let arrived = try await walk(world, to: leg, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))

        let state = try await world.journey.state(for: .owner)
        #expect(state.position == leg)
        #expect(state.respawnLeg == leg)
        #expect(state.balance == arrived.balance)
        let onward = try await walk(world, to: leg + 1, ordinal: 2, at: Self.minute(3))
        #expect(onward.arrivals.map(\.leg) == [leg + 1])
    }

    @Test("Two knock-outs in a row leave the traveller at the same campfire")
    func twoInARow() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        let once = try await world.journey.state(for: .owner)
        try await knockOut(world, at: Self.minute(3))
        #expect(try await world.journey.state(for: .owner) == once)
        #expect(once.position == 2)

        try await walk(world, to: 3, ordinal: 2, at: Self.minute(4))
        #expect(try await world.journey.state(for: .owner).position == 3)
    }

    @Test("Winning, fleeing and leaving a fight open move nobody")
    func otherEndingsMoveNobody() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        let atTheDen = try await world.journey.state(for: .owner)

        // Tries the flight first in each fight and wins the ones it fails in,
        // until a seed gets away: both endings, through the real engine.
        var fled = false
        var seed: UInt64 = 1
        while !fled {
            try #require(seed < 500, "no immediate flight in 500 seeds")
            let ending = try await fight(world, level: 99, seed: seed, fleeing: true, at: Self.minute(2), for: .owner)
            fled = ending.outcome == .fled
            seed += 1
        }
        let won = try await fight(world, level: 99, seed: 5, at: Self.minute(3), for: .owner)
        guard case .won = won.outcome else { throw UnexpectedAnswer(answer: "\(won.outcome)") }
        let after = try await world.journey.state(for: .owner)
        #expect(after.position == atTheDen.position)
        #expect(after.respawnLeg == atTheDen.respawnLeg)
        #expect(after.balance == atTheDen.balance)

        guard case .opened = try await world.fights.open(
            speciesID: "reeve", levelsBySkill: SQLiteFightStoreTests.uniform(1), seed: 8,
            at: Self.minute(4), for: .owner
        ) else { throw UnexpectedAnswer(answer: "the last fight did not open") }
        #expect(try await world.journey.state(for: .owner).position == atTheDen.position)
    }

    @Test("A fight left open for seven days sends the traveller back, and the road says so until the next walk")
    func lostByLeavingItOpen() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        guard case .opened(let ticket) = try await world.fights.open(
            speciesID: "moor_bandit", onLeg: 7, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 5,
            at: Self.minute(2), for: .owner
        ) else { throw UnexpectedAnswer(answer: "it did not open") }
        _ = try await world.fights.keepPlays(fightID: ticket.fightID, plays: [.endTurn], at: Self.minute(3), for: .owner)
        #expect(try await world.journey.state(for: .owner).lostFight == nil)

        let found = Self.minute(9 * 24 * 60)
        try await world.fights.loseFightLeftOpen(at: found, for: .owner)
        let state = try await world.journey.state(for: .owner)
        #expect(state.position == 2 && state.openFight == nil)
        let lost = try #require(state.lostFight)
        #expect(lost.ticket.fightID == ticket.fightID && lost.ticket.plays == [.endTurn])
        #expect(lost.ticket.lostAt == ticket.lostAt)
        #expect(lost.result.leftOpen == true && lost.result.outcome == .knockedOut)

        // The way back from the pile begins, and it is not said again.
        try await walk(world, to: 3, ordinal: 2, at: found.addingTimeInterval(60))
        #expect(try await world.journey.state(for: .owner).lostFight == nil)
        // Nor is a fight lost by playing it ever called one left open.
        try await knockOut(world, at: found.addingTimeInterval(120))
        #expect(try await world.journey.state(for: .owner).lostFight == nil)
    }

    @Test("While a fight is open the road says so and nobody walks on; it opens again when the fight ends")
    func anOpenFightClosesTheRoad() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        #expect(try await world.journey.state(for: .owner).openFight == nil)
        guard case .opened(let ticket) = try await world.fights.open(
            speciesID: "moor_bandit", onLeg: 7, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 5,
            at: Self.minute(2), for: .owner
        ) else { throw UnexpectedAnswer(answer: "it did not open") }
        let open = try await world.journey.state(for: .owner)
        #expect(open.openFight == JourneyOpenFightPayload(speciesID: "moor_bandit", leg: 7))

        func spend(ordinal: Int64) async throws -> JourneySpendResult {
            try await world.journey.spend(
                regionID: "lowlands", toLeg: 9, ordinal: ordinal, at: Self.minute(3), for: .owner)
        }
        #expect(try await spend(ordinal: 2) == .fightOpen)
        #expect(try await spend(ordinal: 1) == .wrongOrdinal, "a walk already paid for is still told")
        #expect(try await world.journey.state(for: .owner) == open)

        let played = try SQLiteFightStoreTests.play(ticket)
        guard case .accepted = try await world.fights.finish(
            fightID: ticket.fightID, plays: played.plays, fingerprint: try played.log.fingerprint(),
            at: Self.minute(4), for: .owner
        ) else { throw UnexpectedAnswer(answer: "it was not taken") }
        #expect(try await world.journey.state(for: .owner).openFight == nil)
        try await walk(world, to: 9, ordinal: 2, at: Self.minute(5))
    }

    // MARK: Only what was met is fought

    @Test("Only what waits on the walk can be fought, where it waits, and what is met in the wild only once")
    func onlyWhatWasMetIsFought() async throws {
        let world = try await makeWorld()
        // The store the game runs on; `world.fights` plays whatever it is asked to.
        let strict = SQLiteFightStore(
            database: world.database, equipment: SQLiteEquipmentStore(database: world.database), opensOnlyWhatWasMet: true
        )
        func refuses(_ speciesID: SpeciesID, onLeg leg: Int?) async throws -> Bool {
            try await strict.open(
                speciesID: speciesID, onLeg: leg, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 5,
                at: Self.minute(9), for: .owner
            ) == .notMet
        }
        #expect(try await refuses("moor_bandit", onLeg: nil), "nothing is met before the first walk")

        // It meets a bandit on legs 1 and 7, and ends at the den.
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        #expect(try await refuses("reeve", onLeg: 7))
        #expect(try await refuses("reeve", onLeg: nil))
        #expect(try await refuses("moor_bandit", onLeg: 5))
        #expect(try await refuses("moor_bandit", onLeg: 9))
        #expect(try await refuses("anvil", onLeg: 11), "the boss is further on")

        _ = try await fight(world, onLeg: 7, level: 99, seed: 5, at: Self.minute(2), for: .owner)
        #expect(try await refuses("moor_bandit", onLeg: 7), "it was fought")
        #expect(try await world.journey.state(for: .owner).recentEncounters?.map(\.leg) == [1])

        // A den's creature is there however often it is fought.
        _ = try await fight(world, onLeg: 8, level: 99, seed: 5, at: Self.minute(3), for: .owner)
        guard case .opened(let ticket) = try await strict.open(
            speciesID: "moor_bandit", onLeg: 8, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 5,
            at: Self.minute(4), for: .owner
        ) else { throw UnexpectedAnswer(answer: "the den was empty") }
        // Still open, it is handed back whatever is asked for.
        #expect(try await strict.open(
            speciesID: "reeve", onLeg: 7, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 6,
            at: Self.minute(5), for: .owner
        ) == .encounterOpen(ticket))
    }

    @Test("Knocked out, the traveller has nothing left to fight until they walk again")
    func nothingIsMetAfterAKnockOut() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        #expect(try await world.journey.state(for: .owner).recentEncounters == nil)
        let strict = SQLiteFightStore(
            database: world.database, equipment: SQLiteEquipmentStore(database: world.database), opensOnlyWhatWasMet: true
        )
        for leg in [1, 8, nil] as [Int?] {
            #expect(try await strict.open(
                speciesID: "moor_bandit", onLeg: leg, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 5,
                at: Self.minute(3), for: .owner
            ) == .notMet)
        }
        try await walk(world, to: 8, ordinal: 2, at: Self.minute(4))
        guard case .opened = try await strict.open(
            speciesID: "moor_bandit", onLeg: 8, levelsBySkill: SQLiteFightStoreTests.uniform(99), seed: 5,
            at: Self.minute(5), for: .owner
        ) else { throw UnexpectedAnswer(answer: "the den was empty") }
    }

    // MARK: What the walk back costs and pays

    @Test("A knock-out costs no Move Points, and every leg walked again is paid for again")
    func walkingBackIsChargedAgain() async throws {
        let world = try await makeWorld(movePoints: 12)
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        let fallen = try await world.journey.state(for: .owner)
        #expect(fallen.balance == 4)
        #expect(fallen.spendable == 4)

        // The den is six legs back up the road, and four are affordable.
        #expect(try await world.journey.spend(
            regionID: "lowlands", toLeg: 8, ordinal: 2, at: Self.minute(3), for: .owner
        ) == .insufficientMovePoints)
        let back = try await walk(world, to: 6, ordinal: 2, at: Self.minute(3))
        #expect(back.balance == 0)

        let row = try #require(try await world.database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db, sql: "SELECT from_leg, to_leg, cost FROM journey_spend WHERE ordinal = 2"
            )
        })
        #expect(row["from_leg"] == 2)
        #expect(row["to_leg"] == 6)
        #expect(row["cost"] == 4)
    }

    /// A knock-out uses no ordinal, so a phone that has not heard of one sends
    /// the right ordinal from the wrong leg. The answer is the one that makes
    /// it read again, even where the purse or the leg would have refused the
    /// walk anyway.
    @Test("A walk priced from a leg the traveller has left is refused, and nothing is written", arguments: [
        (8, 9, 50), (8, 9, 9), (0, 1, 50)
    ])
    func walkPricedFromTheWrongLeg(fromLeg: Int, toLeg: Int, movePoints: Int) async throws {
        let world = try await makeWorld(movePoints: movePoints)
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        let fallen = try await world.journey.state(for: .owner)
        try #require(fallen.position == 2)
        let written = try await rowsEverWritten(world)

        #expect(try await world.journey.spend(
            regionID: "lowlands", fromLeg: fromLeg, toLeg: toLeg, ordinal: 2, at: Self.minute(3), for: .owner
        ) == .wrongOrdinal)
        #expect(try await rowsEverWritten(world) == written)
        #expect(try await world.journey.state(for: .owner) == fallen)

        // Priced again from the campfire, the same ordinal pays what its card says.
        guard case .spent(let onward) = try await world.journey.spend(
            regionID: "lowlands", fromLeg: 2, toLeg: 3, ordinal: 2, at: Self.minute(4), for: .owner
        ) else { throw UnexpectedAnswer(answer: "the walk from the campfire was refused") }
        #expect(onward.arrivals.map(\.leg) == [3])
        #expect(onward.balance == fallen.balance - 1)
    }

    /// Treasure and the event pay once per leg for good. A gather pays once
    /// per arrival (invariant 38 of the fights design), so walking back to one
    /// is a new arrival under a new ordinal, and the first one's row stands.
    @Test("Legs walked again keep what was claimed on them, and a gather is a new arrival")
    func claimedLegsStayClaimed() async throws {
        let world = try await makeWorld(nodeRules: JourneyNodeRules(eventLampPerMille: 1_000))
        let first = try await walk(world, to: 7, ordinal: 1, at: Self.minute(1))
        #expect(first.arrivals.first { $0.leg == 5 }?.outcome?.item != nil)
        #expect(first.arrivals.first { $0.leg == 6 }?.outcome?.item != nil)
        let fall = try await knockOut(world, at: Self.minute(2))
        try #require(fall.dropped.isEmpty, "the road's few finds are all kept, so the bag only gains from here")
        let bagBefore = try await bag(world)

        let again = try await walk(world, to: 7, ordinal: 2, at: Self.minute(3))
        #expect(again.arrivals.map(\.leg) == [3, 4, 5, 6, 7])
        #expect(again.arrivals[0].outcome == .shop)
        #expect(again.arrivals[2].outcome == .alreadyClaimed)
        #expect(again.arrivals[3].outcome == .alreadyClaimed)

        let gathered = try #require(again.arrivals[1].outcome?.gather)
        var expected = bagBefore
        for item in gathered.items { expected[item.itemID, default: 0] += item.quantity }
        #expect(try await bag(world) == expected, "only the new gather may pay")

        let events = try await world.database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                SELECT kind, leg, spend_ordinal FROM journey_node_event ORDER BY id
                """)
        }
        #expect(events.map { "\($0["kind"] as String) \($0["leg"] as Int) in walk \($0["spend_ordinal"] as Int)" } == [
            "rest 2 in walk 1", "visit 3 in walk 1", "treasure 5 in walk 1", "event 6 in walk 1",
            "visit 3 in walk 2"
        ])
        let gathers = try await world.journey.state(for: .owner).recentGathers
        #expect(gathers?.map(\.spendOrdinal) == [2, 1])
        #expect(gathers?.first?.items == gathered.items)
        #expect(gathers?.last?.items == first.arrivals.first { $0.leg == 4 }?.outcome?.gather?.items)
    }

    @Test("The pile stays with the fight it fell in, through the walk back, and is collected without another fight")
    func pileStaysWhereItFell() async throws {
        let world = try await makeWorld()
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner
        )
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        let fall = try await knockOut(world, at: Self.minute(2))
        try #require(!fall.dropped.isEmpty)
        let pile = try await world.fights.pile(at: Self.minute(2), for: .owner)
        #expect(pile.fightID == fall.fightID)
        #expect(pile.remaining == fall.dropped)
        #expect(pile.piles?.map(\.leg) == [8])
        #expect(pile.piles?.map(\.isReached) == [false])
        #expect(try await world.journey.state(for: .owner).position == 2, "the traveller moved, the pile did not")

        // From the campfire, and from one leg short of it, it is out of reach.
        #expect(try await world.fights.recoverPile(at: Self.minute(2), for: .owner) == .empty)
        try await walk(world, to: 7, ordinal: 2, at: Self.minute(3))
        #expect(try await world.fights.recoverPile(at: Self.minute(3), for: .owner) == .empty)
        #expect(try await world.fights.pile(at: Self.minute(3), for: .owner) == pile)

        try await walk(world, to: 8, ordinal: 3, at: Self.minute(3))
        #expect(try await world.fights.pile(at: Self.minute(3), for: .owner).piles?.map(\.isReached) == [true])
        let fights = try await SQLiteFightStoreTests.fightRowCount(world.fights)
        #expect(try await world.fights.recoverPile(at: Self.minute(4), for: .owner).remaining == fall.dropped)
        #expect(try await world.fights.pile(at: Self.minute(4), for: .owner) == .empty)
        #expect(try await SQLiteFightStoreTests.fightRowCount(world.fights) == fights)
        #expect(try await world.journey.state(for: .owner).position == 8)
    }

    /// The phone shows a walk a leg at a time after the whole of it is paid
    /// for, so a fight on the way is lost short of where the walk ended.
    @Test("A fight on the way leaves its pile on the leg it was on, and one not on the walk where the traveller stands",
          arguments: [(claimed: 7, recorded: 7), (claimed: 2, recorded: 8), (claimed: 9, recorded: 8), (claimed: nil, recorded: 8)]
            as [(claimed: Int?, recorded: Int)])
    func pileLiesOnTheLegOfTheFight(claimed: Int?, recorded: Int) async throws {
        let world = try await makeWorld()
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner
        )
        try await walk(world, to: 2, ordinal: 1, at: Self.minute(1))
        try await walk(world, to: 8, ordinal: 2, at: Self.minute(2))
        try await knockOut(world, onLeg: claimed, at: Self.minute(3))
        #expect(try await world.fights.pile(at: Self.minute(3), for: .owner).piles?.map(\.leg) == [recorded])
    }

    @Test("Falling again on the way back takes the pile still ahead for good, and only the new one is picked up")
    func fallingAgainTakesThePileAhead() async throws {
        let world = try await makeWorld()
        func fillTheBag() async throws {
            try await SQLiteFightStoreTests.farmPurse(
                world.fights, above: CombatRules.default.keptItemsOnDeath,
                openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner
            )
        }
        try await fillTheBag()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        let far = try await knockOut(world, at: Self.minute(2))
        try await fillTheBag()
        try await walk(world, to: 6, ordinal: 2, at: Self.minute(3))
        let near = try await knockOut(world, onLeg: 4, at: Self.minute(4))
        try #require(!far.dropped.isEmpty && !near.dropped.isEmpty)
        #expect(near.lostForGood == far.dropped)

        try await walk(world, to: 4, ordinal: 3, at: Self.minute(5))
        let before = try await bag(world)
        let pickedUp = try await world.fights.recoverPile(at: Self.minute(6), for: .owner)
        #expect(pickedUp.piles?.map(\.fightID) == [near.fightID])
        var expected = before
        for stack in near.dropped { expected[stack.itemID.rawValue, default: 0] += stack.quantity }
        #expect(try await bag(world) == expected)

        // Neither the end of the road nor a second request brings the first back.
        try await walk(world, to: 8, ordinal: 4, at: Self.minute(7))
        #expect(try await world.fights.pile(at: Self.minute(8), for: .owner) == .empty)
        #expect(try await world.fights.recoverPile(at: Self.minute(8), for: .owner) == .empty)
        #expect(try await bag(world) == expected)
    }

    @Test("The pause that holds the skills holds the pile too, and rot goes on where it was when the pause ends")
    func thePauseHoldsThePile() async throws {
        let world = try await makeWorld()
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner
        )
        let fell = Self.minute(2)
        let fall = try await knockOut(world, at: fell)
        let units = fall.dropped.map(\.quantity).reduce(0, +)
        let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * 86_400
        let pauses = SQLiteDecayPauseStore(database: world.database)
        func pile(_ days: TimeInterval) async throws -> FallenPilePayload? {
            try await world.fights.pile(at: fell.addingTimeInterval(days), for: .owner).piles?.first
        }

        _ = try await pauses.start(at: fell, for: .owner)
        let held = try #require(try await pile(interval * 2))
        #expect(held.items == fall.dropped && held.isHeld == true)
        #expect(held.nextLossAt == fell.addingTimeInterval(interval * 3))
        _ = try await pauses.end(at: fell.addingTimeInterval(interval * 2), for: .owner)

        let still = try #require(try await pile(interval * 3 - 1))
        #expect(still.items == fall.dropped && still.isHeld == nil)
        let left = try await pile(interval * 3)?.items.map(\.quantity).reduce(0, +) ?? 0
        #expect(left == units - 1)
    }

    /// The road only runs forward, so a pile behind the campfire the traveller
    /// woke at must not be lost for good.
    @Test("A pile short of the campfire the traveller wakes at can be picked up from there")
    func aPileBehindTheCampfireStaysInReach() async throws {
        let world = try await makeWorld()
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner
        )
        try await walk(world, to: 10, ordinal: 1, at: Self.minute(1))
        let fall = try await knockOut(world, onLeg: 7, at: Self.minute(2))
        #expect(try await world.journey.state(for: .owner).position == 9)
        #expect(try await world.fights.recoverPile(at: Self.minute(3), for: .owner).remaining == fall.dropped)
    }

    @Test("A fight from before fights kept their leg left its pile where the walk before it ended")
    func pileFromBeforeTheLegWasKept() async throws {
        let world = try await makeWorld()
        try await SQLiteFightStoreTests.farmPurse(
            world.fights, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.minute(0), submittedAt: Self.minute(0), for: .owner
        )
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        try await world.database.writer.write { db in try db.execute(sql: "UPDATE fight SET leg = NULL") }
        try await walk(world, to: 3, ordinal: 2, at: Self.minute(3))
        #expect(try await world.fights.pile(at: Self.minute(3), for: .owner).piles?.map(\.leg) == [8])
    }

    // MARK: Wild encounters

    @Test("A walk says what it met on each leg, the next read says it again, and nothing is written for it")
    func aWalkSaysWhatItMet() async throws {
        let world = try await makeWorld()
        let first = try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        #expect(first.arrivals.filter { $0.wildSpeciesID != nil }.map(\.leg) == [1, 7])
        #expect(try await world.journey.state(for: .owner).recentEncounters == [
            JourneyRecentEncounterPayload(leg: 1, speciesID: "moor_bandit", spendOrdinal: 1),
            JourneyRecentEncounterPayload(leg: 7, speciesID: "moor_bandit", spendOrdinal: 1)
        ])
        #expect(try await SQLiteFightStoreTests.fightRowCount(world.fights) == 0)

        // The second walk meets nothing, and the first one's are not told again.
        try await walk(world, to: 9, ordinal: 2, at: Self.minute(2))
        #expect(try await world.journey.state(for: .owner).recentEncounters == nil)
    }

    @Test("What a walk met and nobody fought is counted once, as the next walk sets off")
    func walkingPastIsCounted() async throws {
        let world = try await makeWorld()
        func bandits(for user: UserID = .owner) async throws -> SpeciesRecordCounts? {
            try await world.fights.records(for: user).first { $0.speciesID == "moor_bandit" }
        }
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        #expect(try await bandits() == nil, "both can still be fought")
        _ = try await fight(world, onLeg: 7, level: 99, seed: 5, at: Self.minute(2), for: .owner)

        // Sent twice, the second walk still leaves only the one on leg 1 behind.
        try await walk(world, to: 9, ordinal: 2, at: Self.minute(3))
        #expect(try await world.journey.spend(
            regionID: "lowlands", toLeg: 9, ordinal: 2, at: Self.minute(4), for: .owner) == .wrongOrdinal)
        let counted = try #require(try await bandits())
        #expect(counted.fought == 1 && counted.walkedPast == 1)
        let bandit = try #require(Compendium.build(records: [counted]).records.first { $0.speciesID == "moor_bandit" })
        #expect(bandit.walkedPast == 1)
        #expect(try await world.fights.openEncounter(for: .owner) == nil)
        #expect(try await bandits(for: try UserID("friend")) == nil)
    }

    @Test("Nobody walks past what was further on than the knock-out that ended the walk")
    func aKnockOutEndsWhatIsMet() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, onLeg: 4, at: Self.minute(2))
        try await walk(world, to: 3, ordinal: 2, at: Self.minute(3))
        let records = try await world.fights.records(for: .owner)
        #expect(records.first { $0.speciesID == "moor_bandit" }?.walkedPast == 1, "the one on leg 1, not the one on leg 7")
        let reeve = try #require(records.first { $0.speciesID == "reeve" })
        #expect(reeve.killedYou == 1 && reeve.walkedPast == 0)
    }

    @Test("The land under a walk is walked land, for the one who walked it, and a knock-out does not undo it")
    func landWalked() async throws {
        let world = try await makeWorld()
        #expect(try await world.journey.walkedBiomes(for: .owner).isEmpty)
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        #expect(try await world.journey.walkedBiomes(for: .owner) == ["lowland_moor"])
        try await knockOut(world, onLeg: 4, at: Self.minute(2))
        #expect(try await world.journey.walkedBiomes(for: .owner) == ["lowland_moor"])
        #expect(try await world.journey.walkedBiomes(for: try UserID("friend")).isEmpty)
    }

    @Test("What is met on a leg takes nothing from what the leg's stop pays")
    func anEncounterAndAStopOnOneLeg() async throws {
        var constants = Journey.Constants.default
        constants.regionWilds["lowlands"]?.encounterPerMille = 1_000
        let world = try await makeWorld(constants: constants)
        let answer = try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        #expect(answer.arrivals.filter { $0.wildSpeciesID != nil }.map(\.leg) == Array(1...7))
        #expect(answer.arrivals.first { $0.leg == 4 }?.outcome?.gather != nil)
        #expect(answer.arrivals.first { $0.leg == 5 }?.outcome?.item != nil)
    }

    // MARK: The log

    @Test("Spend ordinals carry on across a knock-out, and a retried spend is still taken once")
    func ordinalsCarryOn() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        let fallen = try await world.journey.state(for: .owner)
        #expect(fallen.lastSpendOrdinal == 1)

        // The walk before the fall, sent again by a phone that never heard
        // back, now asks for ground ahead of the campfire: still used up.
        for ordinal: Int64 in [1, 3] {
            #expect(try await world.journey.spend(
                regionID: "lowlands", toLeg: 8, ordinal: ordinal, at: Self.minute(3), for: .owner
            ) == .wrongOrdinal)
        }
        #expect(try await world.journey.state(for: .owner) == fallen)

        try await walk(world, to: 4, ordinal: 2, at: Self.minute(4))
        let landed = try await world.journey.state(for: .owner)
        #expect(try await world.journey.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 2, at: Self.minute(5), for: .owner
        ) == .wrongOrdinal)
        #expect(try await world.journey.state(for: .owner) == landed)
        let ordinals = try await world.database.writer.read { db in
            try Int64.fetchAll(db, sql: "SELECT ordinal FROM journey_spend ORDER BY id")
        }
        #expect(ordinals == [1, 2])
    }

    @Test("A knock-out at the very instant of a walk comes after it: the fight is met where the walk ends")
    func atTheSameInstantAsTheWalk() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(1))
        #expect(try await world.journey.state(for: .owner).position == 2)
    }

    @Test("A walk paid for after a knock-out stands, even if the clock stopped or went back between them",
          arguments: [0.0, -0.000_1, -60, -86_400])
    func aLaterWalkStands(clockStep: TimeInterval) async throws {
        let world = try await makeWorld()
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        let fell = Self.minute(10_000)
        try await knockOut(world, at: fell)

        let back = try await walk(world, to: 4, ordinal: 2, at: fell.addingTimeInterval(clockStep))
        #expect(back.arrivals.map(\.leg) == [3, 4])
        let onward = try await walk(world, to: 5, ordinal: 3, at: fell.addingTimeInterval(clockStep))
        #expect(onward.arrivals.map(\.leg) == [5])
    }

    /// Before this rule a walk carried straight on from where the traveller
    /// fell. Its row says where it went, and that still stands: only a
    /// knock-out nobody has walked on from moves anyone back.
    @Test("A fight lost after a walk sends the traveller back, even if the clock stopped or went back between them",
          arguments: [0.0, -0.004, -2.0, -3600.0])
    func aLaterKnockOutStands(clockStep: TimeInterval) async throws {
        let world = try await makeWorld()
        let arrived = Self.minute(60)
        try await walk(world, to: 8, ordinal: 1, at: arrived)
        try await knockOut(world, at: arrived.addingTimeInterval(clockStep))
        #expect(try await world.journey.state(for: .owner).position == 2)

        // The walk back is stamped by the same slow clock, and still stands.
        let back = try await walk(world, to: 4, ordinal: 2, at: arrived.addingTimeInterval(clockStep))
        #expect(back.position == 4)
        #expect(try await world.journey.state(for: .owner).position == 4)
    }

    @Test("Another user's later walk never moves the time a fight is stamped with")
    func aKnockOutIsStampedAfterItsOwnWalksOnly() async throws {
        let neighbour = try UserID("neighbour")
        let world = try await makeWorld(users: [.owner, neighbour])
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(90), for: neighbour)
        try await knockOut(world, at: Self.minute(2))

        let stamped = try await world.database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT submitted_at FROM fight WHERE user_id = 'owner'")
        }
        #expect(stamped == Self.minute(2).timeIntervalSince1970)
    }

    @Test("The road keeps the score at a den and at the boss, and leaves out what was met in the wild and other players")
    func theScoreAtEachStop() async throws {
        let other = try UserID("other-user")
        let world = try await makeWorld(users: [.owner, other])
        for user in [UserID.owner, other] { try await walk(world, to: 11, ordinal: 1, at: Self.minute(1), for: user) }
        #expect(try await world.journey.state(for: .owner).stopRecords == [])

        for minute in 2...4 { try await knockOut(world, onLeg: 8, at: Self.minute(Double(minute))) }
        try await knockOut(world, onLeg: 8, at: Self.minute(5), for: other)
        let won = try await fight(world, onLeg: 8, level: 99, seed: 5, at: Self.minute(6), for: .owner)
        guard case .won = won.outcome else { throw UnexpectedAnswer(answer: "\(won.outcome)") }
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET species_id = 'moor_bandit'")
            // One was met on the open road, and one is from before fights kept their leg.
            try db.execute(sql: "UPDATE fight SET leg = 5 WHERE id = 3")
            try db.execute(sql: "UPDATE fight SET leg = NULL, region_id = NULL WHERE id = 1")
        }
        let anvil = try await fight(world, "anvil", onLeg: 11, level: 1, seed: 8, at: Self.minute(7), for: .owner)
        try #require(anvil.outcome == .knockedOut)

        #expect(try await world.journey.state(for: .owner).stopRecords == [
            JourneyStopRecordPayload(leg: 8, lost: 2, won: 1), JourneyStopRecordPayload(leg: 11, lost: 1, won: 0)
        ])
        #expect(try await world.journey.state(for: other).stopRecords == [JourneyStopRecordPayload(leg: 8, lost: 1, won: 0)])
    }

    @Test("An old knock-out already walked on from moves nobody")
    func alreadyWalkedOnFrom() async throws {
        let world = try await makeWorld()
        try await walk(world, to: 5, ordinal: 1, at: Self.minute(1))
        try await knockOut(world, at: Self.minute(2))
        try await world.database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO journey_spend (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
                VALUES ('owner', 2, 'lowlands', 5, 7, 2, ?)
                """, arguments: [Self.minute(3).timeIntervalSince1970])
        }
        let state = try await world.journey.state(for: .owner)
        #expect(state.position == 7)
        #expect(state.balance == 50 - 5 - 2)
        try await walk(world, to: 8, ordinal: 3, at: Self.minute(4))
    }

    // MARK: Whose, where, and after a restart

    @Test("Another region's walks and rests never move this one, and a knock-out counts only where it happened")
    func anotherRegionNeverLeaksIn() async throws {
        var constants = Journey.Constants.default
        constants.regionLegCounts["other-region"] = constants.regionLegCounts["lowlands"]
        constants.regionNodeKinds["other-region"] = constants.regionNodeKinds["lowlands"]
        constants.regionGatherTables["other-region"] = constants.regionGatherTables["lowlands"]
        let world = try await makeWorld(constants: constants)

        try await walk(world, to: 4, ordinal: 1, at: Self.minute(1))
        let elsewhere = try await walk(world, to: 10, ordinal: 2, at: Self.minute(2), in: "other-region")
        #expect(elsewhere.arrivals.map(\.leg) == Array(1...10), "walked from its own entrance")
        #expect(elsewhere.position == 10)
        #expect(elsewhere.respawnLeg == 9)

        let here = try await world.journey.state(for: .owner)
        #expect(here.position == 4)
        #expect(here.respawnLeg == 2)
        // The purse and the ordinals are the account's, whichever the region.
        #expect(here.balance == 50 - 4 - 10)
        #expect(here.lastSpendOrdinal == 2)

        // A fight is opened in the region the player is in, which is this one.
        try await knockOut(world, at: Self.minute(3))
        #expect(try await world.journey.state(for: .owner).position == 2)
        let onward = try await walk(world, to: 11, ordinal: 3, at: Self.minute(4), in: "other-region")
        #expect(onward.arrivals.map(\.leg) == [11])
        #expect(try await world.journey.state(for: .owner).position == 2)
    }

    @Test("Another user's walks, rests and knock-outs never move this one")
    func anotherUserNeverLeaksIn() async throws {
        let other = try UserID("other-user")
        let world = try await makeWorld(users: [.owner, other])
        try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
        try await walk(world, to: 9, ordinal: 1, at: Self.minute(2), for: other)
        try await walk(world, to: 11, ordinal: 2, at: Self.minute(3), for: other)

        try await knockOut(world, at: Self.minute(4), for: other)
        #expect(try await world.journey.state(for: other).position == 9)
        #expect(try await world.journey.state(for: .owner).position == 8)

        try await knockOut(world, at: Self.minute(5))
        #expect(try await world.journey.state(for: .owner).position == 2)
        #expect(try await world.journey.state(for: other).position == 9)
    }

    @Test("Reopening the database gives the same answer, and the walk carries on from it")
    func reopening() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("journey-knock-out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("ironroad.sqlite").path

        let before: JourneyStatePayload
        do {
            let world = try await makeWorld(database: try IronroadDatabase(path: path))
            try await walk(world, to: 8, ordinal: 1, at: Self.minute(1))
            try await knockOut(world, at: Self.minute(2))
            before = try await world.journey.state(for: .owner)
        }
        #expect(before.position == 2)

        let database = try IronroadDatabase(path: path)
        let journey = SQLiteJourneyStore(database: database)
        #expect(try await journey.state(for: .owner) == before)
        guard case .spent(let back) = try await journey.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 2, at: Self.minute(3), for: .owner
        ) else { throw UnexpectedAnswer(answer: "the walk after reopening was refused") }
        #expect(back.arrivals.map(\.leg) == [3, 4])
        #expect(back.balance == before.balance - 2)
    }

    // MARK: Helpers

    /// A walk that must land, and that the next read must agree with: the
    /// spend's own answer and `GET /journey` are the same fold. It does not
    /// say which leg it was priced from, as an older phone does not.
    @discardableResult
    private func walk(
        _ world: World, to leg: Int, ordinal: Int64, at date: Date,
        in regionID: String = "lowlands", for user: UserID = .owner
    ) async throws -> JourneySpendResponsePayload {
        let result = try await world.journey.spend(
            regionID: regionID, toLeg: leg, ordinal: ordinal, at: date, for: user
        )
        guard case .spent(let response) = result else { throw UnexpectedAnswer(answer: "\(result)") }
        #expect(response.position == leg)
        let read = try await world.journey.state(for: user)
        #expect(read.balance == response.balance)
        #expect(read.lastSpendOrdinal == ordinal)
        if regionID == read.regionID {
            #expect(JourneySpendResponsePayload(state: read, arrivals: response.arrivals) == response)
        }
        return response
    }

    /// Every row the connection has inserted, updated or deleted so far.
    private func rowsEverWritten(_ world: World) async throws -> Int? {
        try await world.database.writer.read { try Int.fetchOne($0, sql: "SELECT total_changes()") }
    }

    /// A real fight the character cannot survive.
    @discardableResult
    private func knockOut(
        _ world: World, onLeg leg: Int? = nil, at date: Date, for user: UserID = .owner
    ) async throws -> FightResultPayload {
        let result = try await fight(world, "reeve", onLeg: leg, level: 1, seed: 8, at: date, for: user)
        try #require(result.outcome == .knockedOut)
        return result
    }

    private func fight(
        _ world: World, _ speciesID: SpeciesID = "moor_bandit", onLeg leg: Int? = nil, level: Int, seed: UInt64,
        fleeing: Bool = false, at date: Date, for user: UserID
    ) async throws -> FightResultPayload {
        guard case .opened(let ticket) = try await world.fights.open(
            speciesID: speciesID, onLeg: leg, levelsBySkill: SQLiteFightStoreTests.uniform(level), seed: seed,
            at: date, for: user
        ) else { throw UnexpectedAnswer(answer: "\(speciesID) did not open") }
        var state = try FightState(input: ticket.input)
        if fleeing { try state.apply(.run) }
        try SQLiteFightStoreTests.fightOn(&state)
        let submission = try await world.fights.finish(
            fightID: ticket.fightID, plays: state.plays,
            fingerprint: try FightEngine.run(input: ticket.input, plays: state.plays).fingerprint(),
            at: date, for: user
        )
        guard case .accepted(let result) = submission else { throw UnexpectedAnswer(answer: "\(submission)") }
        return result
    }

    private func bag(_ world: World) async throws -> [String: Int] {
        let stacks = try await world.fights.bag(for: .owner).stacks
        return Dictionary(uniqueKeysWithValues: stacks.map { ($0.itemID.rawValue, $0.quantity) })
    }

    /// A journey and its fights over one database, with `movePoints` to spend
    /// for each of `users`.
    private func makeWorld(
        database: IronroadDatabase? = nil, movePoints: Int = 50, users: [UserID] = [.owner],
        constants: Journey.Constants = .default, nodeRules: JourneyNodeRules = .default
    ) async throws -> World {
        let database = try database ?? IronroadDatabase.inMemory()
        for user in users {
            try await fund(database, movePoints: movePoints, for: user)
        }
        return World(
            database: database,
            journey: SQLiteJourneyStore(database: database, constants: constants, nodeRules: nodeRules),
            fights: SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        )
    }

    /// One settled workout worth `movePoints`, written directly for the
    /// reason `SQLiteJourneyStoreTests`' own `insertWorkout` documents.
    private func fund(_ database: IronroadDatabase, movePoints: Int, for user: UserID) async throws {
        let workoutID = "w-\(user.rawValue)"
        let endedAt = Self.minute(-60)
        let baseXP = Double(movePoints) * Journey.Constants.default.xpPerMovePoint
        try await database.writer.write { db in
            try claimAward(workoutID: workoutID, kind: .earned, occurredAt: endedAt, in: db, for: user)
            try db.execute(
                sql: """
                    INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                    VALUES (?, 'earned', 'Workout', ?, ?, ?)
                    """,
                arguments: [workoutID, endedAt.timeIntervalSince1970, endedAt.timeIntervalSince1970, user.rawValue]
            )
            try write(
                xpBySkill: [.chest: baseXP], workoutID: workoutID, kind: .earned,
                occurredAt: endedAt, to: db, for: user
            )
            try writeRecoveryEnergyWorkoutDebit(
                RecoveryEnergyWorkoutDebit(
                    workoutID: workoutID, startedAt: nil, occurredAt: endedAt,
                    title: "Workout", cost: 10, formulaVersion: 1
                ),
                pendingXPDeadlineAt: endedAt.addingTimeInterval(86_400), to: db, for: user
            )
            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'applied', pre_workout_balance = 50, tier = 'normal',
                        multiplier_numerator = 1, multiplier_denominator = 1,
                        energy_rules_version = 1, store_instance_id = 'test-store',
                        ledger_revision = 0, workout_cursor = 0, computed_at = ?,
                        evidence_status = 'complete', finalized_at = ?
                    WHERE workout_id = ? AND user_id = ?
                    """,
                arguments: [
                    endedAt.timeIntervalSince1970, endedAt.timeIntervalSince1970, workoutID, user.rawValue
                ]
            )
            try #require(db.changesCount == 1)
        }
    }
}
