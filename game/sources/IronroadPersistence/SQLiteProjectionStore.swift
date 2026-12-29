import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

public enum SQLiteProjectionStoreError: Error, Equatable, CustomStringConvertible {
    case unknownStoredSkill(String)
    case invalidStoredSet(workoutID: String, exerciseIndex: Int, setIndex: Int)
    case invalidStoredEnergyMultiplier(workoutID: String)
    case unmappedProjectedSet(workoutID: String, exerciseIndex: Int, setIndex: Int)
    case missingHistoricalAdaptation(workoutID: String)
    case invalidScoringInput(workoutID: String)
    case bodyMassRequired(workoutID: String)

    public var description: String {
        switch self {
        case .unknownStoredSkill(let raw): "Stored projection input contains unknown skill '\(raw)'."
        case .invalidStoredSet(let id, let exercise, let set): "Workout \(id) has invalid adapted set \(exercise)/\(set)."
        case .invalidStoredEnergyMultiplier(let id): "Workout \(id) has an invalid stored Energy multiplier."
        case .unmappedProjectedSet(let id, let exercise, let set): "Workout \(id) has no source coordinate \(exercise)/\(set)."
        case .missingHistoricalAdaptation(let id): "Workout \(id) lacks historical source or adaptation context; verified historical input is required before replay."
        case .invalidScoringInput(let id): "Workout \(id) has invalid scoring provenance."
        case .bodyMassRequired(let id): "Workout \(id) requires a dated body-mass provider."
        }
    }
}

/// S2 supplies its synchronous SQLite reader here. It runs inside the same
/// writer transaction as the raw stream read and must not re-enter the writer.
public typealias ProjectionBodyMassResolver = @Sendable (Database, Date, UserID) throws -> Double?

public struct SQLiteProjectionStore: ProjectionStore {
    let database: IronroadDatabase
    let bodyMassResolver: ProjectionBodyMassResolver
    let deliveryCreationEnabled: Bool

    public init(database: IronroadDatabase,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
                deliveryCreationEnabled: Bool = false) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.deliveryCreationEnabled = deliveryCreationEnabled
    }

    public func replay(fromDate anchor: Date?, reason: ProjectionReason, now: Date, for user: UserID) async throws -> ProjectionRunReceipt {
        try await database.writer.write { db in
            try performReplay(anchor: anchor, reason: reason, now: now, in: db, for: user,
                              bodyMassResolver: bodyMassResolver)
        }
    }

    public func replay(fromDate anchor: Date?, reason: ProjectionReason, now: Date, causeKey: String,
                       sourceWorkoutID: String? = nil, for user: UserID) async throws -> ProjectionRunReceipt {
        try await database.writer.write { db in
            try performReplay(anchor: anchor, reason: reason, now: now, in: db, for: user,
                              bodyMassResolver: bodyMassResolver, causeKey: causeKey,
                              sourceWorkoutID: sourceWorkoutID, deliveryCreationEnabled: deliveryCreationEnabled)
        }
    }

    public func rescore(toScoringVersion: Int, operationID: String, now: Date, for user: UserID) async throws -> ProjectionRunReceipt {
        try ProjectionOperations.validateRescore(toScoringVersion: toScoringVersion, operationID: operationID)
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            if let existing = try Row.fetchOne(db, sql: "SELECT target_scoring_version, projection_run_id FROM scoring_rescore_operation WHERE user_id = ? AND operation_id = ?", arguments: [user.rawValue, operationID]) {
                guard (existing["target_scoring_version"] as Int) == toScoringVersion else { throw ProjectionOperationError.operationConflict }
                return try readProjectionRun(id: existing["projection_run_id"], in: db, for: user)
            }
            // Validate every old stamp/input before changing version meaning.
            _ = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
            let beforeTotals = try readTotals(in: db, for: user)
            try db.execute(sql: "UPDATE workout_log SET scoring_version = ? WHERE user_id = ?", arguments: [toScoringVersion, user.rawValue])
            try db.execute(sql: "UPDATE derived_award SET scoring_version = ? WHERE user_id = ?", arguments: [toScoringVersion, user.rawValue])
            // `rules_version` never moves: it is whichever ActivityScoring.Rules
            // priced the base at founding time, and rescore only ever
            // restamps grading (`scoring_version`, which prices P).
            try db.execute(sql: "UPDATE activity SET scoring_version = ? WHERE user_id = ?", arguments: [toScoringVersion, user.rawValue])
            let receipt = try performReplay(anchor: nil, reason: .rescore, now: now, in: db, for: user,
                                            bodyMassResolver: bodyMassResolver, beforeTotals: beforeTotals,
                                            causeKey: "rescore:\(operationID)", deliveryCreationEnabled: deliveryCreationEnabled)
            try db.execute(sql: """
                INSERT INTO scoring_rescore_operation (user_id, operation_id, target_scoring_version, projection_run_id)
                VALUES (?, ?, ?, ?)
                """, arguments: [user.rawValue, operationID, toScoringVersion, receipt.runID])
            return receipt
        }
    }
}

