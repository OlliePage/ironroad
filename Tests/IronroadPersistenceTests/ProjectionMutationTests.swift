import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Atomic projection mutations")
struct ProjectionMutationTests {
    private let instant = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("An empty anchored suffix audits without adapting or decaying unaffected legacy history")
    func emptySuffixPreservesUnknownHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'legacy', 'earned', ?)", arguments: [instant.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES ('owner', 'legacy', 'Legacy', ?)", arguments: [instant.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('owner', 'legacy', 'chest', 100, 'earned', ?)", arguments: [instant.timeIntervalSince1970])
        }
        let before = try await database.writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM xp_event") }
        let projection = SQLiteProjectionStore(database: database)
        let later = instant.addingTimeInterval(100 * 86_400)
        let receipt = try await projection.replay(fromDate: later, reason: .weighIn, now: later, causeKey: "mass-after-history", for: .owner)
        #expect(receipt.workoutsReplayed == 0)
        #expect(receipt.levelsChanged.isEmpty)
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT * FROM xp_event"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_decay_event"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run WHERE reason = 'weigh_in' AND workouts_replayed = 0"))
        }
        #expect(after.0 == before)
        #expect(after.1 == 0)
        #expect(after.2 == 1)
        // Moving the anchor over the unknown history still refuses replay;
        // the fast path does not invent its original adaptation.
        await #expect(throws: SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: "legacy")) {
            try await projection.replay(fromDate: instant, reason: .weighIn, now: later, causeKey: "mass-after-history", for: .owner)
        }
    }

    @Test("A named rescore changes historical server versions atomically and retries the same receipt")
    func namedRescoreIsAtomicAndIdempotent() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = try #require(DerivedAwardSources.source(id: "healthkit.mindful-minutes"))
        let request = DerivedAwardRequest(awardID: "derived-rescore", source: source.id, skill: .prayer,
                                          xp: 100, occurredAt: instant, formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database).record(request, source: source,
            receivedAt: instant, scoringVersion: 1, for: .owner)
        let projection = SQLiteProjectionStore(database: database)
        let receipt = try await projection.rescore(toScoringVersion: 2, operationID: "v2-rehearsal", now: instant, for: .owner)
        let replay = try await projection.rescore(toScoringVersion: 2, operationID: "v2-rehearsal", now: instant.addingTimeInterval(60), for: .owner)
        #expect(receipt == replay)
        let values = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'derived-rescore'"),
             try Int.fetchOne(db, sql: "SELECT scoring_version FROM derived_award WHERE award_id = 'derived-rescore'"),
             try Int.fetchOne(db, sql: "SELECT formula_version FROM derived_award WHERE award_id = 'derived-rescore'"),
             try Double.fetchOne(db, sql: "SELECT xp FROM derived_award WHERE award_id = 'derived-rescore'"))
        }
        #expect(values.0 == 2 && values.1 == 2)
        #expect(values.2 == 1 && values.3 == 100)
        await #expect(throws: ProjectionOperationError.operationConflict) {
            try await projection.rescore(toScoringVersion: 1, operationID: "v2-rehearsal", now: instant, for: .owner)
        }
    }

    @Test("Invalid named rescore inputs are rejected before any projection write")
    func invalidNamedRescoreDoesNotWrite() async throws {
        let database = try IronroadDatabase.inMemory()
        let projection = SQLiteProjectionStore(database: database)
        await #expect(throws: ProjectionOperationError.invalidOperationID) {
            try await projection.rescore(toScoringVersion: 2, operationID: "unsafe operation", now: instant, for: .owner)
        }
        await #expect(throws: Projection.Error.unsupportedScoringVersion(999)) {
            try await projection.rescore(toScoringVersion: 999, operationID: "safe", now: instant, for: .owner)
        }
        let count = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") }
        #expect(count == 0)
    }
}
