import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Rook workout stakes")
struct RookWagerTests {
    let now = Date(timeIntervalSince1970: 10_000)

    private var start: TrainStartPayload { routine(ids: ["bench", "row"]) }

    private func routine(ids: [String]) -> TrainStartPayload {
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
                                             lastObservation: now.addingTimeInterval(-3_600)), lastSets: sets, lastDoneAt: now.addingTimeInterval(-3_600))
                }), lastXP: nil)
    }

    private var request: RookOfferRequest { .init(workoutID: UUID().uuidString.lowercased(), routineID: "a") }

    private func invite(_ database: IronroadDatabase, at date: Date) async throws -> RookOfferRequest {
        let store = SQLiteRivalProfileStore(database: database)
        var profile = try await store.profile(at: date, for: .owner)
        if profile.settings.state == .unintroduced {
            profile = try await store.save(.init(state: .active, weeklyLimit: 7), at: date, for: .owner)
            try await RivalWagerTests.priorSession(in: database, at: date)
        }
        let workout = UUID()
        _ = try await store.meet(.init(workoutID: workout, revision: profile.settings.revision, weekStart: profile.weekStart,
                                      routineID: start.routineID), start: start, at: date, for: .owner)
        return .init(workoutID: workout.uuidString.lowercased(), routineID: start.routineID)
    }

    private func funded() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "rook-test", at: now)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
            _ = try forgeKinetics(workoutID: "prior", xp: 40_000, occurredAt: now, in: db, for: .owner)
        }
        try await database.writer.write { db in
            for (id, time) in [("one", -100_000), ("two", -200_000)] {
                try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES ('owner',?,'earned',?)",
                               arguments: [id, time])
                try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner',?,'Routine',?)",
                               arguments: [id, time])
                for (offset, name) in ["bench", "row"].enumerated() {
                    try db.execute(sql: """
                        INSERT INTO workout_exercise (user_id,workout_id,exercise_index,title,template_id)
                        VALUES ('owner',?,?,?,?)
                        """, arguments: [id, offset, name, name])
                    for index in 0..<5 {
                        try db.execute(sql: """
                            INSERT INTO workout_set(user_id,workout_id,exercise_index,set_index,set_type,is_scored,weight_kg,repetitions)
                            VALUES ('owner',?,?,?,'normal',1,80,5)
                            """, arguments: [id, offset, index])
                    }
                }
            }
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
            let sets = wager.sets.filter { $0.templateID == exercise.templateID }.map { _ in
                LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 5 + adjustment)
            }
            return LoggedWorkoutSubmission.Exercise(templateID: exercise.templateID, title: exercise.title, supersetID: nil,
                sets: sets + [LoggedSet(kind: "normal", weightKilograms: 120, repetitions: 8)])
        }
        return LoggedWorkoutSubmission(schemaVersion: 1, id: wager.workoutID, routineID: wager.routineID, title: "A",
            startedAt: now, endedAt: now.addingTimeInterval(600), keepBoth: false, exercises: lifts,
            rookSlots: slots ?? [0, 1, 2, 3, 4, -1, 5, 6, 7, 8, 9, -1])
    }

    @Test("Only one kind of stake can bind to a workout, including a delayed decision from another device",
          arguments: ["gear", "quoteThenGear", "kinetics"])
    func exclusiveStakes(order: String) async throws {
        let db = try await funded()
        let coins = SQLiteRookWagerStore(database: db)
        let gear = SQLiteRivalProfileStore(database: db)
        let offer = request
        let id = try #require(UUID(uuidString: offer.workoutID))
        let instant = now
        try await db.writer.write { db in try bagAdjust(db, item: "leather_jerkin", by: 1, at: instant, for: .owner) }
        let profile = try await gear.save(.init(state: .active), at: now, for: .owner)
        try await RivalWagerTests.giveRivalKit(in: db)
        try await RivalWagerTests.priorSession(in: db, at: now)
        let visit = RivalMeetingRequest(workoutID: id, revision: profile.settings.revision, weekStart: profile.weekStart,
                                        routineID: start.routineID)
        _ = try await gear.meet(visit, start: start, at: now, for: .owner)
        let terms = RivalWagerRequest(revision: profile.settings.revision, season: 1, yourItem: "leather_jerkin",
                                      rivalItem: "leather_hood", workoutID: id)
        if order == "gear" {
            _ = try await gear.wager(terms, at: now, for: .owner)
            await #expect(throws: RookWagerError.conflict) { try await coins.offer(offer, start: start, at: now, for: .owner) }
        } else {
            let quote = try await coins.offer(offer, start: start, at: now, for: .owner)
            let decision = RookDecisionRequest(id: quote.id, accept: true)
            if order == "kinetics" {
                let accepted = try await coins.decide(decision, at: now, for: .owner)
                #expect(accepted.state == .accepted)
                await #expect(throws: RivalError.unavailable) { try await gear.wager(terms, at: now, for: .owner) }
                let after = try await gear.profile(at: now, for: .owner)
                #expect(after.wager?.locked == nil && after.wager?.available.contains(terms.yourItem) == true)
                return
            }
            _ = try await gear.wager(terms, at: now, for: .owner)
            let late = try await coins.decide(decision, at: now, for: .owner)
            #expect(late.state == .void && late.receipt == nil)
        }
        let after = try await gear.profile(at: now, for: .owner)
        #expect(after.wager?.locked?.workoutID == id)
        #expect(try await db.writer.read { try spendableKinetics(at: instant, in: $0, for: .owner) } == 10_000)
    }

    private static func ownPlumKnot(in db: Database, at date: Date) throws {
        try db.execute(sql: """
            INSERT INTO random_event(user_id,source_ref,arrived_at,payload_json,completed_at)
            VALUES ('owner','prior-visit',0,'{}',1)
            """)
        try grantKeepsake(.plumKnot, eventID: db.lastInsertedRowID, proof: "prior-win", at: date, in: db, for: .owner)
    }

    @Test("A first practice uses the confirmed sets once and offers neither stake nor win")
    func firstTogether() async throws {
        let database = try await funded()
        let date = now
        let rival = SQLiteRivalProfileStore(database: database)
        let profile = try await rival.save(.init(state: .active), at: date, for: .owner)
        try await RivalWagerTests.giveRivalKit(in: database)
        try await database.writer.write { db in
            try bagAdjust(db, item: "leather_jerkin", by: 1, at: date, for: .owner)
        }
        let template = StarterRoutines.all[0].exercises[0].templateID
        let start = routine(ids: [template])
        let id = UUID()
        let meeting = try await rival.meet(.init(workoutID: id, revision: profile.settings.revision,
            weekStart: profile.weekStart, routineID: start.routineID, scheduled: true), start: start, at: date, for: .owner)
        let match = try #require(meeting.match)
        #expect(match.isFirstSession == true && match.turns.count == 5)
        let terms = RivalWagerRequest(revision: 1, season: 1, yourItem: "leather_jerkin",
                                      rivalItem: "leather_hood", workoutID: id)
        await #expect(throws: RivalError.unavailable) { try await rival.wager(terms, at: date, for: .owner) }
        let key = id.uuidString.lowercased()
        let exercise = LoggedWorkoutSubmission.Exercise(templateID: template, title: "Press", supersetID: nil,
            sets: [LoggedSet(kind: "normal", weightKilograms: 20, repetitions: 5)])
        let sent = LoggedWorkoutSubmission(schemaVersion: 1, id: key, routineID: start.routineID, title: "A",
            startedAt: date, endedAt: date.addingTimeInterval(600), keepBoth: false, exercises: [exercise],
            rookPracticeSlots: [0])
        let store = SQLiteLoggedWorkoutStore(database: database)
        #expect(try await store.record(sent, body: APIJSONCoding.encode(sent), receivedAt: sent.endedAt, for: .owner) == .recorded)
        let workout = LoggedWorkouts.workoutID(for: key)
        try await database.writer.write { db in
            try recordRookPractice(workoutID: workout, at: sent.endedAt, in: db, for: .owner)
            try recordRookPractice(workoutID: workout, at: sent.endedAt, in: db, for: .owner)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM rook_result") == 0)
        }
        let preview = try await rival.preview(at: date, for: .owner)
        #expect(preview.confirmedTrainingDay == sent.endedAt)
        #expect(preview.season?.sessions == [])
        let tomorrow = date.addingTimeInterval(86400)
        let after = try await rival.profile(at: tomorrow, for: .owner)
        let sessions = try #require(after.season?.sessions)
        #expect(sessions.count == 1)
        #expect(sessions.first?.lifts?[template] == match.turns.map(\.lift))
        #expect(try await rival.profile(at: tomorrow, for: .owner) == after)
    }

    @Test("Only an accepted, server-backed practice victory pays the Plum Knot",
          arguments: ["accepted", "ignored", "reusedSlot", "noMeeting", "lateKnot"])
    func practiceBonus(scenario: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let date = now
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "rook-test", at: date)
        let offer = try await invite(database, at: date)
        let key = scenario == "noMeeting" ? request.workoutID : offer.workoutID
        let exercises = start.exercises.map { exercise in
            LoggedWorkoutSubmission.Exercise(templateID: exercise.templateID, title: exercise.title, supersetID: nil,
                sets: Array(repeating: LoggedSet(kind: "normal", weightKilograms: 100, repetitions: 10), count: 5))
        }
        var slots = Array(0..<10)
        if scenario == "reusedSlot" { slots[1] = 0 }
        let sent = LoggedWorkoutSubmission(schemaVersion: 1, id: key, routineID: start.routineID, title: "A",
            startedAt: date, endedAt: date.addingTimeInterval(600), keepBoth: false, exercises: exercises,
            rookPracticeSlots: scenario == "ignored" ? nil : slots)
        let store = SQLiteLoggedWorkoutStore(database: database)
        let id = LoggedWorkouts.workoutID(for: key)
        let body = try APIJSONCoding.encode(sent)
        if scenario != "lateKnot" {
            try await database.writer.write { db in try Self.ownPlumKnot(in: db, at: date) }
        }
        #expect(try await store.record(sent, body: body, receivedAt: sent.endedAt, for: .owner) == .recorded)
        try await SQLiteImmediateWorkoutOutcomeTests().score(database: database, id: id, xpBySkill: [.chest: 100, .back: 80])
        try await database.writer.write { db in
            if scenario == "lateKnot" { try Self.ownPlumKnot(in: db, at: sent.endedAt) }
            let mode = try String.fetchOne(db, sql: "SELECT mode FROM rook_result WHERE workout_id = ?", arguments: [id])
            let recorded = scenario == "accepted" || scenario == "lateKnot"
            #expect(mode == (recorded ? "practice" : nil))
            try recordRookPractice(workoutID: id, at: sent.endedAt, in: db, for: .owner)
            try grantPlumKnot(workoutID: id, at: sent.endedAt, in: db, for: .owner)
            try grantPlumKnot(workoutID: id, at: sent.endedAt, in: db, for: UserID("other"))
            let grants = try Double.fetchAll(db, sql: "SELECT xp FROM xp_event WHERE kind = 'granted' ORDER BY xp")
            #expect(grants == (scenario == "accepted" ? [4.0, 5.0] : []))
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(xp_awarded) FROM game_event_skill_award") == 180)
        }
    }

    @Test("A deferred victory pays exactly once from the final receipt and survives a projection rebuild")
    func deferredPlumKnot() async throws {
        let database = try IronroadDatabase.inMemory()
        let date = SQLiteEnergyCheckReplayTests().at
        let id = "plum-won"
        try await database.writer.write { db in
            try Self.ownPlumKnot(in: db, at: date)
            try saveRookResult(workoutID: id, mode: "yard", player: 2, rival: 1, won: true, at: date, in: db, for: .owner)
            try grantPlumKnot(workoutID: id, at: date, in: db, for: .owner)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM xp_award") == 0)
        }
        try await SQLiteEnergyCheckReplayTests().process(database, id: id, at: date, sets: 3)
        try await database.writer.write { db in
            let receipt = try #require(try Double.fetchOne(db, sql: "SELECT SUM(xp_awarded) FROM game_event_skill_award"))
            let grants = try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event WHERE kind='granted' ORDER BY skill")
            let total = grants.reduce(0.0) { $0 + ($1["xp"] as Double) }
            #expect(receipt > 0 && abs(total - receipt / 20) < 1e-8)
            _ = try performReplay(anchor: nil, reason: .devReplay, now: date.addingTimeInterval(60), in: db,
                                  for: .owner, bodyMassResolver: { _, _, _ in 80 })
            try grantPlumKnot(workoutID: id, at: date, in: db, for: .owner)
            #expect(try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event WHERE kind='granted' ORDER BY skill") == grants)
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(xp_awarded) FROM game_event_skill_award") == receipt)
        }
    }

    @Test(arguments: [-1, 0, 1])
    func settlementAfterForge(adjustment: Int) async throws {
        let database = try await funded()
        let store = SQLiteRookWagerStore(database: database)
        let quote = try await store.offer(invite(database, at: now), start: start, at: now, for: .owner)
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
        let terms = try #require(quote.validTerms)
        #expect(match.validTerms == terms && match.sets == quote.sets)
        #expect(try await store.wager(match.workoutID, at: now, for: .owner) == match)
        // Inspect only the private test database. Force a tied opponent
        // score for reproducible checks either side of the real baseline.
        try await database.writer.write { db in
            let data = try #require(try Data.fetchOne(db, sql: "SELECT snapshot FROM rook_wager"))
            var frozen = try APIJSONCoding.decode(RookContest.self, from: data)
            #expect(frozen.rolledXP != nil && frozen.dice?.terms == terms)
            frozen.rolledXP = terms.baseline
            try db.execute(sql: "UPDATE rook_wager SET snapshot = ?", arguments: [try APIJSONCoding.encode(frozen)])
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
            #expect(try spendableKinetics(at: late, in: db, for: .owner) == Int64(10 - terms.risk) * 1_000)
            #expect(try kineticsBalanceThousandths(in: db, for: .owner) == 10_000)
            #expect(try rookBalance(in: db, for: other) == 0)
        }
        await #expect(throws: SQLitePlayerDataStoreError.stillPaid) {
            try await database.writer.write { db in try DeletedSessions.clear([id], at: late, in: db, for: .owner) }
        }
        let shop = SQLiteShopStore(database: database, isOpen: true)
        let buy = ShopTransactionRequest(transactionID: "shop-11111111-1111-4111-8111-000000000001", itemID: "bread",
                                         quantity: 9, thousandths: 9_000)
        #expect(try await shop.buy(buy, at: Date(timeIntervalSince1970: 1_788_270_000), for: .owner) == .refused(.insufficientKinetics))
        try await database.writer.write { db in try Self.ownPlumKnot(in: db, at: sent.startedAt) }
        try await SQLiteImmediateWorkoutOutcomeTests().score(database: database, id: id, xpBySkill: [.chest: 14_275])
        let settled = try #require(try await store.wager(sent.id, at: late, for: .owner))
        let result = try #require(settled.receipt)
        #expect(result.yourBefore == 13_000)
        #expect(result.rook == terms.baseline)
        #expect(result.transfer == (adjustment == 0 ? 0 : adjustment > 0 ? terms.reserve : -terms.risk))
        #expect(settled.rookResult()?.transfer == result.transfer)
        #expect(result.yourBefore + result.rookBefore == result.yourAfter + result.rookAfter)
        #expect(result.yourAfter - result.yourBefore == Int64(result.transfer) * 1_000)
        #expect(try await store.decide(decision, at: late, for: .owner) == settled)
        try await database.writer.write { db in
            let forge = try readKineticsReceipt(workoutID: id, in: db, for: .owner)
            #expect(forge?.balanceAfter == 13)
            try settleRookWager(id, forged: forge, at: late, in: db, for: .owner)
            #expect(try String.fetchOne(db, sql: "SELECT mode FROM rook_result WHERE workout_id = ?", arguments: [id]) == "kinetics")
            let granted = try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE kind = 'granted'") ?? 0
            #expect(granted == (adjustment > 0 ? 713.75 : 0))
            #expect(try spendableKinetics(at: late, in: db, for: .owner) == result.yourAfter)
            #expect(try rookBalance(in: db, for: .owner) == result.rookAfter)
        }
        await #expect(throws: RookWagerError.unavailable) {
            try await store.offer(request, start: start, at: late, for: .owner)
        }
        try await database.writer.write { db in
            // Late correction to an unrelated forge. Only the corrected
            // coin balance moves, never either side of the signed wager.
            try db.execute(sql: "UPDATE kinetics_forge SET current_units = 0 WHERE workout_id = 'prior'")
            try settleRookWager(id, forged: nil, at: late, in: db, for: .owner)
            #expect(try kineticsBalanceThousandths(in: db, for: .owner) == result.yourAfter - 10_000)
            #expect(try rookBalance(in: db, for: .owner) == result.rookAfter)
            #expect(try rookTransfers(in: db, for: .owner) == Int64(result.transfer) * 1_000)
            for (table, sql) in DeletedSessions.blanked where table == "rook_wager" {
                try db.execute(sql: sql, arguments: [UserID.owner.rawValue, id])
            }
            #expect(try rookTransfers(in: db, for: .owner) == Int64(result.transfer) * 1_000)
        }
        #expect(try await store.wager(sent.id, at: late, for: .owner) == nil)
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
        let quote = try await store.offer(invite(db, at: now), start: start, at: now, for: .owner)
        let no = try await store.decide(.init(id: quote.id, accept: false), at: now, for: .owner)
        #expect(no.state == .declined)
        await #expect(throws: RookWagerError.conflict) {
            try await store.decide(.init(id: quote.id, accept: true), at: now, for: .owner)
        }
        let second = try await store.offer(invite(db, at: now), start: start, at: now, for: .owner)
        #expect(try await store.decide(.init(id: second.id, accept: true), at: second.expiresAt, for: .owner).state == .expired)
        let third = try await store.offer(invite(db, at: second.expiresAt), start: start, at: second.expiresAt, for: .owner)
        let match = try await store.decide(.init(id: third.id, accept: true), at: second.expiresAt, for: .owner)
        await #expect(throws: RookWagerError.conflict) { try await store.offer(request, start: start, at: third.expiresAt, for: .owner) }
        #expect(try await store.wager(match.workoutID, at: match.expiresAt, for: .owner)?.state == .expired)
        // The hold ended while offline. Still log the workout without charging it.
        let sent = submission(match)
        let result = try await SQLiteLoggedWorkoutStore(database: db).record(
            sent, body: APIJSONCoding.encode(sent), receivedAt: match.expiresAt, for: .owner)
        #expect(result == .recorded)
        #expect(try await store.wager(sent.id, at: match.expiresAt, for: .owner)?.state == .expired)
        await #expect(throws: RookWagerError.unavailable) {
            try await store.offer(request, start: start, at: match.expiresAt, for: .owner)
        }
        #expect(try await db.writer.read { try spendableKinetics(at: match.expiresAt, in: $0, for: .owner) } == 10_000)
    }

    @Test func liveInvitationAndPractice() async throws {
        let db = try await funded()
        let store = SQLiteRookWagerStore(database: db)
        await #expect(throws: RookWagerError.unavailable) { try await store.offer(request, start: start, at: now, for: .owner) }
        let visit = try await invite(db, at: now)
        _ = try await invite(db, at: now)
        let earned = try await db.writer.read { db in
            try Int.fetchAll(db, sql: "SELECT units FROM rook_training WHERE event_id = 'first-lifting-practice'")
        }
        #expect(earned.isEmpty)
        let quote = try await store.offer(visit, start: start, at: now, for: .owner)
        let rival = SQLiteRivalProfileStore(database: db)
        _ = try await rival.save(.init(revision: 1, state: .paused), at: now, for: .owner)
        let void = try await store.decide(.init(id: quote.id, accept: true), at: now, for: .owner)
        #expect(void.state == .void && void.receipt == nil)
    }

    @Test func affordabilityAtAcceptance() async throws {
        let db = try await funded()
        let store = SQLiteRookWagerStore(database: db)
        let fourth = try await store.offer(invite(db, at: now), start: start, at: now, for: .owner)
        try await db.writer.write { conn in
            try conn.execute(sql: "UPDATE kinetics_forge SET current_units = 0")
        }
        #expect(try await store.decide(.init(id: fourth.id, accept: true), at: now, for: .owner).state == .void)
    }

    @Test func originalSlotIsNeverReassigned() async throws {
        let db = try await funded()
        let store = SQLiteRookWagerStore(database: db)
        let quote = try await store.offer(invite(db, at: now), start: start, at: now, for: .owner)
        let match = try await store.decide(.init(id: quote.id, accept: true), at: now, for: .owner)
        let log = SQLiteLoggedWorkoutStore(database: db)
        for invalid in [[0], [0, 0, 2, 3, 4, -1, 5, 6, 7, 8, 9, -1], [5, 1, 2, 3, 4, -1, 0, 6, 7, 8, 9, -1]] {
            let sent = submission(match, slots: invalid)
            await #expect(throws: LoggedWorkoutError.invalid("rookSlots")) {
                try await log.record(sent, body: APIJSONCoding.encode(sent), receivedAt: sent.endedAt, for: .owner)
            }
        }
        let skipped = submission(match, slots: [-1, 1, 2, 3, 4, -1, 5, 6, 7, 8, 9, -1])
        var contest = try RookContest(start)
        let terms = try contest.price(at: now)
        #expect(try contest.score(skipped) * 10 == Double(terms.baseline * 9))
    }

    @Test func inconsistentOrMissingHistoryPlaysFree() async throws {
        let db = try await funded()
        let request = try await invite(db, at: now)
        let store = SQLiteRookWagerStore(database: db)
        try await db.writer.write { db in
            try db.execute(sql: "UPDATE workout_set SET repetitions = 2 WHERE workout_id = 'one'")
        }
        await #expect(throws: RookWagerError.unavailable) { try await store.offer(request, start: start, at: now, for: .owner) }
        try await db.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = 1 WHERE workout_id = 'one'")
        }
        await #expect(throws: RookWagerError.unavailable) { try await store.offer(request, start: start, at: now, for: .owner) }
    }

    @Test func decisiveOddsAndReturns() throws {
        for chance in 0...100 {
            guard let terms = RookWager.Terms(baseline: 101, chance: chance) else {
                #expect(!(20...70).contains(chance))
                continue
            }
            #expect(terms.baseWin > terms.risk)
            #expect(chance * terms.baseWin - (100 - chance) * terms.risk >= 10 * terms.risk)
            #expect(terms.transfer(you: 106, rook: 90) == terms.baseWin)
            #expect(terms.transfer(you: 107, rook: 90) == terms.baseWin + 1)
            #expect(terms.transfer(you: 111, rook: 90) == terms.baseWin + 1)
            #expect(terms.transfer(you: 112, rook: 90) == terms.reserve)
        }
        let offer = try #require(RookWager.Terms(baseline: 100, chance: 40))
        #expect(offer.risk == 4 && offer.baseWin == 7 && offer.reserve == 9)
        #expect(4 * offer.baseWin - 6 * offer.risk == 4)
        #expect(offer.transfer(you: 105, rook: 104) == 8)
        #expect(offer.transfer(you: 110, rook: 109) == 9)
        #expect(offer.transfer(you: 110, rook: 110) == 0)
        #expect(offer.transfer(you: 110, rook: 111) == -4)
    }

    /// Ollie, 2 January 2027: the odds are meant to favour taking the wager at every size. Only the stakes grow.
    @Test func largerStakesKeepTheOdds() throws {
        for chance in 20...70 {
            let one = try #require(RookWager.Terms(baseline: 100, chance: chance))
            for size in 1...RookWager.Terms.largest {
                let terms = try #require(RookWager.Terms(baseline: 100, chance: chance, size: size))
                #expect(terms.risk == one.risk * size && terms.size == size)
                #expect(chance * terms.baseWin - (100 - chance) * terms.risk >= 10 * terms.risk)
                // What the ledger takes.
                #expect((2 * size...4 * size).contains(terms.risk) && (terms.risk + 1...9 * size).contains(terms.baseWin))
                #expect(terms.transfer(you: 110, rook: 1) == terms.reserve && terms.transfer(you: 105, rook: 1) == terms.baseWin + size)
            }
        }
        #expect(RookWager.Terms(baseline: 100, chance: 40, size: 0) == nil && RookWager.Terms(baseline: 100, chance: 40, size: 11) == nil)
    }

    @Test(arguments: [
        // Yours, Rook's, the stake. A quarter of your purse, and no more than Rook can pay.
        (4, 9, 4), (31, 1_000, 4), (32, 1_000, 8), (100, 1_000, 24), (160, 1_000, 40), (10_000, 10_000, 40),
        (10_000, 17, 4), (10_000, 18, 8), (10_000, 0, 4)
    ])
    func stakesFollowBothPurses(yours: Int64, rooks: Int64, stake: Int) throws {
        let terms = try #require(RookWager.Terms(baseline: 100, chance: 40)).raised(yours: yours * 1_000, rooks: rooks * 1_000)
        #expect(terms.risk == stake)
    }

    /// An app from before version 80 reads the smallest wager as it always has, and a saved one is still good.
    @Test func theSmallestWagerIsWrittenAsBefore() throws {
        let terms = try #require(RookWager.Terms(baseline: 101, chance: 40))
        let text = try #require(String(data: APIJSONCoding.encode(terms), encoding: .utf8))
        #expect(!text.contains("scale"))
        let old = Data(#"{"baseline":101,"baseWin":7,"risk":4,"chance":40}"#.utf8)
        #expect(try APIJSONCoding.decode(RookWager.Terms.self, from: old) == terms)
        let larger = try #require(RookWager.Terms(baseline: 101, chance: 40, size: 3))
        #expect(try APIJSONCoding.decode(RookWager.Terms.self, from: APIJSONCoding.encode(larger)) == larger)
    }

    /// The whole way with a fuller purse: offered, held, won or lost, and paid once.
    @Test(arguments: [-1, 1])
    func aLargerWagerIsPaidInFull(adjustment: Int) async throws {
        let db = try await funded()
        try await db.writer.write { conn in
            _ = try forgeKinetics(workoutID: "savings", xp: 360_000, occurredAt: now, in: conn, for: .owner)
            try trainRook("savings", xp: 400_000, in: conn, for: .owner)
        }
        let store = SQLiteRookWagerStore(database: db)
        let quote = try await store.offer(invite(db, at: now), start: start, at: now, for: .owner)
        let terms = try #require(quote.validTerms)
        #expect(terms.size > 1 && quote.yourStake == terms.risk && quote.rookStake == terms.reserve)
        #expect(Int64(terms.risk) * 4 <= 100)
        let match = try await store.decide(.init(id: quote.id, accept: true), at: now, for: .owner)
        #expect(match.state == .accepted && match.validTerms == terms)
        #expect(try await db.writer.read { try spendableKinetics(at: now, in: $0, for: .owner) } == Int64(100 - terms.risk) * 1_000)
        try await db.writer.write { conn in
            let data = try #require(try Data.fetchOne(conn, sql: "SELECT snapshot FROM rook_wager"))
            var frozen = try APIJSONCoding.decode(RookContest.self, from: data)
            frozen.rolledXP = terms.baseline
            try conn.execute(sql: "UPDATE rook_wager SET snapshot = ?", arguments: [try APIJSONCoding.encode(frozen)])
        }
        let sent = submission(match, adjustment: adjustment), id = LoggedWorkouts.workoutID(for: sent.id)
        _ = try await SQLiteLoggedWorkoutStore(database: db).record(sent, body: APIJSONCoding.encode(sent), receivedAt: sent.endedAt, for: .owner)
        try await SQLiteImmediateWorkoutOutcomeTests().score(database: db, id: id, xpBySkill: [.chest: 14_275])
        let settled = try #require(try await store.wager(sent.id, at: sent.endedAt, for: .owner))
        #expect(settled.receipt?.transfer == (adjustment > 0 ? terms.reserve : -terms.risk))
        #expect(settled.rookResult()?.transfer == settled.receipt?.transfer)
    }

    @Test func frozenDiceAgainstSeededTrials() throws {
        struct Seeded: RandomNumberGenerator {
            var seed: UInt64 = 19
            mutating func next() -> UInt64 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return seed
            }
        }
        var contest = try RookContest(start)
        let offer = try contest.price(at: now)
        let dice = try #require(contest.dice)
        var random = Seeded()
        var wins = 0, draws = 0
        for _ in 0..<30_000 {
            let score = dice.draw(using: &random)
            if score < offer.baseline { wins += 1 }
            if score == offer.baseline { draws += 1 }
        }
        let rate = 100.0 * Double(wins) / Double(30_000 - draws)
        print("Normal workout simulation, quoted \(offer.chance)%, wins \(wins), draws \(draws), decisive \(rate)%")
        #expect(rate >= Double(offer.chance) - 1 && rate <= Double(offer.chance) + 2)
        #expect(RookDice(baseline: contest.baseline, figures: start.figures, at: now + 29*86400) == nil)
        let suppressed = contest.baseline.map { RookWager.Set(templateID: $0.templateID, index: $0.index,
                                                              lift: .init(kilograms: 40, reps: 5)) }
        #expect(RookDice(baseline: suppressed, figures: start.figures, at: now) == nil)
    }
}
