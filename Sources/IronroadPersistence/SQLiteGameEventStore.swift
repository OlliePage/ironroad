import Foundation
import GRDB
import IronroadCore
import IronroadServer

public struct SQLiteGameEventStore: WorkoutOutcomeStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func unseen(limit: Int) async throws -> WorkoutOutcomePage {
        guard (1...50).contains(limit) else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.read { db in
            let unseenCount = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*)
                    FROM game_event event
                    JOIN event_receipt receipt ON receipt.event_id = event.event_id
                    WHERE event.state = 'terminal' AND receipt.seen_at IS NULL
                    """
            ) ?? 0
            let eventIDs = try String.fetchAll(
                db,
                sql: """
                    SELECT event.event_id
                    FROM game_event event
                    JOIN event_receipt receipt ON receipt.event_id = event.event_id
                    WHERE event.state = 'terminal' AND receipt.seen_at IS NULL
                    ORDER BY event.finalized_at ASC, event.event_id ASC
                    LIMIT ?
                    """,
                arguments: [limit + 1]
            )
            let selected = Array(eventIDs.prefix(limit))
            let outcomes = try selected.map {
                try requireStoredOutcome(eventID: $0, from: db)
            }
            return WorkoutOutcomePage(
                outcomes: outcomes,
                unseenCount: unseenCount,
                hasMore: eventIDs.count > limit
            )
        }
    }

    public func outcome(eventID: String) async throws -> WorkoutOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.read { db in
            try storedOutcomeOrCorruption(eventID: eventID, from: db)
        }
    }

    public func markSeen(
        eventID: String,
        at: Date
    ) async throws -> WorkoutOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              at.timeIntervalSince1970.isFinite else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.write { db in
            guard let current = try storedOutcomeOrCorruption(
                eventID: eventID,
                from: db
            ) else { return nil }
            guard at >= current.finalizedAt else {
                throw WorkoutOutcomeStoreError.validation
            }
            try db.execute(
                sql: """
                    UPDATE event_receipt SET seen_at = ?
                    WHERE event_id = ? AND seen_at IS NULL
                    """,
                arguments: [at.timeIntervalSince1970, eventID]
            )
            return try requireStoredOutcome(eventID: eventID, from: db)
        }
    }
}

private func storedOutcomeOrCorruption(
    eventID: String,
    from db: Database
) throws -> WorkoutOutcomePayload? {
    if let outcome = try readStoredWorkoutOutcome(eventID: eventID, from: db) {
        return outcome
    }
    let state = try String.fetchOne(
        db,
        sql: "SELECT state FROM game_event WHERE event_id = ?",
        arguments: [eventID]
    )
    if state == "terminal" { throw WorkoutOutcomeStoreError.corruption }
    return nil
}

private func requireStoredOutcome(
    eventID: String,
    from db: Database
) throws -> WorkoutOutcomePayload {
    guard let outcome = try storedOutcomeOrCorruption(eventID: eventID, from: db) else {
        throw WorkoutOutcomeStoreError.corruption
    }
    return outcome
}
