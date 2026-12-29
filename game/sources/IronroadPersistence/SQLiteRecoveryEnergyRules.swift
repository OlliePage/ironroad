import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The server's Energy rules history. Empty means v1 throughout, which is what
/// every test database and every server before rules v2 has.
func readRecoveryEnergyRulesSchedule(from db: Database) throws -> RecoveryEnergyRulesSchedule {
    let epochs = try Row.fetchAll(db, sql: """
        SELECT schema_version, effective_from FROM recovery_energy_rules_epoch ORDER BY effective_from
        """).map {
        RecoveryEnergyRulesEpoch(schemaVersion: $0["schema_version"],
                                 effectiveFrom: Date(timeIntervalSince1970: $0["effective_from"]))
    }
    return try RecoveryEnergyRulesSchedule(epochs: epochs).validated()
}

public enum SQLiteRecoveryEnergyRules {
    /// Called once at boot with the configured version. When it differs from
    /// the version in force, a new epoch starting now is appended; otherwise
    /// nothing changes. History is never rewritten, so a later rollback to v1
    /// is another epoch, and every earlier workout keeps the rules it had.
    @discardableResult
    public static func record(version: Int, at now: Date,
                              in database: IronroadDatabase) async throws -> RecoveryEnergyRulesSchedule {
        guard RecoveryEnergyRules.supported(schemaVersion: version) != nil else {
            throw RecoveryEnergyValidationError.unsupportedSchemaVersion(version)
        }
        guard now.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyValidationError.invalidEventDate
        }
        return try await database.writer.write { db in
            let current = try readRecoveryEnergyRulesSchedule(from: db)
            guard current.latestRules.schemaVersion != version else { return current }
            if let last = current.epochs.last, last.effectiveFrom >= now {
                // A clock behind the last switch cannot order a new one.
                throw RecoveryEnergyValidationError.invalidEventDate
            }
            try db.execute(sql: """
                INSERT INTO recovery_energy_rules_epoch (effective_from, schema_version, recorded_at)
                VALUES (?, ?, ?)
                """, arguments: [now.timeIntervalSince1970, version, now.timeIntervalSince1970])
            return try readRecoveryEnergyRulesSchedule(from: db)
        }
    }

    public static func schedule(in database: IronroadDatabase) async throws -> RecoveryEnergyRulesSchedule {
        try await database.writer.read { try readRecoveryEnergyRulesSchedule(from: $0) }
    }
}

/// The rules for a workout starting at `startedAt` (or ending at `occurredAt`
/// when the start is unknown) and, for an effort formula, the player's
/// previous Hevy sessions' pre-modifier XP. Only workouts with a debit are
/// Hevy sessions; their `unmodified_base_xp` is the same `E` a v2 cost uses.
func readRecoveryEnergyCostContext(workoutID: String, startedAt: Date?, occurredAt: Date,
                                   for user: UserID, from db: Database) throws -> RecoveryEnergyCostContext {
    let boundary = startedAt ?? occurredAt
    let rules = try readRecoveryEnergyRulesSchedule(from: db).rules(at: boundary)
    guard rules.effortReferenceCost != nil else { return RecoveryEnergyCostContext(rules: rules, referenceEfforts: []) }
    let earliest = boundary.addingTimeInterval(-rules.effortReferenceWindow)
    let history = try Row.fetchAll(db, sql: """
        SELECT COALESCE(debit.started_at, debit.occurred_at) AS started_at, award.unmodified_base_xp AS effort
        FROM recovery_energy_workout_debit debit
        JOIN workout_base_award award ON award.user_id = debit.user_id AND award.workout_id = debit.workout_id
        JOIN workout_log log ON log.user_id = debit.user_id AND log.workout_id = debit.workout_id
        WHERE debit.user_id = ? AND debit.workout_id <> ? AND log.deleted_at IS NULL
          AND COALESCE(debit.started_at, debit.occurred_at) >= ?
          AND COALESCE(debit.started_at, debit.occurred_at) < ?
          AND award.unmodified_base_xp > 0
        """, arguments: [user.rawValue, workoutID, earliest.timeIntervalSince1970, boundary.timeIntervalSince1970]
    ).map { RecoveryEnergyEffortSample(startedAt: Date(timeIntervalSince1970: $0["started_at"]), effortXP: $0["effort"]) }
    return RecoveryEnergyCostContext(
        rules: rules,
        referenceEfforts: RecoveryEnergyCalculator.effortReferenceSample(history: history, before: boundary, rules: rules)
    )
}
