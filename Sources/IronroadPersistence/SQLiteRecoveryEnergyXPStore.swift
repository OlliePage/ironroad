import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteRecoveryEnergyXPError: Error, Equatable,
    CustomStringConvertible {
    case invalidLimit(Int)
    case invalidStoredChallenge(workoutID: String)
    case invalidStoredOutcome(workoutID: String)
    case unsupportedEnergyRulesVersion(Int)

    public var description: String {
        switch self {
        case .invalidLimit(let limit):
            "The pending Energy XP limit is invalid; received \(limit)."
        case .invalidStoredChallenge(let workoutID):
            "Stored Energy XP challenge for \(workoutID) is invalid."
        case .invalidStoredOutcome(let workoutID):
            "Stored Energy XP outcome for \(workoutID) is invalid."
        case .unsupportedEnergyRulesVersion(let version):
            "Energy rules version \(version) is not supported."
        }
    }
}

/// SQLite implementation of the privacy-bounded, idempotent two-phase XP
/// finalization protocol.
public struct SQLiteRecoveryEnergyXPStore: WorkoutEnergyXPStore,
    WorkoutEnergyXPTimeoutStore, RecoveryEnergyCheckSweepStore {
    let database: IronroadDatabase
    let bodyMassResolver: ProjectionBodyMassResolver
    private let constants: WorkoutEnergyXPConstants
    private let now: @Sendable () -> Date
    private let outcomeFinalizer: SQLiteWorkoutOutcomeFinalizer
    let checksEnabled: Bool

    public init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        constants: WorkoutEnergyXPConstants = .default,
        checksEnabled: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false
    ) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.constants = constants
        self.checksEnabled = checksEnabled
        self.now = now
        self.outcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(
            content: content,
            deliveryCreationEnabled: deliveryCreationEnabled
        )
    }

    init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        constants: WorkoutEnergyXPConstants = .default,
        checksEnabled: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        deliveryIDGenerator: @escaping @Sendable () -> String,
        apnsIDGenerator: @escaping @Sendable () -> UUID,
        terminalOutcomeFailpoint: SQLiteTerminalOutcomeFailpoint
    ) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.constants = constants
        self.checksEnabled = checksEnabled
        self.now = now
        self.outcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(
            content: content,
            deliveryCreationEnabled: deliveryCreationEnabled,
            deliveryIDGenerator: deliveryIDGenerator,
            apnsIDGenerator: apnsIDGenerator,
            failpoint: terminalOutcomeFailpoint
        )
    }

    public func pendingChallenges(
        limit: Int,
        for user: UserID
    ) async throws -> RecoveryEnergyXPChallengeListPayload {
        guard (1...constants.maximumLimit).contains(limit) else {
            throw SQLiteRecoveryEnergyXPError.invalidLimit(limit)
        }
        let challenges = try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT outcome.workout_id, outcome.challenge,
                           CASE WHEN outcome.evidence_source IN ('cachedSnapshot', 'none')
                                THEN outcome.check_closes_at ELSE outcome.deadline_at END AS deadline_at,
                           outcome.formula_version, outcome.finalization_policy,
                           outcome.evidence_version,
                           outcome.issued_energy_rules_version,
                           debit.sequence, debit.started_at,
                           (SELECT COALESCE(MAX(sequence), 0)
                              FROM recovery_energy_workout_debit
                             WHERE user_id = ?) AS high_water
                    FROM recovery_energy_xp_outcome outcome
                    JOIN recovery_energy_workout_debit debit
                      ON debit.workout_id = outcome.workout_id
                     AND debit.user_id = outcome.user_id
                    WHERE outcome.user_id = ? AND (outcome.status = 'pending' OR
                        (? AND outcome.finalization_policy = 'energyEvidence'
                         AND outcome.evidence_source IN ('cachedSnapshot', 'none')
                         AND outcome.scored_status IS NOT NULL AND outcome.check_confirmed_at IS NULL
                         AND outcome.check_closes_at > ?))
                    ORDER BY debit.sequence ASC
                    LIMIT ?
                    """,
                arguments: [user.rawValue, user.rawValue, checksEnabled, now().timeIntervalSince1970, limit]
            ).map { row in
                let workoutID: String = row["workout_id"]
                _ = try readWorkoutXPFinalizationPolicy(row, workoutID: workoutID)
                let startedAt: Double? = row["started_at"]
                let deadlineAt: Double = row["deadline_at"]
                let challenge = RecoveryEnergyXPChallengePayload(
                    workoutID: workoutID,
                    challenge: row["challenge"],
                    debitSequence: row["sequence"],
                    requiredDebitCursor: row["high_water"],
                    formulaVersion: row["formula_version"],
                    energyRulesVersion: row["issued_energy_rules_version"],
                    evidenceVersion: row["evidence_version"],
                    startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
                    deadlineAt: Date(timeIntervalSince1970: deadlineAt)
                )
                do {
                    return try challenge.validated()
                } catch {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredChallenge(
                        workoutID: workoutID
                    )
                }
            }
        }
        let payload = RecoveryEnergyXPChallengeListPayload(
            challenges: challenges
        )
        return try payload.validated()
    }

    public func apply(
        _ attestation: RecoveryEnergyXPAttestationPayload,
        for user: UserID
    ) async throws -> WorkoutEnergyXPApplyResult {
        try attestation.validated()
        return try await database.writer.write { db in
            guard let stored = try StoredEnergyXPRow.fetch(
                workoutID: attestation.workoutID,
                for: user,
                from: db
            ) else { return .notFound }

            guard stored.challenge == attestation.challenge else {
                return .conflict
            }
            if stored.evidenceSource == "cachedSnapshot" || stored.evidenceSource == "none" {
                guard let outcome = try readRecoveryEnergyXPOutcome(workoutID: attestation.workoutID, for: user, from: db) else {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: attestation.workoutID)
                }
                let transactionNow = now()
                guard transactionNow.timeIntervalSince1970.isFinite else { throw RecoveryEnergyXPValidationError.invalidComputedAt }
                guard checksEnabled, stored.policy == .energyEvidence, stored.confirmedAt == nil,
                      let closes = stored.checkClosesAt, transactionNow.timeIntervalSince1970 < closes else { return .duplicate(outcome) }
                guard stored.formulaVersion == attestation.formulaVersion,
                      stored.issuedEnergyRulesVersion == attestation.energyRulesVersion,
                      stored.evidenceVersion == attestation.evidenceVersion else { return .invalid }
                // Before the cursor check: a follower told "stale" would refresh and ask again for ever.
                guard try mayAnswerForEnergy(attestation.storeInstanceID, workoutID: attestation.workoutID,
                                             scoredFrom: stored.storeInstanceID, for: user, in: db)
                else { return .pending(outcome.waitingForTheKeeper()) }
                if attestation.evidenceStatus == .recoveryUnavailable { return .pending(outcome) }
                let highWater = try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(sequence), 0) FROM recovery_energy_workout_debit WHERE user_id = ?",
                                                 arguments: [user.rawValue]) ?? 0
                if attestation.workoutCursor < highWater { return .stale }
                if attestation.workoutCursor > highWater { return .invalid }
                guard let balance = attestation.preWorkoutBalance else { return .invalid }
                let result = try applyEnergyCheck(workoutID: attestation.workoutID,
                    evidence: .init(balance: balance, source: .phoneAttestation, attestation: attestation),
                    at: transactionNow, for: user, in: db, bodyMassResolver: bodyMassResolver, checksEnabled: checksEnabled)
                if result == .notOpen { return .pending(outcome) }
                guard let checked = try readRecoveryEnergyXPOutcome(workoutID: attestation.workoutID, for: user, from: db) else {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: attestation.workoutID)
                }
                return .applied(checked)
            }
            if stored.status != .pending {
                let outcome = try readRecoveryEnergyXPOutcome(
                    workoutID: attestation.workoutID,
                    for: user,
                    from: db
                )
                guard let outcome else {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                        workoutID: attestation.workoutID
                    )
                }
                // A timeout has no client fingerprint. Any correctly
                // authenticated late claimant for the same challenge receives
                // the terminal neutral result; it can never rewrite it.
                if stored.status == .neutralUnavailable {
                    return .duplicate(outcome)
                }
                guard stored.matches(attestation) else { return .conflict }
                return .duplicate(outcome)
            }

            guard stored.formulaVersion == attestation.formulaVersion,
                  stored.issuedEnergyRulesVersion
                    == attestation.energyRulesVersion,
                  stored.evidenceVersion == attestation.evidenceVersion else {
                return .invalid
            }
            guard let xpRules = RecoveryEnergyXPRules.supported(
                formulaVersion: stored.formulaVersion,
                evidenceVersion: attestation.evidenceVersion
            ) else { return .invalid }
            guard RecoveryEnergyRules.supported(
                schemaVersion: attestation.energyRulesVersion
            ) != nil else {
                throw SQLiteRecoveryEnergyXPError.unsupportedEnergyRulesVersion(
                    attestation.energyRulesVersion
                )
            }

            let transactionNow = now()
            guard transactionNow.timeIntervalSince1970.isFinite else {
                throw RecoveryEnergyXPValidationError.invalidComputedAt
            }
            guard stored.deadlineAt.timeIntervalSince1970.isFinite else {
                throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                    workoutID: attestation.workoutID
                )
            }

            let previouslyVisibleActivities = try visibleEnergyHistoryActivityIDs(in: db, for: user)
            let beforeTotals = try readTotals(in: db, for: user)
            // The server clock owns the boundary. At the exact deadline a
            // complete phone claim is already too late and neutral fallback
            // wins in this same transaction.
            if stored.policy == .immediateNeutral || transactionNow >= stored.deadlineAt {
                guard try finalizeNeutralUnavailable(
                    workoutID: attestation.workoutID,
                    finalizedAt: transactionNow,
                    for: user,
                    in: db
                ) else { return .conflict }
                try replayAfterEnergyFinalization(workoutID: attestation.workoutID, at: transactionNow,
                                                  in: db, for: user, bodyMassResolver: bodyMassResolver,
                                                  beforeTotals: beforeTotals)
                guard let outcome = try readRecoveryEnergyXPOutcome(
                    workoutID: attestation.workoutID,
                    for: user,
                    from: db
                ) else {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                        workoutID: attestation.workoutID
                    )
                }
                _ = try outcomeFinalizer.finalizeWorkoutOutcome(
                    workoutID: attestation.workoutID,
                    terminalEnergy: outcome,
                    finalizedAt: transactionNow,
                    for: user,
                    in: db,
                    beforeTotals: beforeTotals
                )
                try capturePublishedActivityEnergyHistory(excluding: previouslyVisibleActivities,
                    at: transactionNow, in: db, for: user)
                return .applied(outcome)
            }

            // An unavailable phone report is informative only. It must not
            // close the grace window before a later complete replay can win.
            // Nor may a device that does not keep this player's Energy.
            let mayAnswer = try mayAnswerForEnergy(attestation.storeInstanceID, workoutID: attestation.workoutID,
                                                   scoredFrom: stored.storeInstanceID, for: user, in: db)
            if attestation.evidenceStatus == .recoveryUnavailable || !mayAnswer {
                guard let outcome = try readRecoveryEnergyXPOutcome(
                    workoutID: attestation.workoutID,
                    for: user,
                    from: db
                ) else {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                        workoutID: attestation.workoutID
                    )
                }
                return .pending(mayAnswer ? outcome : outcome.waitingForTheKeeper())
            }

            let currentDebitCursor = try Int64.fetchOne(
                db,
                sql: "SELECT COALESCE(MAX(sequence), 0) FROM recovery_energy_workout_debit WHERE user_id = ?",
                arguments: [user.rawValue]
            ) ?? 0
            if attestation.workoutCursor < currentDebitCursor { return .stale }
            if attestation.workoutCursor > currentDebitCursor { return .invalid }

            guard let balance = attestation.preWorkoutBalance else {
                throw RecoveryEnergyXPValidationError.inconsistentEvidence
            }
            let tier = RecoveryEnergyXPCalculator.tier(
                for: balance,
                rules: xpRules
            )
            let multiplier = RecoveryEnergyXPCalculator.multiplier(
                for: tier,
                rules: xpRules
            )

            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = ?, pre_workout_balance = ?, tier = ?,
                        multiplier_numerator = ?, multiplier_denominator = ?,
                        energy_rules_version = ?,
                        evidence_version = ?,
                        store_instance_id = ?, ledger_revision = ?,
                        workout_cursor = ?, computed_at = ?,
                        evidence_status = ?, finalized_at = ?
                    -- user_id, not just workout_id: the phone names the
                    -- workout in its claim, so without this a claim could
                    -- finalise a workout belonging to someone else.
                    WHERE workout_id = ? AND status = 'pending'
                      AND user_id = ?
                    """,
                arguments: [
                    RecoveryEnergyXPStatus.applied.rawValue,
                    attestation.preWorkoutBalance,
                    tier.rawValue,
                    multiplier.numerator,
                    multiplier.denominator,
                    attestation.energyRulesVersion,
                    attestation.evidenceVersion,
                    attestation.storeInstanceID,
                    attestation.ledgerRevision,
                    attestation.workoutCursor,
                    attestation.computedAt.timeIntervalSince1970,
                    attestation.evidenceStatus.rawValue,
                    transactionNow.timeIntervalSince1970,
                    attestation.workoutID,
                    user.rawValue
                ]
            )
            guard db.changesCount == 1 else { return .conflict }

            try replayAfterEnergyFinalization(workoutID: attestation.workoutID, at: transactionNow,
                                              in: db, for: user, bodyMassResolver: bodyMassResolver,
                                              beforeTotals: beforeTotals)

            guard let outcome = try readRecoveryEnergyXPOutcome(
                workoutID: attestation.workoutID,
                for: user,
                from: db
            ) else {
                throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                    workoutID: attestation.workoutID
                )
            }
            _ = try outcomeFinalizer.finalizeWorkoutOutcome(
                workoutID: attestation.workoutID,
                terminalEnergy: outcome,
                finalizedAt: transactionNow,
                for: user,
                in: db,
                beforeTotals: beforeTotals
            )
            try capturePublishedActivityEnergyHistory(excluding: previouslyVisibleActivities,
                at: transactionNow, in: db, for: user)
            return .applied(outcome)
        }
    }

    public func finalizeExpired(
        at now: Date,
        limit: Int
    ) async throws -> WorkoutEnergyXPTimeoutBatch {
        guard now.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyXPValidationError.invalidComputedAt
        }
        guard (1...constants.maximumLimit).contains(limit) else {
            throw SQLiteRecoveryEnergyXPError.invalidLimit(limit)
        }

        // This is the deliberately unscoped sweep: it must finalise every
        // account's expired outcomes, not just one. Each row still names its
        // own owner, read alongside its workout ID, so the finalizer below
        // (which does write user-scoped predicates) always acts as the
        // correct user rather than a fixed one.
        //
        // One that fails stays due, so the next page starts after it: enough of
        // them at the front would otherwise keep every other player's waiting
        // for good.
        var finalizedCount = 0
        var firstError: (any Error)?
        var last: (deadline: Double, workoutID: String, user: String)?
        var hasMore = true
        while hasMore, finalizedCount < limit {
            let wanted = limit - finalizedCount
            let after = last
            let due = try await database.writer.read { db in
                try Row.fetchAll(
                    db,
                    sql: """
                        SELECT workout_id, user_id, deadline_at
                        FROM recovery_energy_xp_outcome
                        WHERE status = 'pending'
                          AND (deadline_at <= ? OR finalization_policy = 'immediateNeutral')
                          AND (deadline_at, workout_id, user_id) > (?, ?, ?)
                        ORDER BY deadline_at ASC, workout_id ASC, user_id ASC
                        LIMIT ?
                    """,
                    arguments: [now.timeIntervalSince1970, after?.deadline ?? -.greatestFiniteMagnitude,
                                after?.workoutID ?? "", after?.user ?? "", wanted + 1]
                ).map { (deadline: $0["deadline_at"] as Double, workoutID: $0["workout_id"] as String, user: $0["user_id"] as String) }
            }
            hasMore = due.count > wanted
            last = due.prefix(wanted).last
            for (_, workoutID, rawUserID) in due.prefix(wanted) {
                try Task.checkCancellation()
                do {
                    let user = try UserID(rawUserID)
                    let finalized = try await database.writer.write { db in
                        let previouslyVisibleActivities = try visibleEnergyHistoryActivityIDs(in: db, for: user)
                        let beforeTotals = try readTotals(in: db, for: user)
                        guard try finalizeNeutralUnavailable(
                            workoutID: workoutID,
                            finalizedAt: now,
                            for: user,
                            in: db
                        ) else { return false }
                        try replayAfterEnergyFinalization(workoutID: workoutID, at: now, in: db, for: user,
                                                          bodyMassResolver: bodyMassResolver, beforeTotals: beforeTotals)
                        guard let outcome = try readRecoveryEnergyXPOutcome(
                            workoutID: workoutID,
                            for: user,
                            from: db
                        ) else {
                            throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                                workoutID: workoutID
                            )
                        }
                        _ = try outcomeFinalizer.finalizeWorkoutOutcome(
                            workoutID: workoutID,
                            terminalEnergy: outcome,
                            finalizedAt: now,
                            for: user,
                            in: db,
                            beforeTotals: beforeTotals
                        )
                        try capturePublishedActivityEnergyHistory(excluding: previouslyVisibleActivities,
                            at: now, in: db, for: user)
                        return true
                    }
                    if finalized { finalizedCount += 1 }
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
        }
        if let firstError { throw firstError }
        return WorkoutEnergyXPTimeoutBatch(
            finalizedCount: finalizedCount,
            hasMore: hasMore
        )
    }
}

