import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteRecoveryEnergyWorkoutDebitError: Error, Equatable,
    CustomStringConvertible {
    case invalidCursor(Int64)
    case invalidLimit(Int)
    case invalidWorkoutID
    case invalidStartDate
    case invalidDate
    case invalidTitle
    case invalidCost(Int)
    case invalidFormulaVersion(Int)
    case invalidStoredDebit(sequence: Int64)

    public var description: String {
        switch self {
        case .invalidCursor(let cursor):
            "The workout Energy cursor must be non-negative; received \(cursor)."
        case .invalidLimit(let limit):
            "The workout Energy page limit is invalid; received \(limit)."
        case .invalidWorkoutID:
            "The workout Energy debit has an invalid or mismatched workout ID."
        case .invalidStartDate:
            "The workout Energy debit has an invalid or mismatched start date."
        case .invalidDate:
            "The workout Energy debit has an invalid or mismatched date."
        case .invalidTitle:
            "The workout Energy debit has an invalid or mismatched title."
        case .invalidCost(let cost):
            "The workout Energy debit cost is out of range; received \(cost)."
        case .invalidFormulaVersion(let version):
            "The workout Energy debit formula version must be positive; received \(version)."
        case .invalidStoredDebit(let sequence):
            "Stored workout Energy debit \(sequence) is invalid."
        }
    }
}

/// GRDB-backed insertion-cursor feed for immutable workout Energy debits.
public struct SQLiteRecoveryEnergyWorkoutDebitStore: WorkoutEnergyDebitStore {
    private let database: IronroadDatabase
    private let constants: WorkoutEnergyDebitConstants

    public init(
        database: IronroadDatabase,
        constants: WorkoutEnergyDebitConstants = .default
    ) {
        self.database = database
        self.constants = constants
    }

    public func debits(
        after sequence: Int64,
        limit: Int,
        for user: UserID
    ) async throws -> RecoveryEnergyWorkoutDebitPagePayload {
        guard sequence >= 0 else {
            throw SQLiteRecoveryEnergyWorkoutDebitError.invalidCursor(sequence)
        }
        guard (1...constants.maximumLimit).contains(limit) else {
            throw SQLiteRecoveryEnergyWorkoutDebitError.invalidLimit(limit)
        }

        let readLimit = limit + 1
        let fetched = try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT sequence, workout_id, started_at, occurred_at, title, cost,
                           formula_version
                    FROM recovery_energy_workout_debit
                    WHERE sequence > ? AND user_id = ?
                    ORDER BY sequence ASC
                    LIMIT ?
                """,
                arguments: [sequence, user.rawValue, readLimit]
            )
            return try rows.map { row in
                let storedSequence: Int64 = row["sequence"]
                let workoutID: String = row["workout_id"]
                let startedAt: Double? = row["started_at"]
                let occurredAt: Double = row["occurred_at"]
                let title: String = row["title"]
                let cost: Int = row["cost"]
                let formulaVersion: Int = row["formula_version"]
                guard storedSequence > 0,
                      !workoutID.isEmpty,
                      workoutID.utf8.count
                        <= WorkoutHistoryConstants.default.maximumWorkoutIDLength,
                      startedAt?.isFinite != false,
                      occurredAt.isFinite,
                      !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      (0...RecoveryEnergyRules.default.maximumBalance)
                        .contains(cost),
                      formulaVersion > 0
                else {
                    throw SQLiteRecoveryEnergyWorkoutDebitError.invalidStoredDebit(
                        sequence: storedSequence
                    )
                }
                return RecoveryEnergyWorkoutDebitPayload(
                    sequence: storedSequence,
                    workoutID: workoutID,
                    startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
                    occurredAt: Date(timeIntervalSince1970: occurredAt),
                    title: title,
                    cost: cost,
                    formulaVersion: formulaVersion
                )
            }
        }
        let hasMore = fetched.count > limit
        let debits = Array(fetched.prefix(limit))

        return RecoveryEnergyWorkoutDebitPagePayload(
            debits: debits,
            nextCursor: debits.last?.sequence ?? sequence,
            hasMore: hasMore
        )
    }
}

func validateRecoveryEnergyWorkoutDebit(
    _ debit: RecoveryEnergyWorkoutDebit,
    workoutID: String,
    occurredAt: Date,
    workout: WorkoutDetailPayload
) throws {
    guard !workoutID.isEmpty,
          debit.workoutID == workoutID,
          debit.workoutID == workout.id
    else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidWorkoutID
    }
    guard debit.occurredAt.timeIntervalSince1970.isFinite,
          debit.occurredAt == occurredAt,
          debit.occurredAt == workout.endedAt
    else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidDate
    }
    guard debit.startedAt == workout.startedAt else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidStartDate
    }
    guard debit.startedAt.map({ $0 <= debit.occurredAt }) != false else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidStartDate
    }
    guard !debit.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          debit.title == workout.title
    else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidTitle
    }
    guard (0...RecoveryEnergyRules.default.maximumBalance)
        .contains(debit.cost)
    else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidCost(debit.cost)
    }
    guard debit.formulaVersion > 0 else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidFormulaVersion(
            debit.formulaVersion
        )
    }
}

func writeRecoveryEnergyWorkoutDebit(
    _ debit: RecoveryEnergyWorkoutDebit,
    pendingXPDeadlineAt: Date,
    finalizationPolicy: WorkoutXPFinalizationPolicy = .default,
    to db: Database,
    for user: UserID
) throws {
    guard pendingXPDeadlineAt.timeIntervalSince1970.isFinite else {
        throw SQLiteStoreValidationError.invalidEnergyXPCommitDate
    }
    try db.execute(
        sql: """
            INSERT INTO recovery_energy_workout_debit
                (user_id, workout_id, started_at, occurred_at, title, cost, formula_version)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
        arguments: [
            user.rawValue,
            debit.workoutID,
            debit.startedAt?.timeIntervalSince1970,
            debit.occurredAt.timeIntervalSince1970,
            debit.title,
            debit.cost,
            debit.formulaVersion
        ]
    )
    try db.execute(
        sql: """
            INSERT INTO recovery_energy_xp_outcome (
                user_id, workout_id, challenge, status, deadline_at,
                multiplier_numerator, multiplier_denominator,
                formula_version, evidence_version,
                issued_energy_rules_version, finalization_policy
            ) VALUES (?, ?, ?, 'pending', ?, 1, 1, ?, ?, ?, ?)
            """,
        arguments: [
            user.rawValue,
            debit.workoutID,
            UUID().uuidString.lowercased(),
            pendingXPDeadlineAt.timeIntervalSince1970,
            RecoveryEnergyXPRules.default.formulaVersion,
            RecoveryEnergyXPRules.default.evidenceVersion,
            RecoveryEnergyRules.default.schemaVersion,
            finalizationPolicy.rawValue
        ]
    )
}
