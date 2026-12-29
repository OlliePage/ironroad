import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Historical reads never reconcile, write, or feed precision checkpoints into XP.
struct StoredEnergyHistorySource {
    let kind: String
    let id: String
    let capturedAt: Date
    let occurredAt: Date
    let display: EnergyHistoryDisplay
    let removed: Bool
    let amounts: [EnergyHistoryKey: Double]

    func attributions(component: String) -> [WorkoutXPAttributionPayload] {
        Skill.allCases.compactMap { skill in
            let key = EnergyHistoryKey(sourceKind: kind, sourceID: id, skill: skill, component: component)
            return amounts[key].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
    }

    /// `occurredAt` is the time of the workout's XP. A workout that earned none
    /// has the moment it was scored there, so its end comes from its Energy cost.
    func endedAt(debitedAt: Date?) -> Date { amounts.isEmpty ? debitedAt ?? occurredAt : occurredAt }
}

func readHistoricalEnergySources(in db: Database, for user: UserID) throws -> [StoredEnergyHistorySource] {
    guard try db.tableExists("energy_history_source") else { return [] }
    let amounts = try Row.fetchAll(db, sql: """
        SELECT source_kind, source_id, skill, component, amount FROM energy_history_origin_amount
        WHERE user_id = ? ORDER BY source_kind, source_id, skill, component
        """, arguments: [user.rawValue])
    var bySource: [String: [String: [EnergyHistoryKey: Double]]] = [:]
    for row in amounts {
        guard let skill = Skill(rawValue: row["skill"]), let amount: Double = row["amount"], amount.isFinite else {
            throw Projection.Error.invalidEntry
        }
        let key = EnergyHistoryKey(sourceKind: row["source_kind"], sourceID: row["source_id"], skill: skill, component: row["component"])
        bySource[key.sourceKind, default: [:]][key.sourceID, default: [:]][key] = amount
    }
    return try Row.fetchAll(db, sql: """
        SELECT source.*, CASE WHEN source.source_kind = 'award' AND NOT EXISTS (
            SELECT 1 FROM xp_award award LEFT JOIN workout_log log
            ON log.user_id = award.user_id AND log.workout_id = award.workout_id
            WHERE award.user_id = source.user_id AND award.workout_id = source.source_id
              AND award.kind = 'earned' AND log.deleted_at IS NULL) THEN 1 ELSE 0 END AS removed
        FROM energy_history_source source WHERE source.user_id = ? ORDER BY source_kind, source_id
        """, arguments: [user.rawValue]).map { row in
        let kind: String = row["source_kind"], id: String = row["source_id"], json: String = row["display_json"]
        let display = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(json.utf8))
        guard display.version == 1, let at: Double = row["occurred_at"], at.isFinite else { throw Projection.Error.invalidEntry }
        return StoredEnergyHistorySource(kind: kind, id: id, capturedAt: Date(timeIntervalSince1970: row["captured_at"]),
            occurredAt: Date(timeIntervalSince1970: at),
            display: display, removed: row["removed"], amounts: bySource[kind]?[id] ?? [:])
    }
}

/// A player's stored originals, read once for everything a page shows. Every
/// workout adds one, so no entry on the page may read them all for itself.
struct StoredEnergyHistory {
    let sources: [StoredEnergyHistorySource]
    private let awards: [String: StoredEnergyHistorySource]
    private let awardsByParentWorkout: [String?: [StoredEnergyHistorySource]]

    init(in db: Database, for user: UserID) throws {
        sources = try readHistoricalEnergySources(in: db, for: user)
        let stored = sources.filter { $0.kind == "award" }
        awards = Dictionary(uniqueKeysWithValues: stored.map { ($0.id, $0) })
        awardsByParentWorkout = Dictionary(grouping: stored) { $0.display.activity?.parentWorkoutID }
    }

    func award(_ id: String) -> StoredEnergyHistorySource? { awards[id] }
    func activities(insideWorkout id: String) -> [StoredEnergyHistorySource] { awardsByParentWorkout[id] ?? [] }
}

struct StoredEnergyHistoryCheck {
    let workoutID: String
    let payload: RecoveryEnergyCheckPayload
    let totals: EnergyCheckTotals
    let amounts: [Skill: Double]
}