private struct StoredEnergyXPRow {
    let policy: WorkoutXPFinalizationPolicy
    let challenge: String
    let status: RecoveryEnergyXPStatus
    let deadlineAt: Date
    let preWorkoutBalance: Int?
    let formulaVersion: Int
    let energyRulesVersion: Int?
    let evidenceVersion: Int?
    let issuedEnergyRulesVersion: Int?
    let storeInstanceID: String?
    let ledgerRevision: Int64?
    let workoutCursor: Int64?
    let computedAt: Double?
    let evidenceStatus: RecoveryEnergyXPEvidenceStatus?
    let evidenceSource: String?
    let checkClosesAt: Double?
    let confirmedAt: Double?

    static func fetch(workoutID: String, for user: UserID, from db: Database) throws -> Self? {
        // Historical migration builders finalize genuine legacy outcomes before
        // v70 exists. Those schemas have no cached-check state to read.
        let hasCachedEvidence = try db.columns(in: "recovery_energy_xp_outcome").contains { $0.name == "evidence_source" }
        let checkColumns = hasCachedEvidence ? "evidence_source, check_closes_at, check_confirmed_at"
            : "NULL AS evidence_source, NULL AS check_closes_at, NULL AS check_confirmed_at"
        guard let row = try Row.fetchOne(
            db,
            sql: """
                SELECT challenge, status, deadline_at, pre_workout_balance, finalization_policy,
                       formula_version, energy_rules_version,
                       evidence_version, issued_energy_rules_version,
                       store_instance_id,
                       ledger_revision, workout_cursor, computed_at,
                       evidence_status, \(checkColumns)
                FROM recovery_energy_xp_outcome
                WHERE workout_id = ? AND user_id = ?
                """,
            arguments: [workoutID, user.rawValue]
        ) else { return nil }
        guard let status = RecoveryEnergyXPStatus(rawValue: row["status"]) else {
            throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                workoutID: workoutID
            )
        }
        let rawEvidence: String? = row["evidence_status"]
        let evidence = rawEvidence.flatMap(RecoveryEnergyXPEvidenceStatus.init)
        if rawEvidence != nil, evidence == nil {
            throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
                workoutID: workoutID
            )
        }
        return StoredEnergyXPRow(
            policy: try readWorkoutXPFinalizationPolicy(row, workoutID: workoutID),
            challenge: row["challenge"],
            status: status,
            deadlineAt: Date(timeIntervalSince1970: row["deadline_at"]),
            preWorkoutBalance: row["pre_workout_balance"],
            formulaVersion: row["formula_version"],
            energyRulesVersion: row["energy_rules_version"],
            evidenceVersion: row["evidence_version"],
            issuedEnergyRulesVersion: row["issued_energy_rules_version"],
            storeInstanceID: row["store_instance_id"],
            ledgerRevision: row["ledger_revision"],
            workoutCursor: row["workout_cursor"],
            computedAt: row["computed_at"],
            evidenceStatus: evidence, evidenceSource: row["evidence_source"],
            checkClosesAt: row["check_closes_at"], confirmedAt: row["check_confirmed_at"]
        )
    }

    func matches(_ attestation: RecoveryEnergyXPAttestationPayload) -> Bool {
        challenge == attestation.challenge
            && preWorkoutBalance == attestation.preWorkoutBalance
            && formulaVersion == attestation.formulaVersion
            && energyRulesVersion == attestation.energyRulesVersion
            && evidenceVersion == attestation.evidenceVersion
            && storeInstanceID == attestation.storeInstanceID
            && ledgerRevision == attestation.ledgerRevision
            && workoutCursor == attestation.workoutCursor
            && computedAt == attestation.computedAt.timeIntervalSince1970
            && evidenceStatus == attestation.evidenceStatus
    }
}

