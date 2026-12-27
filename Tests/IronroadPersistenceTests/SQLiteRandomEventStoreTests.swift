import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Roadwarden event persistence")
struct SQLiteRandomEventStoreTests {
    private let now = Date(timeIntervalSince1970: 1_788_270_000)
    private let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
    private func award(_ suffix: Int, at date: Date) -> DerivedAwardRequest {
        DerivedAwardRequest(awardID: String(format: "derived-00000000-0000-4000-8000-%012d", suffix),
            source: source.id, skill: .endurance, xp: 1_000, occurredAt: date, formulaVersion: 1)
    }
    private var certainRules: RandomEventRules {
        RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)
    }

    @Test("Server and phone capability gates both precede arrival")
    func capabilityGates() async throws {
        let database = try IronroadDatabase.inMemory()
        let disabled = SQLiteRandomEventStore(database: database)
        #expect(try await disabled.events(at: now, for: .owner).enabled == false)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        _ = try await derived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        let events = SQLiteRandomEventStore(database: database, enabled: true)
        #expect(try await events.events(at: now, for: .owner).active == nil)
        try await events.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        _ = try await derived.record(award(2, at: now.addingTimeInterval(60)), source: source,
            receivedAt: now.addingTimeInterval(60), for: .owner)
        let event = try #require(try await events.events(at: now.addingTimeInterval(60), for: .owner).active)
        #expect(event.visitorID == .roadwarden)
        #expect(event.params.skill == .endurance)
        _ = try await derived.record(award(3, at: now.addingTimeInterval(120)), source: source,
            receivedAt: now.addingTimeInterval(120), for: .owner)
        #expect(try await events.events(at: now.addingTimeInterval(120), for: .owner).active?.id == event.id)
    }

    @Test("Attestation requires a later recorded award and pays once across retries")
    func attestedCompletion() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        _ = try await derived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        let event = try #require(try await store.events(at: now, for: .owner).active)
        let finish = now.addingTimeInterval(3_600)
        let request = RandomEventCompletionRequest(awardID: award(2, at: finish).awardID,
            startedAt: now.addingTimeInterval(1), endedAt: finish, formulaVersion: 1, satisfied: true)
        await #expect(throws: RandomEventStoreError.invalidEvidence) {
            try await store.complete(eventID: event.id, request: request, at: finish, for: .owner)
        }
        _ = try await derived.record(award(2, at: finish), source: source, receivedAt: finish, for: .owner)
        // Ordinary drops may already be opened or still unopened; event grants
        // must never change either bundle state or its quantities.
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO session_drop(user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                VALUES (?, ?, ?, 1, 0, 1, ?, NULL)
                """, arguments: [UserID.owner.rawValue, request.awardID, event.lampGrade.itemID.rawValue,
                                   finish.timeIntervalSince1970])
        }
        let receipt = try await store.complete(eventID: event.id, request: request, at: finish, for: .owner)
        #expect(receipt.duplicate == false)
        let ordinary = try await SQLiteSessionDropStore(database: database).list(for: .owner)
        #expect(ordinary.bundles.first?.state == .unopened)
        #expect(ordinary.bundles.first?.items.first?.quantity == 1)
        #expect(try await store.complete(eventID: event.id, request: request, at: finish, for: .owner).duplicate)
        let changed = RandomEventCompletionRequest(awardID: request.awardID,
            startedAt: now.addingTimeInterval(2), endedAt: finish, formulaVersion: 1, satisfied: true)
        await #expect(throws: RandomEventStoreError.conflict) {
            try await store.complete(eventID: event.id, request: changed, at: finish, for: .owner)
        }
        let rewardCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT SUM(quantity) FROM random_event_reward WHERE event_id = ?", arguments: [event.id])
        }
        #expect(rewardCount == 2)
        let bagCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT SUM(quantity) FROM bag_item WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(bagCount == 2)
        #expect(receipt.rewardTransactionID == "event:\(event.id):reward")
        #expect(try await store.events(at: finish, for: .owner).completed.count == 1)
    }

    @Test("Own trigger, backdated, expired and cross-user claims cannot pay")
    func invalidChronology() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        let trigger = award(1, at: now)
        _ = try await derived.record(trigger, source: source, receivedAt: now, for: .owner)
        let event = try #require(try await store.events(at: now, for: .owner).active)
        let own = RandomEventCompletionRequest(awardID: trigger.awardID,
            startedAt: now.addingTimeInterval(-60), endedAt: now, formulaVersion: 1, satisfied: true)
        await #expect(throws: RandomEventStoreError.invalidEvidence) {
            try await store.complete(eventID: event.id, request: own, at: now, for: .owner)
        }
        let other = try UserID("another-account")
        await #expect(throws: RandomEventStoreError.notFound) {
            try await store.complete(eventID: event.id, request: own, at: now, for: other)
        }
        let departed = try await store.events(at: now.addingTimeInterval(15 * 86_400), for: .owner)
        #expect(departed.active == nil)
        // Departure stops being invisible (Ollie, 2026-09-24): the unfinished
        // visit is exposed once, in its own bucket, so a farewell can show.
        #expect(departed.departed.map(\.id) == [event.id])
        #expect(departed.completed.isEmpty)
        let count = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop") }
        #expect(count == 0)
    }
    @Test("A departed visit stays hidden while its path's capability is off, the same as an active one (PR #168 review, 2026-09-24)")
    func departedRespectsTheSameGateAsActive() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        _ = try await derived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        let event = try #require(try await store.events(at: now, for: .owner).active)
        let departsAt = now.addingTimeInterval(15 * 86_400)
        #expect(try await store.events(at: departsAt, for: .owner).departed.map(\.id) == [event.id])

        // The server-level gate goes off: an active visit already reads
        // `enabled == false`/`active == nil` in that state, and a departed
        // one must read just as invisible, not leak through unfiltered.
        let gateOff = SQLiteRandomEventStore(database: database, enabled: false)
        #expect(try await gateOff.events(at: departsAt, for: .owner).departed.isEmpty)

        // The player's own device capability goes off instead: same result.
        try await store.setCapability(.init(roadwardenHealth: false), at: departsAt, for: .owner)
        #expect(try await store.events(at: departsAt, for: .owner).departed.isEmpty)
    }

    @Test("Expired, false and unsupported proofs cannot grant, while a valid offline proof can")
    func evidenceWindowAndVersion() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        _ = try await derived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        let event = try #require(try await store.events(at: now, for: .owner).active)
        let finish = now.addingTimeInterval(3_600)
        _ = try await derived.record(award(2, at: finish), source: source, receivedAt: finish, for: .owner)
        for proof in [
            RandomEventCompletionRequest(awardID: award(2, at: finish).awardID,
                startedAt: now.addingTimeInterval(1), endedAt: finish, formulaVersion: 2),
            RandomEventCompletionRequest(awardID: award(2, at: finish).awardID,
                startedAt: now.addingTimeInterval(1), endedAt: finish, satisfied: false),
            RandomEventCompletionRequest(awardID: award(2, at: finish).awardID,
                startedAt: now.addingTimeInterval(-1), endedAt: finish),
            RandomEventCompletionRequest(awardID: award(2, at: finish).awardID,
                startedAt: now.addingTimeInterval(1), endedAt: event.departsAt!)
        ] {
            await #expect(throws: RandomEventStoreError.invalidEvidence) {
                try await store.complete(eventID: event.id, request: proof, at: event.departsAt!, for: .owner)
            }
        }
        let valid = RandomEventCompletionRequest(awardID: award(2, at: finish).awardID,
            startedAt: now.addingTimeInterval(1), endedAt: finish)
        let delayed = event.departsAt!.addingTimeInterval(86_400)
        #expect(try await store.complete(eventID: event.id, request: valid, at: delayed, for: .owner).duplicate == false)
        // Completed after its own departure window: no farewell, it is a
        // completion, not a departure.
        let afterCompletion = try await store.events(at: delayed, for: .owner)
        #expect(afterCompletion.departed.isEmpty)
        #expect(afterCompletion.completed.map(\.id) == [event.id])
        let replacement = SQLiteRandomEventStore(database: database, enabled: true)
        #expect(try await replacement.complete(eventID: event.id, request: valid, at: delayed, for: .owner).duplicate)
        // Completing a visit must not introduce a fake workout into future replay.
        _ = try await derived.record(award(3, at: delayed), source: source, receivedAt: delayed, for: .owner)
        let historyCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_log")
        }
        #expect(historyCount == 3)
    }

    @Test("The global gate stays off after device opt-in and recorded award replay never redraws")
    func globalAndDuplicateGates() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        let disabledDerived = SQLiteDerivedAwardStore(database: database, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        _ = try await disabledDerived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        #expect(try await store.events(at: now, for: .owner).active == nil)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        // Replaying the same previously-recorded source cannot invent an arrival.
        _ = try await derived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        #expect(try await store.events(at: now, for: .owner).active == nil)
        let next = now.addingTimeInterval(60)
        _ = try await derived.record(award(2, at: next), source: source, receivedAt: next, for: .owner)
        let event = try #require(try await store.events(at: next, for: .owner).active)
        _ = try await derived.record(award(2, at: next), source: source, receivedAt: next, for: .owner)
        #expect(try await store.events(at: next, for: .owner).active?.id == event.id)
    }

    /// A visit that arrived at `now`, and a recorded run an hour later that completes it.
    private func visit(in database: IronroadDatabase, for user: UserID = .owner,
                       awards: (Int, Int) = (1, 2)) async throws -> (event: RandomEventPayload, proof: RandomEventCompletionRequest) {
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: user)
        _ = try await derived.record(award(awards.0, at: now), source: source, receivedAt: now, for: user)
        let event = try #require(try await store.events(at: now, for: user).active)
        let finish = now.addingTimeInterval(3_600)
        _ = try await derived.record(award(awards.1, at: finish), source: source, receivedAt: finish, for: user)
        return (event, RandomEventCompletionRequest(awardID: award(awards.1, at: finish).awardID,
                                                    startedAt: now.addingTimeInterval(1), endedAt: finish))
    }

    @Test("A reward is marked seen once, for every device, and keeps its first time")
    func aRewardIsMarkedSeenOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let (event, proof) = try await visit(in: database)
        let completed = now.addingTimeInterval(4_000), opened = now.addingTimeInterval(5_000)
        _ = try await store.complete(eventID: event.id, request: proof, at: completed, for: .owner)
        let unopened = try await store.events(at: completed, for: .owner)
        #expect(unopened.completed.map(\.seenAt) == [nil])
        // An unopened reward reads exactly as it did before there was a mark.
        #expect(!String(decoding: try APIJSONCoding.encode(unopened), as: UTF8.self).contains("seenAt"))

        // It is a reward now, so a farewell cannot mark it.
        #expect(try await store.markSeen(eventID: event.id, rewarded: false, at: opened, for: .owner)
            == RandomEventSeenReceipt(eventID: event.id, seenAt: nil))
        #expect(try await store.markSeen(eventID: event.id, rewarded: true, at: opened, for: .owner)
            == RandomEventSeenReceipt(eventID: event.id, seenAt: opened))
        #expect(try await store.markSeen(eventID: event.id, rewarded: true, at: opened.addingTimeInterval(60), for: .owner)
            == RandomEventSeenReceipt(eventID: event.id, seenAt: opened))

        let read = try await store.events(at: opened.addingTimeInterval(120), for: .owner)
        #expect(read.completed.map(\.seenAt) == [opened])
        let wire = try APIJSONCoding.decode(RandomEventsPayload.self, from: APIJSONCoding.encode(read))
        #expect(wire.completed.first?.seenAt == opened)

        // The reward was granted, so it can be marked after visitors are switched off.
        let switchedOff = SQLiteRandomEventStore(database: database, enabled: false)
        #expect(try await switchedOff.markSeen(eventID: event.id, rewarded: true, at: opened, for: .owner).seenAt == opened)
    }

    @Test("A visit still under way has nothing to have seen")
    func aLiveVisitIsNotMarkedSeen() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let (event, _) = try await visit(in: database)
        for rewarded in [true, false] {
            #expect(try await store.markSeen(eventID: event.id, rewarded: rewarded, at: now.addingTimeInterval(60), for: .owner)
                == RandomEventSeenReceipt(eventID: event.id, seenAt: nil))
        }
        #expect(try await store.events(at: now.addingTimeInterval(120), for: .owner).active?.seenAt == nil)
    }

    @Test("A farewell already said never hides a reward that lands late")
    func aLateRewardClearsTheFarewell() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let (event, proof) = try await visit(in: database)
        let left = try #require(event.departsAt).addingTimeInterval(60)
        #expect(try await store.markSeen(eventID: event.id, rewarded: true, at: left, for: .owner).seenAt == nil)
        #expect(try await store.markSeen(eventID: event.id, rewarded: false, at: left, for: .owner).seenAt == left)
        #expect(try await store.events(at: left, for: .owner).departed.map(\.seenAt) == [left])

        _ = try await store.complete(eventID: event.id, request: proof, at: left.addingTimeInterval(60), for: .owner)
        #expect(try await store.events(at: left.addingTimeInterval(60), for: .owner).completed.map(\.seenAt) == [nil])
        let opened = left.addingTimeInterval(120)
        #expect(try await store.markSeen(eventID: event.id, rewarded: true, at: opened, for: .owner).seenAt == opened)
    }

    @Test("Another player's visit cannot be marked, and neither can one that never was")
    func onlyThePlayersOwnVisitIsMarked() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let (event, proof) = try await visit(in: database)
        _ = try await store.complete(eventID: event.id, request: proof, at: now.addingTimeInterval(4_000), for: .owner)
        for (id, user) in [(event.id, try UserID("another-account")), (event.id + 1, .owner)] {
            await #expect(throws: RandomEventStoreError.notFound) {
                try await store.markSeen(eventID: id, rewarded: true, at: now.addingTimeInterval(5_000), for: user)
            }
        }
        #expect(try await store.events(at: now.addingTimeInterval(5_000), for: .owner).completed.map(\.seenAt) == [nil])
    }

    @Test("A late older completion cannot award a cosmetic twice across two frozen visits")
    func lateVisitsAwardCosmeticOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, enabled: true)
        let derived = SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: certainRules, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        try await store.setCapability(.init(roadwardenHealth: true), at: now, for: .owner)
        _ = try await derived.record(award(1, at: now), source: source, receivedAt: now, for: .owner)
        let first = try #require(try await store.events(at: now, for: .owner).active)
        let firstEnd = now.addingTimeInterval(3_600)
        _ = try await derived.record(award(2, at: firstEnd), source: source, receivedAt: firstEnd, for: .owner)
        let nextArrival = now.addingTimeInterval(15 * 86_400)
        _ = try await derived.record(award(3, at: nextArrival), source: source, receivedAt: nextArrival, for: .owner)
        let second = try #require(try await store.events(at: nextArrival, for: .owner).active)
        #expect(first.reward.contains { $0.itemID == "roadwarden_boots" })
        #expect(second.reward.contains { $0.itemID == "roadwarden_boots" })
        let secondEnd = nextArrival.addingTimeInterval(3_600)
        _ = try await derived.record(award(4, at: secondEnd), source: source, receivedAt: secondEnd, for: .owner)
        let firstProof = RandomEventCompletionRequest(awardID: award(2, at: firstEnd).awardID,
            startedAt: now.addingTimeInterval(1), endedAt: firstEnd)
        let secondProof = RandomEventCompletionRequest(awardID: award(4, at: secondEnd).awardID,
            startedAt: nextArrival.addingTimeInterval(1), endedAt: secondEnd)
        _ = try await store.complete(eventID: first.id, request: firstProof, at: secondEnd, for: .owner)
        // Worn cosmetics remain owned and must be caught by the same transaction.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE bag_item SET worn_slot = 'feet' WHERE user_id = ? AND item_id = 'roadwarden_boots'",
                arguments: [UserID.owner.rawValue])
        }
        _ = try await store.complete(eventID: second.id, request: secondProof, at: secondEnd, for: .owner)
        let boots = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = 'roadwarden_boots'",
                arguments: [UserID.owner.rawValue])
        }
        #expect(boots == 1)
        let saved = try await store.events(at: secondEnd, for: .owner)
        let secondCompleted = try #require(saved.completed.first { $0.id == second.id })
        #expect(secondCompleted.reward.count == 1)
        #expect(secondCompleted.reward.allSatisfy { $0.itemID != "roadwarden_boots" })
        #expect(secondCompleted.cosmeticAlreadyOwned)
    }

}
