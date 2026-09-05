import Foundation
import GRDB
import IronroadCore
import IronroadServer

public struct SQLiteNotificationPreferenceStore: NotificationPreferenceStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func current(for user: UserID) async throws -> NotificationPreferencesPayload {
        try await database.writer.read { db in
            try readPreferences(for: user, from: db)
        }
    }

    public func replace(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) async throws -> NotificationPreferenceReplaceResult {
        guard expectedRevision >= 1, at.timeIntervalSince1970.isFinite else {
            throw WorkoutOutcomeStoreError.validation
        }
        return try await database.writer.write { db in
            let current = try readPreferences(for: user, from: db)
            guard current.revision == expectedRevision else {
                return .conflict(current: current)
            }
            try db.execute(
                sql: """
                    UPDATE notification_preference
                    SET workout_summaries = ?, level_ups = ?, loot_ready = ?,
                        zero_xp_diagnostics = ?, decay_warnings = ?,
                        bonus_events = ?, revision = revision + 1,
                        updated_at = ?
                    WHERE user_id = ? AND singleton_id = 1 AND revision = ?
                    """,
                arguments: [
                    preferences.workoutSummaries ? 1 : 0,
                    preferences.levelUps ? 1 : 0,
                    preferences.lootReady ? 1 : 0,
                    preferences.zeroXPDiagnostics ? 1 : 0,
                    preferences.decayWarnings ? 1 : 0,
                    preferences.bonusEvents ? 1 : 0,
                    at.timeIntervalSince1970,
                    user.rawValue,
                    expectedRevision
                ]
            )
            guard db.changesCount == 1 else {
                return .conflict(current: try readPreferences(for: user, from: db))
            }
            return .updated(try readPreferences(for: user, from: db))
        }
    }
}

private func readPreferences(
    for user: UserID,
    from db: Database
) throws -> NotificationPreferencesPayload {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT schema_version, workout_summaries, level_ups, loot_ready,
                   zero_xp_diagnostics, decay_warnings, bonus_events, revision
            FROM notification_preference WHERE user_id = ? AND singleton_id = 1
            """,
        arguments: [user.rawValue]
    ) else { throw WorkoutOutcomeStoreError.corruption }
    let boolColumns = [
        "workout_summaries", "level_ups", "loot_ready",
        "zero_xp_diagnostics", "decay_warnings", "bonus_events"
    ]
    guard boolColumns.allSatisfy({ (row[$0] as Int) == 0 || (row[$0] as Int) == 1 }) else {
        throw WorkoutOutcomeStoreError.corruption
    }
    let payload = NotificationPreferencesPayload(
        schemaVersion: row["schema_version"],
        revision: row["revision"],
        preferences: NotificationPreferenceSet(
            workoutSummaries: row["workout_summaries"] as Int == 1,
            levelUps: row["level_ups"] as Int == 1,
            lootReady: row["loot_ready"] as Int == 1,
            zeroXPDiagnostics: row["zero_xp_diagnostics"] as Int == 1,
            decayWarnings: row["decay_warnings"] as Int == 1,
            bonusEvents: row["bonus_events"] as Int == 1
        )
    )
    do {
        return try payload.validated()
    } catch {
        throw WorkoutOutcomeStoreError.corruption
    }
}