func finalizeNeutralUnavailable(
    workoutID: String,
    finalizedAt: Date,
    for user: UserID,
    in db: Database
) throws -> Bool {
    guard finalizedAt.timeIntervalSince1970.isFinite else {
        throw RecoveryEnergyXPValidationError.invalidComputedAt
    }
    guard let stored = try StoredEnergyXPRow.fetch(workoutID: workoutID, for: user, from: db),
          stored.status == .pending else { return false }
    guard stored.deadlineAt.timeIntervalSince1970.isFinite else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
    }
    guard stored.policy == .immediateNeutral || finalizedAt >= stored.deadlineAt else { return false }
    try db.execute(
        sql: """
            UPDATE recovery_energy_xp_outcome
            SET status = 'neutralUnavailable',
                pre_workout_balance = NULL,
                tier = NULL,
                multiplier_numerator = 1,
                multiplier_denominator = 1,
                energy_rules_version = NULL,
                store_instance_id = NULL,
                ledger_revision = NULL,
                workout_cursor = NULL,
                computed_at = NULL,
                evidence_status = 'recoveryUnavailable',
                finalized_at = ?
            WHERE workout_id = ? AND user_id = ?
              AND status = 'pending'
              AND (finalization_policy = 'immediateNeutral'
                   OR (finalization_policy = 'energyEvidence' AND deadline_at <= ?))
            """,
        arguments: [
            finalizedAt.timeIntervalSince1970,
            workoutID,
            user.rawValue,
            finalizedAt.timeIntervalSince1970
        ]
    )
    return db.changesCount == 1
}

