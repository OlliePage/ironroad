import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Two devices read one outing from Apple Health, and the second read more of
/// it. The outing is priced on the fuller reading, and a price never goes down.
@Suite("A fuller Apple Health reading of one outing")
struct HealthActivityFullerReadingTests {
    private static let now = Date(timeIntervalSince1970: 86_400 * 20_350 + 12 * 3_600)
    /// One whose loot box holds something.
    private static let iPad = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a7"
    private static let iPhone = "4d17c9e6-2b58-4f03-9a71-c0e85d6b1f94"

    private struct Kept: Equatable {
        var activities: Int
        var revision: Int
        var skills: [String: Double]
        var totals: [String: Double]
        /// Boxes, forges, results and notices, row for row.
        var rewards: [String: [String]]
    }

    /// An hour of tennis, with what its heart rate is worth where that was read.
    /// Its copy on another device may be up to two seconds longer.
    private func match(_ id: String, heartRate: Double?, longerBy extra: Double = 0) -> HealthActivitySubmission {
        .init(submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .tennis,
              startedAt: Self.now.addingTimeInterval(-3_660), endedAt: Self.now.addingTimeInterval(-60 + extra),
              activeSeconds: 3_600 + extra, distanceMetres: nil, averageWatts: nil,
              method: heartRate == nil ? .durationEstimate : .heartRateFallback, heartRateBaseXP: heartRate, formulaVersion: 6)
    }

