import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteReconciliationStoreError: Error, Equatable, CustomStringConvertible {
    case invalidKind(workoutID: String, kind: String)
    case invalidLimit

    public var description: String {
        switch self {
        case .invalidKind(let workoutID, let kind):
            "Workout revision \(workoutID) has an unrecognised kind '\(kind)' in SQLite."
        case .invalidLimit: "The pending revision limit is invalid."
        }
    }
}

/// `GET /reconciliation`'s persistence. Writes only `workout_revision` and
/// `reconciliation_cursor` — nothing here ever touches `xp_award`, `xp_event`
/// or `workout_log`, and nothing in those tables is read any differently
/// because this store exists. `WorkoutReconciliationService` is the only
/// writer; the route (`GET /reconciliation`) is the only other reader.
public struct SQLiteReconciliationStore: ReconciliationStore {
    private let database: IronroadDatabase
    private let constants: ReconciliationConstants

    public init(
        database: IronroadDatabase,
        constants: ReconciliationConstants = .default
    ) {
        self.database = database
        self.constants = constants
    }

    public func cursor(for user: UserID) async throws -> ReconciliationCursor? {
        try await database.writer.read { db in
            try Self.readCursor(from: db, for: user)
        }
    }

    /// Only the ids one pass's events actually mention are ever queried, so
    /// a long-lived account's history is never scanned in full.
    public func scoringFacts(
        workoutIDs: [String],
        for user: UserID
    ) async throws -> [String: ScoringFact] {
        guard !workoutIDs.isEmpty else { return [:] }

        return try await database.writer.read { db in
            var facts: [String: ScoringFact] = [:]

            let placeholders = workoutIDs.map { _ in "?" }.joined(separator: ", ")
            let awardRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT
                        award.workout_id AS workout_id,
                        MIN(award.occurred_at) AS occurred_at,
                        (
                            SELECT ingest.since FROM ingest
                            WHERE ingest.workout_id = award.workout_id
                              AND ingest.user_id = award.user_id
                        ) AS ingest_since
                    FROM xp_award award
                    WHERE award.user_id = ? AND award.workout_id IN (\(placeholders))
                    GROUP BY award.workout_id
                    """,
                arguments: StatementArguments([user.rawValue] + workoutIDs)
            )
            for row in awardRows {
                let workoutID: String = row["workout_id"]
                let ingestSince: Double? = row["ingest_since"]
                let occurredAt: Double = row["occurred_at"]
                facts[workoutID] = .scored(
                    at: Date(timeIntervalSince1970: ingestSince ?? occurredAt)
                )
            }

            // Only ids the award query above did not already resolve: a
            // scored workout is `.scored` regardless of what `ingest` says,
            // per Decision 2. Restricted to `inFlight`/`failed` — the two
            // states `SQLiteIngestLedger` uses for a claim not yet scored —
            // so a `completed` ingest row with no award (a ledger repaired
            // to completed without ever recording XP) reports `.unknown`
            // rather than being mistaken for the retry service's business.
            let remaining = workoutIDs.filter { facts[$0] == nil }
            if !remaining.isEmpty {
                let remainingPlaceholders = remaining.map { _ in "?" }.joined(separator: ", ")
                let ingestWorkoutIDs = try String.fetchAll(
                    db,
                    sql: """
                        SELECT DISTINCT workout_id FROM ingest
                        WHERE user_id = ? AND state IN ('inFlight', 'failed')
                          AND workout_id IN (\(remainingPlaceholders))
                        """,
                    arguments: StatementArguments([user.rawValue] + remaining)
                )
                for workoutID in ingestWorkoutIDs {
                    facts[workoutID] = .inFlight
                }
            }

            // Its row is completed with no award, because the award is under the
            // ID of the lift logged here.
            let repeats = try String.fetchAll(
                db, sql: "SELECT workout_id FROM logged_workout_repeat WHERE user_id = ? AND workout_id IN (\(placeholders))",
                arguments: StatementArguments([user.rawValue] + workoutIDs))
            for workoutID in repeats where facts[workoutID] == nil {
                facts[workoutID] = .repeatOfLogged
            }
            let leftOut = try String.fetchAll(
                db, sql: "SELECT workout_id FROM hevy_workout_left_out WHERE user_id = ? AND workout_id IN (\(placeholders))",
                arguments: StatementArguments([user.rawValue] + workoutIDs))
            for workoutID in leftOut where facts[workoutID] == nil {
                facts[workoutID] = .leftOut
            }

            for workoutID in workoutIDs where facts[workoutID] == nil {
                facts[workoutID] = .unknown
            }
            return facts
        }
    }

    /// The migration's `idx_workout_revision_identity` (on `user_id,
    /// workout_id, kind, COALESCE(hevy_updated_at, -1)`) makes a repeat a
    /// no-op — a pass that re-observes an id inside the cursor's overlap
    /// window, or after retrying a failed pass, writes nothing new for it.
    /// The `COALESCE` matters: SQLite treats NULLs as pairwise distinct in a
    /// plain UNIQUE constraint, and a `.deleted` revision with no
    /// `deleted_at` is a routine, nil `hevy_updated_at` — without folding
    /// nil onto one sentinel, the same nil-timestamp deletion would insert a
    /// fresh row every pass instead of colliding.
    public func record(
        _ revisions: [WorkoutRevision],
        observedAt: Date,
        for user: UserID
    ) async throws {
        guard !revisions.isEmpty else { return }
        try await database.writer.write { db in
            for revision in revisions {
                try db.execute(
                    sql: """
                        INSERT INTO workout_revision (
                            user_id, workout_id, kind, hevy_updated_at, scored_at, observed_at
                        ) VALUES (?, ?, ?, ?, ?, ?)
                        ON CONFLICT (user_id, workout_id, kind, COALESCE(hevy_updated_at, -1))
                        DO NOTHING
                        """,
                    arguments: [
                        user.rawValue,
                        revision.workoutID,
                        revision.kind.rawValue,
                        revision.hevyUpdatedAt?.timeIntervalSince1970,
                        revision.scoredAt?.timeIntervalSince1970,
                        observedAt.timeIntervalSince1970
                    ]
                )
            }
        }
    }

    public func advanceCursor(to since: Date, lastPassAt: Date, for user: UserID) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO reconciliation_cursor (user_id, since, last_pass_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(user_id) DO UPDATE SET
                        since = excluded.since,
                        last_pass_at = excluded.last_pass_at
                    """,
                arguments: [user.rawValue, since.timeIntervalSince1970, lastPassAt.timeIntervalSince1970]
            )
        }
    }

    public func pendingApplications(limit: Int, for user: UserID) async throws -> [PendingWorkoutRevision] {
        guard (1...constants.maximumRevisionsListed).contains(limit) else { throw SQLiteReconciliationStoreError.invalidLimit }
        return try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT revision.id, revision.workout_id, revision.kind
                FROM workout_revision revision
                WHERE revision.user_id = ? AND revision.kind IN ('edited', 'deleted')
                  AND NOT EXISTS (
                    SELECT 1 FROM workout_revision_application application
                    WHERE application.user_id = revision.user_id
                      AND application.cause_key = 'hevy-revision:' || revision.id
                  )
                ORDER BY COALESCE(revision.hevy_updated_at, revision.observed_at), revision.id
                LIMIT ?
                """, arguments: [user.rawValue, limit]).map { row in
                    let raw: String = row["kind"]
                    guard let kind = WorkoutRevisionKind(rawValue: raw) else {
                        throw SQLiteReconciliationStoreError.invalidKind(workoutID: row["workout_id"], kind: raw)
                    }
                    return .init(revisionID: row["id"], workoutID: row["workout_id"], kind: kind)
                }
        }
    }

    public func list(for user: UserID) async throws -> ReconciliationPayload {
        try await database.writer.read { db in
            let cursor = try Self.readCursor(from: db, for: user)

            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT
                        revision.workout_id AS workout_id,
                        revision.kind AS kind,
                        revision.hevy_updated_at AS hevy_updated_at,
                        revision.scored_at AS scored_at,
                        revision.observed_at AS observed_at,
                        workout_log.title AS title,
                        (
                            SELECT COALESCE(SUM(xp_event.xp), 0) FROM xp_event
                            WHERE xp_event.user_id = revision.user_id
                              AND xp_event.workout_id = revision.workout_id
                              AND xp_event.kind = 'earned'
                        ) AS standing_xp
                    FROM workout_revision revision
                    LEFT JOIN workout_log
                      ON workout_log.workout_id = revision.workout_id
                     AND workout_log.user_id = revision.user_id
                    WHERE revision.user_id = ?
                    ORDER BY revision.observed_at DESC, revision.id DESC
                    LIMIT ?
                    """,
                arguments: [user.rawValue, constants.maximumRevisionsListed]
            )

            let revisions = try rows.map { row -> ReconciliationRevisionPayload in
                let workoutID: String = row["workout_id"]
                let kindRaw: String = row["kind"]
                guard let kind = WorkoutRevisionKind(rawValue: kindRaw) else {
                    throw SQLiteReconciliationStoreError.invalidKind(
                        workoutID: workoutID,
                        kind: kindRaw
                    )
                }
                let hevyUpdatedAt: Double? = row["hevy_updated_at"]
                let scoredAt: Double? = row["scored_at"]
                let observedAt: Double = row["observed_at"]
                let standingXP: Double = row["standing_xp"]
                return ReconciliationRevisionPayload(
                    workoutID: workoutID,
                    kind: kind,
                    hevyUpdatedAt: hevyUpdatedAt.map(Date.init(timeIntervalSince1970:)),
                    scoredAt: scoredAt.map(Date.init(timeIntervalSince1970:)),
                    observedAt: Date(timeIntervalSince1970: observedAt),
                    title: row["title"],
                    standingXP: standingXP
                )
            }

            return ReconciliationPayload(
                lastPassAt: cursor?.lastPassAt,
                since: cursor?.since,
                revisions: revisions
            )
        }
    }

    private static func readCursor(from db: Database, for user: UserID) throws -> ReconciliationCursor? {
        guard let row = try Row.fetchOne(
            db,
            sql: "SELECT since, last_pass_at FROM reconciliation_cursor WHERE user_id = ?",
            arguments: [user.rawValue]
        ) else {
            return nil
        }
        return ReconciliationCursor(
            since: Date(timeIntervalSince1970: row["since"]),
            lastPassAt: Date(timeIntervalSince1970: row["last_pass_at"])
        )
    }
}
