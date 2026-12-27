import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum RecoveryEnergyRepriceError: Error, Equatable, CustomStringConvertible {
    case invalidOperationID
    case rulesV3NotInForce(latestVersion: Int)

    public var description: String {
        switch self {
        case .invalidOperationID: "Re-price operation names are 1-128 letters, digits, '.', '_' or '-'."
        case .rulesV3NotInForce(let latest):
            "Energy rules v\(latest) are in force. Deploy with ENERGY_RULES_VERSION=3 before re-pricing, "
                + "or new workouts would keep being priced by the rules being withdrawn. Nothing was changed."
        }
    }
}

/// What `energy-reprice` did, or would do, to each workout it touched.
public struct RecoveryEnergyRepriceReport: Codable, Equatable, Sendable {
    public struct Workout: Codable, Equatable, Sendable {
        public let userID: String
        public let workoutID: String
        public let title: String
        public let oldCost: Int
        public let newCost: Int
        public let oldBalance: Int?
        public let newBalance: Int?
        public let oldTier: String?
        public let newTier: String?
        public let oldMultiplier: String
        public let newMultiplier: String
        public let xpBefore: Double
        public let xpAfter: Double
        public let result: String
    }

    public let operationID: String
    public let dryRun: Bool
    public let revisionsWritten: Int
    public let workouts: [Workout]

    /// The operator's before/after view, one line per workout.
    public func table() -> String {
        func balance(_ value: Int?) -> String { value.map(String.init) ?? "-" }
        let header = ["workout", "title", "cost", "balance", "tier", "multiplier", "XP", "result"]
        let rows = workouts.map { workout -> [String] in
            [workout.workoutID, workout.title,
             workout.oldCost == workout.newCost ? "\(workout.oldCost)" : "\(workout.oldCost) -> \(workout.newCost)",
             "\(balance(workout.oldBalance)) -> \(balance(workout.newBalance))",
             "\(workout.oldTier ?? "-") -> \(workout.newTier ?? "-")",
             "\(workout.oldMultiplier) -> \(workout.newMultiplier)",
             "\(Self.xp(workout.xpBefore)) -> \(Self.xp(workout.xpAfter))",
             workout.result]
        }
        let widths = header.indices.map { column in
            ([header] + rows).map { $0[column].count }.max() ?? 0
        }
        func line(_ cells: [String]) -> String {
            cells.enumerated().map { $0.element.padding(toLength: widths[$0.offset], withPad: " ", startingAt: 0) }
                .joined(separator: "  ").trimmingCharacters(in: .whitespaces)
        }
        var lines = [line(header)] + rows.map(line)
        lines.append("\(revisionsWritten) cost revision(s) \(dryRun ? "would be" : "were") written. "
            + (dryRun ? "Dry run: nothing was changed." : "Operation \(operationID) applied."))
        return lines.joined(separator: "\n")
    }

    static func xp(_ value: Double) -> String { String(format: "%.1f", value) }
    static func multiplier(numerator: Int, denominator: Int) -> String {
        "x" + String(format: "%.2f", Double(numerator) / Double(max(denominator, 1)))
    }
}

private struct RepriceRehearsal: Error {
    let revisions: Int
    let workouts: [RecoveryEnergyRepriceReport.Workout]
}

extension SQLiteRecoveryEnergyXPStore {
    /// Ollie's ruling of 14 Oct 2026: rules v2's effort cost is withdrawn.
    public static let rulesV2WithdrawnReason = "rules v2 withdrawn 14 Oct 2026"

