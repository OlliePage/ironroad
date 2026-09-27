import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

// hevyRow, healthRow, arrive, state and t0 live in ActivityIdentityTestSupport.swift,
// shared with ActivitySettlementTests and ActivityAnswerRouteTests.

@Suite("Activity identity: linking, revision and settlement")
struct ActivityIdentityTests {

    @Test func activityRevisionIsARecordableProjectionReason() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            _ = try recordProjectionRun(reason: .activityRevision, now: Date(timeIntervalSince1970: 1_758_300_000),
                                        workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
        }
    }

    // MARK: Task 3 — resolve as founded, linked or pending

    @Test func crossSourceOrderDoesNotDoubleAward() throws {
        for order in [[hevyRow(), healthRow()], [healthRow(), hevyRow()]] {
            let database = try IronroadDatabase.inMemory()
            for request in order { try arrive(request, database) }
            let result = try state(database)
            #expect(result.activities == 1 && result.paidIDs.count == 1)
            let records = try database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT link_state FROM activity_record ORDER BY link_state")
            }
            #expect(records == ["founding", "linked"])
        }
    }

    @Test func linkedAwardIsIndependentOfArrivalOrder() throws {
        let a = try IronroadDatabase.inMemory(), b = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), a); try arrive(healthRow(watts: 110), a)
        try arrive(healthRow(watts: 110), b); try arrive(hevyRow(), b)
        #expect(try state(a).base == state(b).base)
        #expect(try state(a).base["conditioning"] != nil)
    }

    @Test func doubtfulCandidateIsPaidOnceAndAsks() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        let before = try state(database)
        #expect(try arrive(healthRow(metres: 800), database).kind == .pending(activityID: "activity-hevy-w-4"))
        #expect(try state(database).base == before.base)
        #expect(try state(database).activities == 1)
    }

    @Test func unansweredQuestionStaysCountedOnceThroughReplay() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400 * 30), in: db, for: .owner)
        }
        #expect(try state(database).paidIDs == ["activity-hevy-w-4"])
    }

    @Test func historicalRowsWithoutIdentityAreNeverMatched() async throws {
        let database = try IronroadDatabase.inMemory()
        // A legacy v5 Health award for the same row, recorded before the switch.
        let source = DerivedAwardSources.source(id: "healthkit.workout.conditioning")!
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(
            DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id,
                                skill: .conditioning, xp: 500, occurredAt: t0.addingTimeInterval(3320), formulaVersion: 5),
            source: source, receivedAt: t0.addingTimeInterval(3320), for: .owner)
        guard case .founded = try arrive(hevyRow(), database).kind else { Issue.record("expected a new activity"); return }
    }

    // MARK: Task 4 — linking re-prices under the stamped rules

    @Test func richerLateEvidenceRevisesTheAwardEitherWay() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)          // duration estimate
        let estimated = try state(database).base["conditioning"]!
        try arrive(healthRow(), database)                                 // distance with time
        let measured = try state(database).base["conditioning"]!
        #expect(measured != estimated)
        let revisions = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT revision, cause, scored_record_id FROM activity_revision ORDER BY revision")
        }
        #expect(revisions.map { $0["cause"] as String } == ["initial", "linked"])
        #expect((revisions[1]["scored_record_id"] as String) == "health-a")
    }

    @Test func linkWithoutAChangeStillAuditsBothSources() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(), database)
        let before = try state(database).base
        try arrive(hevyRow(), database)                                  // same rank, Health keeps paying
        #expect(try state(database).base == before)
        #expect(try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT MAX(revision) FROM activity_revision") } == 2)
    }

    @Test func linkRevisionEarlierThanTheIngestAnchorIsReplayed() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(healthRow(metres: nil), database)                    // Health founds at t0+3320, active time only
        try database.writer.write { db in
            // The Hevy commit replays from its own end (t0+5400), later than the activity.
            let resolution = try resolveActivity(hevyRow(), causeKey: "k", recordedAt: t0.addingTimeInterval(5400), in: db, for: .owner)
            let anchor = min(t0.addingTimeInterval(5400), resolution.replayAnchor ?? .distantFuture)
            try performReplay(anchor: anchor, reason: .hevyImport, now: t0.addingTimeInterval(5400), in: db, for: .owner)
        }
        let paid = try database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE workout_id = 'activity-health-a' AND skill = 'conditioning'")
        }
        let expectedBase = try ActivityScoring.score(hevyRow().record.evidence(), version: .v6).skillShares[.conditioning]!
        let p = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        #expect(abs((paid ?? 0) - expectedBase * p) < 1e-6)
    }
}
