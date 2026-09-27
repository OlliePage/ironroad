import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 86_400 * 20_350 + 12 * 3600)
private let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

private func run(active: Double = 1800, distance: Double? = 5000, id: String = uuid) -> (HealthActivitySubmission, ActivityRecord) {
    let submission = HealthActivitySubmission(
        submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
        startedAt: now.addingTimeInterval(-active - 60), endedAt: now.addingTimeInterval(-60),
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

    @Test func changedBodyIsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        let (first, firstRecord) = run()
        _ = try await store(database).record(first, record: firstRecord, receivedAt: now, for: .owner)
        let (changed, changedRecord) = run(distance: 5100)
        #expect(try await store(database).record(changed, record: changedRecord, receivedAt: now, for: .owner) == .conflict)
    }

    /// Owner decision 2: nothing one-off is rolled at founding, so the
    /// arrival order of the two apps cannot decide the loot.
    @Test func healthActivityRollsNothingBeforeSettlement() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        _ = try await store(database, roll: 0).record(submission, record: record, receivedAt: now, for: .owner)
        let id = "activity-health-\(uuid)"
        let counts = try await database.writer.read { db in
            [try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop_roll WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_forge WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM random_event")!]
        }
        #expect(counts == [0, 0, 0, 0, 0])
    }
}