private func readProjectionRun(id: Int64, in db: Database, for user: UserID) throws -> ProjectionRunReceipt {
    guard let row = try Row.fetchOne(db, sql: "SELECT workouts_replayed, levels_changed_json FROM projection_run WHERE user_id = ? AND id = ?", arguments: [user.rawValue, id]) else {
        throw ProjectionOperationError.operationConflict
    }
    let json: String = row["levels_changed_json"]
    let decoded = try JSONDecoder().decode([String: [String: Int]].self, from: Data(json.utf8))
    var changed: [Skill: (before: Int, after: Int)] = [:]
    for (rawSkill, change) in decoded {
        guard let skill = Skill(rawValue: rawSkill), let before = change["before"], let after = change["after"],
              (1...99).contains(before), (1...99).contains(after) else { throw ProjectionOperationError.operationConflict }
        changed[skill] = (before, after)
    }
    return ProjectionRunReceipt(runID: id, workoutsReplayed: row["workouts_replayed"], levelsChanged: changed)
}

struct ProjectionStreamContext {
    var occurredAtByWorkoutID: [String: Date] = [:]
    var frozenWorkoutIDs: Set<String> = []
    var omittedSetsByWorkoutID: [String: [WorkoutSetCoordinate: String]] = [:]
    var deletedWorkoutIDs: Set<String> = []
    var derivedAwardIDs: Set<String> = []
    var activityAwardIDs: Set<String> = []
    /// The find each workout rolled when it first arrived, gear engine only.
    var outfitDrawsByWorkoutID: [String: OutfitDraw] = [:]
}

func projectionState(before entry: ProjectionEntry, at date: Date, in db: Database, for user: UserID,
                     bodyMassResolver: ProjectionBodyMassResolver) throws -> ProjectionState {
    let totals = try readTotals(in: db, for: user)
    try WorkoutScoring.validate(totals: Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0) }))
    let (stream, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
    let pauses = SkillDecay.effectiveIntervals(try skillPauseIntervals(in: db, for: user), rules: .default, now: date)
    return try Projection.replay(stream: stream.filter { $0.precedes(entry) }, versions: ScoringVersion.registry,
                                 evaluateDecayThrough: date, decayPauses: pauses, decaySpeeds: try decaySpeeds(in: db, for: user))
}

/// Where a replay starts when a workout's Energy becomes known or changes: the
/// earlier of its end and any cardio logged in it. That cardio takes the same
/// Energy but keeps its own time when an edit moves the workout's end later.
func energyReplayStart(workoutID: String, in db: Database, for user: UserID) throws -> Date? {
    guard let endedAt = try Double.fetchOne(db, sql: "SELECT ended_at FROM workout_log WHERE user_id = ? AND workout_id = ?",
                                            arguments: [user.rawValue, workoutID]) else { return nil }
    let cardio = try Double.fetchOne(db, sql: "SELECT MIN(occurred_at) FROM activity WHERE user_id = ? AND energy_workout_id = ?",
                                     arguments: [user.rawValue, workoutID])
    return Date(timeIntervalSince1970: min(endedAt, cardio ?? endedAt))
}

/// Legacy W1-only histories retain their timeout behavior. Once this row or
/// any later row is recomputable, Energy changes must update that causal
/// suffix atomically; missing historical adaptation refuses the transaction.
func replayAfterEnergyFinalization(workoutID: String, at now: Date, in db: Database, for user: UserID,
                                  bodyMassResolver: ProjectionBodyMassResolver, beforeTotals: [SkillTotals]? = nil) throws {
    guard let anchor = try energyReplayStart(workoutID: workoutID, in: db, for: user) else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
    }
    let needsReplay = try Bool.fetchOne(db, sql: """
        SELECT EXISTS (
            SELECT 1 FROM workout_log log
            WHERE log.user_id = ? AND log.deleted_at IS NULL AND log.ended_at >= ?
              AND (EXISTS (SELECT 1 FROM workout_scoring_input input
                           WHERE input.user_id = log.user_id AND input.workout_id = log.workout_id)
                   OR EXISTS (SELECT 1 FROM derived_award award
                              WHERE award.user_id = log.user_id AND award.award_id = log.workout_id))
        )
        """, arguments: [user.rawValue, anchor.timeIntervalSince1970]) ?? false
    guard needsReplay else { return }
    try performReplay(anchor: anchor, reason: .energyFinalized, now: now,
                      in: db, for: user, bodyMassResolver: bodyMassResolver, beforeTotals: beforeTotals,
                      causeKey: "energy-finalized:\(workoutID)")
}

