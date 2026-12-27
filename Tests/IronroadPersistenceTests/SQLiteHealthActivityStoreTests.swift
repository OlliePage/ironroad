import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 86_400 * 20_350 + 12 * 3600)
private let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

private func run(active: Double = 1800, distance: Double? = 5000, id: String = uuid,
                 endedAt: Date = now.addingTimeInterval(-60), daysAgo: Double = 0) -> (HealthActivitySubmission, ActivityRecord) {
    let endedAt = endedAt.addingTimeInterval(-daysAgo * 86_400)
    let submission = HealthActivitySubmission(
        submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
        startedAt: endedAt.addingTimeInterval(-active), endedAt: endedAt,
        activeSeconds: active, distanceMetres: distance, averageWatts: nil,
        method: distance == nil ? .durationEstimate : .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
    return (submission, try! HealthActivities.validate(submission, now: now))
}

@Suite("SQLite Health activity store")
struct SQLiteHealthActivityStoreTests {

    private func store(_ database: IronroadDatabase, roll: Double = 0.999) -> SQLiteHealthActivityStore {
        SQLiteHealthActivityStore(database: database, dropRoll: { roll }, pilotDropRoll: { 0.999 })
    }

    @Test func equalEvidenceAcrossSourcesScoresEqually() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        guard case .recorded(let receipt) = try await store(database).record(submission, record: record, receivedAt: now, for: .owner)
        else { Issue.record("not recorded"); return }
        let hevyScore = try ActivityScoring.score(ActivityEvidence(activity: .running, source: .hevy,
                                                                   activeSeconds: 1800, distanceMetres: 5000), version: .v6)
        let paid = Dictionary(uniqueKeysWithValues: receipt.baseXP.map { ($0.skill, $0.xp) })
        #expect(paid == Dictionary(uniqueKeysWithValues: hevyScore.skillShares.map { ($0.key.rawValue, $0.value) }))
        #expect(receipt.method == .performanceDistance && receipt.linkState == .founding)
        #expect(receipt.activityID == "activity-health-\(uuid)")
    }

    /// One phone can sign in as two people, and sends its Health history as each.
    @Test("A Health sample one player has sent is refused from another, by either route, and moves nothing",
          arguments: [true, false], [true, false])
    func anotherPlayersSample(firstAsAward: Bool, thenAsAward: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        let source = HealthSessionTestSupport.endurance, friend = try UserID("friend")
        try await database.writer.write { try provisionDefaultNotificationPreferences(for: friend, at: now, in: $0) }
        func send(asAward: Bool, for user: UserID) async throws -> String {
            if asAward {
                let award = DerivedAwardRequest(awardID: "derived-\(uuid)", source: source.id, skill: .endurance, xp: 500,
                                                occurredAt: submission.endedAt, formulaVersion: 1)
                return "\(try await SQLiteDerivedAwardStore(database: database).record(award, source: source, receivedAt: now, for: user))"
            }
            return "\(try await store(database).record(submission, record: record, receivedAt: now, for: user))"
        }
        #expect(try await send(asAward: firstAsAward, for: .owner).hasPrefix("recorded"))
        let before = try AccountDataFixture.contents(database)
        #expect(try await send(asAward: thenAsAward, for: friend) == "conflict")
        #expect(try AccountDataFixture.contents(database) == before)
    }

    @Test func sameSubmissionTwiceIsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        _ = try await store(database).record(submission, record: record, receivedAt: now, for: .owner)
        guard case .duplicate = try await store(database).record(submission, record: record, receivedAt: now, for: .owner)
        else { Issue.record("expected duplicate"); return }
        let counts = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = 'activity-health-\(uuid)'")!)
        }
        #expect(counts.0 == 1 && counts.1 > 0)
    }

    /// An outing whose active time reads past its window is trimmed the same
    /// way every time it is sent, so a retry finds its own row, and it is paid
    /// exactly what the window alone would pay.
    @Test func anOutingTrimmedToItsWindowIsStillADuplicateWhenSentAgain() async throws {
        let body = try APIJSONCoding.encode(HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .running,
            startedAt: now.addingTimeInterval(-1_860), endedAt: now.addingTimeInterval(-60),
            activeSeconds: 1_800.0006, distanceMetres: 5_000, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6))
        func send(to database: IronroadDatabase) async throws -> HealthActivityRecordResult {
            let submission = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
            return try await store(database).record(
                submission, record: HealthActivities.validate(submission, now: now), receivedAt: now, for: .owner)
        }
        let database = try IronroadDatabase.inMemory()
        guard case .recorded(let first) = try await send(to: database) else { Issue.record("not recorded"); return }
        guard case .duplicate(let second) = try await send(to: database) else { Issue.record("expected duplicate"); return }
        #expect(second.baseXP == first.baseXP)

        let exact = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        guard case .recorded(let window) = try await store(exact).record(submission, record: record, receivedAt: now, for: .owner)
        else { Issue.record("not recorded"); return }
        #expect(first.baseXP == window.baseXP)

        let trimmed = try await database.writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT active_seconds = elapsed_seconds FROM activity_record")
        }
        #expect(trimmed == true)
    }

    /// The phone hears how "Same activity?" was answered only by sending the
    /// same bytes again.
    @Test(arguments: [(ActivityAnswer.same, ActivityLinkState.linked), (.separate, .separated)])
    func theSameSummaryIsToldHowItsQuestionWasAnswered(answer: ActivityAnswer, linkState: ActivityLinkState) async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        // Hevy's own record of the outing, too far off in distance to join unasked.
        try await database.writer.write { db in
            _ = try resolveActivity(ActivityAwardRequest(record: ActivityRecord(
                recordID: "hevy-w1", source: .hevy, sourceWorkoutID: "w1", activity: .running,
                windowStart: record.windowStart, windowEnd: record.windowEnd, windowIsExact: false,
                occurredAt: record.occurredAt, activeSeconds: 1800, elapsedSeconds: nil, distanceMetres: 2500, averageWatts: nil),
                rulesVersion: 6), causeKey: "test:hevy-w1", recordedAt: now, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        func send() async throws -> HealthActivityReceiptPayload? {
            switch try await store(database).record(submission, record: record, receivedAt: now, for: .owner) {
            case .recorded(let receipt), .duplicate(let receipt): receipt
            case .conflict: nil
            }
        }
        for _ in 0..<2 {
            let asked = try #require(try await send())
            #expect(asked.linkState == .pending && asked.baseXP.isEmpty)
        }
        _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
            .answer(recordID: record.recordID, ActivityAnswerRequest(answer: answer), answeredAt: now, for: .owner)
        let told = try #require(try await send())
        #expect(told.linkState == linkState && told.duplicate)
        #expect(told.baseXP.contains { $0.skill == Skill.endurance.rawValue && $0.xp > 0 })
    }

    @Test func changedBodyIsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        let (first, firstRecord) = run()
        _ = try await store(database).record(first, record: firstRecord, receivedAt: now, for: .owner)
        let (changed, changedRecord) = run(distance: 5100)
        #expect(try await store(database).record(changed, record: changedRecord, receivedAt: now, for: .owner) == .conflict)
    }

    /// Owner question 10 (15 October 2026): no settlement window. A Health
    /// workout settles as it is recorded, so its loot is rolled at once and
    /// its outcome opens for the push and walkthrough.
    @Test func healthActivityRollsItsLootTheMomentItIsRecorded() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        _ = try await store(database, roll: 0).record(submission, record: record, receivedAt: now, for: .owner)
        let id = "activity-health-\(uuid)"
        let counts = try await database.writer.read { db in
            [try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop_roll WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_settlement WHERE activity_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event WHERE workout_id = ?", arguments: [id])!]
        }
        #expect(counts[0] > 0)
        #expect(counts[1] == 1)
        #expect(counts[2] == 1)
    }

    /// An import settles before its own XP lands, so its result starts from the
    /// totals the day before left behind and announces the levels it raised.
    @Test func aSecondRunsResultStartsFromTheTotalsBeforeIt() async throws {
        let database = try IronroadDatabase.inMemory()
        let (yesterday, yesterdayRecord) = run(id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a1", daysAgo: 1)
        _ = try await store(database).record(yesterday, record: yesterdayRecord,
                                             receivedAt: now.addingTimeInterval(-86_400), for: .owner)
        let (today, todayRecord) = run(), before = try await skillTotals(database)
        _ = try await store(database).record(today, record: todayRecord, receivedAt: now, for: .owner)
        let outcome = try await expectResultMovedByItsOwnXP("activity-health-\(uuid)", from: before, database)
        #expect(outcome.skillAwards.allSatisfy { $0.totalXPBefore > 0 })
    }

    @Test func roadwardenCompletesFromAHealthActivity() async throws {
        let database = try IronroadDatabase.inMemory()
        let start = Date(timeIntervalSince1970: 1_788_270_000)
        let rules = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)
        let events = SQLiteRandomEventStore(database: database, enabled: true)
        try await events.setCapability(.init(roadwardenHealth: true), at: start, for: .owner)
        let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
        _ = try await SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: rules,
                                              dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            .record(DerivedAwardRequest(awardID: "derived-00000000-0000-4000-8000-000000000001", source: source.id,
                                        skill: .endurance, xp: 1_000, occurredAt: start, formulaVersion: 1),
                    source: source, receivedAt: start, for: .owner)
        let event = try #require(try await events.events(at: start, for: .owner).active)

        let second = "00000000-0000-4000-8000-000000000002"
        let finish = start.addingTimeInterval(3 * 3600)
        let submission = HealthActivitySubmission(
            submissionID: "health-\(second)", workoutUUID: second, sourceRevision: 1, activity: .running,
            startedAt: finish.addingTimeInterval(-3600), endedAt: finish, activeSeconds: 3600, distanceMetres: 10_000,
            averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        _ = try await SQLiteHealthActivityStore(database: database, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
            .record(submission, record: try HealthActivities.validate(submission, now: finish), receivedAt: finish, for: .owner)
        // The phone's RandomEventHealthProof still sends the derived- id.
        let proof = RandomEventCompletionRequest(awardID: "derived-\(second)", startedAt: finish.addingTimeInterval(-3600),
                                                 endedAt: finish, formulaVersion: 1, satisfied: true)
        let receipt = try await events.complete(eventID: event.id, request: proof, at: finish, for: .owner)
        #expect(receipt.duplicate == false)
        #expect(try await events.complete(eventID: event.id, request: proof, at: finish, for: .owner).duplicate)
    }

    /// The claim carries the phone's word for when the outing started, and the
    /// server holds the outing itself. One deleted from the Log never happened.
    @Test(arguments: [(-1_000.0, false, false), (-0.002, false, false), (0.0, false, true), (60.0, false, true), (60.0, true, false)])
    func roadwardenCountsOnlyAnOutingStartedOnceHeHadArrived(
        secondsAfterArrival: Double, isDeleted: Bool, counts: Bool
    ) async throws {
        let database = try IronroadDatabase.inMemory()
        let stores = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default, now: { now }, randomEventsEnabled: true,
            randomEventRules: .init(arrivalChancePercent: 100, cosmeticChancePercent: 100), refreshExerciseTemplates: { [] })
        let events = stores.randomEvents
        let yesterday = now.addingTimeInterval(-86_400)
        try await events.setCapability(.init(roadwardenHealth: true), at: yesterday.addingTimeInterval(-86_400), for: .owner)
        let (first, firstRecord) = run(endedAt: yesterday.addingTimeInterval(-60))
        _ = try await stores.healthActivities.record(first, record: firstRecord, receivedAt: yesterday, for: .owner)
        let event = try #require(try await events.events(at: yesterday, for: .owner).active)

        let second = "00000000-0000-4000-8000-000000000002"
        let start = event.arrivedAt.addingTimeInterval(secondsAfterArrival)
        let (outing, record) = run(active: 5_400, distance: 16_000, id: second, endedAt: start.addingTimeInterval(5_400))
        _ = try await stores.healthActivities.record(outing, record: record, receivedAt: now, for: .owner)
        if isDeleted {
            let log = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now })
            #expect(try await log.removeWorkout(id: "activity-health-\(second)", for: .owner))
        }
        let claim = RandomEventCompletionRequest(
            awardID: "derived-\(second)", startedAt: max(start, event.arrivedAt), endedAt: outing.endedAt)
        if counts {
            #expect(try await events.complete(eventID: event.id, request: claim, at: now, for: .owner).duplicate == false)
        } else {
            await #expect(throws: RandomEventStoreError.invalidEvidence) {
                try await events.complete(eventID: event.id, request: claim, at: now, for: .owner)
            }
        }
    }

    /// Outings the app held back or was refused reach the server together,
    /// weeks after they ended. Every one is paid; none is news.
    @Test func aBacklogOfOldOutingsIsPaidWithoutABurstOfNotices() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in try HealthSessionTestSupport.registerDevices(db, at: now) }
        let store = SQLiteHealthActivityStore(database: database, deliveryCreationEnabled: true, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
        func send(daysOld: Int) async throws {
            let (submission, record) = run(id: "00000000-0000-4000-8000-0000000000\(10 + daysOld)",
                                           endedAt: now.addingTimeInterval(Double(-daysOld) * 86_400 - 60))
            guard case .recorded(let receipt) = try await store.record(submission, record: record, receivedAt: now, for: .owner)
            else { Issue.record("not recorded"); return }
            #expect(!receipt.baseXP.isEmpty)
        }
        func notices() async throws -> Int {
            try await HealthSessionTestSupport.counts(
                database, tables: ["push_delivery", "level_up_push_delivery", "equipment_discovery_push_delivery"]).reduce(0, +)
        }
        for days in (1...20).reversed() { try await send(daysOld: days) }
        let sent = try await notices()
        #expect(sent == 0)
        // Each result still waits in the app, with whatever levels it brought.
        #expect(try await HealthSessionTestSupport.counts(database, tables: ["event_receipt", "activity_settlement"]) == [20, 20])
        #expect(try await HealthSessionTestSupport.counts(database, tables: ["workout_level_up_notice"])[0] > 0)

        try await send(daysOld: 0)
        #expect(try await notices() > 0)
    }
}