    @discardableResult
    private func send(_ submission: HealthActivitySubmission, to database: IronroadDatabase) async throws -> HealthActivityReceiptPayload {
        let store = SQLiteHealthActivityStore(database: database, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
        switch try await store.record(submission, record: HealthActivities.validate(submission, now: Self.now),
                                      receivedAt: Self.now, for: .owner) {
        case .recorded(let receipt), .duplicate(let receipt): return receipt
        case .conflict: throw CancellationError()
        }
    }

    private func kept(_ database: IronroadDatabase) async throws -> Kept {
        try await database.writer.read { db in
            func figures(_ sql: String) throws -> [String: Double] {
                Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: sql).map { ($0[0] as String, $0[1] as Double) })
            }
            return Kept(
                activities: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
                revision: try Int.fetchOne(db, sql: "SELECT MAX(revision) FROM activity")!,
                skills: try figures("SELECT skill, SUM(base_xp) FROM activity_award_skill GROUP BY skill"),
                totals: try figures("SELECT skill, SUM(xp) FROM xp_event GROUP BY skill"),
                rewards: Dictionary(uniqueKeysWithValues: try [
                    "activity_settlement", "session_drop_roll", "session_drop", "kinetics_forge", "game_event",
                    "event_receipt", "workout_level_up_notice", "correction_event"
                ].map { ($0, try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid").map(\.description)) }))
        }
    }

    private func database(after submissions: HealthActivitySubmission...) async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        // Stamped with today's date, long after these outings.
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        for submission in submissions { try await send(submission, to: database) }
        return database
    }

    /// Hevy's own recording of the same hour.
    private func hevy(_ record: HealthActivitySubmission, minutes: Double, in database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            _ = try resolveActivity(ActivityAwardRequest(record: ActivityRecord(
                recordID: "hevy-w1", source: .hevy, sourceWorkoutID: "w1", activity: .tennis,
                windowStart: record.startedAt, windowEnd: record.endedAt, windowIsExact: false, occurredAt: record.endedAt,
                activeSeconds: minutes * 60, elapsedSeconds: nil, distanceMetres: nil, averageWatts: nil), rulesVersion: 6),
                causeKey: "test:hevy-w1", recordedAt: Self.now, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
    }

    @Test("The iPad's copy had no heart rate, so the iPhone's raises the pay to what it alone would have been", arguments: [iPad, iPhone])
    func theFullerCopyRaisesThePay(secondID: String) async throws {
        let alone = try await kept(database(after: match(secondID, heartRate: 9_000)))
        let database = try await database(after: match(Self.iPad, heartRate: nil))
        let first = try await kept(database)
        #expect(first.totals.values.reduce(0, +) < alone.totals.values.reduce(0, +))
        #expect(["activity_settlement", "session_drop", "kinetics_forge"].allSatisfy { first.rewards[$0]?.isEmpty == false })
        let receipt = try await send(match(secondID, heartRate: 9_000), to: database)
        #expect(receipt.duplicate && receipt.submissionID == "health-\(secondID)" && receipt.method == .heartRateFallback)
        let raised = try await kept(database)
        #expect(raised.activities == 1 && raised.revision == first.revision + 1)
        #expect(raised.skills == alone.skills && raised.totals == alone.totals)
        #expect(raised.rewards == first.rewards) // nothing is given or announced twice
        let activityID = receipt.activityID
        let revisions = try await database.writer.read { try readActivityReceipt(activityID: activityID, in: $0, for: .owner)?.revisions }
        #expect(revisions?.last?.reason == "Updated when a fuller Apple Health reading arrived")
        // Neither device's next try changes anything.
        try await send(match(Self.iPad, heartRate: nil), to: database)
        try await send(match(secondID, heartRate: 9_000), to: database)
        #expect(try await kept(database) == raised)
    }

    @Test("A poorer copy, or one no better, changes nothing", arguments: [nil, 100, 9_500] as [Double?])
    func nothingIsLowered(second: Double?) async throws {
        let database = try await database(after: match(Self.iPhone, heartRate: 9_000))
        let first = try await kept(database)
        try await send(match(Self.iPad, heartRate: second), to: database)
        #expect(try await kept(database) == first)
    }

    @Test("Heart rate worth less than the time already paid leaves the pay, and its explanation, alone")
    func aFullerReadingWorthLess() async throws {
        let database = try await database(after: match(Self.iPad, heartRate: nil))
        let first = try await kept(database)
        let receipt = try await send(match(Self.iPhone, heartRate: 1), to: database)
        #expect(receipt.method == .durationEstimate)
        #expect(try await kept(database) == first)
    }

    /// An hour on a gym's bike. Its watts were typed, and Apple Health is never told them.
    private func ride(_ id: String, watts: Double?, heartRate: Double? = nil) -> HealthActivitySubmission {
        .init(submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .cycling,
              startedAt: Self.now.addingTimeInterval(-3_660), endedAt: Self.now.addingTimeInterval(-60),
              activeSeconds: 3_600, distanceMetres: nil, averageWatts: watts,
              method: watts != nil ? .performancePower : heartRate == nil ? .durationEstimate : .heartRateFallback,
              heartRateBaseXP: heartRate, formulaVersion: 6)
    }

    @Test("An older app sent Apple Health's copy of a ride first, and the watts typed in Ironroad still pay for it",
          arguments: [iPad, iPhone], [nil, 2_000] as [Double?])
    func typedWattsOutrankTheCopy(rideID: String, heartRate: Double?) async throws {
        let alone = try await kept(database(after: ride(rideID, watts: 201)))
        let database = try await database(after: ride(Self.iPad, watts: nil, heartRate: heartRate))
        let receipt = try await send(ride(rideID, watts: 201), to: database)
        #expect(receipt.duplicate && receipt.method == .performancePower)
        let paid = try await kept(database)
        #expect(paid.activities == 1 && paid.skills == alone.skills && paid.totals == alone.totals)
    }

    @Test("An outing deleted from the Log is not paid for a fuller copy")
    func aDeletedOuting() async throws {
        let database = try await database(after: match(Self.iPad, heartRate: nil))
        let log = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in nil }, now: { Self.now })
        #expect(try await log.removeWorkout(id: "activity-health-\(Self.iPad)", for: .owner))
        let deleted = try await kept(database)
        try await send(match(Self.iPhone, heartRate: 9_000), to: database)
        #expect(try await kept(database) == deleted)
    }

    @Test("While the player is asked \"Same activity?\" nothing is paid, and the answer prices the fuller copy")
    func aCopyThatIsWaiting() async throws {
        let database = try IronroadDatabase.inMemory()
        let poorer = match(Self.iPad, heartRate: nil)
        try await hevy(poorer, minutes: 30, in: database)
        #expect(try await send(poorer, to: database).linkState == .pending)
        let before = try await kept(database)
        #expect(try await send(match(Self.iPhone, heartRate: 9_000), to: database).baseXP.isEmpty)
        #expect(try await kept(database) == before)
        _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
            .answer(recordID: "health-\(Self.iPad)", ActivityAnswerRequest(answer: .same), answeredAt: Self.now, for: .owner)
        #expect(try await send(match(Self.iPhone, heartRate: 9_000), to: database).method == .heartRateFallback)
    }

    @Test("A fuller copy that is a moment longer raises the pay as much as one of the same length",
          arguments: [iPad, iPhone], [0.001, 1])
    func aLongerCopyRaisesThePay(secondID: String, extra: Double) async throws {
        let alone = try await kept(database(after: match(secondID, heartRate: 9_000)))
        let database = try await database(after: match(Self.iPad, heartRate: nil))
        #expect(try await send(match(secondID, heartRate: 9_000, longerBy: extra), to: database).method == .heartRateFallback)
        #expect(try await kept(database).totals == alone.totals)
    }

    @Test("Waiting on \"Same activity?\" with a fuller copy that is a moment longer, neither answer takes or loses XP",
          arguments: [ActivityAnswer.same, .separate], [0.001, 1])
    func aLongerCopyThatIsWaiting(answer: ActivityAnswer, extra: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let poorer = match(Self.iPad, heartRate: nil)
        try await hevy(poorer, minutes: 30, in: database)
        #expect(try await send(poorer, to: database).linkState == .pending)
        let before = try await kept(database).totals.values.reduce(0, +)
        #expect(before > 0)
        try await send(match(Self.iPhone, heartRate: 9_000, longerBy: extra), to: database)
        _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
            .answer(recordID: "health-\(Self.iPad)", ActivityAnswerRequest(answer: answer), answeredAt: Self.now, for: .owner)
        #expect(try await kept(database).totals.values.reduce(0, +) > before)
        let receipt = try await send(match(Self.iPhone, heartRate: 9_000, longerBy: extra), to: database)
        #expect(receipt.method == .heartRateFallback && !receipt.baseXP.isEmpty)
    }

    @Test("An outing joined to its Hevy workout is raised too, and is still one activity")
    func joinedToHevy() async throws {
        let database = try IronroadDatabase.inMemory()
        let poorer = match(Self.iPad, heartRate: nil)
        try await hevy(poorer, minutes: 60, in: database)
        #expect(try await send(poorer, to: database).linkState == .linked)
        let before = try await kept(database)
        let receipt = try await send(match(Self.iPhone, heartRate: 9_000), to: database)
        #expect(receipt.linkState == .linked && receipt.activityID == "activity-hevy-w1" && receipt.method == .heartRateFallback)
        let raised = try await kept(database)
        #expect(raised.activities == 1 && raised.totals.values.reduce(0, +) > before.totals.values.reduce(0, +))
    }
}