/// Every Energy check that changed something, or only those of one workout.
func readHistoricalEnergyChecks(in db: Database, for user: UserID, workoutID: String? = nil) throws -> [StoredEnergyHistoryCheck] {
    guard try db.tableExists("recovery_energy_check") else { return [] }
    var arguments: StatementArguments = [user.rawValue]
    if let workoutID { arguments += [workoutID] }
    return try Row.fetchAll(db, sql: """
        SELECT * FROM recovery_energy_check WHERE user_id = ?\(workoutID == nil ? "" : " AND workout_id = ?") AND changed = 1
        ORDER BY checked_at DESC, operation_key DESC
        """, arguments: arguments).map { row in
        let operation: String = row["operation_key"], workoutID: String = row["workout_id"]
        let json: String = row["final_totals_json"]
        let totals = try JSONDecoder().decode(EnergyCheckTotals.self, from: Data(json.utf8))
        let children = try Row.fetchAll(db, sql: """
            SELECT skill, amount, source_kind, source_id FROM energy_history_adjustment
            WHERE user_id = ? AND operation_key = ? AND operation_kind = 'energyCheck'
              AND projection_run_id = ? ORDER BY source_kind, source_id, skill, component
            """, arguments: [user.rawValue, operation, row["projection_run_id"] as Int64])
        var amounts: [Skill: [Double]] = [:]
        for child in children {
            guard let skill = Skill(rawValue: child["skill"]) else { throw Projection.Error.invalidEntry }
            amounts[skill, default: []].append(child["amount"])
        }
        let sums = try amounts.mapValues { try energyHistorySum($0) }
        guard let toTier = RecoveryEnergyXPTier(rawValue: row["to_tier"]) else { throw Projection.Error.invalidEntry }
        let floorID: String? = row["floor_award_id"]
        let includesLater = children.contains {
            let kind: String = $0["source_kind"], id: String = $0["source_id"]
            return !(kind == "award" && id == workoutID) && !(kind == "grant" && id == floorID)
        }
        let payload = RecoveryEnergyCheckPayload(id: operation,
            checkedAt: Date(timeIntervalSince1970: row["checked_at"]), source: row["source"],
            fromTier: (row["from_tier"] as String?).flatMap(RecoveryEnergyXPTier.init), toTier: toTier,
            fromBalance: row["from_balance"], fromProvisional: (row["from_status"] as String) == "neutralUnavailable",
            toBalance: row["to_balance"], xpChange: try energyHistorySum(children.map { $0["amount"] as Double }),
            levelKept: totals.skills.contains { $0.floorCredit > 0 }, includesLaterProgression: includesLater)
        return StoredEnergyHistoryCheck(workoutID: workoutID, payload: payload, totals: totals, amounts: sums)
    }
}

/// Deterministic compensated summation, with no tolerance hiding real changes.
func energyHistorySum(_ amounts: [Double]) throws -> Double {
    var sum = 0.0, compensation = 0.0
    for amount in amounts {
        guard amount.isFinite else { throw Projection.Error.invalidEntry }
        let next = sum + amount
        compensation += abs(sum) >= abs(amount) ? (sum - next) + amount : (amount - next) + sum
        sum = next
        guard sum.isFinite, compensation.isFinite else { throw Projection.Error.invalidEntry }
    }
    let result = sum + compensation
    guard result.isFinite else { throw Projection.Error.invalidEntry }
    return result
}

func readHistoricalWorkoutAdjustments(
    id: String, stored: StoredEnergyHistory, in db: Database, for user: UserID
) throws -> [WorkoutHistoryAdjustmentPayload] {
    let sourceIDs: [String] = [id] + stored.activities(insideWorkout: id).map(\.id)
    let rows = try Row.fetchAll(db, sql: """
        SELECT operation_key, operation_kind, occurred_at, amount
        FROM energy_history_adjustment
        WHERE user_id = ? AND source_kind = 'award' AND source_id IN (\(sourceIDs.map { _ in "?" }.joined(separator: ", ")))
          AND operation_kind <> 'energyCheck' AND amount <> 0
        ORDER BY occurred_at DESC, operation_key DESC, source_id, skill, component
        """, arguments: [user.rawValue] + StatementArguments(sourceIDs))
    return try Dictionary(grouping: rows) { $0["operation_key"] as String }.map { key, rows in
        let row = rows[0]
        return WorkoutHistoryAdjustmentPayload(id: key, occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
            kind: row["operation_kind"], xpChange: try energyHistorySum(rows.map { $0["amount"] as Double }))
    }.filter { $0.xpChange != 0 }.sorted { ($0.occurredAt, $0.id) > ($1.occurredAt, $1.id) }
}

