import Foundation
import GRDB
import IronroadCore
import IronroadServer

public struct SQLiteGameEventStore: WorkoutOutcomeStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func unseen(limit: Int, for user: UserID) async throws -> WorkoutOutcomePage {
        try await unseen(limit: limit, includeDecayDigests: true, for: user)
    }

    public func unseen(limit: Int, includeDecayDigests: Bool, for user: UserID) async throws -> WorkoutOutcomePage {
        guard (1...50).contains(limit) else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.read { db in
            let selection = """
                SELECT 'outcome' AS kind, event.event_id, event.finalized_at, event.occurred_at,
                    event.source = 'healthKit' AND event.finalized_at - event.occurred_at >= \(WorkoutOutcomeNotices.lifeSeconds) AS is_old_news
                FROM game_event event
                JOIN event_receipt receipt ON receipt.event_id = event.event_id
                    AND receipt.user_id = event.user_id
                -- A deleted workout is off the Log, so its result opens on
                -- nothing. What its going took away is a correction of its own.
                LEFT JOIN workout_log workout ON workout.workout_id = event.workout_id
                    AND workout.user_id = event.user_id
                WHERE event.user_id = ? AND event.state = 'terminal' AND receipt.seen_at IS NULL
                    AND workout.deleted_at IS NULL
                UNION ALL
                SELECT 'correction' AS kind, event_id, finalized_at, occurred_at, 0 AS is_old_news
                FROM correction_event WHERE user_id = ? AND seen_at IS NULL
                UNION ALL
                SELECT 'decay_digest' AS kind, event_id, finalized_at, occurred_at, 0 AS is_old_news
                FROM decay_digest_event WHERE user_id = ? AND seen_at IS NULL AND ? = 1
                """
            let unseenCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM (\(selection))",
                                               arguments: [user.rawValue, user.rawValue, user.rawValue, includeDecayDigests]) ?? 0
            // Old news waits unread, so by age alone a page of it would keep
            // today's results from the apps. It fills what they leave, and the
            // page keeps the oldest-first order the apps insist on. Of several
            // finished at one moment the page takes what happened first. It still
            // lists those by id, for an app refuses a page in any other order,
            // and puts them in their own order itself (`finishedBefore`).
            let choice = "SELECT * FROM (\(selection)) ORDER BY is_old_news, finalized_at, occurred_at, event_id LIMIT ?"
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM (\(choice)) ORDER BY finalized_at, event_id",
                                       arguments: [user.rawValue, user.rawValue, user.rawValue, includeDecayDigests, limit])
            let items = try rows.map { row -> ProgressionInboxItem in
                let eventID: String = row["event_id"]
                switch row["kind"] as String {
                case "outcome": return .outcome(try requireStoredOutcome(eventID: eventID, for: user, from: db))
                case "correction":
                    guard let value = try readStoredCorrection(eventID: eventID, for: user, from: db) else {
                        throw WorkoutOutcomeStoreError.corruption
                    }
                    return .correction(value)
                case "decay_digest":
                    guard let value = try readStoredDecayDigest(eventID: eventID, for: user, from: db) else {
                        throw WorkoutOutcomeStoreError.corruption
                    }
                    return .decayDigest(value)
                default: throw WorkoutOutcomeStoreError.corruption
                }
            }
            return WorkoutOutcomePage(items: items, unseenCount: unseenCount, hasMore: unseenCount > rows.count)
        }
    }

    public func outcome(eventID: String, for user: UserID) async throws -> WorkoutOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.read { db in
            try storedOutcomeOrCorruption(eventID: eventID, for: user, from: db)
        }
    }

    public func resultID(ofWorkout workoutID: String, for user: UserID) async throws -> String? {
        try await database.writer.read { db in
            // The source is there for the index. Each files its results under the workout's own ID.
            try String.fetchOne(db, sql: """
                SELECT event_id FROM game_event
                WHERE source IN ('hevy', 'healthKit') AND source_workout_id = ? AND user_id = ? AND state = 'terminal'
                ORDER BY finalized_at DESC, created_at DESC, schema_version DESC, event_id LIMIT 1
                """, arguments: [workoutID, user.rawValue])
        }
    }

    public func markSeen(
        eventID: String,
        at: Date,
        for user: UserID
    ) async throws -> WorkoutOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              at.timeIntervalSince1970.isFinite else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.write { db in
            guard let current = try storedOutcomeOrCorruption(
                eventID: eventID,
                for: user,
                from: db
            ) else { return nil }
            guard at >= current.finalizedAt else {
                throw WorkoutOutcomeStoreError.validation
            }
            try db.execute(
                sql: """
                    UPDATE event_receipt SET seen_at = ?
                    WHERE event_id = ? AND user_id = ? AND seen_at IS NULL
                    """,
                arguments: [at.timeIntervalSince1970, eventID, user.rawValue]
            )
            return try requireStoredOutcome(eventID: eventID, for: user, from: db)
        }
    }

    public func correction(eventID: String, for user: UserID) async throws -> CorrectionOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { throw WorkoutOutcomeStoreError.validation }
        return try await database.writer.read { db in try readStoredCorrection(eventID: eventID, for: user, from: db) }
    }

    public func markCorrectionSeen(eventID: String, at: Date, for user: UserID) async throws -> CorrectionOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID), at.timeIntervalSince1970.isFinite else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.write { db in
            guard let current = try readStoredCorrection(eventID: eventID, for: user, from: db) else { return nil }
            guard at >= current.finalizedAt else { throw WorkoutOutcomeStoreError.validation }
            try db.execute(sql: "UPDATE correction_event SET seen_at = ? WHERE user_id = ? AND event_id = ? AND seen_at IS NULL",
                           arguments: [at.timeIntervalSince1970, user.rawValue, eventID])
            return try readStoredCorrection(eventID: eventID, for: user, from: db)
        }
    }

    public func decayDigest(eventID: String, for user: UserID) async throws -> DecayDigestOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { throw WorkoutOutcomeStoreError.validation }
        return try await database.writer.read { db in try readStoredDecayDigest(eventID: eventID, for: user, from: db) }
    }

    public func markDecayDigestSeen(eventID: String, at: Date, for user: UserID) async throws -> DecayDigestOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID), at.timeIntervalSince1970.isFinite,
              at.timeIntervalSince1970 >= -62_135_596_800, at.timeIntervalSince1970 < 253_402_300_800 else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.write { db in
            guard let current = try readStoredDecayDigest(eventID: eventID, for: user, from: db) else { return nil }
            guard at >= current.finalizedAt else { throw WorkoutOutcomeStoreError.validation }
            try db.execute(sql: "UPDATE decay_digest_event SET seen_at = ? WHERE user_id = ? AND event_id = ? AND seen_at IS NULL",
                           arguments: [at.timeIntervalSince1970, user.rawValue, eventID])
            return try readStoredDecayDigest(eventID: eventID, for: user, from: db)
        }
    }

}

private func storedOutcomeOrCorruption(
    eventID: String,
    for user: UserID,
    from db: Database
) throws -> WorkoutOutcomePayload? {
    if let outcome = try readStoredWorkoutOutcome(eventID: eventID, for: user, from: db) {
        // Here, not in `readStoredWorkoutOutcome`: the finaliser takes its level
        // notices from that, and a flat receipt must not be hidden from it.
        return outcome.restoringProgressionBeforeAward()
    }
    let state = try String.fetchOne(
        db,
        sql: "SELECT state FROM game_event WHERE event_id = ? AND user_id = ?",
        arguments: [eventID, user.rawValue]
    )
    if state == "terminal" { throw WorkoutOutcomeStoreError.corruption }
    return nil
}

private func requireStoredOutcome(
    eventID: String,
    for user: UserID,
    from db: Database
) throws -> WorkoutOutcomePayload {
    guard let outcome = try storedOutcomeOrCorruption(eventID: eventID, for: user, from: db) else {
        throw WorkoutOutcomeStoreError.corruption
    }
    return outcome
}