/// All source amounts are PRE-Energy. No multiply/divide round-trip: pending
/// rows remain materialised, and ordinary read projections apply Energy once.
@discardableResult
func performReplay(anchor: Date?, reason: ProjectionReason, now: Date, in db: Database, for user: UserID,
                   bodyMassResolver: ProjectionBodyMassResolver = { _, _, _ in nil },
                   beforeTotals: [SkillTotals]? = nil, causeKey: String? = nil,
                   sourceWorkoutID: String? = nil, deliveryCreationEnabled: Bool = false,
                   energyHistoryOwner: EnergyHistoryMutationOwner = .ordinary) throws -> ProjectionRunReceipt {
    try validate(occurredAt: now)
    if let anchor { try validate(occurredAt: anchor) }
    if let causeKey { try validateProjectionCause(causeKey) }
    let correctionCause = CorrectionCause(rawValue: reason.rawValue)
    if let correctionCause {
        guard let causeKey,
              (correctionCause != .hevyEdit && correctionCause != .hevyDelete) || sourceWorkoutID != nil else {
            throw ProjectionOperationError.invalidOperationID
        }
        if let originalRun = try existingCorrectionRun(causeKey: causeKey, cause: correctionCause,
                                                       sourceWorkoutID: sourceWorkoutID, in: db, for: user) {
            return try readProjectionRun(id: originalRun, in: db, for: user)
        }
    }
    let before = try beforeTotals ?? readTotals(in: db, for: user)
    try WorkoutScoring.validate(totals: Dictionary(uniqueKeysWithValues: before.map { ($0.skill, $0) }))
    if let anchor {
        // A new dated input after all scored sources has no causal suffix.
        // In particular, saving a present weigh-in must not require missing
        // adaptation for an unrelated legacy workout or add incidental decay.
        // Include deleted sources so deletion still removes their old awards.
        let hasAffectedSource = try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM workout_log WHERE user_id = ? AND ended_at >= ?)
                OR EXISTS (SELECT 1 FROM derived_award WHERE user_id = ? AND occurred_at >= ?)
            """, arguments: [user.rawValue, anchor.timeIntervalSince1970,
                              user.rawValue, anchor.timeIntervalSince1970]) ?? false
        if !hasAffectedSource {
            return try recordProjectionRun(reason: reason, now: now, workoutsReplayed: 0,
                                           levelsChanged: [:], in: db, for: user)
        }
    }
    let (entries, context) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver, energyHistoryOwner: energyHistoryOwner)
    let pauses = SkillDecay.effectiveIntervals(try skillPauseIntervals(in: db, for: user), rules: .default, now: now)
    let state = try Projection.replay(stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: now,
                                      decayPauses: pauses, decaySpeeds: try decaySpeeds(in: db, for: user))
    let ids = context.occurredAtByWorkoutID.filter { anchor == nil || $0.value >= anchor! }.keys.sorted()
    for id in ids where !context.frozenWorkoutIDs.contains(id) {
        try db.execute(sql: "DELETE FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'", arguments: [user.rawValue, id])
        try db.execute(sql: "DELETE FROM muscle_memory_event WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
        try db.execute(sql: "DELETE FROM workout_set_xp WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
    }
    let included = Set(ids)
    for row in state.xpEvents where included.contains(row.workoutID) && !context.frozenWorkoutIDs.contains(row.workoutID) {
        try db.execute(sql: """
            INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [row.workoutID, row.skill.rawValue, row.xp, row.kind.rawValue, row.occurredAt.timeIntervalSince1970, user.rawValue])
    }
    for row in state.muscleMemoryEvents where included.contains(row.workoutID) && !context.frozenWorkoutIDs.contains(row.workoutID) {
        try db.execute(sql: """
            INSERT INTO muscle_memory_event (user_id, workout_id, skill, xp_bonus, occurred_at) VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, row.workoutID, row.skill.rawValue, row.xpBonus, row.occurredAt.timeIntervalSince1970])
    }
    for row in state.setXP where included.contains(row.workoutID) && !context.frozenWorkoutIDs.contains(row.workoutID) {
        guard row.coordinateSpace == .source else {
            throw SQLiteProjectionStoreError.unmappedProjectedSet(workoutID: row.workoutID, exerciseIndex: row.exerciseIndex, setIndex: row.setIndex)
        }
        try db.execute(sql: """
            INSERT INTO workout_set_xp (workout_id, exercise_index, set_index, skill, xp, user_id) VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [row.workoutID, row.exerciseIndex, row.setIndex, row.skill.rawValue, row.xp, user.rawValue])
    }
    for id in ids where !context.frozenWorkoutIDs.contains(id) {
        for (coordinate, message) in context.omittedSetsByWorkoutID[id] ?? [:] {
            try db.execute(sql: "UPDATE workout_set SET is_scored = 0, message = ? WHERE user_id = ? AND workout_id = ? AND exercise_index = ? AND set_index = ?",
                           arguments: [message, user.rawValue, id, coordinate.exerciseIndex, coordinate.setIndex])
        }
    }
    for row in state.setStates where included.contains(row.workoutID) && !context.frozenWorkoutIDs.contains(row.workoutID) {
        try db.execute(sql: "UPDATE workout_set SET is_scored = ?, message = ? WHERE user_id = ? AND workout_id = ? AND exercise_index = ? AND set_index = ?",
                       arguments: [row.isScored, row.message, user.rawValue, row.workoutID, row.coordinate.exerciseIndex, row.coordinate.setIndex])
    }
    for id in ids {
        try db.execute(sql: "DELETE FROM workout_base_award WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
    }
    for row in state.baseAwards where included.contains(row.workoutID) {
        try db.execute(sql: """
            INSERT INTO workout_base_award (user_id, workout_id, base_xp_before_p, unmodified_base_xp, graded_levels_json)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, row.workoutID, row.baseXPBeforeP, row.unmodifiedBaseXP,
                             try row.gradedLevels.map(gradedLevelsJSON)])
    }
    let bases = Dictionary(uniqueKeysWithValues: state.baseAwards.map { ($0.workoutID, $0) })
    // A Health session or an activity stores its nine unit rolls when its
    // rewards are drawn, like a Hevy workout, and reconciles from them. One
    // without any (recorded before rolls were kept, or paid back later) stays
    // skipped, so replay never mints retroactive luck for it.
    let rolledIDs = Set(try String.fetchAll(db, sql: "SELECT DISTINCT workout_id FROM session_drop_roll WHERE user_id = ?",
                                            arguments: [user.rawValue]))
    for id in ids where !context.derivedAwardIDs.contains(id) || rolledIDs.contains(id) {
        // Stage 4: an activity's loot is rolled once, at settlement, from
        // `activity_settlement.loot_base_xp` — never from its (possibly
        // since-revised) `unmodified_base_xp`, and never before it has
        // settled at all (owner decision 2: order-independent loot).
        let baseWorkoutXP: Double?
        if ActivityAwards.isActivityAwardID(id) {
            baseWorkoutXP = context.deletedWorkoutIDs.contains(id) ? 0 : try Double.fetchOne(db, sql: """
                SELECT loot_base_xp FROM activity_settlement WHERE user_id = ? AND activity_id = ?
                """, arguments: [user.rawValue, id])
        } else {
            baseWorkoutXP = context.deletedWorkoutIDs.contains(id) ? 0 : bases[id]?.unmodifiedBaseXP
        }
        try reconcileUnopenedSessionDrops(workoutID: id,
            baseWorkoutXP: baseWorkoutXP, isDeleted: context.deletedWorkoutIDs.contains(id),
            outfitFind: bases[id]?.outfitFindBasis.flatMap { context.outfitDrawsByWorkoutID[id]?.find(on: $0) },
            occurredAt: context.occurredAtByWorkoutID[id]!, in: db, for: user)
    }
    _ = try materializeProjectedDecay(state.decayEvents, in: db, for: user)
    try db.execute(sql: "DELETE FROM rolling_best WHERE user_id = ?", arguments: [user.rawValue])
    for (id, best) in state.rollingBests {
        try db.execute(sql: """
            INSERT INTO rolling_best (user_id, exercise_id, peak, reference_value, last_observation) VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, id, best.peak, best.referenceValue, best.lastObservation.timeIntervalSince1970])
    }
    try reconcileKinetics(in: db, for: user)
    let after = try readTotals(in: db, for: user)
    try WorkoutScoring.validate(totals: Dictionary(uniqueKeysWithValues: after.map { ($0.skill, $0) }))
    try giveSkillCapes(levelsBySkill: Dictionary(uniqueKeysWithValues: after.map { ($0.skill, $0.level) }), at: now, in: db, for: user)
    var changed: [Skill: (before: Int, after: Int)] = [:]
    let beforeBySkill = Dictionary(uniqueKeysWithValues: before.map { ($0.skill, $0.level) })
    for row in after where beforeBySkill[row.skill] != row.level {
        changed[row.skill] = (beforeBySkill[row.skill] ?? 1, row.level)
    }
    let receipt = try recordProjectionRun(reason: reason, now: now, workoutsReplayed: ids.count,
                                          levelsChanged: changed, in: db, for: user)
    if let correctionCause, let causeKey {
        try recordCorrection(cause: correctionCause, causeKey: causeKey, sourceWorkoutID: sourceWorkoutID,
                             occurredAt: anchor ?? now, finalizedAt: now, runID: receipt.runID,
                             before: before, after: after, deliveryCreationEnabled: deliveryCreationEnabled,
                             in: db, for: user)
    }
    try reconcileProtectedEnergyHistory(operation: .projection(runID: receipt.runID, at: now),
        in: db, for: user, owner: energyHistoryOwner)
    return receipt
}