/// Reads the typed projection context for a workout. Base rows stay immutable;
/// awarded XP is the base sum multiplied by the finalized rational value.
func readRecoveryEnergyXPOutcome(
    workoutID: String,
    for user: UserID,
    from db: Database
) throws -> RecoveryEnergyXPOutcomePayload? {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT outcome.status, outcome.pre_workout_balance, outcome.tier,
                   outcome.multiplier_numerator,
                   outcome.multiplier_denominator, outcome.formula_version, outcome.finalization_policy, outcome.evidence_source,
                   outcome.deadline_at, outcome.finalized_at, outcome.store_instance_id, outcome.computed_at,
                   COALESCE(SUM(event.xp), 0) AS base_xp
            FROM recovery_energy_xp_outcome outcome
            LEFT JOIN xp_event event
              ON event.workout_id = outcome.workout_id
             AND event.kind = 'earned'
             AND event.user_id = outcome.user_id
            WHERE outcome.workout_id = ? AND outcome.user_id = ?
            GROUP BY outcome.workout_id
            """,
        arguments: [workoutID, user.rawValue]
    ) else { return nil }

    let finalizationPolicy = try readWorkoutXPFinalizationPolicy(row, workoutID: workoutID)
    guard let status = RecoveryEnergyXPStatus(rawValue: row["status"]),
          let multiplierNumerator: Int = row["multiplier_numerator"],
          let multiplierDenominator: Int = row["multiplier_denominator"],
          multiplierNumerator >= 0, multiplierDenominator > 0,
          let formulaVersion: Int = row["formula_version"],
          formulaVersion > 0
    else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
            workoutID: workoutID
        )
    }
    let rawTier: String? = row["tier"]
    let tier = rawTier.flatMap(RecoveryEnergyXPTier.init)
    if rawTier != nil, tier == nil {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
            workoutID: workoutID
        )
    }
    let baseXP: Double = row["base_xp"]
    let multiplier = RecoveryEnergyXPMultiplier(
        numerator: multiplierNumerator,
        denominator: multiplierDenominator
    )
    let outcome = RecoveryEnergyXPOutcomePayload(
        status: status,
        preWorkoutBalance: row["pre_workout_balance"],
        tier: tier,
        multiplier: multiplier,
        formulaVersion: formulaVersion,
        baseXP: baseXP,
        awardedXP: multiplier.applying(to: baseXP),
        finalizationPolicy: finalizationPolicy,
        evidenceSource: row["evidence_source"],
        neutralReason: deadlineNeutralReason(row, policy: finalizationPolicy, status: status)
    )
    do {
        return try outcome.validated()
    } catch {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
            workoutID: workoutID
        )
    }
}

func readHistoricalRecoveryEnergyXPOutcome(
    workoutID: String,
    stored: StoredEnergyHistory,
    for user: UserID,
    from db: Database
) throws -> RecoveryEnergyXPOutcomePayload? {
    guard try db.tableExists("energy_history_source") else {
        return try readRecoveryEnergyXPOutcome(workoutID: workoutID, for: user, from: db)
    }
    let original = "outcome.scored_status IS NOT NULL"
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT outcome.scored_status AS original_status, CASE WHEN \(original) THEN outcome.scored_status ELSE outcome.status END AS status,
                   CASE WHEN \(original) THEN outcome.scored_balance ELSE outcome.pre_workout_balance END AS pre_workout_balance,
                   CASE WHEN \(original) THEN outcome.scored_tier ELSE outcome.tier END AS tier,
                   CASE WHEN \(original) THEN outcome.scored_multiplier_numerator ELSE outcome.multiplier_numerator END AS multiplier_numerator,
                   CASE WHEN \(original) THEN outcome.scored_multiplier_denominator ELSE outcome.multiplier_denominator END AS multiplier_denominator,
                   outcome.formula_version, outcome.finalization_policy, outcome.evidence_source,
                   outcome.deadline_at, outcome.finalized_at, outcome.store_instance_id, outcome.computed_at,
                   COALESCE(SUM(event.xp), 0) AS base_xp
            FROM recovery_energy_xp_outcome outcome
            LEFT JOIN xp_event event
              ON event.workout_id = outcome.workout_id
             AND event.kind = 'earned'
             AND event.user_id = outcome.user_id
            WHERE outcome.workout_id = ? AND outcome.user_id = ?
            GROUP BY outcome.workout_id
            """,
        arguments: [workoutID, user.rawValue]
    ) else { return nil }

    let finalizationPolicy = try readWorkoutXPFinalizationPolicy(row, workoutID: workoutID)
    guard let status = RecoveryEnergyXPStatus(rawValue: row["status"]),
          let multiplierNumerator: Int = row["multiplier_numerator"],
          let multiplierDenominator: Int = row["multiplier_denominator"],
          multiplierNumerator >= 0, multiplierDenominator > 0,
          let formulaVersion: Int = row["formula_version"],
          formulaVersion > 0
    else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
            workoutID: workoutID
        )
    }
    let rawTier: String? = row["tier"]
    let tier = rawTier.flatMap(RecoveryEnergyXPTier.init)
    if rawTier != nil, tier == nil {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
            workoutID: workoutID
        )
    }
    var baseXP: Double = row["base_xp"]
    let multiplier = RecoveryEnergyXPMultiplier(
        numerator: multiplierNumerator,
        denominator: multiplierDenominator
    )
    let awardedXP: Double
    if let frozen = stored.award(workoutID) {
        awardedXP = try energyHistorySum(frozen.attributions(component: "earned").map(\.xp))
        baseXP = awardedXP * Double(multiplier.denominator) / Double(multiplier.numerator)
    } else { awardedXP = multiplier.applying(to: baseXP) }
    let checks = try readHistoricalEnergyChecks(in: db, for: user, workoutID: workoutID).map(\.payload)
    let outcome = RecoveryEnergyXPOutcomePayload(
        status: status,
        preWorkoutBalance: row["pre_workout_balance"],
        tier: tier,
        multiplier: multiplier,
        formulaVersion: formulaVersion,
        baseXP: baseXP,
        awardedXP: awardedXP,
        finalizationPolicy: finalizationPolicy,
        evidenceSource: row["evidence_source"],
        energyChecks: (row["original_status"] as String?) == nil && checks.isEmpty ? nil : checks,
        neutralReason: deadlineNeutralReason(row, policy: finalizationPolicy, status: status)
    )
    do {
        return try outcome.validated()
    } catch {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(
            workoutID: workoutID
        )
    }
}