func readFrozenWorkout(id: String, stored: StoredEnergyHistory, in db: Database, for user: UserID,
                       classifyCurrentSource: Bool = false) throws -> WorkoutDetailPayload? {
    guard let source = stored.award(id) else { return nil }
    // The cost as priced now: a re-priced workout shows its revised cost
    // beside its preserved original XP, never the withdrawn one.
    let effective = try EffectiveDebitCostSQL(in: db)
    let debitRow = try Row.fetchOne(db, sql: """
        SELECT debit.started_at, debit.occurred_at, debit.title, \(effective.cost) AS cost,
               \(effective.formulaVersion) AS formula_version
        FROM recovery_energy_workout_debit debit \(effective.join)
        WHERE debit.user_id = ? AND debit.workout_id = ?
        """, arguments: [user.rawValue, id])
    let debit = debitRow.map { row in
        RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: (row["started_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
            occurredAt: Date(timeIntervalSince1970: row["occurred_at"]), title: row["title"], cost: row["cost"], formulaVersion: row["formula_version"])
    }
    // Preserve all original XP/receipt facts. Only normal detail reads may call
    // the displayed source current, after comparing its complete physical trace.
    // Explicit original, ledger and list reads retain their historical marker.
    let isCurrent = try classifyCurrentSource
        && isCurrentWorkoutSource(source, debitStartedAt: debit?.startedAt, debitedAt: debit?.occurredAt, in: db, for: user)
    let activity = source.display.activity != nil ? try readActivityReceipt(activityID: id, stored: stored, in: db, for: user) : nil
    let children = try readHistoricalActivityReceiptsForWorkout(id: id, stored: stored, in: db, for: user)
    // An activity from Apple Health costs no Energy, so its start is only in its own entry.
    let activityStart: Double? = source.display.activity == nil ? nil : try Double.fetchOne(db, sql: """
        SELECT started_at FROM workout_log WHERE user_id = ? AND workout_id = ?
        """, arguments: [user.rawValue, id])
    let startedAt = debit?.startedAt ?? activityStart.map(Date.init(timeIntervalSince1970:))
    return WorkoutDetailPayload(id: id, title: try shownTitle(source.display.title, ofEntry: id, in: db, for: user), startedAt: startedAt,
        endedAt: source.endedAt(debitedAt: debit?.occurredAt),
        attributions: source.attributions(component: "earned"), exercises: source.display.exercises,
        detailsAvailable: !source.display.exercises.isEmpty,
        detailMessage: source.removed ? "This entry was removed. Its original result is preserved here." : nil,
        recoveryEnergyDebit: debit,
        recoveryEnergyXP: try readHistoricalRecoveryEnergyXPOutcome(workoutID: id, stored: stored, for: user, from: db),
        bonusWeekend: try readBonusWeekend(workoutID: id, in: db, for: user),
        comeback: try readComeback(sourceID: id, in: db, for: user),
        drinks: try readUsedDrinks(workoutID: id, in: db, for: user),
        activity: activity, activities: children.isEmpty ? nil : children,
        bonusAttributions: try readWorkoutBonus(id: id, activities: children, stored: stored, in: db, for: user),
        historyAdjustments: try readHistoricalWorkoutAdjustments(id: id, stored: stored, in: db, for: user), frozenOriginal: !isCurrent, sourceRemoved: source.removed,
        badge: try logBadge(ofEntry: id, in: db, for: user).rawValue)
}

/// Those of `ids` whose normal detail read shows the preserved original instead
/// of the workout as it stands now, so a list can agree with the page it opens.
func readFrozenWorkoutIDs(among ids: [String], in db: Database, for user: UserID) throws -> Set<String> {
    let requested = Set(ids)
    guard !requested.isEmpty else { return [] }
    var frozen = Set<String>()
    for source in try readHistoricalEnergySources(in: db, for: user) where source.kind == "award" && requested.contains(source.id) {
        let debit = try Row.fetchOne(db, sql: """
            SELECT started_at, occurred_at FROM recovery_energy_workout_debit WHERE user_id = ? AND workout_id = ?
            """, arguments: [user.rawValue, source.id])
        let startedAt = debit.flatMap { $0["started_at"] as Double? }, debitedAt = debit.map { $0["occurred_at"] as Double }
        let isCurrent = try isCurrentWorkoutSource(
            source, debitStartedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
            debitedAt: debitedAt.map(Date.init(timeIntervalSince1970:)), in: db, for: user)
        if !isCurrent { frozen.insert(source.id) }
    }
    return frozen
}

/// Whether the live workout still matches what was stored when it was scored.
private func isCurrentWorkoutSource(
    _ source: StoredEnergyHistorySource, debitStartedAt: Date?, debitedAt: Date?, in db: Database, for user: UserID
) throws -> Bool {
    guard !source.removed, source.display.version == 1, !source.display.exercises.isEmpty,
          let current = try Row.fetchOne(db, sql: """
            SELECT title, started_at, ended_at FROM workout_log
            WHERE user_id = ? AND workout_id = ? AND deleted_at IS NULL
            """, arguments: [user.rawValue, source.id]) else { return false }
    let title: String? = current["title"]
    let startedAt: Double? = current["started_at"]
    let endedAt: Double? = current["ended_at"]
    // The stored display has no independent archived start. Compare only
    // the available receipt/debit anchor; never describe it as an archive.
    guard let title, let endedAt, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          title == source.display.title, endedAt.isFinite, startedAt?.isFinite != false,
          startedAt == debitStartedAt?.timeIntervalSince1970,
          endedAt == source.endedAt(debitedAt: debitedAt).timeIntervalSince1970 else { return false }
    let live = try readEnergyHistoryExercises(workoutID: source.id, for: user, from: db, includeAttributions: false)
    return sameWorkoutSourceTrace(source.display.exercises, live)
}

func readHistoricalActivityReceiptsForWorkout(
    id: String, stored: StoredEnergyHistory, in db: Database, for user: UserID
) throws -> [ActivityReceiptPayload] {
    var children = try stored.activities(insideWorkout: id).compactMap {
        try readActivityReceipt(activityID: $0.id, stored: stored, in: db, for: user)
    }
    children += try readActivityReceiptsForHevyWorkout(workoutID: id, in: db, for: user).filter { stored.award($0.activityID) == nil }
    return children.sorted { ($0.hevyExerciseIndex ?? Int.max, $0.activityID) < ($1.hevyExerciseIndex ?? Int.max, $1.activityID) }
}

/// The muscle memory a workout's tiles add: its own, and that of each activity
/// recorded inside it, whose XP they count as the workout's too.
func readWorkoutBonus(id: String, activities: [ActivityReceiptPayload], stored: StoredEnergyHistory,
                      in db: Database, for user: UserID) throws -> [WorkoutXPAttributionPayload]? {
    guard let own = try readHistoricalBonus(id: id, stored: stored, in: db, for: user) else { return nil }
    return try activities.reduce(own) {
        mergeAttributions($0, try readHistoricalBonus(id: $1.activityID, stored: stored, in: db, for: user) ?? [])
    }
}

private func readHistoricalBonus(id: String, stored: StoredEnergyHistory, in db: Database, for user: UserID) throws -> [WorkoutXPAttributionPayload]? {
    guard !stored.sources.isEmpty else { return nil }
    if let source = stored.award(id) { return source.attributions(component: "muscleMemory") }
    var bonus: [Skill: Double] = [:]
    for row in try readMuscleMemoryRows(in: db, for: user, workoutID: id) {
        guard let skill = Skill(rawValue: row["skill"]), let amount: Double = row["amount"], amount.isFinite else {
            throw Projection.Error.invalidEntry
        }
        bonus[skill] = amount
    }
    return Skill.allCases.compactMap { skill in bonus[skill].map { .init(skill: skill, xp: $0) } }
}

/// Exact ordered source equality, excluding repriced XP and aggregate shares.
/// A source change anywhere in the receipt keeps the whole protected view original.
///
/// Written as one step per level. As a single expression, the server image's
/// compiler (Swift 6.2.4 on Linux) refuses it as too complex to type-check,
/// although Xcode accepts it.
private func sameWorkoutSourceTrace(_ original: [WorkoutExercisePayload], _ current: [WorkoutExercisePayload]) -> Bool {
    guard original.count == current.count,
          Set(original.map(\.index)).count == original.count else { return false }
    return zip(original, current).allSatisfy { old, live in sameExerciseSource(old, live) }
}

private func sameExerciseSource(_ old: WorkoutExercisePayload, _ live: WorkoutExercisePayload) -> Bool {
    guard old.index >= 0, old.index == live.index, old.title == live.title,
          old.templateID == live.templateID, old.primarySkill == live.primarySkill,
          old.isWeightAndReps == live.isWeightAndReps, old.sets.count == live.sets.count,
          Set(old.sets.map(\.index)).count == old.sets.count else { return false }
    return zip(old.sets, live.sets).allSatisfy { before, after in sameSetSource(before, after) }
}

private func sameSetSource(_ before: WorkoutSetPayload, _ after: WorkoutSetPayload) -> Bool {
    guard before.index >= 0, before.index == after.index, before.type == after.type,
          before.weightKilograms == after.weightKilograms, before.repetitions == after.repetitions,
          before.distanceMetres == after.distanceMetres, before.durationSeconds == after.durationSeconds,
          before.rpe == after.rpe, before.isScored == after.isScored,
          before.message == after.message else { return false }
    let measurements: [Double?] = [before.weightKilograms, before.repetitions, before.distanceMetres,
                                   before.durationSeconds, before.rpe]
    return measurements.allSatisfy { $0?.isFinite != false }
}
