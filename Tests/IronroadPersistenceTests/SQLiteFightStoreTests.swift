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
    /// choices and the log, exactly as a phone would.
    static func play(_ ticket: FightTicket) throws -> (choices: [FightChoice], log: FightLog) {
        var state = try FightState(input: ticket.input)
        while !state.isOver {
            try state.apply(.attack(move: 0))
            try #require(state.round < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, choices: state.choices)
        return (state.choices, log)
    }

    @Test("Opening snapshots the inputs and issues the seed")
    func open() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(40), seed: 42,
            at: Self.openedAt, for: .owner
        ))
        #expect(ticket.fightID == 1)
        #expect(ticket.input.seed == 42)
        #expect(ticket.input.speciesID == "moor_bandit")
        #expect(ticket.input.weapon == nil)
        #expect(ticket.input.character == CombatStatistics.project(levelsBySkill: Self.uniform(40)))
        #expect(ticket.input.prayersUnlocked == PrayerRegistry.unlocked(atLevel: 40).map(\.id))
        #expect(ticket.species.id == "moor_bandit")
        #expect(try await store.open(speciesID: "nobody", levelsBySkill: [:], seed: 1, at: Self.openedAt, for: .owner) == nil)
    }

    @Test("A won fight is accepted once, credits its drops, and counts in the records", .disabled("Task 17"))
    func win() async throws {
        let store = try Self.makeStore()
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 5,
            at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        guard case .won(let drops) = played.log.outcome else {
            Issue.record("a maxed character should win"); return
        }
        let submission = try await store.submit(
            fightID: ticket.fightID, choices: played.choices,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        guard case .accepted(let result) = submission else {
            Issue.record("expected acceptance, got \(submission)"); return
        }
        #expect(result.outcome == played.log.outcome)
        #expect(result.fingerprint == (try played.log.fingerprint()))
        #expect(result.kept.isEmpty && result.dropped.isEmpty)
        for drop in drops {
            #expect(result.bag.stacks.contains { $0.itemID == drop.itemID && $0.quantity >= drop.quantity })
        }
        #expect(result.bag.coins == drops.first { $0.itemID == ItemCatalog.coins }?.quantity ?? 0)

        let again = try await store.submit(
            fightID: ticket.fightID, choices: played.choices,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        )
        #expect(again == .rejected(.alreadySubmitted))

        let records = try await store.records(for: .owner)
        let bandit = try #require(records.first { $0.speciesID == "moor_bandit" })
        #expect(bandit.fought == 1 && bandit.killed == 1 && bandit.killedYou == 0)
        #expect(Set(bandit.dropsSeen) == Set(drops.map(\.itemID)))
    }

    @Test("A knock-out keeps three items and drops the rest into the pile", .disabled("Task 17"))
    func knockOut() async throws {
        let store = try Self.makeStore()
        // Earn a purse first, through a real win.
        let first = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 8,
            at: Self.openedAt, for: .owner
        ))
        let firstPlay = try Self.play(first)
        _ = try await store.submit(fightID: first.fightID, choices: firstPlay.choices,
                                   fingerprint: try firstPlay.log.fingerprint(), at: Self.submittedAt, for: .owner)
        let before = try await store.bag(for: .owner)
        #expect(before.coins >= 2)

        let second = try #require(try await store.open(
            speciesID: "reeve", levelsBySkill: Self.uniform(1), seed: 8,
            at: Self.submittedAt, for: .owner
        ))
        let secondPlay = try Self.play(second)
        #expect(secondPlay.log.outcome == .knockedOut)
        let submission = try await store.submit(
            fightID: second.fightID, choices: secondPlay.choices,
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
        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(50), seed: 3,
            at: Self.openedAt, for: .owner
        ))
        let played = try Self.play(ticket)
        #expect(try await store.submit(fightID: 99, choices: played.choices, fingerprint: "0",
                                       at: Self.submittedAt, for: .owner) == .rejected(.notFound))
        #expect(try await store.submit(fightID: ticket.fightID, choices: [.attack(move: 7)], fingerprint: "0",
                                       at: Self.submittedAt, for: .owner) == .rejected(.invalidChoices))
        #expect(try await store.submit(fightID: ticket.fightID, choices: Array(played.choices.dropLast()),
                                       fingerprint: "0", at: Self.submittedAt, for: .owner) == .rejected(.invalidChoices))
        #expect(try await store.submit(fightID: ticket.fightID, choices: played.choices,
                                       fingerprint: "0000000000000000", at: Self.submittedAt, for: .owner)
            == .rejected(.replayMismatch))
        #expect(try await store.submit(fightID: ticket.fightID, choices: played.choices,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt,
                                       for: try UserID("someone_else")) == .rejected(.notFound))
        #expect(try await store.records(for: .owner).isEmpty)
        // Nothing was consumed or closed by the rejections: the correct submission still lands.
        guard case .accepted(let result) = try await store.submit(
            fightID: ticket.fightID, choices: played.choices,
            fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner
        ) else { Issue.record("the correct submission should be accepted after rejections"); return }
        if case .won(let drops) = played.log.outcome {
            let bag = try await store.bag(for: .owner)
            for drop in drops {
                #expect(bag.stacks.contains { $0.itemID == drop.itemID && $0.quantity >= drop.quantity })
            }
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
            let ticket = try #require(try await store.open(
                speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: seed,
                at: Self.openedAt, for: .owner
            ))
            let played = try Self.play(ticket)
            _ = try await store.submit(fightID: ticket.fightID, choices: played.choices,
                                       fingerprint: try played.log.fingerprint(), at: Self.submittedAt, for: .owner)
            breadBefore = try await store.bag(for: .owner).stacks.first { $0.itemID == "bread" }?.quantity ?? 0
            seed += 1
        }
        try #require(breadBefore > 0, "no bread dropped in 200 bandit fights")

        let ticket = try #require(try await store.open(
            speciesID: "moor_bandit", levelsBySkill: Self.uniform(99), seed: 300,
            at: Self.submittedAt, for: .owner
        ))
        #expect(ticket.input.bag.contains { $0.itemID == "bread" })
        var state = try FightState(input: ticket.input)
        try state.apply(.eat("bread"))
        while !state.isOver {
            try state.apply(.attack(move: 0))
            try #require(state.round < 1_000)
        }
        let log = try FightEngine.run(input: ticket.input, choices: state.choices)
        let submission = try await store.submit(
            fightID: ticket.fightID, choices: state.choices,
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
}