func readRecoveryEnergyXPOutcomes(
    workoutIDs: [String],
    stored: StoredEnergyHistory,
    for user: UserID,
    from db: Database
) throws -> [String: RecoveryEnergyXPOutcomePayload] {
    try workoutIDs.reduce(into: [:]) { result, workoutID in
        if let outcome = try readHistoricalRecoveryEnergyXPOutcome(
            workoutID: workoutID,
            stored: stored,
            for: user,
            from: db
        ) {
            result[workoutID] = outcome
        }
    }
}

/// The one server-stored rational used by workout, exercise, set, ledger and
/// headline projections. Keeping the arithmetic here prevents read surfaces
/// from drifting onto subtly different multiplier logic.
let recoveryEnergyXPMultiplierSQL = """
    COALESCE(
        outcome.multiplier_numerator * 1.0
            / outcome.multiplier_denominator,
        1.0
    )
    """

/// SQL fragment used at historical XP read boundaries. Pending rows retain
/// their base trace in workout history; applied rows use the shared rational.
let recoveryEnergyXPProjectionSQL = """
    CASE WHEN event.kind = 'earned' THEN
        (\(recoveryEnergyXPMultiplierSQL))
    ELSE 1.0 END
    """

/// Progression cannot move until Energy XP has one terminal outcome. Workout
/// history deliberately uses the base-trace projection above while pending,
/// but headline totals and skill ledgers must not grant XP and later retract it.
let recoveryEnergyXPProgressionProjectionSQL = """
    CASE
        WHEN event.kind = 'earned' AND outcome.status = 'pending' THEN 0.0
        ELSE (\(recoveryEnergyXPProjectionSQL))
    END
    """

