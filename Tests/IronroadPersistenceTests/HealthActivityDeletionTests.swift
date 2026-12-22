import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// The owner's rule of 15 October 2026 (HANDOVER.md): a real duplicate is
/// deleted from the Adventure Log. A recorded activity's XP must go with it,
/// as a Hevy workout's always has. Tested by comparing with a server that
/// never recorded the deleted activity at all.
@Suite("Deleting a recorded activity")
struct HealthActivityDeletionTests {
    private static let morning = Date(timeIntervalSince1970: 86_400 * 20_350 + 9 * 3600)
    private static let evening = morning.addingTimeInterval(9 * 3600)
    private static let first = "11111111-7e9d-4a65-83ba-1e7c9d05f3a2"
    private static let second = "22222222-7e9d-4a65-83ba-1e7c9d05f3a2"

    private func record(_ uuid: String, _ activity: ActivityType, endingAt end: Date, metres: Double? = 5000,
                        in database: IronroadDatabase, roll: Double = 0.999) async throws -> HealthActivityRecordResult {
        let submission = HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: activity,
            startedAt: end.addingTimeInterval(-1860), endedAt: end, activeSeconds: 1800, distanceMetres: metres,
            averageWatts: nil, method: metres == nil ? .flexibilityMinutes : .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        return try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                                   dropRoll: { roll }, pilotDropRoll: { 0.999 })
            .record(submission, record: HealthActivities.validate(submission, now: end), receivedAt: end, for: .owner)
    }

    private func delete(_ id: String, from database: IronroadDatabase) async throws {
        let history = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                                now: { Self.evening.addingTimeInterval(3600) })
        #expect(try await history.removeWorkout(id: id, for: .owner))
    }

    private func totals(_ database: IronroadDatabase) async throws -> [Skill: Double] {
        Dictionary(uniqueKeysWithValues: try await SQLiteSkillXPStore(database: database).totals(for: .owner)
            .map { ($0.skill, $0.total) })
    }

    @Test("Its XP goes, and sending it again does not bring it back")
    func deletingTakesTheXPBack() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try await record(Self.first, .running, endingAt: Self.morning, in: database, roll: 0)
        #expect(try await totals(database).values.reduce(0, +) > 0)

        try await delete("activity-health-\(Self.first)", from: database)

        #expect(try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 5, for: .owner).isEmpty)
        #expect(try await totals(database).values.allSatisfy { $0 == 0 })
        #expect(try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop WHERE opened_at IS NULL")
        } == 0, "its unopened reward goes with it")
        guard case .duplicate = try await record(Self.first, .running, endingAt: Self.morning, in: database)
        else { Issue.record("a second copy of a deleted activity must not be recorded afresh"); return }
        #expect(try await totals(database).values.allSatisfy { $0 == 0 })
    }

    @Test("What is left is exactly what recording the others alone would have paid")
    func theRestIsPricedAsIfItNeverHappened() async throws {
        let both = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        _ = try await record(Self.first, .running, endingAt: Self.morning, in: both)
        _ = try await record(Self.second, .running, endingAt: Self.evening, in: both)
        _ = try await record(Self.second, .running, endingAt: Self.evening, in: alone)

        try await delete("activity-health-\(Self.first)", from: both)

        let left = try await totals(both), expected = try await totals(alone)
        for skill in Skill.allCases {
            #expect(abs((left[skill] ?? 0) - (expected[skill] ?? 0)) < 1e-6, "\(skill)")
        }
    }

    /// Someone deletes the Health copy so that the workout app's copy counts.
    /// The copy that arrives next must not join the one they deleted.
    @Test("A later copy of the session counts on its own")
    func aDeletedActivityTakesNoLaterMatch() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try arrive(healthRow(), database)
        try await delete("activity-health-a", from: database)

        let resolution = try arrive(hevyRow(), database)
        try arrive(hevyRow(), alone)

        guard case .founded = resolution.kind else { Issue.record("joined a deleted activity: \(resolution.kind)"); return }
        #expect(try await totals(database) == totals(alone))
    }

    @Test("A later stretch that day is priced as the first one")
    func aDeletedStretchUsesUpNoneOfTheDay() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        _ = try await record(Self.first, .yoga, endingAt: Self.morning, metres: nil, in: database)
        try await delete("activity-health-\(Self.first)", from: database)
        _ = try await record(Self.second, .yoga, endingAt: Self.evening, metres: nil, in: database)
        _ = try await record(Self.second, .yoga, endingAt: Self.evening, metres: nil, in: alone)
        #expect(try await totals(database) == totals(alone))
    }

    /// Older servers hid the row and went on paying it. The five-minute sweep
    /// puts those right once, in the inbox but without an alert.
    @Test("An activity an older server deleted is put right by the sweep, once")
    func theSweepPutsOldDeletionsRight() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        _ = try await record(Self.first, .running, endingAt: Self.morning, in: database)
        _ = try await record(Self.second, .running, endingAt: Self.evening, in: database)
        _ = try await record(Self.second, .running, endingAt: Self.evening, in: alone)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ?",
                           arguments: [Self.evening.timeIntervalSince1970, "activity-health-\(Self.first)"])
        }
        let sweep = SQLiteActivitySettlementStore(database: database, deliveryCreationEnabled: true,
                                                  bodyMassResolver: { _, _, _ in 80 })
        _ = try await sweep.settleDue(now: Self.evening.addingTimeInterval(7200), for: .owner)

        let left = try await totals(database), expected = try await totals(alone)
        for skill in Skill.allCases {
            #expect(abs((left[skill] ?? 0) - (expected[skill] ?? 0)) < 1e-6, "\(skill)")
        }
        func count(_ table: String) async throws -> Int {
            try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)")! }
        }
        #expect(try await count("correction_event") == 1)
        #expect(try await count("correction_push_delivery") == 0)
        let runs = try await count("projection_run")
        _ = try await sweep.settleDue(now: Self.evening.addingTimeInterval(7500), for: .owner)
        #expect(try await count("projection_run") == runs)
    }

    /// Once an Energy result has been scored, XP history is kept as an
    /// immutable first amount plus dated adjustments. The deletion must be one
    /// of those adjustments, so the skill page still adds up to the total.
    @Test("Under kept Energy history, the skill page still adds up")
    func protectedHistoryRecordsTheRemoval() async throws {
        let database = try IronroadDatabase.inMemory()
        let checks = SQLiteEnergyCheckReplayTests()
        try await checks.process(database, id: "lift", at: Self.morning, sets: 3, cached: true)
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.morning })
        let challenge = try #require(try await store.pendingChallenges(limit: 1, for: .owner).challenges.first)
        _ = try await store.apply(.init(formulaVersion: 1, evidenceVersion: 1, workoutID: "lift",
            challenge: challenge.challenge, preWorkoutBalance: 90, energyRulesVersion: 1, storeInstanceID: "phone",
            ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor, computedAt: Self.morning,
            evidenceStatus: .complete), for: .owner)
        let before = try await totals(database)
        let id = "activity-health-\(Self.first)"
        _ = try await record(Self.first, .running, endingAt: Self.evening, in: database)
        #expect(try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE source_id = ?", arguments: [id])
        } == 1, "the activity's first amount is kept, or this test proves nothing")

        try await delete(id, from: database)

        let after = try await totals(database)
        for skill in Skill.allCases { #expect(abs((after[skill] ?? 0) - (before[skill] ?? 0)) < 1e-6, "\(skill)") }
        try await SQLiteEnergyCheckHistoryTests().assertCompleteHistory(database)
        let page = try await SQLiteSkillLedgerStore(database: database).entries(for: .endurance, awardLimit: 100, user: .owner)
        #expect(page.entries.contains { $0.workoutID == id && $0.sourceRemoved == true })
    }
}
