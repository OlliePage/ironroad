import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging
import Testing
@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 86_400 * 20_350 + 12 * 3600)
private let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
/// The same outing's ID on another device.
private let otherUUID = "4d17c9e6-2b58-4f03-9a71-c0e85d6b1f94"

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
    /// same bytes again. Another device hears it the same way, under the ID its
    /// own copy of the outing has.
    @Test(arguments: [(ActivityAnswer.same, ActivityLinkState.linked), (.separate, .separated)], [uuid, otherUUID])
    func theSameSummaryIsToldHowItsQuestionWasAnswered(
        answered: (answer: ActivityAnswer, linkState: ActivityLinkState), askingAgain: String
    ) async throws {
        let database = try IronroadDatabase.inMemory()
        let (_, record) = run()
        // Hevy's own record of the outing, too far off in distance to join unasked.
        try await database.writer.write { db in
            _ = try resolveActivity(ActivityAwardRequest(record: ActivityRecord(
                recordID: "hevy-w1", source: .hevy, sourceWorkoutID: "w1", activity: .running,
                windowStart: record.windowStart, windowEnd: record.windowEnd, windowIsExact: false,
                occurredAt: record.occurredAt, activeSeconds: 1800, elapsedSeconds: nil, distanceMetres: 2500, averageWatts: nil),
                rulesVersion: 6), causeKey: "test:hevy-w1", recordedAt: now, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        func send(_ id: String) async throws -> HealthActivityReceiptPayload? {
            let (submission, record) = run(id: id)
            switch try await store(database).record(submission, record: record, receivedAt: now, for: .owner) {
            case .recorded(let receipt), .duplicate(let receipt): return receipt
            case .conflict: return nil
            }
        }
        for id in [uuid, askingAgain] {
            let asked = try #require(try await send(id))
            #expect(asked.submissionID == "health-\(id)")
            #expect(asked.linkState == .pending && asked.baseXP.isEmpty)
        }
        _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
            .answer(recordID: record.recordID, ActivityAnswerRequest(answer: answered.answer), answeredAt: now, for: .owner)
        let told = try #require(try await send(askingAgain))
        #expect(told.submissionID == "health-\(askingAgain)")
        #expect(told.linkState == answered.linkState && told.duplicate)
        #expect(told.baseXP.contains { $0.skill == Skill.endurance.rawValue && $0.xp > 0 })
    }

    /// An ID names one outing. Another kind of outing, or another time, under
    /// the same ID is a mistake, and the first stands.
    @Test(arguments: [(ActivityType.walking, 0.0, 0.0), (.running, 3, 3), (.running, -3, 0), (.running, 0, 3)])
    func anotherOutingUnderTheSameIDIsAConflict(activity: ActivityType, startsLater: Double, endsLater: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let (first, firstRecord) = run(active: 1_790)
        _ = try await store(database).record(first, record: firstRecord, receivedAt: now, for: .owner)
        let changed = HealthActivitySubmission(
            submissionID: first.submissionID, workoutUUID: uuid, sourceRevision: 1, activity: activity,
            startedAt: first.startedAt.addingTimeInterval(startsLater), endedAt: first.endedAt.addingTimeInterval(endsLater),
            activeSeconds: 1_790, distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        #expect(try await store(database).record(changed, record: HealthActivities.validate(changed, now: now),
                                                 receivedAt: now, for: .owner) == .conflict)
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

/// Apple does not promise that a run has the same ID on the Watch as on the
/// iPhone, so the server also knows an outing by its times.
@Suite("One outing pays once, whichever device sends it")
struct SameOutingTests {
    private static let watch = uuid, phone = otherUUID

    private func store(_ database: IronroadDatabase, logger: Logger = Logger(label: "test.same-outing")) -> SQLiteHealthActivityStore {
        SQLiteHealthActivityStore(database: database, dropRoll: { 0 }, pilotDropRoll: { 0.999 }, logger: logger)
    }

    /// One device's copy of an outing that ended about a minute ago. Health's
    /// times are never whole seconds.
    private func copy(_ id: String, _ activity: ActivityType = .running, startsLater: Double = 0, endsLater: Double = 0,
                      minutes: Double = 30, active: Double? = nil, metres: Double? = 5_000) -> HealthActivitySubmission {
        let end = now.addingTimeInterval(-60.437)
        return HealthActivitySubmission(
            submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: activity,
            startedAt: end.addingTimeInterval(-minutes * 60 - 30 + startsLater), endedAt: end.addingTimeInterval(endsLater),
            activeSeconds: active ?? minutes * 60, distanceMetres: metres, averageWatts: nil,
            method: metres == nil ? .durationEstimate : .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
    }

    /// Over the wire, which keeps the dates to the millisecond.
    private func send(_ copy: HealthActivitySubmission, at date: Date = now, for user: UserID = .owner,
                      logger: Logger = Logger(label: "test.same-outing"), to database: IronroadDatabase) async throws -> HealthActivityRecordResult {
        let sent = try APIJSONCoding.decode(HealthActivitySubmission.self, from: APIJSONCoding.encode(copy))
        return try await store(database, logger: logger)
            .record(sent, record: HealthActivities.validate(sent, now: now), receivedAt: date, for: user)
    }

    private func delete(_ id: String, from database: IronroadDatabase) async throws {
        let log = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now })
        #expect(try await log.removeWorkout(id: "activity-health-\(id)", for: .owner))
    }

    /// Everything a new outing could add to.
    private func stored(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        var tables = try await HealthSessionTestSupport.snapshot(database)
        for table in ["activity", "activity_record", "activity_award_skill", "activity_revision", "activity_settlement", "bag_item"] {
            tables[table] = try await database.writer.read { db in
                try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
            }
        }
        return tables
    }

    @Test("The second copy is told yes under its own ID, and adds nothing", arguments: [true, false])
    func theFirstCopyStands(theWatchIsFirst: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        let copies = [copy(Self.watch), copy(Self.phone, startsLater: 0.4, endsLater: -1, active: 1_795, metres: 4_900)]
        let (first, second) = theWatchIsFirst ? (copies[0], copies[1]) : (copies[1], copies[0])
        guard case .recorded(let paid) = try await send(first, to: database) else { Issue.record("not recorded"); return }
        let before = try await stored(database)

        // Each device may lose its answer and send again.
        for sent in [second, first, second] {
            guard case .duplicate(let receipt) = try await send(sent, at: now.addingTimeInterval(600), to: database)
            else { Issue.record("a second copy was taken for another outing"); return }
            #expect(receipt == HealthActivityReceiptPayload(
                submissionID: sent.submissionID, activityID: paid.activityID, linkState: .founding, method: paid.method,
                explanation: paid.explanation, baseXP: paid.baseXP, duplicate: true))
        }

        #expect(try await stored(database) == before)
        _ = try await send(first, to: alone)
        let total = try await skillTotals(database), expected = try await skillTotals(alone)
        #expect(total == expected && total.values.contains { $0 > 0 })
    }

    @Test("Two seconds apart at either end is the same outing, and any more is asked about", arguments: [
        (2.0, 0.0, true), (0, -2, true), (-2, 2, true), (2, -2, true),
        (2.1, 0, false), (0, -2.1, false), (-2.1, 2, false), (3, 3, false)
    ])
    func howFarApartTheTimesMayBe(startsLater: Double, endsLater: Double, isTheSame: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await send(copy(Self.watch), to: database)
        let before = try await skillTotals(database)
        let answer = try await send(copy(Self.phone, startsLater: startsLater, endsLater: endsLater), to: database)
        let after = try await skillTotals(database)
        if isTheSame {
            guard case .duplicate = answer else { Issue.record("expected the same outing"); return }
            #expect(after == before)
        } else {
            guard case .recorded(let receipt) = answer else { Issue.record("expected a question"); return }
            #expect(receipt.linkState == .pending && after == before)
        }
    }

    @Test("Another kind of outing at the same times is another outing")
    func anotherKind() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await send(copy(Self.watch), to: database)
        guard case .recorded(let walk) = try await send(copy(Self.phone, .walking, metres: 3_000), to: database)
        else { Issue.record("a walk was taken for the run"); return }
        #expect(walk.linkState == .founding && !walk.baseXP.isEmpty)
    }

    @Test("Another player's outing at the same times is theirs")
    func anotherPlayer() async throws {
        let database = try IronroadDatabase.inMemory(), friend = try UserID("friend")
        let mine = copy(Self.watch)
        _ = try await send(mine, to: database)
        let found = try await database.writer.read { db in
            try [UserID.owner, friend].map {
                try sameOuting(activity: .running, start: mine.startedAt, end: mine.endedAt, distanceMetres: nil, for: $0, in: db)
            }
        }
        #expect(found == [mine.submissionID, nil])
        guard case .recorded(let theirs) = try await send(copy(Self.phone), for: friend, to: database)
        else { Issue.record("one player was answered with another's outing"); return }
        #expect(theirs.activityID == "activity-health-\(Self.phone)")
        #expect(try await SQLiteSkillXPStore(database: database).totals(for: friend).contains { $0.total > 0 })
    }

    /// A ride typed into Health as 50 km, deleted there and typed again as
    /// 5 km, has the same times and is a correction.
    @Test("A distance put right is paid once the wrong one is deleted from the Log, and asked about before", arguments: [false, true])
    func aCorrectedDistance(theWrongOneIsDeleted: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        let right = copy(Self.phone, .cycling, minutes: 120, metres: 5_000)
        _ = try await send(copy(Self.watch, .cycling, minutes: 120, metres: 50_000), to: database)
        if theWrongOneIsDeleted { try await delete(Self.watch, from: database) }
        guard case .recorded(let receipt) = try await send(right, to: database) else { Issue.record("the correction was not taken"); return }
        #expect(receipt.linkState == (theWrongOneIsDeleted ? .founding : .pending))
        guard theWrongOneIsDeleted else { return }
        _ = try await send(right, to: alone)
        let paid = try await skillTotals(database)[.endurance] ?? 0, expected = try await skillTotals(alone)[.endurance] ?? 0
        #expect(paid > 0 && abs(paid - expected) < 1e-6)
    }

    @Test("Distances up to 5 per cent apart, or missing from either copy, are the same outing, and any more is asked about", arguments: [
        (5_000.0 as Double?, 4_800.0 as Double?, true), (4_800, 5_000, true), (5_000, 4_750, true),
        (nil, 5_000, true), (5_000, nil, true), (nil, nil, true), (0, 5_000, true), (5_000, 0, true),
        (5_000, 4_700, false), (4_700, 5_000, false)
    ])
    func howFarApartTheDistancesMayBe(first: Double?, second: Double?, isTheSame: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await send(copy(Self.watch, metres: first), to: database)
        let answer = try await send(copy(Self.phone, metres: second), to: database)
        if isTheSame {
            guard case .duplicate = answer else { Issue.record("expected the same outing"); return }
        } else {
            guard case .recorded(let receipt) = answer else { Issue.record("expected a question"); return }
            #expect(receipt.linkState == .pending)
        }
    }

    /// Two apps that each put the run in Apple Health, such as Ironroad and one
    /// on the Watch. Both used to be paid.
    @Test("A second app's copy is paid nothing until the player says it was another run", arguments: [ActivityAnswer.same, .separate])
    func twoAppsRecordOneRun(answer: ActivityAnswer) async throws {
        let database = try IronroadDatabase.inMemory()
        let third = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a3"
        _ = try await send(copy(Self.watch), to: database)
        let paid = try await skillTotals(database)
        let second = copy(Self.phone, startsLater: 20, endsLater: 20, metres: 5_100)
        guard case .recorded(let asked) = try await send(second, to: database) else { Issue.record("not recorded"); return }
        #expect(asked.linkState == .pending && asked.baseXP.isEmpty && asked.activityID == "activity-health-\(Self.watch)")
        #expect(try await skillTotals(database) == paid)
        let waiting = try await stored(database)
        guard case .duplicate = try await send(second, to: database) else { Issue.record("asked twice"); return }
        #expect(try await stored(database) == waiting)

        let log = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now })
        func question() async throws -> ActivityQuestionPayload? {
            try await log.workout(id: "activity-health-\(Self.watch)", for: .owner)?.activity?.question
        }
        #expect(try await question()?.recordID == second.submissionID)
        #expect(try await question()?.detail == ActivityReceiptCopy.questionDetailTwoApps.message)

        for _ in 1...2 {
            _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
                .answer(recordID: second.submissionID, ActivityAnswerRequest(answer: answer), answeredAt: now, for: .owner)
        }
        #expect(try await question() == nil)
        let after = try await skillTotals(database)
        if answer == .same {
            for skill in Skill.allCases { #expect(abs((after[skill] ?? 0) - (paid[skill] ?? 0)) < 1e-6, "\(skill)") }
        } else {
            #expect((after[.endurance] ?? 0) > (paid[.endurance] ?? 0) * 1.5)
        }

        // Whichever it was, a third copy is asked about too.
        guard case .recorded(let another) = try await send(copy(third, startsLater: 21, endsLater: 24), to: database)
        else { Issue.record("not recorded"); return }
        #expect(another.linkState == .pending)
        #expect(another.activityID == "activity-health-\(answer == .same ? Self.watch : Self.phone)")
        #expect(try await skillTotals(database) == after)
    }

    @Test("A row that two devices put in Health is asked about before the second pays, and one sent again is only a repeat")
    func twoCopiesOfARow() async throws {
        let database = try IronroadDatabase.inMemory()
        guard case .recorded(let first) = try await send(copy(Self.watch, .rowing), to: database) else { Issue.record("not recorded"); return }
        let paid = try await skillTotals(database)
        #expect(first.linkState != .pending && (paid[.back] ?? 0) > 0)
        // Twenty seconds later at both ends of half an hour is 98 per cent shared.
        let second = copy(Self.phone, .rowing, startsLater: 20, endsLater: 20)
        guard case .recorded(let asked) = try await send(second, to: database) else { Issue.record("not recorded"); return }
        #expect(asked.linkState == .pending && asked.baseXP.isEmpty && asked.activityID == first.activityID)
        for again in [copy(Self.watch, .rowing), second] {
            guard case .duplicate = try await send(again, to: database) else { Issue.record("taken twice"); return }
        }
        #expect(try await skillTotals(database) == paid)
    }

    /// 10:16 on the rower, of which Ironroad says that ten minutes were set.
    @Test("A row a little over the ten minutes that were set trains Conditioning, whichever app's copy comes first, and is never moved again", arguments: [
        ([600.0], Skill.conditioning), ([nil], .endurance), ([nil, 600], .conditioning), ([600, nil], .conditioning), ([600, 600], .conditioning),
    ] as [([Double?], Skill)], [true, false])
    func aTimeThatWasSet(told: ([Double?], Skill), paysByIt: Bool) async throws {
        let (copies, trains) = told
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteHealthActivityStore(database: database, dropRoll: { 0 }, pilotDropRoll: { 0.999 }, outfits: paysByIt ? .live : nil)
        var paid: [String: Double] = [:]
        for (planned, id) in zip(copies, [Self.watch, Self.phone]) {
            let sent = copy(id, .rowing, minutes: 616.0 / 60, metres: 2_100)
            var record = try HealthActivities.validate(sent, now: now)
            record.plannedSeconds = planned
            switch try await store.record(sent, record: record, receivedAt: now, for: .owner) {
            case .recorded(let receipt), .duplicate(let receipt): paid = Dictionary(uniqueKeysWithValues: receipt.baseXP.map { ($0.skill, $0.xp) })
            case .conflict: Issue.record("refused")
            }
        }
        let expected = paysByIt ? trains : .endurance, other: Skill = expected == .endurance ? .conditioning : .endurance
        #expect((paid[expected.rawValue] ?? 0) > 0 && paid[other.rawValue] == nil)
        // The books say the same, each once.
        let earned = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT skill FROM xp_event WHERE skill IN ('conditioning', 'endurance') GROUP BY skill HAVING SUM(xp) > 0.001")
        }
        #expect(earned == [expected.rawValue])
        #expect(try await database.writer.read { try readActivityReceipt(activityID: "activity-health-\(Self.watch)", in: $0, for: .owner) }?.basis != nil)
    }

    @Test("When the paid copy is deleted, the one that was waiting is paid, once")
    func theOtherCopyIsDeleted() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        let second = copy(Self.phone, startsLater: 20, endsLater: 20, metres: 5_100)
        _ = try await send(copy(Self.watch), to: database)
        _ = try await send(second, to: database)
        try await delete(Self.watch, from: database)
        _ = try await send(second, to: database)
        _ = try await send(second, to: alone)
        let paid = try await skillTotals(database), expected = try await skillTotals(alone)
        #expect(expected.values.contains { $0 > 0 })
        for skill in Skill.allCases { #expect(abs((paid[skill] ?? 0) - (expected[skill] ?? 0)) < 1e-6, "\(skill)") }
    }

    /// The first figures stand. Nothing the server has already paid is worked
    /// out again, however far off the second copy is.
    @Test("The same ID with other figures is the same outing", arguments: [
        (5_100.0 as Double?, 1_800.0, 0.0), (50_000, 1_800, 0), (nil, 1_800, 0), (5_000, 1_700, 0), (5_000, 1_800, 1)
    ])
    func otherFiguresUnderTheSameID(metres: Double?, active: Double, endsLater: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        guard case .recorded(let paid) = try await send(copy(Self.watch), to: database) else { Issue.record("not recorded"); return }
        let before = try await stored(database)
        guard case .duplicate(let receipt) = try await send(copy(Self.watch, endsLater: endsLater, active: active, metres: metres), to: database)
        else { Issue.record("expected the same outing"); return }
        #expect(receipt.baseXP == paid.baseXP && receipt.method == .performanceDistance)
        #expect(try await stored(database) == before)
    }

    @Test("An outing deleted from the Log does not come back from another device")
    func aDeletedOutingStaysDeleted() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await send(copy(Self.watch), to: database)
        try await delete(Self.watch, from: database)
        let before = try await stored(database)
        guard case .duplicate(let receipt) = try await send(copy(Self.phone), to: database)
        else { Issue.record("a deleted outing came back"); return }
        #expect(receipt.submissionID == "health-\(Self.phone)")
        #expect(try await stored(database) == before)
        #expect(try await skillTotals(database).values.allSatisfy { $0 == 0 })
    }

    /// Hevy's own row is matched by other rules (D4), never by this one.
    @Test("A copy of an outing already joined to its Hevy workout is told so")
    func anOutingJoinedToHevy() async throws {
        let database = try IronroadDatabase.inMemory()
        let first = copy(Self.watch)
        try await database.writer.write { db in
            _ = try resolveActivity(ActivityAwardRequest(record: ActivityRecord(
                recordID: "hevy-w1", source: .hevy, sourceWorkoutID: "w1", activity: .running,
                windowStart: first.startedAt, windowEnd: first.endedAt, windowIsExact: false, occurredAt: first.endedAt,
                activeSeconds: 1_800, elapsedSeconds: nil, distanceMetres: 5_000, averageWatts: nil), rulesVersion: 6),
                causeKey: "test:hevy-w1", recordedAt: now, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        guard case .recorded(let joined) = try await send(first, to: database) else { Issue.record("not recorded"); return }
        #expect(joined.linkState == .linked && joined.activityID == "activity-hevy-w1")
        guard case .duplicate(let receipt) = try await send(copy(Self.phone), to: database)
        else { Issue.record("expected the same outing"); return }
        #expect(receipt.linkState == .linked && receipt.activityID == "activity-hevy-w1" && receipt.baseXP == joined.baseXP)
    }

    /// Two rides at the same times, far apart in distance. A copy that says no
    /// distance could be either.
    @Test("Where two could match, one still in the Log is chosen, then the first to arrive", arguments: [
        ([String](), uuid), ([uuid], otherUUID), ([otherUUID], uuid), ([uuid, otherUUID], uuid)
    ])
    func whichOfTwoIsMeant(deleted: [String], chosen: String) async throws {
        let database = try IronroadDatabase.inMemory()
        // The first to arrive has the later ID, so the order is not the IDs'.
        #expect(Self.watch > Self.phone)
        for (minutes, (id, metres)) in [(Self.watch, 50_000.0), (Self.phone, 5_000)].enumerated() {
            _ = try await send(copy(id, .cycling, minutes: 120, metres: metres), at: now.addingTimeInterval(Double(minutes) * 60), to: database)
        }
        // The second waits on the first until the player says it was another ride.
        _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
            .answer(recordID: "health-\(Self.phone)", ActivityAnswerRequest(answer: .separate), answeredAt: now, for: .owner)
        for id in deleted { try await delete(id, from: database) }
        let ride = copy(Self.phone, .cycling, minutes: 120)
        let found = try await database.writer.read { db in
            try sameOuting(activity: .cycling, start: ride.startedAt, end: ride.endedAt, distanceMetres: nil, for: .owner, in: db)
        }
        #expect(found == "health-\(chosen)")
    }

    /// The test evening reads this line to learn whether Health gives a synced
    /// outing the same ID, times and figures.
    @Test("Every repeat writes one line: which kind it was and how far apart the two are, and nothing about the outing")
    func whatTheLogSays() async throws {
        let database = try IronroadDatabase.inMemory(), log = Log()
        func lines(_ copy: HealthActivitySubmission) async throws -> [String] {
            let before = log.lines.count
            _ = try await send(copy, logger: log.logger, to: database)
            return Array(log.lines.dropFirst(before))
        }
        #expect(try await lines(copy(Self.watch)).isEmpty, "a new outing is no repeat")
        #expect(try await lines(copy(Self.watch, .walking)).isEmpty, "nor is a refused one")

        let same = try await lines(copy(Self.watch))
        let changed = try await lines(copy(Self.watch, metres: 4_321))
        let byTimes = try await lines(copy(Self.phone, startsLater: 0.25, endsLater: -1.5, active: 1_777, metres: 4_987.5))
        let noDistance = try await lines(copy(Self.phone, metres: nil))

        for (line, says) in [
            (same, ["same_id_same_figures", "startSecondsApart: 0.000", "distanceMetresApart: 0.000"]),
            (changed, ["same_id_other_figures", "endSecondsApart: 0.000", "distanceMetresApart: 679.000"]),
            (byTimes, ["matched_by_times", "startSecondsApart: 0.250", "endSecondsApart: 1.500",
                       "activeSecondsApart: 23.000", "distanceMetresApart: 12.500"]),
            (noDistance, ["matched_by_times", "distanceMetresApart: one_missing"])
        ] {
            #expect(line.count == 1)
            let text = try #require(line.first)
            for part in says { #expect(text.contains(part), "\(part) in \(text)") }
            for hidden in [Self.watch, Self.phone, "health-", "owner", "running", "5000", "4321", "4987", "1800", "1777",
                           String(Int(now.timeIntervalSince1970) - 61)] {
                #expect(!text.localizedCaseInsensitiveContains(hidden), "\(hidden) in \(text)")
            }
        }
    }

    /// Keeps every line written, whatever the level.
    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var written: [String] = []

        var lines: [String] { lock.withLock { written } }
        var logger: Logger { Logger(label: "test.same-outing") { _ in Handler(log: self) } }

        private struct Handler: LogHandler {
            let log: Log
            var metadata: Logger.Metadata = [:]
            var logLevel: Logger.Level = .trace

            subscript(metadataKey key: String) -> Logger.Metadata.Value? {
                get { metadata[key] }
                set { metadata[key] = newValue }
            }

            func log(event: LogEvent) {
                let fields = (event.metadata ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
                log.lock.withLock { log.written.append(([event.message.description] + fields).joined(separator: " ")) }
            }
        }
    }
}