/// The column has a portable SQL default; Swift owns validation of its closed set.
func readWorkoutXPFinalizationPolicy(
    _ row: Row, workoutID: String
) throws -> WorkoutXPFinalizationPolicy {
    guard let raw: String = row["finalization_policy"],
          let policy = WorkoutXPFinalizationPolicy(rawValue: raw) else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
    }
    return policy
}

struct CachedEnergyEstimate: Equatable {
    let balance: Int?
    let tier: RecoveryEnergyXPTier?
    let snapshotRow: Int64?
    let snapshotAge: TimeInterval?
    let ticks: Int
    let debits: Int
    let highWater: Int64
    var assumedNights = 0
}

/// Read-only, including on the production neutral path. The strict snapshot
/// boundary excludes a passive tick exactly at the workout's start. Debits are
/// priced as the server prices them now, and a reading that still holds a
/// re-priced debit's old cost is passed over, as is one taken too long before
/// the workout (`cachedEnergySnapshotRow`).
func shadowEstimate(workoutID: String, startedAt: Date?, at: Date,
                    for user: UserID, in db: Database) throws -> CachedEnergyEstimate {
    let highWater = try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(sequence), 0) FROM recovery_energy_workout_debit WHERE user_id = ?",
        arguments: [user.rawValue]) ?? 0
    guard let startedAt, let row = try cachedEnergySnapshotRow(before: startedAt, for: user, in: db) else {
        return CachedEnergyEstimate(balance: nil, tier: nil, snapshotRow: nil, snapshotAge: nil, ticks: 0, debits: 0, highWater: highWater)
    }
    let version: Int = row["energy_rules_version"]
    guard RecoveryEnergyRules.supported(schemaVersion: version) != nil else {
        throw SQLiteRecoveryEnergyXPError.unsupportedEnergyRulesVersion(version)
    }
    // Project under the rules in force at each moment, so a snapshot taken
    // before a rules switch rolls forward across it exactly as the phone will.
    let schedule = try readRecoveryEnergyRulesSchedule(from: db)
    let snapshot = rollForwardSnapshot(from: row)
    let debits = try readRollForwardDebitRows(after: snapshot.workoutCursor, excluding: workoutID,
        from: snapshot.passiveAnchor, before: startedAt, for: user, in: db).map {
        RecoveryEnergyRollForward.Debit(sequence: $0["sequence"], workoutID: $0["workout_id"],
            occurredAt: Date(timeIntervalSince1970: $0["occurred_at"]), cost: $0["cost"])
    }
    let projection = try RecoveryEnergyRollForward.projection(from: snapshot, debits: debits,
        excludingWorkoutID: workoutID, workoutStartedAt: startedAt, schedule: schedule)
    return CachedEnergyEstimate(balance: projection.balance, tier: RecoveryEnergyXPCalculator.tier(for: projection.balance),
        snapshotRow: row["id"], snapshotAge: at.timeIntervalSince(snapshot.asOf),
        ticks: projection.passiveTicks, debits: debits.count, highWater: highWater,
        assumedNights: projection.assumedNights)
}

