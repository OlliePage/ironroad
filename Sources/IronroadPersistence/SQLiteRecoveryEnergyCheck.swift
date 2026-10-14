import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging

/// `rulesRevision` is the operator's re-price after a rules change (rules v2
/// withdrawn, 14 Oct 2026): the server's own replay from a clean reading.
enum EnergyCheckSource: String, Codable { case phoneAttestation, serverReestimate, rulesRevision }
struct EnergyCheckEvidence: Codable {
    let balance: Int
    let source: EnergyCheckSource
    var snapshotRow: Int64? = nil
    var attestation: RecoveryEnergyXPAttestationPayload? = nil
}
enum EnergyCheckResult: Equatable {
    case confirmed
    case changed(checkID: Int64, flooredSkills: [Skill])
    case notOpen
}

/// Immutable capped result. The projection receipt intentionally remains the
/// uncapped replay result. Affected marks skills with any changed component,
/// including those whose net change is exactly offset by their floor.
struct EnergyCheckTotals: Codable {
    var version = 1
    let skills: [Entry]
    struct Entry: Codable {
        let skill: Skill
        let beforeRaw: Double
        let beforeTotal: Double
        let beforeLevel: Int
        let afterRaw: Double
        let afterTotal: Double
        let afterLevel: Int
        let floorCredit: Double
        let affected: Bool
    }
}

func energyCheckRawTotal(_ totals: SkillTotals) throws -> Double {
    let value = totals.earned + totals.granted + totals.muscleMemory - totals.decayed
    guard value.isFinite else { throw Projection.Error.invalidEntry }
    return value
}

func energyCheckFloorCredits(shown: [SkillTotals], replayed: [SkillTotals]) throws -> [Skill: Double] {
    let current = Dictionary(uniqueKeysWithValues: replayed.map { ($0.skill, $0) })
    var credits: [Skill: Double] = [:]
    for old in shown {
        guard let new = current[old.skill] else { throw Projection.Error.invalidEntry }
        if new.level < old.level {
            let credit = try Double(LevelCurve.xp(forLevel: old.level)) - energyCheckRawTotal(new)
            guard credit.isFinite, credit > 0 else { throw Projection.Error.invalidEntry }
            credits[old.skill] = credit
        }
    }
    return credits
}