func recordProjectionRun(reason: ProjectionReason, now: Date, workoutsReplayed: Int,
                                 levelsChanged: [Skill: (before: Int, after: Int)],
                                 in db: Database, for user: UserID) throws -> ProjectionRunReceipt {
    let encoded = Dictionary(uniqueKeysWithValues: levelsChanged.map { ($0.key.rawValue, ["before": $0.value.before, "after": $0.value.after]) })
    let data = try JSONEncoder().encode(encoded)
    try db.execute(sql: """
        INSERT INTO projection_run (user_id, reason, from_workout_id, started_at, finished_at, workouts_replayed, levels_changed_json)
        VALUES (?, ?, NULL, ?, ?, ?, ?)
        """, arguments: [user.rawValue, reason.rawValue, now.timeIntervalSince1970, now.timeIntervalSince1970, workoutsReplayed, String(decoding: data, as: UTF8.self)])
    return ProjectionRunReceipt(runID: db.lastInsertedRowID, workoutsReplayed: workoutsReplayed, levelsChanged: levelsChanged)
}

func validateScoringInput(_ input: WorkoutScoringInput, workoutID: String) throws {
    guard input.schemaVersion == 1, input.bodyMassAtIngestKilograms.isFinite, input.bodyMassAtIngestKilograms > 0,
          Set(input.exercises.map(\.sourceExerciseIndex)).count == input.exercises.count,
          input.equipmentBoostsAtIngest.allSatisfy({
              !$0.exerciseTag.isEmpty && $0.multiplierNumerator > 0 && $0.multiplierDenominator > 0
                  && $0.multiplier.isFinite
          }), input.outfit?.isValid ?? true else {
        throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID)
    }
    for exercise in input.exercises {
        guard exercise.sourceExerciseIndex >= 0,
              Set(exercise.sets.map(\.sourceSetIndex)).count == exercise.sets.count,
              exercise.sets.allSatisfy({ $0.sourceSetIndex >= 0 && ($0.effectiveLoadAtIngest.map { $0.isFinite && $0 >= 0 } ?? true) }),
              exercise.modifiersBySkill.values.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID)
        }
        // A timed hold is valid replay input; a version without a tempo
        // omits it at reconstruction rather than refusing the account.
        switch HevyExerciseType(rawValue: exercise.exerciseType) {
        case .unrecognised, .timeOrDistance: throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID)
        default: break
        }
    }
}