@discardableResult
func finalizeFromCachedEnergy(workoutID: String, startedAt: Date?, finalizedAt: Date,
                              for user: UserID, in db: Database) throws -> CachedEnergyEstimate {
    let estimate = try shadowEstimate(workoutID: workoutID, startedAt: startedAt, at: finalizedAt, for: user, in: db)
    let multiplier = estimate.tier.map { RecoveryEnergyXPCalculator.multiplier(for: $0) }
        ?? RecoveryEnergyXPMultiplier(numerator: 1, denominator: 1)
    let snapshot = try estimate.snapshotRow.flatMap { id in
        try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_snapshot WHERE user_id = ? AND id = ?", arguments: [user.rawValue, id])
    }
    // Copy actual snapshot provenance, not a fabricated phone attestation.
    // The new marker distinguishes these
    // terminal rows from historical pending/timeout rows forever.
    try db.execute(sql: """
        UPDATE recovery_energy_xp_outcome SET status = ?, pre_workout_balance = ?, tier = ?,
            multiplier_numerator = ?, multiplier_denominator = ?, finalized_at = ?,
            evidence_source = ?, energy_snapshot_row = ?, estimate_debit_high_water = ?, check_closes_at = ?,
            evidence_status = ?, store_instance_id = ?, ledger_revision = ?, workout_cursor = ?,
            computed_at = ?, energy_rules_version = ?
        WHERE user_id = ? AND workout_id = ? AND status = 'pending'
          AND finalization_policy = 'energyEvidence' AND evidence_source IS NULL AND deadline_at = ?
        """, arguments: [estimate.tier == nil ? "neutralUnavailable" : "applied", estimate.balance, estimate.tier?.rawValue,
            multiplier.numerator, multiplier.denominator, finalizedAt.timeIntervalSince1970,
            estimate.snapshotRow == nil ? "none" : "cachedSnapshot", estimate.snapshotRow, estimate.highWater,
            startedAt?.addingTimeInterval(604800).timeIntervalSince1970,
            estimate.tier == nil ? "recoveryUnavailable" : "complete", snapshot?["store_instance_id"] as String?,
            snapshot?["ledger_revision"] as Int64?, snapshot?["workout_cursor"] as Int64?,
            snapshot?["as_of"] as Double?, snapshot?["energy_rules_version"] as Int?,
            user.rawValue, workoutID, finalizedAt.timeIntervalSince1970])
    guard db.changesCount == 1 else { throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID) }
    return estimate
}

