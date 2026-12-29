import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Atomic projection mutations")
struct ProjectionMutationTests {
    private let instant = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Named rescore failure rolls stamps, projection and correction back; retry retains the original receipt")
    func namedRescoreRollbackIncludesCorrectionAndOperation() async throws {
        let database = try IronroadDatabase.inMemory()
        let request = DerivedAwardRequest(awardID: "derived-00000000-0000-4000-8000-000000000083",
            source: "healthkit.mindful-minutes", skill: .prayer, xp: 82.99, occurredAt: instant, formulaVersion: 1)
        let source = try DerivedAwards.validate(request, now: instant)
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: source,
            receivedAt: instant, scoringVersion: 1, for: .owner)
        // Stage 1 (`nt-source-neutral-outcomes`) opens and finishes this
        // Health award's own result in the same write; mark it seen, exactly
        // as a client that already viewed it would, so the unseen count
        // below counts only the rescore's own correction.
        let recordedOutcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: request.awardID))
        _ = try await SQLiteGameEventStore(database: database).markSeen(eventID: recordedOutcome.id, at: instant, for: .owner)
        let before = try await mutationRows(database)
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER fail_rescore_operation BEFORE INSERT ON scoring_rescore_operation BEGIN SELECT RAISE(ABORT, 'rescore failpoint'); END")
        }
        let projection = SQLiteProjectionStore(database: database)
        await #expect(throws: DatabaseError.self) {
            try await projection.rescore(toScoringVersion: 2, operationID: "correct-prayer-v2", now: instant, for: .owner)
        }
        #expect(try await mutationRows(database) == before)
        try await database.writer.write { db in try db.execute(sql: "DROP TRIGGER fail_rescore_operation") }
        let run = try await projection.rescore(toScoringVersion: 2, operationID: "correct-prayer-v2", now: instant, for: .owner)
        #expect(run.levelsChanged[.prayer]?.before == 1 && run.levelsChanged[.prayer]?.after == 2)
        let page = try await SQLiteGameEventStore(database: database).unseen(limit: 20, for: .owner)
        let item = try #require(page.items.first)
        guard case .correction(let correction) = item else { Issue.record("Expected the rescore correction"); return }
        #expect(correction.cause == .rescore && page.unseenCount == 1)
        _ = try await SQLiteGameEventStore(database: database).markCorrectionSeen(eventID: correction.id, at: instant, for: .owner)
        let committed = try await mutationRows(database)
        let duplicate = try await projection.rescore(toScoringVersion: 2, operationID: "correct-prayer-v2",
                                                     now: instant.addingTimeInterval(60), for: .owner)
        #expect(duplicate == run)
        #expect(try await mutationRows(database) == committed)
    }

    @Test("A correction-causing replay requires its stable cause before opening materialization")
    func correctionReplayWithoutCauseRefusesMutation() async throws {
        let database = try IronroadDatabase.inMemory()
        let before = try await mutationRows(database)
        await #expect(throws: ProjectionOperationError.invalidOperationID) {
            try await SQLiteProjectionStore(database: database).replay(fromDate: nil, reason: .rescore, now: instant, for: .owner)
        }
        #expect(try await mutationRows(database) == before)
    }

    private func mutationRows(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["xp_award", "workout_log", "derived_award", "workout_scoring_input",
                "workout_set", "workout_set_xp", "workout_base_award", "xp_event", "muscle_memory_event", "rolling_best", "skill_decay_event",
                "projection_run", "scoring_rescore_operation", "workout_revision_application", "correction_event", "correction_push_delivery",
                "game_event", "game_event_skill_award", "game_event_progression", "game_event_presentation", "event_receipt", "push_delivery",
                "recovery_energy_xp_outcome", "session_drop", "session_drop_roll", "gear_drop_roll", "bag_item", "skill_pet", "clue_scroll", "journey_spend"].map {
                    ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
                })
        }
    }

    @Test("An empty anchored suffix audits without adapting or decaying unaffected legacy history")
    func emptySuffixPreservesUnknownHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'legacy', 'earned', ?)", arguments: [instant.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES ('owner', 'legacy', 'Legacy', ?)", arguments: [instant.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('owner', 'legacy', 'chest', 100, 'earned', ?)", arguments: [instant.timeIntervalSince1970])
        }
        let before = try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM xp_event") }
        let projection = SQLiteProjectionStore(database: database)
        let later = instant.addingTimeInterval(100 * 86_400)
        let receipt = try await projection.replay(fromDate: later, reason: .weighIn, now: later, causeKey: "mass-after-history", for: .owner)
        #expect(receipt.workoutsReplayed == 0)
        #expect(receipt.levelsChanged.isEmpty)
        let after = try await database.writer.read { db in
            (try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM xp_event"),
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
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: source,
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