func readProjectionStream(from db: Database, for user: UserID,
                          bodyMassResolver: ProjectionBodyMassResolver,
                          energyHistoryOwner: EnergyHistoryMutationOwner = .ordinary) throws -> ([ProjectionEntry], ProjectionStreamContext) {
    // Earned rows without their source cannot silently vanish from P, peaks,
    // muscle memory and training context while still appearing in Stats.
    if let orphan = try String.fetchOne(db, sql: """
        SELECT event.workout_id FROM xp_event event
        WHERE event.user_id = ? AND event.kind = 'earned'
          AND NOT EXISTS (SELECT 1 FROM workout_log log
                          WHERE log.user_id = event.user_id AND log.workout_id = event.workout_id)
          AND NOT EXISTS (SELECT 1 FROM derived_award award
                          WHERE award.user_id = event.user_id AND award.award_id = event.workout_id)
        ORDER BY event.occurred_at, event.workout_id LIMIT 1
        """, arguments: [user.rawValue]) {
        throw SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: orphan)
    }
    var entries: [ProjectionEntry] = []
    var context = ProjectionStreamContext()
    let grants = try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp, occurred_at FROM xp_event WHERE user_id = ? AND kind = 'granted'", arguments: [user.rawValue])
    let ownedFloors = Set(try String.fetchAll(db,
        sql: "SELECT floor_award_id FROM recovery_energy_check WHERE user_id = ? AND floor_award_id IS NOT NULL",
        arguments: [user.rawValue]))
    let pendingFloor = try energyHistoryOwner.pendingFloorAwardID(for: user)
    var grantAmounts: [String: [Skill: Double]] = [:]
    var grantDates: [String: Date] = [:]
    for row in grants {
        let id: String = row["workout_id"]
        let skill = try storedSkill(row["skill"])
        grantAmounts[id, default: [:]][skill] = row["xp"]
        grantDates[id] = Date(timeIntervalSince1970: row["occurred_at"])
    }
    for id in grantAmounts.keys.sorted() {
        entries.append(.grant(.init(id: id, occurredAt: grantDates[id]!, xpBySkill: grantAmounts[id]!,
                                    isEnergyFloor: ownedFloors.contains(id) || pendingFloor == id)))
    }
    let derived = try Row.fetchAll(db, sql: "SELECT award_id, source, skill, xp, occurred_at, scoring_version, received_at FROM derived_award WHERE user_id = ? AND NOT EXISTS (SELECT 1 FROM workout_log log WHERE log.user_id = derived_award.user_id AND log.workout_id = derived_award.award_id AND log.deleted_at IS NOT NULL)", arguments: [user.rawValue])
    var derivedIDs: Set<String> = []
    var wornGear = try WornGearHistory(in: db, for: user)
    for row in derived {
        let id: String = row["award_id"]
        derivedIDs.insert(id)
        context.derivedAwardIDs.insert(id)
        let date = Date(timeIntervalSince1970: row["occurred_at"])
        entries.append(.derivedAward(.init(id: id, occurredAt: date, scoringVersion: row["scoring_version"],
                                          xpBySkill: [try storedSkill(row["skill"]): row["xp"]], source: row["source"],
                                          trainingMultiplier: try readBonusWeekendFactor(workoutID: id, in: db, for: user),
                                          worn: try wornGear.worn(at: Date(timeIntervalSince1970: row["received_at"])))))
        context.occurredAtByWorkoutID[id] = date
    }
    for entry in try readActivityEntries(wornGear: &wornGear, in: db, for: user) {
        derivedIDs.insert(entry.id)
        context.derivedAwardIDs.insert(entry.id)
        context.activityAwardIDs.insert(entry.id)
        context.occurredAtByWorkoutID[entry.id] = entry.occurredAt
        entries.append(.derivedAward(entry))
    }
    let workouts = try Row.fetchAll(db, sql: """
        SELECT workout_id, ended_at, scoring_version, deleted_at FROM workout_log WHERE user_id = ?
        """, arguments: [user.rawValue])
    let drinkFactors = try readDrinkFactors(in: db, for: user)
    for row in workouts {
        let id: String = row["workout_id"]
        guard !derivedIDs.contains(id) else { continue }
        let date = Date(timeIntervalSince1970: row["ended_at"])
        let versionID: Int = row["scoring_version"]
        guard let version = ScoringVersion.supported(id: versionID) else { throw Projection.Error.unsupportedScoringVersion(versionID) }
        let deleted = (row["deleted_at"] as Double?) != nil
        context.occurredAtByWorkoutID[id] = date
        if deleted {
            context.deletedWorkoutIDs.insert(id)
            entries.append(.workout(.init(id: id, occurredAt: date, scoringVersion: versionID, exercises: [],
                                          energyMultiplier: nil, bodyMassKilograms: nil, deleted: true)))
            continue
        }
        let json = try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
        let input: WorkoutScoringInput?
        if let json {
            do { input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8)) }
            catch { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: id) }
            try validateScoringInput(input!, workoutID: id)
        } else { input = nil }
        context.outfitDrawsByWorkoutID[id] = input?.outfit?.draw
        let attributionCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_exercise_attribution WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id]) ?? 0
        let frozen = input == nil || (!(input?.exercises.isEmpty ?? true) && attributionCount == 0)
        let recordedXP = try recordedAmounts(table: "xp_event", column: "xp", workoutID: id, db: db, user: user, earnedOnly: true)
        if input == nil {
            let scoredCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_set WHERE user_id = ? AND workout_id = ? AND is_scored = 1", arguments: [user.rawValue, id]) ?? 0
            guard scoredCount == 0 && recordedXP.values.allSatisfy({ $0 == 0 }) else {
                throw SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: id)
            }
        }
        let mass: Double?
        if !frozen && version.id != ScoringVersion.v1.id {
            mass = try bodyMassResolver(db, date, user)
            guard let mass, mass.isFinite, mass > 0 else { throw SQLiteProjectionStoreError.bodyMassRequired(workoutID: id) }
        } else { mass = input?.bodyMassAtIngestKilograms }
        let reconstructed = try readAdaptedExercises(workoutID: id, input: input, useHistoricalLoad: frozen || version.id == ScoringVersion.v1.id,
                                                   mass: mass, lifting: version.lifting, db: db, user: user)
        if !frozen { context.omittedSetsByWorkoutID[id] = reconstructed.omittedSets }
        let energy = try terminalEnergy(workoutID: id, db: db, user: user)
        let record: FrozenWorkoutRecord?
        if frozen {
            context.frozenWorkoutIDs.insert(id)
            let rows = try Row.fetchAll(db, sql: "SELECT exercise_index, set_index, skill, xp FROM workout_set_xp WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
            let base = try Row.fetchOne(db, sql: "SELECT base_xp_before_p, unmodified_base_xp FROM workout_base_award WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
            record = FrozenWorkoutRecord(
                setXP: try rows.map { .init(exerciseIndex: $0["exercise_index"], setIndex: $0["set_index"], skill: try storedSkill($0["skill"]), xp: $0["xp"]) },
                xpBySkill: recordedXP,
                rawMuscleMemoryBonus: try recordedAmounts(table: "muscle_memory_event", column: "xp_bonus", workoutID: id, db: db, user: user),
                baseXPBeforeP: base?["base_xp_before_p"] ?? (version.id == 1 ? recordedXP.total : nil),
                unmodifiedBaseXP: base?["unmodified_base_xp"]
            )
        } else { record = nil }
        entries.append(.workout(.init(id: id, occurredAt: date, scoringVersion: versionID, exercises: reconstructed.exercises,
                                      energyMultiplier: energy, bodyMassKilograms: mass, deleted: false, frozen: record,
                                      modifiersByExerciseID: OutfitAtIngest.modifiers(
                                          worn: input?.outfit?.worn ?? [], exercises: reconstructed.exercises,
                                          over: reconstructed.modifiers, version: version),
                                      sourceCoordinatesByExerciseID: reconstructed.coordinates,
                                      trainingMultiplier: try readBonusWeekendFactor(workoutID: id, in: db, for: user),
                                      comebackMultiplier: try readComeback(sourceID: id, in: db, for: user)?.multiplier ?? 1,
                                      drinkMultiplier: drinkFactors[id] ?? 1)))
    }
    return (entries, context)
}