    /// Re-prices every rules-v2 debit at the v1 duration cost, then rescores
    /// each workout whose pre-workout Energy those prices fed. One write
    /// transaction per account; a dry run builds the same report and rolls it
    /// all back. Idempotent: a second run finds the revisions written and the
    /// tiers already moved, and changes nothing. Everybody who was charged a
    /// withdrawn price has their turn, unless `player` names one.
    public func repriceWithdrawnRulesV2(operationID: String, now: Date, dryRun: Bool,
                                        only player: UserID? = nil) async throws -> RecoveryEnergyRepriceReport {
        guard ProjectionOperations.isValidOperationID(operationID) else { throw RecoveryEnergyRepriceError.invalidOperationID }
        try validate(occurredAt: now)
        // Re-pricing while v2 still prices new workouts would leave every
        // later workout at the withdrawn price with no revision to fix it.
        let latest = try await SQLiteRecoveryEnergyRules.schedule(in: database).latestRules.schemaVersion
        guard latest >= 3 else { throw RecoveryEnergyRepriceError.rulesV3NotInForce(latestVersion: latest) }
        let users = try await database.writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT user_id FROM recovery_energy_workout_debit WHERE formula_version = 2
                UNION SELECT user_id FROM recovery_energy_debit_revision ORDER BY 1
                """)
        }.filter { player == nil || $0 == player?.rawValue }
        var revisions = 0
        var workouts: [RecoveryEnergyRepriceReport.Workout] = []
        for rawUser in users {
            let user = try UserID(rawUser)
            let part: RepriceRehearsal
            do {
                part = try await database.writer.write { db in
                    let result = try reprice(operationKey: "energy-reprice:" + operationID, now: now, in: db, for: user)
                    // Thrown, not returned, so GRDB rolls the transaction back.
                    if dryRun { throw result }
                    return result
                }
            } catch let rehearsal as RepriceRehearsal {
                part = rehearsal
            }
            revisions += part.revisions
            workouts += part.workouts
        }
        return RecoveryEnergyRepriceReport(operationID: operationID, dryRun: dryRun,
                                           revisionsWritten: revisions, workouts: workouts)
    }

    private func reprice(operationKey: String, now: Date, in db: Database, for user: UserID) throws -> RepriceRehearsal {
        let unrevised = try Row.fetchAll(db, sql: """
            SELECT debit.workout_id, debit.started_at, debit.occurred_at
            FROM recovery_energy_workout_debit debit
            LEFT JOIN recovery_energy_debit_revision revision ON revision.workout_id = debit.workout_id
            WHERE debit.user_id = ? AND debit.formula_version = 2 AND revision.workout_id IS NULL
            ORDER BY debit.sequence
            """, arguments: [user.rawValue])
        for debit in unrevised {
            let cost = RecoveryEnergyCalculator.workoutCost(
                startedAt: (debit["started_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
                endedAt: Date(timeIntervalSince1970: debit["occurred_at"]), rules: .v1)
            try db.execute(sql: """
                INSERT INTO recovery_energy_debit_revision
                    (user_id, workout_id, revised_cost, formula_version, reason, operation_key, recorded_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, debit["workout_id"] as String, cost,
                                 RecoveryEnergyRules.v1.workoutFormulaVersion, Self.rulesV2WithdrawnReason,
                                 operationKey, now.timeIntervalSince1970])
        }

        // Every re-priced workout (listed so the operator sees its new cost),
        // and every Energy-scored workout whose stored starting balance could
        // hold a withdrawn price: it started before this run, after a re-priced
        // debit. Only those (`fed`) are rechecked; nothing else can have been
        // mis-scored by v2's prices, so nothing else is touched.
        let candidates = try Row.fetchAll(db, sql: """
            SELECT outcome.workout_id, outcome.status, outcome.tier, outcome.pre_workout_balance,
                   outcome.multiplier_numerator, outcome.multiplier_denominator,
                   outcome.formula_version, outcome.evidence_version, outcome.finalization_policy,
                   outcome.evidence_source, outcome.scored_status,
                   debit.started_at, debit.title, debit.cost, revision.revised_cost,
                   (COALESCE(debit.started_at, debit.occurred_at) < ? AND EXISTS (
                       SELECT 1 FROM recovery_energy_debit_revision other
                       JOIN recovery_energy_workout_debit earlier
                         ON earlier.user_id = other.user_id AND earlier.workout_id = other.workout_id
                       WHERE other.user_id = outcome.user_id AND other.workout_id <> outcome.workout_id
                         AND earlier.occurred_at < COALESCE(debit.started_at, debit.occurred_at))) AS fed
            FROM recovery_energy_xp_outcome outcome
            JOIN recovery_energy_workout_debit debit
              ON debit.user_id = outcome.user_id AND debit.workout_id = outcome.workout_id
            LEFT JOIN recovery_energy_debit_revision revision
              ON revision.user_id = outcome.user_id AND revision.workout_id = outcome.workout_id
            WHERE outcome.user_id = ? AND (revision.workout_id IS NOT NULL OR fed)
            ORDER BY debit.started_at, debit.sequence
            """, arguments: [now.timeIntervalSince1970, user.rawValue])

        // Read every "before" first: one correction replays the whole history
        // and can move a later workout's XP before that workout is reached.
        var before: [String: RecoveryEnergyXPOutcomePayload] = [:]
        for candidate in candidates {
            let workoutID: String = candidate["workout_id"]
            guard let outcome = try readRecoveryEnergyXPOutcome(workoutID: workoutID, for: user, from: db) else {
                throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
            }
            before[workoutID] = outcome
        }
        var results: [String: String] = [:]
        for candidate in candidates {
            let workoutID: String = candidate["workout_id"]
            let oldTier: String? = candidate["tier"]
            guard candidate["fed"] as Bool else {
                results[workoutID] = "re-priced; its own starting Energy is unaffected; left as scored"
                continue
            }
            guard candidate["finalization_policy"] as String == WorkoutXPFinalizationPolicy.energyEvidence.rawValue,
                  candidate["status"] as String == RecoveryEnergyXPStatus.applied.rawValue, oldTier != nil else {
                results[workoutID] = "no Energy tier to recheck"
                continue
            }
            let started = (candidate["started_at"] as Double?).map(Date.init(timeIntervalSince1970:))
            let estimate = try shadowEstimate(workoutID: workoutID, startedAt: started, at: now, for: user, in: db)
            guard let balance = estimate.balance, let snapshotRow = estimate.snapshotRow,
                  let rules = RecoveryEnergyXPRules.supported(formulaVersion: candidate["formula_version"],
                                                              evidenceVersion: candidate["evidence_version"]) else {
                results[workoutID] = "no usable reading before it; left as scored"
                continue
            }
            let tier = RecoveryEnergyXPCalculator.tier(for: balance, rules: rules)
            if tier.rawValue == oldTier {
                // Same multiplier, so no correction and no history entry; the
                // stored balance stays, and the recomputed one is reported.
                let stored: Int? = candidate["pre_workout_balance"]
                results[workoutID] = "same tier" + (balance == stored ? "" : " (recomputed \(balance))") + "; left as scored"
                continue
            }
            // Upward only (Ollie, 14 Oct 2026): the re-price exists to repay
            // XP the withdrawn prices cost. A lower estimate here comes from
            // what a server replay cannot see (measured sleep, a reading the
            // phone later confirmed), never from v2, so it is reported and left.
            let newMultiplier = RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules)
            let storedNumerator: Int = candidate["multiplier_numerator"]
            let storedDenominator: Int = candidate["multiplier_denominator"]
            guard newMultiplier.numerator * storedDenominator > storedNumerator * newMultiplier.denominator else {
                results[workoutID] = "would be \(tier.rawValue) at \(balance); left as scored (would lower)"
                continue
            }
            guard ["cachedSnapshot", "none"].contains(candidate["evidence_source"] as String? ?? ""),
                  candidate["scored_status"] as String? != nil else {
                results[workoutID] = "would be \(tier.rawValue) at \(balance), but scored before cached Energy; not correctable"
                continue
            }
            let applied = try applyEnergyCheck(workoutID: workoutID,
                evidence: .init(balance: balance, source: .rulesRevision, snapshotRow: snapshotRow),
                at: now, for: user, in: db, bodyMassResolver: bodyMassResolver, checksEnabled: checksEnabled)
            switch applied {
            case .changed(_, let floored):
                results[workoutID] = floored.isEmpty ? "corrected"
                    : "corrected; levels kept for " + floored.map(\.rawValue).joined(separator: ", ")
            case .confirmed:
                results[workoutID] = "same tier; left as scored"
            case .notOpen:
                results[workoutID] = "would be \(tier.rawValue) at \(balance); deferred: "
                    + (checksEnabled ? "a later fact is already scored" : "Energy checks are off")
            }
        }

        // After every correction, so each row shows the XP the final replay gives.
        let workouts = try candidates.map { candidate -> RecoveryEnergyRepriceReport.Workout in
            let workoutID: String = candidate["workout_id"]
            guard let old = before[workoutID], let result = results[workoutID],
                  let new = try readRecoveryEnergyXPOutcome(workoutID: workoutID, for: user, from: db) else {
                throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
            }
            let oldCost: Int = candidate["cost"]
            return .init(userID: user.rawValue, workoutID: workoutID, title: candidate["title"],
                oldCost: oldCost, newCost: candidate["revised_cost"] as Int? ?? oldCost,
                oldBalance: old.preWorkoutBalance, newBalance: new.preWorkoutBalance,
                oldTier: old.tier?.rawValue, newTier: new.tier?.rawValue,
                oldMultiplier: RecoveryEnergyRepriceReport.multiplier(numerator: old.multiplier.numerator,
                                                                      denominator: old.multiplier.denominator),
                newMultiplier: RecoveryEnergyRepriceReport.multiplier(numerator: new.multiplier.numerator,
                                                                      denominator: new.multiplier.denominator),
                xpBefore: old.awardedXP, xpAfter: new.awardedXP, result: result)
        }
        return RepriceRehearsal(revisions: unrevised.count, workouts: workouts)
    }
}
