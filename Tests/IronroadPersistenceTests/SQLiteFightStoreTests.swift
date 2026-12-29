import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite fight store")
struct SQLiteFightStoreTests {
    private static let openedAt = Date(timeIntervalSince1970: 1_788_270_000)
    private static let submittedAt = Date(timeIntervalSince1970: 1_788_270_300)

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    static func makeStore() throws -> SQLiteFightStore {
        let database = try IronroadDatabase.inMemory()
        return SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
    }

    /// Plays the ticket attack-only through the real engine and returns the
    /// plays and the log, exactly as a phone would.
    static func play(_ ticket: FightTicket) throws -> (plays: [FightPlay], log: FightLog) {
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        return (state.plays, log)
    }

    /// Wins real fights against a lesser species, seed 1 upward, until the
    /// bag holds more than `minimumUnits` — so a later knock-out is
    /// guaranteed to drop something past what it keeps. Coins used to make
    /// a large purse trivial from a single win (moor_bandit alone rolled
    /// 2–8 of them); now that a submission never credits them to the bag
    /// (coins are retired, but `DropRoll` still rolls the range unchanged —
    /// see `DropRoll.swift`), a single moor_bandit win averages under one
    /// unit of *credited* loot, so this farms as many wins as it takes
    /// instead of a fixed count. Deterministic: the same species and the
    /// same increasing seed sequence always produce the same drops in the
    /// same order, so two calls with the same `minimumUnits` against an
    /// otherwise-empty bag accumulate identical purses (mirrors
    /// `wearRejectionLeavesBagUnchanged`'s own "farm bandits until ...,
    /// through real fights" loop below).
    @discardableResult
    static func farmPurse(
        _ store: SQLiteFightStore, above minimumUnits: Int,
        openedAt: Date, submittedAt: Date, for user: UserID
    ) async throws -> BagPayload {
        var bag = try await store.bag(for: user)
        var seed: UInt64 = 1
        while bag.stacks.reduce(0, { $0 + $1.quantity }) <= minimumUnits {
            try #require(seed < 1_000, "could not farm past \(minimumUnits) units in 1,000 fights")
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed, at: openedAt, for: user
            ))
            let played = try Self.play(ticket)
            _ = try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: submittedAt, for: user)
            bag = try await store.bag(for: user)
            seed += 1
        }
        return bag
    }

    /// Attack when affordable, otherwise end the turn, until the fight is over.
    static func fightOn(_ state: inout FightState) throws {
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 1_000)
        }
    }

    static func fightRowCount(_ store: SQLiteFightStore) async throws -> Int {
        try await store.database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM fight") ?? 0
        }
    }

    @Test("Open-fight knowledge is scoped and changes only after a valid submission")
    func openFightKnowledge() async throws {
        let store = try Self.makeStore()
        let other = try UserID("watch-other")
        #expect(try await store.hasOpenFight(for: .owner) == false)
        let ticket = try #require(try await store.openFresh(speciesID: "moor_bandit",
            levelsBySkill: Self.uniform(40), seed: 42, at: Self.openedAt, for: .owner))
        #expect(try await store.hasOpenFight(for: .owner) == true)
        #expect(try await store.hasOpenFight(for: other) == false)
        let played = try Self.play(ticket)
        _ = try await store.finish(fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
        #expect(try await store.hasOpenFight(for: .owner) == false)
    }

    @Test("Opening snapshots the inputs and issues the seed")
    func open() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42,
            at: Self.openedAt, for: .owner
        ))
        #expect(ticket.fightID == 1)
        #expect(ticket.input.seed == 42)
        #expect(ticket.input.speciesID == "moor_bandit")
        #expect(ticket.input.weapon == nil)
        #expect(ticket.input.character == CombatStatistics.project(levelsBySkill: Self.uniform(40), weapon: nil))
        #expect(ticket.input.prayersUnlocked == PrayerRegistry.unlocked(atLevel: 40, rules: .default).map(\.id))
        #expect(ticket.species.id == "moor_bandit")
        #expect(try await store.open(speciesID: "nobody", levelsBySkill: [:], seed: 1, at: Self.openedAt, for: .owner)
            == .unknownSpecies)
    }

    @Test("A won fight is accepted once, credits its non-coin drops, and counts them in the records")
    func win() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 5,
            at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        guard case .won(let drops) = played.log.outcome else {
            Issue.record("a maxed character should win"); return
        }
        // Coins are retired, but `DropRoll` is unchanged (fingerprint
        // compatibility — see `DropRoll.swift`), so moor_bandit's table
        // (coinsMinimum 2, coinsMaximum 8) still names them in the raw
        // log. This fixture only proves anything if that is still true.
        try #require(drops.contains { $0.itemID == ItemCatalog.coins })
        let nonCoinDrops = drops.filter { $0.itemID != ItemCatalog.coins }

        let submission = try await store.finish(
            fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted(let result) = submission else {
            Issue.record("expected acceptance, got \(submission)"); return
        }
        // The response strips coins from the outcome too, so a client
        // never has anything to render for them.
        #expect(result.outcome == .won(drops: nonCoinDrops))
        #expect(result.fingerprint == (try played.log.fingerprint()))
        #expect(result.kept.isEmpty && result.dropped.isEmpty)
        for drop in nonCoinDrops {
            #expect(result.bag.stacks.contains { $0.itemID == drop.itemID && $0.quantity >= drop.quantity })
        }
        #expect(result.bag.coins == 0)
        #expect(!result.bag.stacks.contains { $0.itemID == ItemCatalog.coins })

        // The fight is over: another way of playing it is refused.
        let again = try await store.finish(
            fightID: ticket.fightID, plays: [.run],
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        #expect(again == .rejected(.alreadySubmitted))

        let records = try await store.records(for: .owner)
        let bandit = try #require(records.first { $0.speciesID == "moor_bandit" })
        #expect(bandit.fought == 1 && bandit.killed == 1 && bandit.killedYou == 0)
        #expect(Set(bandit.dropsSeen) == Set(nonCoinDrops.map(\.itemID)))
        #expect(!bandit.dropsSeen.contains(ItemCatalog.coins))
    }

    @Test("A knock-out keeps three items and drops the rest into the pile")
    func knockOut() async throws {
        let store = try Self.makeStore()
        // Earn a purse first, through real wins.
        let before = try await Self.farmPurse(
            store, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.openedAt, submittedAt: Self.submittedAt, for: .owner
        )

        let second = try #require(try await store.openFresh(
            speciesID: "reeve", levelsBySkill: Self.uniform(1), seed: 8,
            at: Self.submittedAt, for: .owner
        ))
        let secondPlay = try Self.play(second)
        #expect(secondPlay.log.outcome == .knockedOut)
        let submission = try await store.finish(
            fightID: second.fightID, plays: secondPlay.plays,
            fingerprint: try secondPlay.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted(let result) = submission else {
            Issue.record("expected acceptance"); return
        }
        let expected = DeathResolver.resolve(bag: before.stacks, protectItem: false)
        #expect(result.kept == expected.kept)
        #expect(result.dropped == expected.dropped)
        // As a set: a debited stack moves to the end of the bag's order.
        #expect(Set(result.bag.stacks) == Set(expected.kept))

        let pile = try await store.pile(at: Self.submittedAt, for: .owner)
        #expect(pile.fightID == second.fightID)
        #expect(pile.remaining == expected.dropped)

        let records = try await store.records(for: .owner)
        let reeve = try #require(records.first { $0.speciesID == "reeve" })
        #expect(reeve.fought == 1 && reeve.killed == 0 && reeve.killedYou == 1)
    }

    @Test("Bad submissions are rejected and change nothing")
    func rejections() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(50), seed: 3,
            at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        #expect(try await store.finish(fightID: 99, plays: played.plays, fingerprint: "0",
                                       at: Self.submittedAt, for: .owner) == .rejected(.notFound))
        #expect(try await store.finish(fightID: ticket.fightID, plays: [.play(.attack(7))], fingerprint: "0",
                                       at: Self.submittedAt, for: .owner) == .rejected(.invalidPlays))
        #expect(try await store.finish(fightID: ticket.fightID, plays: Array(played.plays.dropLast()),
                                       fingerprint: "0", at: Self.submittedAt, for: .owner) == .rejected(.invalidPlays))
        #expect(try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: "0000000000000000", at: Self.submittedAt, for: .owner)
            == .rejected(.replayMismatch))
        #expect(try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt,
                                       for: try UserID("someone_else")) == .rejected(.notFound))
        #expect(try await store.records(for: .owner).isEmpty)
        // Nothing was consumed or closed by the rejections: the correct submission still lands.
        guard case .accepted(let result) = try await store.finish(
            fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        ) else { Issue.record("the correct submission should be accepted after rejections"); return }
        if case .won(let drops) = played.log.outcome {
            let bag = try await store.bag(for: .owner)
            // Coins are retired: `played.log.outcome` is the phone's own raw
            // log, still including a coins stack (`DropRoll` is unchanged —
            // see `DropRoll.swift`), but `SQLiteFightStore.submit` never
            // credits one to the bag.
            for drop in drops where drop.itemID != ItemCatalog.coins {
                #expect(bag.stacks.contains { $0.itemID == drop.itemID && $0.quantity >= drop.quantity })
            }
            #expect(bag.coins == 0)
            #expect(!bag.stacks.contains { $0.itemID == ItemCatalog.coins })
        }
        #expect(result.fightID == ticket.fightID)
    }

    @Test("Food eaten in a fight is debited from the bag")
    func consumptionIsDebited() async throws {
        let store = try Self.makeStore()
        // Farm bandits through real fights until bread drops.
        var seed: UInt64 = 1
        var breadBefore = 0
        while breadBefore == 0 && seed < 200 {
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            breadBefore = try await store.bag(for: .owner).stacks.first { $0.itemID == "bread" }?.quantity ?? 0
            seed += 1
        }
        try #require(breadBefore > 0, "no bread dropped in 200 bandit fights")

        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 300,
            at: Self.submittedAt, for: .owner
        ))
        #expect(ticket.input.bag.contains { $0.itemID == "bread" })
        var state = try FightState(input: ticket.input)
        try state.apply(.play(.eat("bread")))
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        let submission = try await store.finish(
            fightID: ticket.fightID, plays: state.plays,
            fingerprint: try log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted = submission else { Issue.record("expected acceptance, got \(submission)"); return }
        let breadAfter = try await store.bag(for: .owner).stacks.first { $0.itemID == "bread" }?.quantity ?? 0
        let breadDropped: Int
        if case .won(let drops) = log.outcome {
            breadDropped = drops.first { $0.itemID == "bread" }?.quantity ?? 0
        } else {
            breadDropped = 0
        }
        #expect(breadAfter == breadBefore - 1 + breadDropped)
    }

    @Test("Wearing checks ownership, slot and requirement, and one item per slot")
    func wear() async throws {
        let store = try Self.makeStore()
        // Farm bandits until a weapon drops, through real fights.
        var weapon: ItemID?
        var seed: UInt64 = 1
        while weapon == nil && seed < 200 {
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            if case .won(let drops) = played.log.outcome {
                weapon = drops.map(\.itemID).first { ItemCatalog.item($0)?.kind == .weapon }
            }
            seed += 1
        }
        let owned = try #require(weapon, "no weapon dropped in 200 bandit fights")

        #expect(try await store.wear(itemID: "iron_maul", slot: .weapon, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .notOwned)
        #expect(try await store.wear(itemID: "no_such_thing", slot: .weapon, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .unknownItem)
        #expect(try await store.wear(itemID: owned, slot: .head, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .wrongSlot)
        let requirement = ItemCatalog.item(owned)!.requirement!
        if requirement.level > 1 {
            #expect(try await store.wear(itemID: owned, slot: .weapon, levelsBySkill: [:],
                                         at: Self.submittedAt, for: .owner) == .requirementNotMet(requirement))
        }
        guard case .updated(let worn) = try await store.wear(
            itemID: owned, slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected an update"); return }
        #expect(worn.worn == [WornItemPayload(slot: "weapon", itemID: owned.rawValue)])

        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 500,
            at: Self.submittedAt, for: .owner
        ))
        #expect(ticket.input.weapon == owned)

        guard case .updated(let cleared) = try await store.wear(
            itemID: nil, slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected an update"); return }
        #expect(cleared.worn.isEmpty)
    }

    @Test("Recovering the pile returns what rot has left")
    func recover() async throws {
        let store = try Self.makeStore()
        try await Self.farmPurse(
            store, above: CombatRules.default.keptItemsOnDeath,
            openedAt: Self.openedAt, submittedAt: Self.submittedAt, for: .owner
        )
        let second = try #require(try await store.openFresh(
            speciesID: "reeve", levelsBySkill: Self.uniform(1), seed: 8,
            at: Self.submittedAt, for: .owner
        ))
        let secondPlay = try Self.play(second)
        guard case .accepted(let result) = try await store.finish(
            fightID: second.fightID, plays: secondPlay.plays,
            fingerprint: try secondPlay.log.fingerprint(), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected acceptance"); return }
        try #require(!result.dropped.isEmpty)

        let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * 86_400
        let later = Self.submittedAt.addingTimeInterval(interval)
        let expected = PileRot.remaining(dropped: result.dropped, droppedAt: Self.submittedAt, now: later)
        #expect(try await store.pile(at: later, for: .owner).remaining == expected)

        let bagBefore = try await store.bag(for: .owner)
        let recovered = try await store.recoverPile(at: later, for: .owner)
        #expect(recovered.remaining == expected)
        let bag = try await store.bag(for: .owner)
        for stack in expected {
            let before = bagBefore.stacks.first { $0.itemID == stack.itemID }?.quantity ?? 0
            let after = bag.stacks.first { $0.itemID == stack.itemID }?.quantity ?? 0
            #expect(after == before + stack.quantity)
        }
        #expect(try await store.pile(at: later, for: .owner) == .empty)
        #expect(try await store.recoverPile(at: later, for: .owner) == .empty)
    }

    @Test("A rejected wear after a successful one leaves the bag unchanged")
    func wearRejectionLeavesBagUnchanged() async throws {
        let store = try Self.makeStore()
        // Farm bandits until a weapon drops, through real fights.
        var weapon: ItemID?
        var seed: UInt64 = 1
        while weapon == nil && seed < 200 {
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            if case .won(let drops) = played.log.outcome {
                weapon = drops.map(\.itemID).first { ItemCatalog.item($0)?.kind == .weapon }
            }
            seed += 1
        }
        let owned = try #require(weapon, "no weapon dropped in 200 bandit fights")

        guard case .updated(let worn) = try await store.wear(
            itemID: owned, slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected an update"); return }
        #expect(worn.worn == [WornItemPayload(slot: "weapon", itemID: owned.rawValue)])

        // A rejected wear on the same slot must leave the currently worn
        // item exactly as it was: validation happens before any write.
        // "leather_jerkin" belongs in the .body slot, so targeting .weapon
        // with it is rejected as the wrong slot regardless of ownership.
        #expect(try await store.wear(itemID: "leather_jerkin", slot: .weapon, levelsBySkill: Self.uniform(99),
                                     at: Self.submittedAt, for: .owner) == .wrongSlot)
        #expect(try await store.bag(for: .owner).worn == worn.worn)
    }

    /// Lost at level one, with the plays that lost it.
    private static func fall(
        _ store: SQLiteFightStore
    ) async throws -> (result: FightResultPayload, plays: [FightPlay]) {
        let ticket = try #require(try await store.openFresh(
            speciesID: "reeve", levelsBySkill: uniform(1), seed: 8, at: submittedAt, for: .owner
        ))
        let played = try play(ticket)
        let submission = try await store.finish(
            fightID: ticket.fightID, plays: played.plays, fingerprint: try played.log.fingerprint(),
            at: submittedAt, for: .owner
        )
        guard case .accepted(let result) = submission, result.outcome == .knockedOut else { throw NotLost() }
        return (result, played.plays)
    }

    private struct NotLost: Error {}

    private static func farm(_ store: SQLiteFightStore) async throws -> BagPayload {
        try await farmPurse(store, above: CombatRules.default.keptItemsOnDeath,
                            openedAt: submittedAt, submittedAt: submittedAt, for: .owner)
    }

    @Test("Falling again takes the pile left behind for good, even when nothing new falls")
    func aSecondFallTakesTheFirstPile() async throws {
        let store = try Self.makeStore()
        _ = try await Self.farm(store)
        let first = try await Self.fall(store).result
        try #require(!first.dropped.isEmpty)
        #expect(first.lostForGood == nil)

        // Three things left, so all three are kept and nothing falls.
        let second = try await Self.fall(store).result
        #expect(second.dropped.isEmpty)
        #expect(second.lostForGood == first.dropped)
        #expect(try await store.pile(at: Self.submittedAt, for: .owner) == .empty)

        // Asked for before the second fall, and arriving after it.
        #expect(try await store.recoverPile(at: Self.submittedAt, for: .owner) == .empty)
        #expect(try await Set(store.bag(for: .owner).stacks) == Set(second.kept))
    }

    @Test("There is one pile, the last, and whatever is sent twice or late, everything is in the bag, in the pile or gone")
    func onePileAtATime() async throws {
        let store = try Self.makeStore()
        _ = try await Self.farm(store)
        let first = try await Self.fall(store)
        let carried = try await Self.farm(store)
        let second = try await Self.fall(store)
        try #require(!first.result.dropped.isEmpty && !second.result.dropped.isEmpty)
        #expect(second.result.lostForGood == first.result.dropped)

        let pile = try await store.pile(at: Self.submittedAt, for: .owner)
        #expect(pile.fightID == second.result.fightID)
        #expect(pile.piles?.map(\.fightID) == [second.result.fightID])
        #expect(pile.remaining == second.result.dropped)

        // The first fight's plays arrive again: answered as before, and nothing moves.
        for fall in [first, second, first] {
            let again = try await store.finish(
                fightID: fall.result.fightID, plays: fall.plays, fingerprint: fall.result.fingerprint,
                at: Self.submittedAt, for: .owner
            )
            #expect(again == .accepted(fall.result))
        }
        #expect(try await store.pile(at: Self.submittedAt, for: .owner) == pile)
        #expect(try await Set(store.bag(for: .owner).stacks) == Set(second.result.kept))

        // Fetched, the bag is what it was before the second fall, and no more.
        #expect(try await store.recoverPile(at: Self.submittedAt, for: .owner) == pile)
        #expect(try await store.recoverPile(at: Self.submittedAt, for: .owner) == .empty)
        #expect(try await Set(store.bag(for: .owner).stacks) == Set(carried.stacks))

        // Fetched in time, it is not lost again by the next fall.
        let third = try await Self.fall(store).result
        #expect(third.lostForGood == nil)
        let (nowOnTheRoad, before) = (third.dropped.map(\.quantity), second.result.dropped.map(\.quantity))
        #expect(nowOnTheRoad.reduce(0, +) == before.reduce(0, +))
    }

    @Test("At the Protect Item prayer level a knock-out keeps four items, with nothing lit")
    func protectItemPerk() async throws {
        let store = try Self.makeStore()
        let rules = CombatRules.default
        // Earn a purse through real wins at a high level, then lose at the perk level.
        let before = try await Self.farmPurse(
            store, above: rules.keptItemsOnDeath + rules.protectItemBonus,
            openedAt: Self.openedAt, submittedAt: Self.submittedAt, for: .owner
        )

        var levels = Self.uniform(1)
        levels[.prayer] = rules.protectItemPrayerLevel
        let ticket = try #require(try await store.openFresh(
            speciesID: "reeve", levelsBySkill: levels, seed: 8, at: Self.submittedAt, for: .owner
        ))
        #expect(ticket.input.character.prayer == rules.protectItemPrayerLevel)
        let played = try Self.play(ticket)
        try #require(played.log.outcome == .knockedOut)
        #expect(!played.log.events.contains { if case .prayerLit = $0 { true } else { false } })
        guard case .accepted(let result) = try await store.finish(
            fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected acceptance"); return }
        let expected = DeathResolver.resolve(bag: before.stacks, protectItem: true, rules: rules)
        #expect(result.kept == expected.kept)
        #expect(result.kept.reduce(0) { $0 + $1.quantity } == rules.keptItemsOnDeath + rules.protectItemBonus)
    }

    @Test("A fight opened under retired rules is rejected, not thrown")
    func staleRules() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42,
            at: Self.openedAt, for: .owner
        ))
        // Age the row to a rules version the engine no longer supports.
        try await store.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET rules_version = 1 WHERE id = ?", arguments: [ticket.fightID])
        }
        let played = try Self.play(ticket)
        let submission = try await store.finish(
            fightID: ticket.fightID, plays: played.plays,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        #expect(submission == .rejected(.staleRules))
        #expect(try await store.records(for: .owner).isEmpty)
    }

    @Test("A fled fight writes no drop and no pile row, and leaves the bag untouched")
    func fled() async throws {
        let store = try Self.makeStore()
        // Opens under the default rules (v4): a moor bandit's pursuit rating,
        // 20, is far below a level-99 character's endurance, so the chance
        // caps at 90% and the first `.run` at most seeds succeeds immediately.
        var seed: UInt64 = 1
        var fled: (ticket: FightTicket, plays: [FightPlay], log: FightLog)?
        while fled == nil && seed < 500 {
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            var state = try FightState(input: ticket.input)
            try state.apply(.run)
            if state.isOver, state.outcome == .fled {
                let log = try FightEngine.run(input: ticket.input, plays: state.plays)
                fled = (ticket, state.plays, log)
            } else {
                // Decision 10: the next seed cannot open until this fight ends.
                try Self.fightOn(&state)
                let log = try FightEngine.run(input: ticket.input, plays: state.plays)
                _ = try await store.finish(fightID: ticket.fightID, plays: state.plays,
                                           fingerprint: try log.fingerprint(), at: Self.submittedAt, for: .owner)
            }
            seed += 1
        }
        let result = try #require(fled, "no immediate flee in 500 seeds")

        let bagBefore = try await store.bag(for: .owner)
        let submission = try await store.finish(
            fightID: result.ticket.fightID, plays: result.plays,
            fingerprint: try result.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted(let accepted) = submission else {
            Issue.record("expected acceptance, got \(submission)"); return
        }
        #expect(accepted.outcome == .fled)
        #expect(accepted.kept.isEmpty && accepted.dropped.isEmpty)
        #expect(try await store.bag(for: .owner) == bagBefore)
        #expect(try await store.pile(at: Self.submittedAt, for: .owner) == .empty)

        let records = try await store.records(for: .owner)
        let bandit = try #require(records.first { $0.speciesID == "moor_bandit" })
        #expect(bandit.killed + bandit.killedYou == bandit.fought - 1, "exactly one of the fights was fled")
        #expect(try await store.openEncounter(for: .owner) == nil, "a Flee ends the encounter")
    }

    @Test("Eating more of an item than the bag holds is rejected, and the bag is left exactly as it was")
    func eatMoreThanBagHolds() async throws {
        let store = try Self.makeStore()
        // Farm bandits until bread drops, exactly as `consumptionIsDebited` does.
        var seed: UInt64 = 1
        var breadBefore = 0
        while breadBefore == 0 && seed < 200 {
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            breadBefore = try await store.bag(for: .owner).stacks.first { $0.itemID == "bread" }?.quantity ?? 0
            seed += 1
        }
        try #require(breadBefore > 0, "no bread dropped in 200 bandit fights")

        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 300,
            at: Self.submittedAt, for: .owner
        ))
        try #require(ticket.input.bag.contains { $0.itemID == "bread" })
        var state = try FightState(input: ticket.input)
        try state.apply(.play(.eat("bread")))
        while !state.isOver {
            if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.turn < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)

        // Desync the bag beneath the fight: something else consumed the
        // last loaf between the fight opening and being submitted, so the
        // store's live bag can no longer cover what the plays consume.
        try await store.database.writer.write { db in
            try db.execute(
                sql: "UPDATE bag_item SET quantity = 0 WHERE user_id = ? AND item_id = ?",
                arguments: [UserID.owner.rawValue, "bread"]
            )
        }
        let bagBefore = try await store.bag(for: .owner)
        let submission = try await store.finish(
            fightID: ticket.fightID, plays: state.plays,
            fingerprint: try log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        #expect(submission == .rejected(.invalidPlays))
        #expect(try await store.bag(for: .owner) == bagBefore)
    }

    // Parameterised over the raw time interval, not a `Date`: Swift Testing
    // renders each argument for its case name, and `Date`'s description
    // traps on a non-finite interval on this toolchain — the very crash this
    // test exists to prove the store itself never reaches.
    @Test("A non-finite date is rejected by every date-taking entry point before it touches the store",
          arguments: [Double.infinity, Double.nan])
    func nonFiniteDateIsRejected(interval: Double) async throws {
        let store = try Self.makeStore()
        let date = Date(timeIntervalSince1970: interval)
        await #expect(throws: SQLiteFightStoreError.invalidDate) {
            try await store.open(speciesID: "moor_bandit", levelsBySkill: Self.uniform(1),
                                 seed: 1, at: date, for: .owner)
        }
        await #expect(throws: SQLiteFightStoreError.invalidDate) {
            try await store.finish(fightID: 1, plays: [], fingerprint: "0", at: date, for: .owner)
        }
        await #expect(throws: SQLiteFightStoreError.invalidDate) {
            try await store.wear(itemID: nil, slot: .weapon, levelsBySkill: [:], at: date, for: .owner)
        }
        await #expect(throws: SQLiteFightStoreError.invalidDate) {
            try await store.pile(at: date, for: .owner)
        }
        await #expect(throws: SQLiteFightStoreError.invalidDate) {
            try await store.recoverPile(at: date, for: .owner)
        }
    }

    @Test("A garbage input_json row makes submit throw corruptRow, not decode silently")
    func corruptInputRowThrows() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42,
            at: Self.openedAt, for: .owner
        ))
        try await store.database.writer.write { db in
            try db.execute(
                sql: "UPDATE fight SET input_json = ? WHERE id = ?",
                arguments: ["not json at all", ticket.fightID]
            )
        }
        await #expect(throws: SQLiteFightStoreError.corruptRow(ticket.fightID)) {
            try await store.finish(fightID: ticket.fightID, plays: [], fingerprint: "0",
                                   at: Self.submittedAt, for: .owner)
        }
    }

    // MARK: Open encounters (decision 10)

    @Test("A second open is refused while one is unresolved, and inserts nothing")
    func secondOpenIsRefusedWhileOneIsOpen() async throws {
        let store = try Self.makeStore()
        let first = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42, at: Self.openedAt, for: .owner
        ))
        let second = try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(40), seed: 43, at: Self.submittedAt, for: .owner
        )
        #expect(second == .encounterOpen(first))
        #expect(try await Self.fightRowCount(store) == 1)
        #expect(try await store.open(speciesID: "nobody", levelsBySkill: [:], seed: 1, at: Self.submittedAt,
                                     for: .owner) == .unknownSpecies)
        // Another user's encounters are their own.
        guard case .opened = try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(40), seed: 44, at: Self.submittedAt,
            for: try UserID("someone_else")
        ) else { Issue.record("another user should open freely"); return }
    }

    @Test("Resuming returns the identical seed and board, even after the bag changes beneath it")
    func resumeReturnsSameSeedAndBoard() async throws {
        let store = try Self.makeStore()
        #expect(try await store.openEncounter(for: .owner) == nil)
        try await store.database.writer.write { db in
            try bagAdjust(db, item: "bread", by: 2, at: Self.openedAt, for: .owner)
        }
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42, at: Self.openedAt, for: .owner
        ))
        try #require(ticket.input.bag == [ItemStack(itemID: "bread", quantity: 2)])
        try await store.database.writer.write { db in
            try bagAdjust(db, item: "bread", by: -2, at: Self.submittedAt, for: .owner)
        }
        #expect(try await store.openEncounter(for: .owner) == ticket)
        #expect(try await store.openEncounter(for: try UserID("someone_else")) == nil)
    }

    @Test("An encounter closes only by a win, a death or a Flee; a rejected submission leaves it open")
    func closesOnlyByWinDeathOrFlee() async throws {
        let store = try Self.makeStore()
        let win = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 8, at: Self.openedAt, for: .owner
        ))
        let winPlay = try Self.play(win)
        #expect(try await store.finish(fightID: win.fightID, plays: winPlay.plays, fingerprint: "0000000000000000",
                                       at: Self.submittedAt, for: .owner) == .rejected(.replayMismatch))
        #expect(try await store.openEncounter(for: .owner)?.fightID == win.fightID, "a rejected submission ends nothing")
        #expect(try await store.hasOpenFight(for: .owner) == true)
        guard case .accepted(let won) = try await store.finish(
            fightID: win.fightID, plays: winPlay.plays, fingerprint: try winPlay.log.fingerprint(),
            at: Self.submittedAt, for: .owner
        ) else { Issue.record("expected the win to be accepted"); return }
        guard case .won = won.outcome else { Issue.record("expected a win"); return }
        #expect(try await store.openEncounter(for: .owner) == nil, "a win ends it")

        let death = try #require(try await store.openFresh(
            speciesID: "reeve", levelsBySkill: Self.uniform(1), seed: 8, at: Self.submittedAt, for: .owner
        ))
        let deathPlay = try Self.play(death)
        try #require(deathPlay.log.outcome == .knockedOut)
        _ = try await store.finish(fightID: death.fightID, plays: deathPlay.plays,
                                   fingerprint: try deathPlay.log.fingerprint(), at: Self.submittedAt, for: .owner)
        #expect(try await store.openEncounter(for: .owner) == nil, "a death ends it")
        #expect(try await store.hasOpenFight(for: .owner) == false)
    }

    @Test("An encounter under retired rules neither blocks the next nor reads as open, and closes as abandoned")
    func retiredRulesDoNotBlock() async throws {
        let store = try Self.makeStore()
        let old = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42, at: Self.openedAt, for: .owner
        ))
        try await store.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET rules_version = 1 WHERE id = ?", arguments: [old.fightID])
        }
        #expect(try await store.openEncounter(for: .owner) == nil)
        #expect(try await store.hasOpenFight(for: .owner) == false)

        guard case .opened(let fresh) = try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(40), seed: 43, at: Self.submittedAt, for: .owner
        ) else { Issue.record("a retired encounter must not block the next"); return }
        #expect(try await store.openEncounter(for: .owner) == fresh)
        let (abandonedAt, reason, outcome) = try await store.database.writer.read { db -> (Double?, String?, String?) in
            guard let row = try Row.fetchOne(
                db, sql: "SELECT abandoned_at, abandoned_reason, outcome FROM fight WHERE id = ?",
                arguments: [old.fightID]) else { return (nil, nil, nil) }
            return (row["abandoned_at"] as Double?, row["abandoned_reason"] as String?, row["outcome"] as String?)
        }
        #expect(abandonedAt == Self.submittedAt.timeIntervalSince1970)
        #expect(reason == "rules_retired")
        #expect(outcome == nil, "abandoned, never a death")
        let played = try Self.play(old)
        #expect(try await store.finish(fightID: old.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt,
                                       for: .owner) == .rejected(.staleRules))
    }

    @Test("The preview shows the numbers a fight would use without opening one")
    func previewOpensNothing() async throws {
        let store = try Self.makeStore()
        // A worn weapon, so a preview that read a different weapon from the
        // fight's snapshot would show here.
        try await store.database.writer.write { db in
            try bagAdjust(db, item: "iron_maul", by: 1, at: Self.openedAt, for: .owner)
        }
        guard case .updated = try await store.wear(
            itemID: "iron_maul", slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.openedAt, for: .owner
        ) else { Issue.record("expected the maul to be worn"); return }
        let preview = try #require(try await store.preview(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), for: .owner
        ))
        #expect(preview.species.id == "moor_bandit")
        #expect(preview.character == CombatStatistics.project(levelsBySkill: Self.uniform(40), weapon: "iron_maul"))
        #expect(preview.weapon == "iron_maul")
        #expect(try await Self.fightRowCount(store) == 0)
        #expect(try await store.openEncounter(for: .owner) == nil)
        #expect(try await store.preview(speciesID: "nobody", levelsBySkill: [:], for: .owner) == nil)

        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 7, at: Self.openedAt, for: .owner
        ))
        #expect(ticket.input.character == preview.character)
        #expect(ticket.input.weapon == preview.weapon)
    }

    @Test("A v5 fight snapshots hit points from lifting and the body mass it was opened at; a v4 fight ignores the mass")
    func rulesV5HitPointsSnapshot() async throws {
        let store = try Self.makeStore()
        // Every skill at 50, 120 kg: 20 + floor(4 × 50 × √1.5) = 264.
        let preview = try #require(try await store.preview(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(50), bodyMassKilograms: 120, rules: .v5, for: .owner
        ))
        #expect(preview.character.hitPoints == 264)
        guard case .opened(let ticket) = try await store.open(
            speciesID: "moor_bandit", onLeg: nil, levelsBySkill: Self.uniform(50), bodyMassKilograms: 120, rules: .v5,
            seed: 7, at: Self.openedAt, for: .owner
        ) else { Issue.record("expected a fresh v5 fight"); return }
        #expect(ticket.input.rulesVersion == 5)
        #expect(ticket.input.character.hitPoints == 264)
        #expect(try await store.openEncounter(for: .owner)?.input.character.hitPoints == 264)

        let v4 = try #require(try await store.preview(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(50), bodyMassKilograms: 120, rules: .v4, for: .owner
        ))
        #expect(v4.character.hitPoints == 220)
    }

    @Test("A v3 fight snapshots each attack's figure from the worn weapon and replays under v3; a v2 fight snapshots none")
    func rulesV3Snapshot() async throws {
        var levels = Self.uniform(20)
        levels[.back] = 70
        levels[.shoulders] = 50
        for rules in [CombatRules.v3, .v2] {
            let store = try Self.makeStore()
            try await store.database.writer.write { db in
                try bagAdjust(db, item: "iron_maul", by: 1, at: Self.openedAt, for: .owner)
            }
            guard case .updated = try await store.wear(
                itemID: "iron_maul", slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.openedAt, for: .owner
            ) else { Issue.record("expected the maul to be worn"); return }
            let preview = try #require(try await store.preview(
                speciesID: "moor_bandit", levelsBySkill: levels, rules: rules, for: .owner
            ))
            guard case .opened(let ticket) = try await store.open(
                speciesID: "moor_bandit", levelsBySkill: levels, rules: rules, seed: 11, at: Self.openedAt, for: .owner
            ) else { Issue.record("expected a fresh open under v\(rules.schemaVersion)"); return }
            #expect(ticket.input.rulesVersion == rules.schemaVersion)
            #expect(ticket.input.weapon == "iron_maul")
            #expect(ticket.input.character.maxHitByAttack == (rules == .v3 ? [60, 60] : nil))
            #expect(preview.character == ticket.input.character)

            let played = try Self.play(ticket)
            let submission = try await store.finish(
                fightID: ticket.fightID, plays: played.plays,
                fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
            )
            guard case .accepted = submission else {
                Issue.record("v\(rules.schemaVersion) replay refused: \(submission)"); return
            }
        }
    }

    /// A weapon is only rows in the content file, so a new one is played here
    /// without an edit.
    @Test("Every weapon in the catalogue can be worn into a fight and played to its end")
    func everyWeaponFights() async throws {
        for weapon in ItemCatalog.all where weapon.kind == .weapon {
            let store = try Self.makeStore()
            try await store.database.writer.write { db in
                try bagAdjust(db, item: weapon.id, by: 1, at: Self.openedAt, for: .owner)
            }
            _ = try await store.wear(itemID: weapon.id, slot: .weapon, levelsBySkill: Self.uniform(99), at: Self.openedAt, for: .owner)
            let ticket = try #require(try await store.openFresh(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 7, at: Self.openedAt, for: .owner))
            #expect(ticket.input.weapon == weapon.id)
            #expect(ticket.input.character.maxHitByAttack == weapon.moves.map { _ in 40 }, "\(weapon.id.rawValue)")
            let played = try Self.play(ticket)
            let submission = try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                                    fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            guard case .accepted = submission else {
                Issue.record("\(weapon.id.rawValue): \(submission)")
                continue
            }
        }
    }

    @Test("A snapshot the engine would refuse is never opened, so it cannot block every later fight")
    func unplayableSnapshotIsRefused() async throws {
        let store = try Self.makeStore()
        // A weapon still worn in the bag but gone from the catalogue and the
        // damage table: v3 has no figure for its attacks.
        try await store.database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES (?, 'retired_sword', 1, 'weapon', ?)
                    """,
                arguments: [UserID.owner.rawValue, Self.openedAt.timeIntervalSince1970]
            )
        }
        await #expect(throws: FightOpenError.unplayable(.unknownWeapon("retired_sword"))) {
            try await store.open(speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), rules: .v3,
                                 seed: 3, at: Self.openedAt, for: .owner)
        }
        #expect(try await Self.fightRowCount(store) == 0)
        #expect(try await store.hasOpenFight(for: .owner) == false)
    }

    @Test("An open encounter the server can no longer read neither locks fights out nor throws, and closes as abandoned")
    func unreadableEncounterDoesNotLockOut() async throws {
        let store = try Self.makeStore()
        let old = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42, at: Self.openedAt, for: .owner
        ))
        // The species was renamed or removed from the registry after the
        // encounter opened: its stored input names an id nothing knows.
        let renamed = FightInput(
            character: old.input.character, weapon: old.input.weapon, armourDefence: old.input.armourDefence,
            prayersUnlocked: old.input.prayersUnlocked, bag: old.input.bag, speciesID: "made_up_species",
            seed: old.input.seed, rulesVersion: old.input.rulesVersion
        )
        let renamedJSON = String(decoding: try APIJSONCoding.encode(renamed), as: UTF8.self)
        try await store.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET input_json = ?, species_id = 'made_up_species' WHERE id = ?",
                           arguments: [renamedJSON, old.fightID])
        }
        #expect(try await store.openEncounter(for: .owner) == nil)
        #expect(try await store.hasOpenFight(for: .owner) == false)

        guard case .opened(let fresh) = try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(40), seed: 43, at: Self.submittedAt, for: .owner
        ) else { Issue.record("an unreadable encounter must not block the next"); return }
        #expect(try await store.openEncounter(for: .owner) == fresh)
        let (reason, outcome) = try await store.database.writer.read { db -> (String?, String?) in
            guard let row = try Row.fetchOne(
                db, sql: "SELECT abandoned_reason, outcome FROM fight WHERE id = ?", arguments: [old.fightID]
            ) else { return (nil, nil) }
            return (row["abandoned_reason"] as String?, row["outcome"] as String?)
        }
        #expect(reason == "unreadable")
        #expect(outcome == nil, "abandoned, never a death")
        #expect(try await store.finish(fightID: old.fightID, plays: [.run], fingerprint: "0000000000000000",
                                       at: Self.submittedAt, for: .owner) == .rejected(.abandoned))
    }

    @Test("A fight abandoned before the rule cannot be submitted and counts nowhere")
    func abandonedFightCannotBeSubmitted() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.openFresh(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 5, at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        // What v45 does to every row the pre-rule phone left open.
        try await store.database.writer.write { db in
            try db.execute(
                sql: "UPDATE fight SET abandoned_at = ?, abandoned_reason = 'pre_encounter_rule' WHERE id = ?",
                arguments: [Self.openedAt.timeIntervalSince1970, ticket.fightID]
            )
        }
        #expect(try await store.openEncounter(for: .owner) == nil)
        #expect(try await store.hasOpenFight(for: .owner) == false)
        #expect(try await store.finish(fightID: ticket.fightID, plays: played.plays,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt,
                                       for: .owner) == .rejected(.abandoned))
        #expect(try await store.records(for: .owner).isEmpty)
        #expect(try await store.pile(at: Self.submittedAt, for: .owner) == .empty)
        guard case .opened = try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 6, at: Self.submittedAt, for: .owner
        ) else { Issue.record("an abandoned fight must not block the next"); return }
    }

    // MARK: Prayers by version (decision 31)

    /// One lifting level far above the rest, so that Iron Grip has something to read.
    static func devoutLevels(prayer: Int = 99) -> [Skill: Int] {
        uniform(45).merging([.back: 80, .prayer: prayer]) { $1 }
    }

    static func openFight(
        _ store: SQLiteFightStore, species: SpeciesID = "anvil", levels: [Skill: Int] = devoutLevels(),
        rules: CombatRules, for user: UserID = .owner
    ) async throws -> FightTicket {
        guard case .opened(let ticket) = try await store.open(
            speciesID: species, levelsBySkill: levels, rules: rules, seed: 3, at: openedAt, for: user
        ) else { throw FightError.unfinished }
        return ticket
    }

    /// A phone playing a v6 fight: every prayer that would do something, then
    /// the first attack, then the turn's end.
    static func playEveryPrayer(_ ticket: FightTicket) throws -> (plays: [FightPlay], log: FightLog) {
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            if let prayer = state.hand.first(where: { $0.kind == .chi && state.prayerRefusal($0.id) == nil }) {
                try state.apply(.play(prayer.id))
            } else if state.stamina >= state.attackMoves[0].staminaCost {
                try state.apply(.play(.attack(0)))
            } else {
                try state.apply(.endTurn)
            }
            try #require(state.plays.count < 5_000)
        }
        return (state.plays, try FightEngine.run(input: ticket.input, plays: state.plays))
    }

    @Test("The snapshot holds the prayers of the rules it was opened under, and the figure Iron Grip reads only from v6")
    func prayersInTheSnapshot() async throws {
        for (version, prayers) in [
            (4, ["ward", "strength", "eagle_eye", "steady", "redemption"]),
            (5, ["ward", "strength", "eagle_eye", "steady", "redemption"]),
            (6, ["stone_skin", "iron_grip", "second_wind", "quickening", "temper"])
        ] as [(Int, [PrayerID])] {
            let rules = try #require(CombatRules.supported(schemaVersion: version))
            let input = try await Self.openFight(try Self.makeStore(), rules: rules).input
            #expect(input.prayersUnlocked == prayers, "v\(version)")
            #expect(input.character.highestLifting == (version == 6 ? 80 : nil), "v\(version)")
            let below = try await Self.openFight(
                try Self.makeStore(), levels: Self.devoutLevels(prayer: 49), rules: rules
            ).input
            #expect(below.prayersUnlocked == Array(prayers.prefix(2)), "v\(version)")
        }
    }

    @Test("A phone's v6 fight with every prayer played replays on the server, and a second try is told the same")
    func everyPrayerReplays() async throws {
        let store = try Self.makeStore()
        let ticket = try await Self.openFight(store, species: "pale_hart", rules: .v6)
        let played = try Self.playEveryPrayer(ticket)
        for card in [CardID.prayer("stone_skin"), .prayer("iron_grip"), .prayer("second_wind"), .prayer("quickening")] {
            try #require(played.plays.contains(.play(card)), "the fixture no longer plays \(card)")
        }
        try #require(played.plays.contains { $0 == .play(.temper(.staminaToChi)) || $0 == .play(.temper(.chiToStamina)) })

        // The app closed before it could submit: the same board comes back.
        #expect(try await store.openEncounter(for: .owner) == ticket)
        let fight = PlayedFight(
            fightID: ticket.fightID, plays: played.plays, fingerprint: try played.log.fingerprint()
        )
        let first = try await Self.submit(fight, to: store)
        guard case .accepted(let result) = first else { Issue.record("expected acceptance, got \(first)"); return }
        #expect(result.fingerprint == fight.fingerprint)
        let rows = try await Self.everyRow(store)
        #expect(try await Self.submit(fight, to: store) == first)
        #expect(try await Self.everyRow(store) == rows)
    }

    @Test("A v5 fight still open when the app and the server change is resumed with its switches, and pays once")
    func resumedSwitchesReplay() async throws {
        let store = try Self.makeStore()
        let ticket = try await Self.openFight(store, rules: .v5)
        let resumed = try #require(try await store.openEncounter(for: .owner))
        #expect(resumed == ticket && resumed.input.rulesVersion == 5)
        var state = try FightState(input: resumed.input)
        for prayer in resumed.input.prayersUnlocked { try state.apply(.pray(prayer, lit: true)) }
        try Self.fightOn(&state)
        #expect(state.events.contains { if case .chiDrained(13, _) = $0 { true } else { false } }, "all five drain")

        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        let fight = PlayedFight(fightID: ticket.fightID, plays: state.plays, fingerprint: try log.fingerprint())
        let first = try await Self.submit(fight, to: store)
        guard case .accepted = first else { Issue.record("expected acceptance, got \(first)"); return }
        let rows = try await Self.everyRow(store)
        #expect(try await Self.submit(fight, to: store) == first)
        #expect(try await Self.everyRow(store) == rows)
    }

    /// Each list goes wrong at its last play, so it is that play the server refuses.
    @Test("A phone that plays a prayer it may not is refused, is paid nothing, and can still submit the real fight")
    func dishonestPrayers() async throws {
        let stoneSkin = FightPlay.play(.prayer("stone_skin")), quickening = FightPlay.play(.prayer("quickening"))
        let ironGrip = FightPlay.play(.prayer("iron_grip"))
        let cheats: [(rules: CombatRules, prayer: Int, plays: [FightPlay], error: FightError)] = [
            // Locked.
            (.v6, 34, [ironGrip], .cardNotInHand(.prayer("iron_grip"))),
            (.v6, 69, [ironGrip, .play(.temper(.staminaToChi))], .cardNotInHand(.temper(.staminaToChi))),
            // Useless: no heavy move is coming, and nothing is missing.
            (.v6, 99, [stoneSkin], .prayerUseless("stone_skin")),
            (.v6, 99, [.play(.prayer("second_wind"))], .prayerUseless("second_wind")),
            // Prayer 60 holds 34 Chi: four Quickenings and two over.
            (.v6, 60, Array(repeating: [quickening, .endTurn, .endTurn], count: 4).flatMap { $0 } + [quickening],
             .chiUnaffordable("quickening")),
            // Twice in a turn, and twice for one enemy move.
            (.v6, 99, [ironGrip, .play(.temper(.staminaToChi)), .play(.temper(.chiToStamina))], .prayerUseless("temper")),
            (.v6, 99, [quickening, quickening], .prayerUseless("quickening")),
            (.v6, 99, [quickening, .endTurn, quickening], .prayerUseless("quickening")),
            // The other version's prayers.
            (.v6, 99, [.pray("ward", lit: true)], .prayerLocked("ward")),
            (.v6, 99, [.pray("stone_skin", lit: true)], .prayerLocked("stone_skin")),
            (.v5, 99, [ironGrip], .cardNotInHand(.prayer("iron_grip"))),
            (.v5, 99, [.pray("iron_grip", lit: true)], .prayerLocked("iron_grip"))
        ]
        for (index, cheat) in cheats.enumerated() {
            let store = try Self.makeStore()
            let ticket = try await Self.openFight(store, levels: Self.devoutLevels(prayer: cheat.prayer), rules: cheat.rules)
            #expect(throws: cheat.error, "\(index)") { try FightEngine.run(input: ticket.input, plays: cheat.plays) }

            // Carried on to an ending, as a phone would have to for it to pay.
            var state = try FightState(input: ticket.input)
            for play in cheat.plays.dropLast() { try state.apply(play) }
            try Self.fightOn(&state)
            let honest = PlayedFight(fightID: ticket.fightID, plays: state.plays, fingerprint: try FightEngine.run(
                input: ticket.input, plays: state.plays).fingerprint())
            var plays = state.plays
            plays.insert(try #require(cheat.plays.last), at: cheat.plays.count - 1)

            let before = try await Self.everyRow(store)
            let refused = try await Self.submit(
                PlayedFight(fightID: ticket.fightID, plays: plays, fingerprint: honest.fingerprint), to: store)
            #expect(refused == .rejected(.invalidPlays), "\(index)")
            #expect(try await Self.everyRow(store) == before, "\(index)")
            // Nor after the fight has ended.
            let late = try await Self.submit(PlayedFight(
                fightID: ticket.fightID, plays: honest.plays + [ironGrip], fingerprint: honest.fingerprint), to: store)
            #expect(late == .rejected(.invalidPlays), "\(index)")
            #expect(try await Self.everyRow(store) == before, "\(index)")
            guard case .accepted = try await Self.submit(honest, to: store) else {
                Issue.record("\(index): the real fight was refused"); continue
            }
        }
    }

    @Test("Two players' prayers are their own: each snapshot reads its player's level, and neither can submit the other's fight")
    func prayersOfTwoPlayers() async throws {
        let store = try Self.makeStore()
        let other = try UserID("second-player")
        let mine = try await Self.openFight(store, rules: .v6)
        let theirs = try await Self.openFight(store, levels: Self.devoutLevels(prayer: 20), rules: .v6, for: other)
        #expect(mine.input.prayersUnlocked.count == 5)
        #expect(theirs.input.prayersUnlocked == ["stone_skin"])

        let played = try Self.playEveryPrayer(mine)
        let before = try await Self.everyRow(store)
        #expect(try await store.finish(
            fightID: mine.fightID, plays: played.plays, fingerprint: try played.log.fingerprint(),
            at: Self.submittedAt, for: other
        ) == .rejected(.notFound))
        // Nor do the owner's plays pass on the other player's own fight, which has one prayer.
        #expect(try await store.finish(
            fightID: theirs.fightID, plays: played.plays, fingerprint: try played.log.fingerprint(),
            at: Self.submittedAt, for: other
        ) == .rejected(.invalidPlays))
        #expect(try await Self.everyRow(store) == before)
        guard case .accepted = try await store.finish(
            fightID: mine.fightID, plays: played.plays, fingerprint: try played.log.fingerprint(),
            at: Self.submittedAt, for: .owner
        ) else { Issue.record("the owner's own fight was refused"); return }
        #expect(try await store.openEncounter(for: other) == theirs)
        #expect(try await store.openEncounter(for: .owner) == nil)
    }

    // MARK: The same submission again (`qa-session-recovery`)

    enum Ending: CaseIterable, Sendable {
        case won, knockedOut, fled
    }

    struct PlayedFight {
        let fightID: Int64
        let plays: [FightPlay]
        let fingerprint: String
    }

    /// Opens a fight over a bag of six loaves and plays it to `ending`, all but
    /// sending the end, so that paying it twice would show: the win eats a loaf
    /// and drops loot, and the knock-out leaves three loaves on the ground.
    static func playFight(to ending: Ending, in store: SQLiteFightStore) async throws -> PlayedFight {
        try await store.database.writer.write { db in
            try bagAdjust(db, item: "bread", by: 6, at: openedAt, for: .owner)
        }
        let (species, level): (SpeciesID, Int) = ending == .knockedOut ? ("reeve", 1) : ("moor_bandit", 99)
        let ticket = try #require(try await store.openFresh(
            speciesID: species, levelsBySkill: uniform(level), seed: 8, at: openedAt, for: .owner
        ))
        var state = try FightState(input: ticket.input)
        switch ending {
        case .won: try state.apply(.play(.eat("bread")))
        case .knockedOut: break
        case .fled: try state.apply(.run)
        }
        try fightOn(&state)
        let log = try FightEngine.run(input: ticket.input, plays: state.plays)
        switch (ending, log.outcome) {
        case (.won, .won(let drops)): try #require(drops.contains { $0.itemID != ItemCatalog.coins })
        case (.knockedOut, .knockedOut), (.fled, .fled): break
        default: Issue.record("the fixture no longer ends as \(ending): \(log.outcome)")
        }
        #expect(try await store.keepPlays(fightID: ticket.fightID, plays: state.plays, at: openedAt, for: .owner)
            == .kept(state.plays))
        return PlayedFight(fightID: ticket.fightID, plays: state.plays, fingerprint: try log.fingerprint())
    }

    static func submit(
        _ fight: PlayedFight, to store: SQLiteFightStore, at date: Date = submittedAt
    ) async throws -> FightSubmission {
        try await store.finish(
            fightID: fight.fightID, plays: fight.plays, fingerprint: fight.fingerprint, at: date, for: .owner)
    }

    private static func everyRow(_ store: SQLiteFightStore) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await store.database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
    }

    @Test("The same submission again is told exactly what the first was, and pays, drops and counts nothing",
          arguments: Ending.allCases)
    func repeatedSubmission(ending: Ending) async throws {
        let store = try Self.makeStore()
        let fight = try await Self.playFight(to: ending, in: store)
        let first = try await Self.submit(fight, to: store)
        guard case .accepted(let result) = first else { Issue.record("expected acceptance, got \(first)"); return }
        // Something else reaches the bag before the retry does: the answer is
        // still the first one, and the bag keeps what it has gained since.
        try await store.database.writer.write { db in
            try bagAdjust(db, item: "stew", by: 1, at: Self.submittedAt, for: .owner)
        }
        let before = try await Self.everyRow(store)

        let again = try await Self.submit(fight, to: store, at: Self.submittedAt.addingTimeInterval(60))
        guard case .accepted(let repeated) = again else { Issue.record("expected the result, got \(again)"); return }
        #expect(try APIJSONCoding.encode(repeated) == APIJSONCoding.encode(result))
        #expect(try await Self.everyRow(store) == before)
    }

    @Test("Other plays, another fingerprint or another player never get a finished fight's result")
    func differentSubmissionIsRefused() async throws {
        let store = try Self.makeStore()
        let fight = try await Self.playFight(to: .won, in: store)
        guard case .accepted = try await Self.submit(fight, to: store) else {
            Issue.record("expected acceptance"); return
        }
        let before = try await Self.everyRow(store)

        let fewerPlays = PlayedFight(
            fightID: fight.fightID, plays: fight.plays.dropLast(), fingerprint: fight.fingerprint)
        #expect(try await Self.submit(fewerPlays, to: store) == .rejected(.alreadySubmitted))
        let otherLog = PlayedFight(fightID: fight.fightID, plays: fight.plays, fingerprint: "0000000000000000")
        #expect(try await Self.submit(otherLog, to: store) == .rejected(.alreadySubmitted))
        #expect(try await store.finish(
            fightID: fight.fightID, plays: fight.plays, fingerprint: fight.fingerprint, at: Self.submittedAt,
            for: try UserID("someone_else")) == .rejected(.notFound))
        #expect(try await Self.everyRow(store) == before)
    }

    @Test("Rules retired between the two tries do not lose the result")
    func repeatOutlivesItsRules() async throws {
        let store = try Self.makeStore()
        let fight = try await Self.playFight(to: .knockedOut, in: store)
        let first = try await Self.submit(fight, to: store)
        guard case .accepted = first else { Issue.record("expected acceptance, got \(first)"); return }
        try await store.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET rules_version = 1 WHERE id = ?", arguments: [fight.fightID])
        }
        #expect(try await Self.submit(fight, to: store) == first)
    }

    @Test("A fight accepted before results were kept, or whose result no longer reads, is refused and never throws",
          arguments: [nil, "not json"] as [String?])
    func repeatWithoutAReadableResult(stored: String?) async throws {
        let store = try Self.makeStore()
        let fight = try await Self.playFight(to: .won, in: store)
        guard case .accepted = try await Self.submit(fight, to: store) else {
            Issue.record("expected acceptance"); return
        }
        try await store.database.writer.write { db in
            try db.execute(sql: "UPDATE fight SET result_json = ? WHERE id = ?", arguments: [stored, fight.fightID])
        }
        #expect(try await Self.submit(fight, to: store) == .rejected(.alreadySubmitted))
    }

    @Test("A result that cannot be stored pays nothing and leaves the encounter open for the same submission")
    func unstoredResultPaysNothing() async throws {
        let store = try Self.makeStore()
        let fight = try await Self.playFight(to: .knockedOut, in: store)
        let before = try await Self.everyRow(store)
        try await store.database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER refuse_result BEFORE UPDATE ON fight WHEN NEW.result_json IS NOT NULL
                BEGIN SELECT RAISE(ABORT, 'fixture result failure'); END
                """)
        }
        let failure = await #expect(throws: DatabaseError.self) { try await Self.submit(fight, to: store) }
        #expect(failure?.message == "fixture result failure")
        #expect(try await Self.everyRow(store) == before)

        try await store.database.writer.write { db in try db.execute(sql: "DROP TRIGGER refuse_result") }
        guard case .accepted = try await Self.submit(fight, to: store) else {
            Issue.record("the same submission should land once the failure clears"); return
        }
    }

    @Test("Two identical submissions at once pay once and hear the same result")
    func simultaneousSubmissions() async throws {
        let store = try Self.makeStore()
        let fight = try await Self.playFight(to: .won, in: store)
        async let one = Self.submit(fight, to: store)
        async let other = Self.submit(fight, to: store)
        let answers = try await [one, other]
        #expect(answers[0] == answers[1])
        guard case .accepted(let result) = answers[0] else { Issue.record("expected acceptance, got \(answers)"); return }
        #expect(try await store.bag(for: .owner) == result.bag)
        #expect(result.bag.stacks.first { $0.itemID == "bread" }?.quantity == 5)
    }
}

extension SQLiteFightStore {
    /// Sends the plays and then the end, as a phone does.
    func finish(
        fightID: Int64, plays: [FightPlay], fingerprint: String, at date: Date, for user: UserID
    ) async throws -> FightSubmission {
        switch try await keepPlays(fightID: fightID, plays: plays, at: date, for: user) {
        case .kept, .rejected(.alreadySubmitted):
            return try await submit(fightID: fightID, plays: plays, fingerprint: fingerprint, at: date, for: user)
        case .rejected(let rejection):
            return .rejected(rejection)
        }
    }
}

extension SQLiteFightStore {
    /// The fresh ticket, or nil when the open was refused. Every test that
    /// opens more than one fight resolves each before opening the next.
    func openFresh(
        speciesID: SpeciesID, levelsBySkill: [Skill: Int], seed: UInt64, at date: Date, for user: UserID
    ) async throws -> FightTicket? {
        guard case .opened(let ticket) = try await open(
            speciesID: speciesID, levelsBySkill: levelsBySkill, seed: seed, at: date, for: user
        ) else { return nil }
        return ticket
    }
}