private func storedSkill(_ raw: String) throws -> Skill {
    guard let skill = Skill(rawValue: raw) else { throw SQLiteProjectionStoreError.unknownStoredSkill(raw) }
    return skill
}

private func recordedAmounts(table: String, column: String, workoutID: String, db: Database, user: UserID, earnedOnly: Bool = false) throws -> [Skill: Double] {
    // Table/column are internal literals, never caller input.
    let rows = try Row.fetchAll(db, sql: "SELECT skill, \(column) AS amount FROM \(table) WHERE user_id = ? AND workout_id = ?" + (earnedOnly ? " AND kind = 'earned'" : ""), arguments: [user.rawValue, workoutID])
    var result: [Skill: Double] = [:]
    for row in rows {
        let amount: Double = row["amount"]
        guard amount.isFinite, amount >= 0 else { throw WorkoutScoring.Error.invalidProgression }
        result[try storedSkill(row["skill"])] = amount
    }
    return result
}

/// Not `private`: stage 4 addendum Task A3's `readActivityEntries`
/// (`SQLiteActivityAwards.swift`) reads the same terminal Energy for a Hevy
/// workout an activity's `energy_workout_id` names, so a Hevy-founded
/// activity's credited XP follows its workout's tier exactly as a workout's
/// own entry does.
func terminalEnergy(workoutID: String, db: Database, user: UserID) throws -> Double? {
    guard let row = try Row.fetchOne(db, sql: "SELECT status, multiplier_numerator, multiplier_denominator FROM recovery_energy_xp_outcome WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID]) else { return 1 }
    let status: String = row["status"]
    if status == "pending" { return nil }
    guard status == "applied" || status == "neutralUnavailable",
          let numerator: Int = row["multiplier_numerator"], let denominator: Int = row["multiplier_denominator"],
          numerator >= 0, denominator > 0 else { throw SQLiteProjectionStoreError.invalidStoredEnergyMultiplier(workoutID: workoutID) }
    return Double(numerator) / Double(denominator)
}

private struct AdaptedProjectionExercises {
    var exercises: [LiftingXP.Exercise] = []
    var coordinates: [String: [WorkoutSetCoordinate]] = [:]
    var modifiers: [String: [Skill: Double]] = [:]
    var omittedSets: [WorkoutSetCoordinate: String] = [:]
}

private func readAdaptedExercises(workoutID: String, input: WorkoutScoringInput?, useHistoricalLoad: Bool,
                                  mass: Double?, lifting: LiftingXP.Constants, db: Database, user: UserID) throws -> AdaptedProjectionExercises {
    guard let input else { return AdaptedProjectionExercises() }
    let rawExercises = try Row.fetchAll(db, sql: "SELECT exercise_index, template_id FROM workout_exercise WHERE user_id = ? AND workout_id = ? ORDER BY exercise_index", arguments: [user.rawValue, workoutID])
    let rawSets = try Row.fetchAll(db, sql: "SELECT exercise_index, set_index, set_type, weight_kg, repetitions, duration_seconds FROM workout_set WHERE user_id = ? AND workout_id = ? ORDER BY exercise_index, set_index", arguments: [user.rawValue, workoutID])
    let attributes = try Row.fetchAll(db, sql: "SELECT exercise_index, skill, share FROM workout_exercise_attribution WHERE user_id = ? AND workout_id = ? ORDER BY exercise_index, skill", arguments: [user.rawValue, workoutID])
    let metadata = Dictionary(uniqueKeysWithValues: input.exercises.map { ($0.sourceExerciseIndex, $0) })
    let sets = Dictionary(uniqueKeysWithValues: rawSets.map { (WorkoutSetCoordinate(exerciseIndex: $0["exercise_index"], setIndex: $0["set_index"]), $0) })
    var shares: [Int: [LiftingXP.Attribution]] = [:]
    for row in attributes {
        shares[row["exercise_index"], default: []].append(.init(skill: try storedSkill(row["skill"]), share: row["share"]))
    }
    var order: [String] = []
    var merged: [String: [LiftingXP.Set]] = [:]
    var attribution: [String: [LiftingXP.Attribution]] = [:]
    var result = AdaptedProjectionExercises()
    for raw in rawExercises {
        let index: Int = raw["exercise_index"]
        guard let meta = metadata[index] else { continue }
        let rawSetIndices = Set(rawSets.filter { ($0["exercise_index"] as Int) == index }.map { $0["set_index"] as Int })
        guard rawSetIndices == Set(meta.sets.map(\.sourceSetIndex)) else {
            throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID)
        }
        guard let id: String = raw["template_id"] else { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID) }
        // A version that does not score custom templates (a rescore down from
        // v8) leaves this one unscored, with that version's own reason.
        if meta.isCustomTemplate == true, !lifting.scoresCustomTemplates {
            for stored in meta.sets {
                result.omittedSets[.init(exerciseIndex: index, setIndex: stored.sourceSetIndex)] = IngestCopy.customExerciseNotScored.message
            }
            continue
        }
        if merged[id] == nil { order.append(id); merged[id] = [] }
        if let previous = result.modifiers[id], previous != meta.modifiersBySkill { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID) }
        result.modifiers[id] = meta.modifiersBySkill
        if attribution[id] == nil { attribution[id] = shares[index] ?? [] }
        for stored in meta.sets.sorted(by: { $0.sourceSetIndex < $1.sourceSetIndex }) {
            let coordinate = WorkoutSetCoordinate(exerciseIndex: index, setIndex: stored.sourceSetIndex)
            guard let rawSet = sets[coordinate] else { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID) }
            let kind = HevySetType(rawValue: rawSet["set_type"]).liftingSetKind
            let type = HevyExerciseType(rawValue: meta.exerciseType)
            var reps: Double = rawSet["repetitions"] ?? 0
            var isMarkedRow = false
            if case .unrecognised = kind { isMarkedRow = true }
            if type == .timed, !isMarkedRow {
                // The same maths as ingest, from the same stored seconds. A
                // version with no tempo (a rescore down to v1 or v2) leaves
                // the hold unscored rather than refusing the whole account.
                guard let tempo = lifting.holdSecondsPerRepetition else {
                    result.omittedSets[coordinate] = IngestCopy.timedOrMeasuredNotScored.message
                    continue
                }
                guard let held = LiftingXP.holdRepetitions(
                    durationSeconds: rawSet["duration_seconds"], secondsPerRepetition: tempo
                ) else {
                    result.omittedSets[coordinate] = IngestCopy.missingOrInvalidHoldTime.message
                    continue
                }
                reps = held
            }
            let load: Double
            if useHistoricalLoad {
                guard let recorded = stored.effectiveLoadAtIngest else { continue }
                load = recorded
            }
            else if case .unrecognised = kind { load = (rawSet["weight_kg"] as Double?) ?? 0 }
            else {
                guard let mass else { throw SQLiteProjectionStoreError.bodyMassRequired(workoutID: workoutID) }
                guard reps.isFinite, reps > 0 else {
                    result.omittedSets[coordinate] = IngestCopy.missingOrInvalidRepetitions.message
                    continue
                }
                switch resolveLoad(type: type,
                                   setWeightKilograms: rawSet["weight_kg"], configuration: .init(bodyMassKilograms: mass),
                                   requiresLoggedWeight: meta.requiresLoggedWeight == true) {
                case .load(let resolved): load = resolved
                case .unscorable(let reason): result.omittedSets[coordinate] = reason; continue
                case .notLifting: throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID)
                }
            }
            merged[id, default: []].append(.init(weightKilograms: load, repetitions: reps, kind: kind))
            result.coordinates[id, default: []].append(coordinate)
        }
    }
    guard Set(rawExercises.map { $0["exercise_index"] as Int }).isSuperset(of: metadata.keys) else { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID) }
    result.exercises = order.map { .init(id: $0, sets: merged[$0]!, attribution: attribution[$0] ?? []) }
    return result
}