/// Caller owns the writer transaction. No final receipt or original scored
/// columns are rewritten. Every mutation below rolls back with that transaction.
@discardableResult
func applyEnergyCheck(workoutID: String, evidence: EnergyCheckEvidence, at now: Date, for user: UserID,
                      in db: Database, bodyMassResolver: ProjectionBodyMassResolver,
                      checksEnabled: Bool = true) throws -> EnergyCheckResult {
    try validate(occurredAt: now)
    guard RecoveryEnergyRules.supportedBalanceRange.contains(evidence.balance) else { throw Projection.Error.invalidEntry }
    guard checksEnabled, let row = try Row.fetchOne(db, sql: """
        SELECT * FROM recovery_energy_xp_outcome WHERE user_id = ? AND workout_id = ?
        """, arguments: [user.rawValue, workoutID]),
          row["finalization_policy"] as String == "energyEvidence",
          ["cachedSnapshot", "none"].contains(row["evidence_source"] as String? ?? ""),
          row["scored_status"] as String? != nil,
          row["status"] as String != "pending" else { return .notOpen }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let highWater = try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(sequence), 0) FROM recovery_energy_workout_debit WHERE user_id = ?",
                                     arguments: [user.rawValue]) ?? 0
    var fingerprintData = try encoder.encode(evidence)
    if evidence.source == .serverReestimate { fingerprintData.append(Data(":\(highWater)".utf8)) }
    // A re-price retried after it applied finds the tier already moved and
    // never reaches here; the current result keeps a later re-price that
    // lands on the same balance from replaying an older, superseded answer.
    if evidence.source == .rulesRevision {
        fingerprintData.append(Data(":\(highWater):\(row["tier"] as String? ?? "none"):\((row["pre_workout_balance"] as Int?).map(String.init) ?? "none")".utf8))
    }
    let fingerprint = SHA256.hexDigest(Array(fingerprintData))
    // Exact retries recover their own immutable result, never allocate another
    // operation or floor. Scope fingerprint lookup to this account and workout.
    if let prior = try Row.fetchOne(db, sql: """
        SELECT id, changed, final_totals_json FROM recovery_energy_check
        WHERE user_id = ? AND workout_id = ? AND evidence_sha256 = ? ORDER BY id LIMIT 1
        """, arguments: [user.rawValue, workoutID, fingerprint]) {
        if prior["changed"] as Int == 0 { return .confirmed }
        let json: String = prior["final_totals_json"]
        let totals = try JSONDecoder().decode(EnergyCheckTotals.self, from: Data(json.utf8))
        return .changed(checkID: prior["id"], flooredSkills: totals.skills.filter { $0.floorCredit > 0 }.map(\.skill).sorted { $0.rawValue < $1.rawValue })
    }
    // The phone's confirmation and the week-long window bound checks of
    // evidence under fixed rules. A rules revision changes the rules
    // themselves, so it may correct a confirmed or closed workout; every
    // other invariant below (replay, history, level floors, audit) holds.
    if evidence.source != .rulesRevision {
        guard row["check_confirmed_at"] as Double? == nil,
              let closes: Double = row["check_closes_at"], closes.isFinite,
              now.timeIntervalSince1970 < closes else { return .notOpen }
    }
    let snapshot = try evidence.snapshotRow.flatMap {
        try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_snapshot WHERE user_id = ? AND id = ?", arguments: [user.rawValue, $0])
    }
    switch evidence.source {
    case .phoneAttestation:
        guard let phone = evidence.attestation else { throw Projection.Error.invalidEntry }
        try phone.validated()
        guard phone.workoutID == workoutID, phone.challenge == row["challenge"] as String,
              phone.preWorkoutBalance == evidence.balance, phone.evidenceStatus == .complete,
              phone.workoutCursor == highWater, phone.formulaVersion == row["formula_version"] as Int,
              phone.evidenceVersion == row["evidence_version"] as Int?,
              phone.energyRulesVersion == row["issued_energy_rules_version"] as Int? else { throw Projection.Error.invalidEntry }
    case .serverReestimate, .rulesRevision:
        guard evidence.attestation == nil, let snapshot,
              RecoveryEnergyRules.supported(schemaVersion: snapshot["energy_rules_version"]) != nil else { throw Projection.Error.invalidEntry }
    }
    guard let rules = RecoveryEnergyXPRules.supported(formulaVersion: row["formula_version"], evidenceVersion: row["evidence_version"]) else {
        throw Projection.Error.invalidEntry
    }
    // A replay must not price a floor before an already scored future fact.
    // The caller keeps the window open and retries at/after that fact's time.
    if try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM xp_event WHERE user_id = ? AND occurred_at > ?)
          OR EXISTS (SELECT 1 FROM workout_log WHERE user_id = ? AND ended_at > ? AND deleted_at IS NULL)
          OR EXISTS (SELECT 1 FROM derived_award WHERE user_id = ? AND occurred_at > ?)
        """, arguments: [user.rawValue, now.timeIntervalSince1970, user.rawValue, now.timeIntervalSince1970,
                            user.rawValue, now.timeIntervalSince1970]) == true { return .notOpen }
    let tier = RecoveryEnergyXPCalculator.tier(for: evidence.balance, rules: rules)
    let multiplier = RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules)
    let changed = (row["tier"] as String?) != tier.rawValue
    let shown = try readTotals(in: db, for: user)
    let before = try readEnergyHistoryContributions(in: db, for: user)
    var snapshots: [String: [String: EnergyHistorySnapshot]] = [:]
    if changed {
        for key in before.keys where snapshots[key.sourceKind]?[key.sourceID] == nil {
            if try energyHistoryHasSource(kind: key.sourceKind, id: key.sourceID, in: db, for: user) { continue }
            snapshots[key.sourceKind, default: [:]][key.sourceID] = try readEnergyHistorySnapshot(
                source: .init(kind: key.sourceKind, id: key.sourceID, capturedAt: now,
                    reason: "beforeEnergyCheck", energyWorkoutID: workoutID, requireReceiptAgreement: false),
                contributions: before, in: db, for: user)
        }
    }
    let operationID = UUID()
    let operationKey = "energy-check:" + operationID.uuidString.lowercased()
    let owner = EnergyHistoryMutationOwner.energyCheck(user: user, operationID: operationID)
    let phone = evidence.attestation
    // Preserve the complete original scored shape, including NULL values.
    try db.execute(sql: """
        UPDATE recovery_energy_xp_outcome SET status = 'applied', pre_workout_balance = ?, tier = ?,
            multiplier_numerator = ?, multiplier_denominator = ?, energy_rules_version = ?,
            store_instance_id = ?, ledger_revision = ?, workout_cursor = ?, computed_at = ?, evidence_status = 'complete',
            check_confirmed_at = ?, energy_snapshot_row = ?, estimate_debit_high_water = ?
        WHERE user_id = ? AND workout_id = ?
        """, arguments: [evidence.balance, tier.rawValue, multiplier.numerator, multiplier.denominator,
            phone?.energyRulesVersion ?? (snapshot?["energy_rules_version"] as Int?),
            phone?.storeInstanceID ?? (snapshot?["store_instance_id"] as String?),
            phone?.ledgerRevision ?? (snapshot?["ledger_revision"] as Int64?),
            phone?.workoutCursor ?? (snapshot?["workout_cursor"] as Int64?),
            phone?.computedAt.timeIntervalSince1970 ?? (snapshot?["as_of"] as Double?),
            // A rules revision keeps whatever the phone confirmed: it neither
            // claims a phone confirmation nor reopens a closed one.
            evidence.source == .phoneAttestation ? now.timeIntervalSince1970
                : evidence.source == .rulesRevision ? row["check_confirmed_at"] as Double? : nil,
            evidence.snapshotRow ?? (row["energy_snapshot_row"] as Int64?), highWater, user.rawValue, workoutID])
    var runID: Int64?
    var floorID: String?
    var credits: [Skill: Double] = [:]
    if changed {
        let anchor = try Double.fetchOne(db, sql: "SELECT ended_at FROM workout_log WHERE user_id = ? AND workout_id = ?",
                                        arguments: [user.rawValue, workoutID]).map(Date.init(timeIntervalSince1970:))
        let run = try performReplay(anchor: anchor, reason: .energyFinalized, now: now, in: db, for: user,
            bodyMassResolver: bodyMassResolver, beforeTotals: shown, causeKey: operationKey, energyHistoryOwner: owner)
        runID = run.runID
        let replayed = try readTotals(in: db, for: user)
        credits = try energyCheckFloorCredits(shown: shown, replayed: replayed)
        if !credits.isEmpty {
            floorID = try owner.pendingFloorAwardID(for: user)
            try writeEnergyCheckFloor(id: floorID!, credits: &credits, shown: shown, at: now, in: db, for: user, owner: owner)
        }
    }
    let final = try readTotals(in: db, for: user)
    let after = try readEnergyHistoryContributions(in: db, for: user)
    let changedKeys = Set(before.keys).union(after.keys).filter { (before[$0]?.amount ?? 0) != (after[$0]?.amount ?? 0) }
    let affectedSkills = Set(changedKeys.map(\.skill).sorted { $0.rawValue < $1.rawValue })
    let shownBySkill = Dictionary(uniqueKeysWithValues: shown.map { ($0.skill, $0) })
    let totals = EnergyCheckTotals(skills: try final.map { current in
        guard let old = shownBySkill[current.skill], current.level >= old.level else { throw Projection.Error.invalidEntry }
        return .init(skill: current.skill, beforeRaw: try energyCheckRawTotal(old), beforeTotal: old.total, beforeLevel: old.level,
                     afterRaw: try energyCheckRawTotal(current), afterTotal: current.total, afterLevel: current.level,
                     floorCredit: credits[current.skill] ?? 0, affected: affectedSkills.contains(current.skill))
    })
    try db.execute(sql: """
        INSERT INTO recovery_energy_check (user_id, workout_id, operation_key, evidence_sha256, final_totals_json,
            source, changed, from_status, from_tier, from_balance, from_multiplier_numerator, from_multiplier_denominator,
            to_tier, to_balance, to_multiplier_numerator, to_multiplier_denominator, snapshot_row, debit_high_water,
            challenge, store_instance_id, ledger_revision, workout_cursor, computed_at, projection_run_id, floor_award_id, checked_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, workoutID, operationKey, fingerprint, String(decoding: try encoder.encode(totals), as: UTF8.self),
            evidence.source.rawValue, changed, row["status"] as String, row["tier"] as String?, row["pre_workout_balance"] as Int?,
            row["multiplier_numerator"] as Int, row["multiplier_denominator"] as Int,
            tier.rawValue, evidence.balance, multiplier.numerator, multiplier.denominator, evidence.snapshotRow, highWater,
            phone?.challenge, phone?.storeInstanceID, phone?.ledgerRevision, phone?.workoutCursor,
            phone?.computedAt.timeIntervalSince1970, runID, floorID, now.timeIntervalSince1970])
    let checkID = db.lastInsertedRowID
    if changed {
        guard let runID else { throw Projection.Error.invalidEntry }
        for key in changedKeys {
            if try !energyHistoryHasSource(kind: key.sourceKind, id: key.sourceID, in: db, for: user) {
                let snapshot: EnergyHistorySnapshot
                if let original = snapshots[key.sourceKind]?[key.sourceID] { snapshot = original }
                else {
                    let display = EnergyHistoryDisplay(title: "", exercises: [], activity: nil,
                        journeyBaseXP: nil, journeyMultiplierNumerator: nil, journeyMultiplierDenominator: nil)
                    snapshot = .init(source: .init(kind: key.sourceKind, id: key.sourceID, capturedAt: now,
                        reason: "beforeEnergyCheck", energyWorkoutID: workoutID), occurredAt: now,
                        displayJSON: String(decoding: try encoder.encode(display), as: UTF8.self), contributions: [:])
                }
                try insertEnergyHistorySnapshot(snapshot, in: db, for: user)
            }
            let canonical = after[key]?.amount ?? 0
            let delta = canonical - (before[key]?.amount ?? 0)
            let previous = try Int64.fetchOne(db, sql: """
                SELECT COALESCE(MAX(revision), 0) FROM energy_history_adjustment
                WHERE user_id = ? AND source_kind = ? AND source_id = ? AND skill = ? AND component = ?
                """, arguments: [user.rawValue, key.sourceKind, key.sourceID, key.skill.rawValue, key.component]) ?? 0
            let (revision, overflow) = previous.addingReportingOverflow(1)
            guard delta.isFinite, canonical.isFinite, !overflow else { throw Projection.Error.invalidEntry }
            try db.execute(sql: """
                INSERT INTO energy_history_adjustment (user_id, operation_key, operation_kind, occurred_at, projection_run_id,
                    source_kind, source_id, skill, component, amount, after_amount, revision)
                VALUES (?, ?, 'energyCheck', ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, operationKey, now.timeIntervalSince1970, runID,
                    key.sourceKind, key.sourceID, key.skill.rawValue, key.component, delta, canonical, revision])
        }
    }
    Logger(label: "ironroad.energy-check").info("Energy check applied", metadata: [
        "user_id": .string(user.rawValue), "workout_id": .string(workoutID),
        "source": .string(evidence.source.rawValue), "from_tier": .string(row["tier"] as String? ?? "none"),
        "to_tier": .string(tier.rawValue), "skills_floored": .string(credits.keys.map(\.rawValue).sorted().joined(separator: ",")),
        "floor_credit": .stringConvertible(credits.values.reduce(0, +))
    ])
    return changed ? .changed(checkID: checkID, flooredSkills: credits.keys.sorted { $0.rawValue < $1.rawValue }) : .confirmed
}

/// Each rejected candidate is rolled back. Only one final immutable award is
/// committed. Increment at the scale of all raw-total operands, since changing
/// credit.nextUp alone can disappear when SQLite adds it to a much larger sum.
func writeEnergyCheckFloor(id: String, credits: inout [Skill: Double], shown: [SkillTotals], at now: Date,
                                   in db: Database, for user: UserID, owner: EnergyHistoryMutationOwner) throws {
    guard try owner.pendingFloorAwardID(for: user) == id else { throw Projection.Error.invalidEntry }
    for _ in 0..<8 {
        var missing: [SkillTotals] = []
        try db.inSavepoint {
            try claimAward(workoutID: id, kind: .granted, occurredAt: now, in: db, for: user)
            try writeAward(xpBySkill: credits, workoutID: id, kind: .granted, occurredAt: now,
                muscleMemoryRules: .default, energyHistoryOwner: owner, to: db, for: user)
            let current = try readTotals(in: db, for: user)
            missing = current.filter { value in shown.contains { $0.skill == value.skill && $0.level > value.level } }
            return missing.isEmpty ? .commit : .rollback
        }
        if missing.isEmpty { return }
        for value in missing {
            let magnitude = [abs(value.earned), abs(value.granted), abs(value.muscleMemory), abs(value.decayed), 1].max()!
            let old = credits[value.skill] ?? 0
            let next = max(old.nextUp, old + magnitude.ulp)
            guard next.isFinite, next > old else { throw Projection.Error.invalidEntry }
            credits[value.skill] = next
        }
    }
    throw Projection.Error.invalidEntry
}

extension SQLiteRecoveryEnergyXPStore {
    /// Default cursor starts a new finite pass. Continuations advance past all
    /// attempts, including unavailable evidence and transaction failures.
    public func reestimateOpen(at now: Date, limit: Int,
                               cursor: RecoveryEnergyCheckCursor? = nil) async throws -> RecoveryEnergyCheckBatch {
        try validate(occurredAt: now)
        guard (1...100).contains(limit) else { throw SQLiteRecoveryEnergyXPError.invalidLimit(limit) }
        guard checksEnabled else { return .init(attemptedCount: 0, changedCount: 0, continuation: nil) }
        if let cursor {
            guard cursor.afterRowID >= 0, cursor.upperRowID >= cursor.afterRowID else { throw Projection.Error.invalidEntry }
        }
        // rowid is unchanged by ordinary updates; this table is never rebuilt
        // or vacuumed while a service pass is in flight. Capture the maximum
        // once so continuous ingest cannot extend this pass indefinitely.
        let page = try await database.writer.read { db -> (Int64, [(Int64, String, String)]) in
            let upper = try cursor?.upperRowID ?? Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(rowid),0) FROM recovery_energy_xp_outcome") ?? 0
            let rows = try Row.fetchAll(db, sql: """
                SELECT rowid AS sweep_rowid, user_id, workout_id FROM recovery_energy_xp_outcome
                WHERE rowid > ? AND rowid <= ? AND finalization_policy = 'energyEvidence'
                    AND evidence_source IN ('cachedSnapshot','none') AND check_confirmed_at IS NULL
                    AND check_closes_at > ? AND scored_status IS NOT NULL AND status <> 'pending'
                ORDER BY rowid LIMIT ?
                """, arguments: [cursor?.afterRowID ?? 0, upper, now.timeIntervalSince1970, limit + 1])
            return (upper, rows.map { ($0["sweep_rowid"], $0["user_id"], $0["workout_id"]) })
        }
        let attempts = Array(page.1.prefix(limit))
        var changed = 0
        let logger = Logger(label: "ironroad.energy-check-sweep")
        for (_, userID, workoutID) in attempts {
            try Task.checkCancellation()
            do {
                let user = try UserID(userID)
                let didChange = try await database.writer.write { db -> Bool in
                    // This fresh writer read serialises with authoritative
                    // phone confirmation. Never trust eligibility from paging.
                    guard checksEnabled, let row = try Row.fetchOne(db, sql: """
                        SELECT outcome.*, workout.started_at FROM recovery_energy_xp_outcome outcome
                        LEFT JOIN workout_log workout ON workout.user_id = outcome.user_id
                            AND workout.workout_id = outcome.workout_id
                        WHERE outcome.user_id = ? AND outcome.workout_id = ?
                            AND outcome.finalization_policy = 'energyEvidence'
                            AND outcome.evidence_source IN ('cachedSnapshot','none')
                            AND outcome.check_confirmed_at IS NULL AND outcome.check_closes_at > ?
                            AND outcome.scored_status IS NOT NULL AND outcome.status <> 'pending'
                        """, arguments: [userID, workoutID, now.timeIntervalSince1970]),
                          let started: Double = row["started_at"], started.isFinite else { return false }
                    // The same reading the estimate would start from, so a
                    // reading passed over for holding an old price never looks new.
                    let newest: Int64? = try cachedEnergySnapshotRow(
                        before: Date(timeIntervalSince1970: started), for: user, in: db)?["id"]
                    let lateDebit = try Bool.fetchOne(db, sql: """
                        SELECT EXISTS(SELECT 1 FROM recovery_energy_workout_debit
                            WHERE user_id = ? AND sequence > ? AND occurred_at < ? AND workout_id <> ?)
                        """, arguments: [userID, row["estimate_debit_high_water"] as Int64? ?? 0, started, workoutID]) ?? false
                    guard newest != (row["energy_snapshot_row"] as Int64?) || lateDebit else { return false }
                    let estimate = try shadowEstimate(workoutID: workoutID, startedAt: Date(timeIntervalSince1970: started),
                        at: now, for: user, in: db)
                    guard let balance = estimate.balance, let snapshotRow = estimate.snapshotRow,
                          let rules = RecoveryEnergyXPRules.supported(formulaVersion: row["formula_version"], evidenceVersion: row["evidence_version"]) else { return false }
                    let tier = RecoveryEnergyXPCalculator.tier(for: balance, rules: rules)
                    if tier.rawValue != (row["tier"] as String?) {
                        let result = try applyEnergyCheck(workoutID: workoutID,
                            evidence: .init(balance: balance, source: .serverReestimate, snapshotRow: snapshotRow),
                            at: now, for: user, in: db, bodyMassResolver: bodyMassResolver, checksEnabled: checksEnabled)
                        if case .changed = result { return true }
                        return false
                    }
                    // Same-tier changes do not create a correction or phone
                    // confirmation. Keep the actual new estimate provenance.
                    try db.execute(sql: """
                        UPDATE recovery_energy_xp_outcome SET pre_workout_balance = ?, energy_snapshot_row = ?,
                            estimate_debit_high_water = ?, energy_rules_version = snapshot.energy_rules_version,
                            store_instance_id = snapshot.store_instance_id, ledger_revision = snapshot.ledger_revision,
                            workout_cursor = snapshot.workout_cursor, computed_at = snapshot.as_of
                        FROM recovery_energy_snapshot snapshot
                        WHERE recovery_energy_xp_outcome.user_id = ? AND recovery_energy_xp_outcome.workout_id = ?
                            AND snapshot.user_id = ? AND snapshot.id = ? AND check_confirmed_at IS NULL
                        """, arguments: [balance, snapshotRow, estimate.highWater, userID, workoutID, userID, snapshotRow])
                    return false
                }
                if didChange { changed += 1 }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A poisoned row must not block another account. Its complete
                // writer transaction rolls back; retry it on the next pass.
                logger.error("Energy re-estimate row failed", metadata: [
                    "user_id": .string(userID), "workout_id": .string(workoutID),
                    "error_class": .string(error is DatabaseError ? "database" : "invalidEvidence")
                ])
            }
        }
        let next = page.1.count > limit ? attempts.last.map {
            RecoveryEnergyCheckCursor(afterRowID: $0.0, upperRowID: page.0)
        } : nil
        return .init(attemptedCount: attempts.count, changedCount: changed, continuation: next)
    }
}
