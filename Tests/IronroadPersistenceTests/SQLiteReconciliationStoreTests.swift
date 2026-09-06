import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite workout reconciliation store")
struct SQLiteReconciliationStoreTests {
    private static let scoredAt = Date(timeIntervalSince1970: 1_800_000_000)

    /// Writes a scored workout exactly as ingest does: an `xp_award` marker,
    /// a `workout_log` row and (optionally) `earned` `xp_event` rows —
    /// enough for `scoringFacts` and `list`'s title/standingXP join, without
    /// pulling in the whole scoring pipeline.
    private func writeScoredWorkout(
        id: String,
        title: String,
        xp: Double,
        occurredAt: Date,
        ingestSince: Date? = nil,
        user: UserID,
        to db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                VALUES (?, 'earned', ?, ?)
                """,
            arguments: [id, occurredAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', ?, ?, ?, ?)
                """,
            arguments: [
                id, title,
                occurredAt.timeIntervalSince1970 - 3_600,
                occurredAt.timeIntervalSince1970,
                user.rawValue
            ]
        )
        if xp > 0 {
            try db.execute(
                sql: """
                    INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id)
                    VALUES (?, 'chest', ?, 'earned', ?, ?)
                    """,
                arguments: [id, xp, occurredAt.timeIntervalSince1970, user.rawValue]
            )
        }
        if let ingestSince {
            try db.execute(
                sql: """
                    INSERT INTO ingest (workout_id, state, since, user_id)
                    VALUES (?, 'completed', ?, ?)
                    """,
                arguments: [id, ingestSince.timeIntervalSince1970, user.rawValue]
            )
        }
    }

    private func writeClaimedWorkout(
        id: String,
        state: String,
        since: Date,
        user: UserID,
        to db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO ingest (workout_id, state, since, user_id)
                VALUES (?, ?, ?, ?)
                """,
            arguments: [id, state, since.timeIntervalSince1970, user.rawValue]
        )
    }

    // MARK: - scoringFacts

    @Test("A scored workout reports .scored at ingest.since, falling back to xp_award.occurred_at")
    func scoredFactsPreferIngestSince() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeScoredWorkout(
                id: "w1", title: "Push day", xp: 100,
                occurredAt: Self.scoredAt,
                ingestSince: Self.scoredAt.addingTimeInterval(-30),
                user: .owner, to: db
            )
            // No ingest row at all: falls back to xp_award.occurred_at.
            try writeScoredWorkout(
                id: "w2", title: "Pull day", xp: 50,
                occurredAt: Self.scoredAt,
                ingestSince: nil,
                user: .owner, to: db
            )
        }
        let store = SQLiteReconciliationStore(database: database)

        let facts = try await store.scoringFacts(workoutIDs: ["w1", "w2"], for: .owner)
        #expect(facts["w1"] == .scored(at: Self.scoredAt.addingTimeInterval(-30)))
        #expect(facts["w2"] == .scored(at: Self.scoredAt))
    }

    @Test("A claimed-but-unscored workout reports .inFlight, regardless of failed or in-flight state")
    func claimedWorkoutsReportInFlight() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeClaimedWorkout(id: "w1", state: "inFlight", since: Self.scoredAt, user: .owner, to: db)
            try writeClaimedWorkout(id: "w2", state: "failed", since: Self.scoredAt, user: .owner, to: db)
        }
        let store = SQLiteReconciliationStore(database: database)

        let facts = try await store.scoringFacts(workoutIDs: ["w1", "w2"], for: .owner)
        #expect(facts["w1"] == .inFlight)
        #expect(facts["w2"] == .inFlight)
    }

    @Test("A workout with neither an award nor an ingest row reports .unknown")
    func unheardOfWorkoutReportsUnknown() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteReconciliationStore(database: database)

        let facts = try await store.scoringFacts(workoutIDs: ["ghost"], for: .owner)
        #expect(facts["ghost"] == .unknown)
    }

    @Test("A completed ingest row with no award reports .unknown, not .inFlight")
    func completedIngestWithNoAwardReportsUnknown() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeClaimedWorkout(id: "w1", state: "completed", since: Self.scoredAt, user: .owner, to: db)
        }
        let store = SQLiteReconciliationStore(database: database)

        let facts = try await store.scoringFacts(workoutIDs: ["w1"], for: .owner)
        #expect(facts["w1"] == .unknown)
    }

    @Test("Facts are scoped to the resolved user; another account's row is invisible")
    func factsAreUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("someoneElse")
        try await database.writer.write { db in
            try writeScoredWorkout(
                id: "w1", title: "Their workout", xp: 100,
                occurredAt: Self.scoredAt, user: other, to: db
            )
        }
        let store = SQLiteReconciliationStore(database: database)

        let facts = try await store.scoringFacts(workoutIDs: ["w1"], for: .owner)
        #expect(facts["w1"] == .unknown)
    }

    // MARK: - record

    @Test("The UNIQUE constraint absorbs a repeated observation of the same revision")
    func repeatedRevisionIsAbsorbed() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteReconciliationStore(database: database)
        let revision = WorkoutRevision(
            workoutID: "w1", kind: .edited,
            hevyUpdatedAt: Self.scoredAt.addingTimeInterval(100),
            scoredAt: Self.scoredAt
        )

        try await store.record([revision], observedAt: Self.scoredAt.addingTimeInterval(200), for: .owner)
        try await store.record([revision], observedAt: Self.scoredAt.addingTimeInterval(300), for: .owner)

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_revision")
        }
        #expect(count == 1)
    }

    @Test("A repeated nil-timestamp deletion is absorbed exactly like a timestamped one")
    func repeatedNilTimestampDeletionIsAbsorbed() async throws {
        // SQLite treats NULLs as pairwise distinct in a plain UNIQUE
        // constraint. A `.deleted` revision with no `deleted_at` at all
        // (`decodeIfPresent`, so a nil `hevyUpdatedAt` here is routine, not
        // an unparseable value) must still collide with itself, or every
        // pass that re-observes it would insert a fresh row forever.
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteReconciliationStore(database: database)
        let revision = WorkoutRevision(
            workoutID: "w1", kind: .deleted, hevyUpdatedAt: nil, scoredAt: Self.scoredAt
        )

        try await store.record([revision], observedAt: Self.scoredAt, for: .owner)
        try await store.record([revision], observedAt: Self.scoredAt.addingTimeInterval(100), for: .owner)
        try await store.record([revision], observedAt: Self.scoredAt.addingTimeInterval(200), for: .owner)

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_revision")
        }
        #expect(count == 1)
    }

    @Test("Different kinds for the same workout are separate rows")
    func differentKindsAreSeparateRows() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteReconciliationStore(database: database)

        try await store.record([
            WorkoutRevision(workoutID: "w1", kind: .edited, hevyUpdatedAt: Self.scoredAt, scoredAt: Self.scoredAt),
            WorkoutRevision(workoutID: "w1", kind: .deleted, hevyUpdatedAt: Self.scoredAt, scoredAt: Self.scoredAt)
        ], observedAt: Self.scoredAt, for: .owner)

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_revision")
        }
        #expect(count == 2)
    }

    // MARK: - cursor

    @Test("The cursor round-trips through advanceCursor and cursor(for:)")
    func cursorRoundTrips() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteReconciliationStore(database: database)

        #expect(try await store.cursor(for: .owner) == nil)

        try await store.advanceCursor(
            to: Self.scoredAt, lastPassAt: Self.scoredAt.addingTimeInterval(5), for: .owner
        )
        let first = try await store.cursor(for: .owner)
        #expect(first?.since == Self.scoredAt)
        #expect(first?.lastPassAt == Self.scoredAt.addingTimeInterval(5))

        // A second advance replaces, never appends: one cursor row per user.
        try await store.advanceCursor(
            to: Self.scoredAt.addingTimeInterval(3_600),
            lastPassAt: Self.scoredAt.addingTimeInterval(3_605),
            for: .owner
        )
        let second = try await store.cursor(for: .owner)
        #expect(second?.since == Self.scoredAt.addingTimeInterval(3_600))

        let rowCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM reconciliation_cursor")
        }
        #expect(rowCount == 1)
    }

    // MARK: - list

    @Test("list reports newest first, bounded, with title and standing XP joined in")
    func listReportsNewestFirstWithProjection() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeScoredWorkout(
                id: "w1", title: "Push day", xp: 250,
                occurredAt: Self.scoredAt, user: .owner, to: db
            )
        }
        let store = SQLiteReconciliationStore(database: database)

        try await store.record([
            WorkoutRevision(
                workoutID: "w1", kind: .edited,
                hevyUpdatedAt: Self.scoredAt.addingTimeInterval(3_600),
                scoredAt: Self.scoredAt
            )
        ], observedAt: Self.scoredAt.addingTimeInterval(3_700), for: .owner)
        try await store.record([
            WorkoutRevision(workoutID: "ghost", kind: .unscored, hevyUpdatedAt: Self.scoredAt, scoredAt: nil)
        ], observedAt: Self.scoredAt.addingTimeInterval(9_000), for: .owner)
        try await store.advanceCursor(
            to: Self.scoredAt.addingTimeInterval(9_000),
            lastPassAt: Self.scoredAt.addingTimeInterval(9_100),
            for: .owner
        )

        let payload = try await store.list(for: .owner)
        #expect(payload.lastPassAt == Self.scoredAt.addingTimeInterval(9_100))
        #expect(payload.since == Self.scoredAt.addingTimeInterval(9_000))
        #expect(payload.revisions.count == 2)

        // Newest (the unscored ghost, observed later) first.
        #expect(payload.revisions[0].workoutID == "ghost")
        #expect(payload.revisions[0].kind == .unscored)
        #expect(payload.revisions[0].title == nil)
        #expect(payload.revisions[0].standingXP == 0)

        #expect(payload.revisions[1].workoutID == "w1")
        #expect(payload.revisions[1].kind == .edited)
        #expect(payload.revisions[1].title == "Push day")
        #expect(payload.revisions[1].standingXP == 250)
    }

    @Test("list is bounded by maximumRevisionsListed")
    func listIsBounded() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteReconciliationStore(
            database: database,
            constants: ReconciliationConstants(maximumRevisionsListed: 2)
        )

        for index in 0..<5 {
            try await store.record([
                WorkoutRevision(
                    workoutID: "w\(index)", kind: .unscored,
                    hevyUpdatedAt: Self.scoredAt, scoredAt: nil
                )
            ], observedAt: Self.scoredAt.addingTimeInterval(Double(index)), for: .owner)
        }

        let payload = try await store.list(for: .owner)
        #expect(payload.revisions.count == 2)
        // Newest two: index 4 then index 3.
        #expect(payload.revisions.map(\.workoutID) == ["w4", "w3"])
    }

    @Test("list is scoped to the resolved user; another account's revisions are invisible")
    func listIsUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("someoneElse")
        let store = SQLiteReconciliationStore(database: database)

        try await store.record([
            WorkoutRevision(workoutID: "w1", kind: .unscored, hevyUpdatedAt: Self.scoredAt, scoredAt: nil)
        ], observedAt: Self.scoredAt, for: other)

        let payload = try await store.list(for: .owner)
        #expect(payload.revisions.isEmpty)
        #expect(payload.lastPassAt == nil)
        #expect(payload.since == nil)
    }
}