/// Cached no-reading estimates are provisional, and phone-declared unavailability
/// is not a deadline either. Only the original deadline writer's stored shape
/// supports this explanation. This never mutates the historical outcome.
private func deadlineNeutralReason(_ row: Row, policy: WorkoutXPFinalizationPolicy,
                                  status: RecoveryEnergyXPStatus) -> String? {
    guard policy == .energyEvidence, status == .neutralUnavailable,
          (row["evidence_source"] as String?) == nil,
          (row["store_instance_id"] as String?) == nil,
          (row["computed_at"] as Double?) == nil,
          let finalized: Double = row["finalized_at"], let deadline: Double = row["deadline_at"],
          finalized.isFinite, deadline.isFinite, finalized >= deadline else { return nil }
    return "readingDeadlinePassed"
}

/// The keeper answers, and so may the ledger the workout was scored from: an
/// iPhone that measured the night before can still say so after an iPad took
/// over. So may those on either side of its start that share one count. A player
/// with no reading yet has no keeper, so anyone may.
private func mayAnswerForEnergy(_ storeInstanceID: String, workoutID: String, scoredFrom: String?,
                                for user: UserID, in db: Database) throws -> Bool {
    guard let keeper = try energyKeeper(for: user, in: db), keeper.storeInstanceID != storeInstanceID else { return true }
    return try storeInstanceID == scoredFrom || ledgersAroundTheStart(of: workoutID, for: user, in: db).contains(storeInstanceID)
}

/// The ledgers of the last reading before a workout, however old, and of the
/// first from its start on, if that one carried on from the other: then its
/// figures reach back over the start as well. An app from before devices shared
/// one Energy counts on its own from 100, and its passive anchor tells: not of
/// two that both began before the rules in force, nor once the reading before
/// the start has been cleared away, when the iPhone's own later one must do. A
/// device that got Energy later says so itself, by not answering.
private func ledgersAroundTheStart(of workoutID: String, for user: UserID, in db: Database) throws -> [String] {
    guard let startedAt = try Double.fetchOne(db, sql: """
        SELECT started_at FROM recovery_energy_workout_debit WHERE user_id = ? AND workout_id = ? AND started_at IS NOT NULL
        """, arguments: [user.rawValue, workoutID]) else { return [] }
    func nearest(_ side: String, _ order: String) throws -> (ledger: String, anchor: Double)? {
        try Row.fetchOne(db, sql: """
            SELECT store_instance_id, passive_anchor FROM recovery_energy_snapshot WHERE user_id = ? AND as_of \(side) ?
            ORDER BY as_of \(order), id \(order) LIMIT 1
            """, arguments: [user.rawValue, startedAt]).map { ($0["store_instance_id"], $0["passive_anchor"]) }
    }
    let before = try nearest("<", "DESC"), after = try nearest(">=", "ASC")
    guard let before else { return after.map { [$0.ledger] } ?? [] }
    guard let after, abs(after.anchor - before.anchor) < 1 else { return [before.ledger] }
    return [before.ledger, after.ledger]
}
