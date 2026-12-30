import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Rook workout stakes")
struct RookWagerTests {
    let now = Date(timeIntervalSince1970: 10_000)

    private var start: TrainStartPayload {
        let ids = ["bench", "row"]
        let sets = Array(repeating: LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 5), count: 5)
        return TrainStartPayload(schemaVersion: 1, routineID: "a", title: "A",
            exercises: ids.map {
                .init(templateID: $0, title: $0, notes: nil, supersetID: nil, restSeconds: 180, targets: sets)
            }, figures: .init(player: TrainPlayerFigures(
                schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 80, energyMultiplier: 1,
                trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                exercises: ids.map { id in
                    .init(templateID: id, title: id, entryKind: .weighted, needsWeight: true,
                          shares: [.init(skill: id == "bench" ? "chest" : "back", share: 1)],
                          rollingBest: .init(exerciseID: id, peak: 100, referenceValue: 100,
                                             lastObservation: now.addingTimeInterval(-3_600)), lastSets: sets)
                }), lastXP: nil)
    }

    private var request: RookOfferRequest { .init(workoutID: UUID().uuidString.lowercased(), routineID: "a") }

    private func funded() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "rook-test", at: now)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
            _ = try forgeKinetics(workoutID: "prior", xp: 40_000, occurredAt: now, in: db, for: .owner)
        }
        let store = SQLiteRookWagerStore(database: database)
        for _ in 0..<80 {
            try await store.practice(id: UUID(), start: start, for: .owner)
            if try await database.writer.read({ try rookBalance(in: $0, for: .owner) >= 12_000 }) { return database }
        }
        throw RookWagerError.unavailable
    }

    private func submission(_ wager: RookWager, adjustment: Int = 0, slots: [Int]? = nil) -> LoggedWorkoutSubmission {
        let lifts = start.exercises.map { exercise in
            let sets = wager.sets.filter { $0.templateID == exercise.templateID }.map { slot in
                LoggedSet(kind: "normal", weightKilograms: 80, repetitions: slot.lift!.reps + adjustment)
            }
            return LoggedWorkoutSubmission.Exercise(templateID: exercise.templateID, title: exercise.title, supersetID: nil,
                sets: sets + [LoggedSet(kind: "normal", weightKilograms: 120, repetitions: 8)])
        }
        return LoggedWorkoutSubmission(schemaVersion: 1, id: wager.workoutID, routineID: wager.routineID, title: "A",
            startedAt: now, endedAt: now.addingTimeInterval(600), keepBoth: false, exercises: lifts,
            rookSlots: slots ?? [0, 1, 2, 3, 4, -1, 5, 6, 7, 8, 9, -1])
    }

    @Test(arguments: [-1, 0, 1])
    func settlementAfterForge(adjustment: Int) async throws {
        let database = try await funded()
        let store = SQLiteRookWagerStore(database: database)
        let quote = try await store.offer(request, start: start, at: now, for: .owner)
        #expect(quote.sets.count == 10 && quote.sets.allSatisfy { $0.lift == nil })
        let other = try UserID("other")
        let decision = RookDecisionRequest(id: quote.id, accept: true)
        async let first = store.decide(decision, at: now, for: .owner)
        async let retry = store.decide(decision, at: now, for: .owner)
        let (match, repeated) = try await (first, retry)
        #expect(match == repeated && match.state == .accepted)
        #expect(try await store.wager(match.workoutID, at: now, for: other) == nil)
        await #expect(throws: RookWagerError.notFound) { try await store.decide(decision, at: now, for: other) }
        await #expect(throws: RookWagerError.conflict) {
            try await store.decide(.init(id: quote.id, accept: false), at: now, for: .owner)
        }
        let log = SQLiteLoggedWorkoutStore(database: database)
        let sent = submission(match, adjustment: adjustment)
        let body = try APIJSONCoding.encode(sent)
        let id = LoggedWorkouts.workoutID(for: sent.id)
        #expect(try await log.record(sent, body: body, receivedAt: sent.endedAt, for: .owner) == .recorded)
        #expect(try await log.record(sent, body: body, receivedAt: sent.endedAt, for: .owner) == .duplicate)
        let late = match.expiresAt.addingTimeInterval(1)
        #expect(try await store.wager(sent.id, at: late, for: .owner)?.state == .accepted)
        try await database.writer.read { db throws -> Void in
            #expect(try spendableKinetics(at: late, in: db, for: .owner) == 5_000)
            #expect(try kineticsBalanceThousandths(in: db, for: .owner) == 10_000)
            #expect(try rookBalance(in: db, for: other) == 0)
        }
        await #expect(throws: SQLitePlayerDataStoreError.stillPaid) {
            try await database.writer.write { db in try DeletedSessions.clear([id], at: late, in: db, for: .owner) }
        }
        let shop = SQLiteShopStore(database: database, isOpen: true)
        let buy = ShopTransactionRequest(transactionID: "shop-11111111-1111-4111-8111-000000000001", itemID: "bread",
                                         quantity: 6, thousandths: 6_000)
        #expect(try await shop.buy(buy, at: Date(timeIntervalSince1970: 1_788_270_000), for: .owner) == .refused(.insufficientKinetics))
        try await SQLiteImmediateWorkoutOutcomeTests().score(database: database, id: id, xpBySkill: [.chest: 14_275])
        let settled = try #require(try await store.wager(sent.id, at: late, for: .owner))
        let result = try #require(settled.receipt)
        #expect(result.yourBefore == 13_000)
        #expect(result.transfer == adjustment * 5)
        #expect(result.yourBefore + result.rookBefore == result.yourAfter + result.rookAfter)
        #expect(result.yourAfter - result.yourBefore == Int64(result.transfer) * 1_000)
        #expect(try await store.decide(decision, at: late, for: .owner) == settled)
        try await database.writer.write { db in
            let forge = try readKineticsReceipt(workoutID: id, in: db, for: .owner)
            #expect(forge?.balanceAfter == 13)
            try settleRookWager(id, forged: forge, in: db, for: .owner)
            #expect(try spendableKinetics(at: late, in: db, for: .owner) == result.yourAfter)
            #expect(try rookBalance(in: db, for: .owner) == result.rookAfter)
        }
        let next = try await store.offer(request, start: start, at: late, for: .owner)
        #expect(next.winChance == 50 + adjustment * 10)
        #expect(next.winChance * next.rookStake == (100 - next.winChance) * next.yourStake)
    }

    @Test func noFreeBalanceAndNoUndecidedStake() async throws {
        let db = try IronroadDatabase.inMemory()
        let store = SQLiteRookWagerStore(database: db)
        await #expect(throws: RookWagerError.unavailable) { try await store.offer(request, start: start, at: now, for: .owner) }
        try await db.writer.write { conn in
            try conn.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
            _ = try forgeKinetics(workoutID: "prior", xp: 40_000, occurredAt: now, in: conn, for: .owner)
        }
        await #expect(throws: RookWagerError.unavailable) { try await store.offer(request, start: start, at: now, for: .owner) }
        let id = UUID()
        try await store.practice(id: id, start: start, for: .owner)
        try await store.practice(id: id, start: start, for: .owner)
        let count = try await db.writer.read { conn in
            try Int.fetchOne(conn, sql: "SELECT COUNT(*) FROM rook_training")
        }
        #expect(count == 1)
    }

    @Test func declineExpiryAndAffordability() async throws {
        let db = try await funded()
        let store = SQLiteRookWagerStore(database: db)
        let quote = try await store.offer(request, start: start, at: now, for: .owner)
        let no = try await store.decide(.init(id: quote.id, accept: false), at: now, for: .owner)
        #expect(no.state == .declined)
        await #expect(throws: RookWagerError.conflict) {
            try await store.decide(.init(id: quote.id, accept: true), at: now, for: .owner)
        }
        let second = try await store.offer(request, start: start, at: now, for: .owner)
        #expect(try await store.decide(.init(id: second.id, accept: true), at: second.expiresAt, for: .owner).state == .expired)
        let third = try await store.offer(request, start: start, at: second.expiresAt, for: .owner)
        let match = try await store.decide(.init(id: third.id, accept: true), at: second.expiresAt, for: .owner)
        await #expect(throws: RookWagerError.conflict) { try await store.offer(request, start: start, at: third.expiresAt, for: .owner) }
        #expect(try await store.wager(match.workoutID, at: match.expiresAt, for: .owner)?.state == .expired)
        let fourth = try await store.offer(request, start: start, at: match.expiresAt, for: .owner)
        try await db.writer.write { conn in
            #expect(try spendableKinetics(at: match.expiresAt, in: conn, for: .owner) == 10_000)
            try conn.execute(sql: "UPDATE kinetics_forge SET current_units = 0")
        }
        #expect(try await store.decide(.init(id: fourth.id, accept: true), at: match.expiresAt, for: .owner).state == .void)
    }

    @Test func originalSlotIsNeverReassigned() async throws {
        let db = try await funded()
        let store = SQLiteRookWagerStore(database: db)
        let quote = try await store.offer(request, start: start, at: now, for: .owner)
        let match = try await store.decide(.init(id: quote.id, accept: true), at: now, for: .owner)
        let log = SQLiteLoggedWorkoutStore(database: db)
        for invalid in [[0], [0, 0, 2, 3, 4, -1, 5, 6, 7, 8, 9, -1], [5, 1, 2, 3, 4, -1, 0, 6, 7, 8, 9, -1]] {
            let sent = submission(match, slots: invalid)
            await #expect(throws: LoggedWorkoutError.invalid("rookSlots")) {
                try await log.record(sent, body: APIJSONCoding.encode(sent), receivedAt: sent.endedAt, for: .owner)
            }
        }
        let skipped = submission(match, slots: [-1, 1, 2, 3, 4, -1, 5, 6, 7, 8, 9, -1])
        let contest = try RookContest(start)
        #expect(try contest.score(skipped) == contest.score(Array(match.sets.dropFirst())))
    }
}
