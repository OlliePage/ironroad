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

    public var description: String {
        switch self {
        case .unknownStoredSkill(let raw):
            "Stored projection input contains unknown skill '\(raw)'."
        case .invalidStoredSet(let workoutID, let exerciseIndex, let setIndex):
            "Workout \(workoutID) exercise \(exerciseIndex) set \(setIndex) is marked scored but has no weight or repetitions."
        case .invalidStoredEnergyMultiplier(let workoutID):
            "Workout \(workoutID)'s stored Energy multiplier has a zero denominator."
        case .unmappedProjectedSet(let workoutID, let exerciseIndex, let setIndex):
            "The fold produced a set-XP row for workout \(workoutID) at (\(exerciseIndex), \(setIndex)) with no matching source set."
        }
    }
}

/// The materialiser: reads a user's whole raw stream (`workout_log` joined to
/// exercises, sets and attribution, plus `derived_award`, plus each
/// workout's terminal Energy multiplier), folds it through `Projection
/// .replay`, and rewrites the projection tables from an anchor forward in
/// one transaction — Decision 4 of
/// `.superpowers/sdd/2026-09-07-scoring-version-and-projection`.
///
/// **How each of the four projection tables' columns is used, and how that
/// was established** (see `Sources/IronroadCore/Projection.swift`'s own doc
/// comments on `ProjectedXPEvent` and `ProjectedMuscleMemoryEvent`, and
/// `Tests/IronroadPersistenceTests/SQLiteProjectionStoreTests.swift`'s
/// `energyDivisionAcrossAllFourTables` for the proof):
///
/// - `xp_event.xp`: `readTotals` (`SQLiteStores.swift`) sums it under
///   `recoveryEnergyXPProgressionProjectionSQL`, which multiplies by the
///   workout's *resolved* Energy multiplier read fresh from
///   `recovery_energy_xp_outcome` at read time (or `1.0` when no outcome row
///   exists). `ProjectedXPEvent.xp` is already `P`- and Energy-scaled
///   (`base × P × energyFactor`), so writing it unchanged would double-scale
///   by Energy the next time totals are read. This store therefore divides
///   the same `energyFactor` back out before the `INSERT`, leaving `base ×
///   P` on the row — `P` stays baked in (nothing downstream ever re-applies
///   it), only Energy is deferred to read time, exactly as it always was for
///   this column.
/// - `muscle_memory_event.xp_bonus`: `readTotals` sums it under the
///   identical Energy projection, joined the same way. `ProjectedMuscleMemoryEvent
///   .xpBonus` is Energy-scaled but never `P`-scaled (ruling A, controller,
///   2026-09-06 — muscle memory prices on the raw session XP). The same
///   per-workout Energy factor is divided back out, leaving the raw bonus
///   `readTotals` expects to scale itself.
/// - `workout_set_xp.xp`: two independent reads confirm this column is
///   pre-Energy, `P` included. `SQLiteWorkoutHistoryStore.readExercises`
///   multiplies it by `recoveryEnergyXPMultiplierSQL` (the same rational) to
///   build the workout detail view's per-set breakdown, and that breakdown
///   is checked byte-for-byte against `xp_event`'s per-skill totals by
///   `validateWorkoutHistory`/`validateReconciliation` at ingest and at read
///   time — so `workout_set_xp` must scale identically to `xp_event` or the
///   reconciliation check would fail on a workout that had merely been
///   replayed. Separately, `SQLiteJourneyStore.readAwards` sums
///   `workout_set_xp.xp` *unscaled by anything* as `base_xp` before applying
///   its own copy of the Energy multiplier for Move Points — confirming
///   again that Energy is not baked in here either. This store applies the
///   identical `energyFactor` divisor as `xp_event`.
/// - `rolling_best`: no Energy or `P` involvement at all — `peak`,
///   `reference_value` and `last_observation` are `LiftingXP.RollingBest`'s
///   own fields, upserted from `ProjectionState.rollingBests` verbatim, the
///   same shape `SQLiteRollingBestStore.save` already writes.
///
/// A frozen entry (no `workout_exercise_attribution` rows at all) takes
/// neither `P` nor a fresh Energy factor — the fold's `factorBySkill` is the
/// identity for it — so its `xp_event`/`workout_set_xp` rows are written back
/// with divisor `1`, reproducing the historical row exactly
/// (`SQLiteProjectionStoreTests.frozenWorkoutRoundTripsUnchanged`,
/// `ProjectionTests.frozenEntriesReproduceTheirRecordedXP`).
public struct SQLiteProjectionStore: ProjectionStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func replay(
        fromDate anchor: Date?,
        reason: ProjectionReason,
        now: Date,
        for user: UserID
    ) async throws -> ProjectionRunReceipt {
        try await database.writer.write { db in
            try performReplay(anchor: anchor, reason: reason, now: now, in: db, for: user)
        }
    }
}

// MARK: - The one write transaction (Decision 4)

private func performReplay(
    anchor: Date?,
    reason: ProjectionReason,
    now: Date,
    in db: Database,
    for user: UserID
) throws -> ProjectionRunReceipt {
    let beforeTotals = try readTotals(in: db, for: user)

    let (entries, context) = try readStream(from: db, for: user)
    let state = try Projection.replay(
        stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: now
    )

    let anchorSeconds = anchor?.timeIntervalSince1970
    let anchorDay = anchorSeconds.map(epochDay)

    try deleteMaterialisedRows(anchorSeconds: anchorSeconds, in: db, for: user)

    for row in state.xpEvents where included(row.occurredAt.timeIntervalSince1970, anchorSeconds) {
        let divisor = context.energyDivisorByWorkoutID[row.workoutID] ?? 1
        try db.execute(
            sql: """
                INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                row.workoutID, row.skill.rawValue, row.xp / divisor, row.kind.rawValue,
                row.occurredAt.timeIntervalSince1970, user.rawValue
            ]
        )
    }

    for row in state.muscleMemoryEvents
    where included(row.occurredAt.timeIntervalSince1970, anchorSeconds) {
        let divisor = context.energyDivisorByWorkoutID[row.workoutID] ?? 1
        try db.execute(
            sql: """
                INSERT INTO muscle_memory_event
                    (user_id, workout_id, skill, xp_bonus, occurred_at)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, row.workoutID, row.skill.rawValue, row.xpBonus / divisor,
                row.occurredAt.timeIntervalSince1970
            ]
        )
    }

    for row in state.setXP {
        guard let occurredAt = context.occurredAtByWorkoutID[row.workoutID] else {
            // A derived award never emits set-XP rows (no exercises); a set
            // row naming an id we never read from `workout_log` would mean
            // the fold and the read side have drifted apart.
            throw SQLiteProjectionStoreError.unmappedProjectedSet(
                workoutID: row.workoutID, exerciseIndex: row.exerciseIndex, setIndex: row.setIndex
            )
        }
        guard included(occurredAt.timeIntervalSince1970, anchorSeconds) else { continue }
        guard let reverse = context.reverseMapsByWorkoutID[row.workoutID],
              let mergeKey = reverse.mergeKeyByPosition[row.exerciseIndex],
              let sources = reverse.setSourcesByMergeKey[mergeKey],
              row.setIndex >= 0, row.setIndex < sources.count
        else {
            throw SQLiteProjectionStoreError.unmappedProjectedSet(
                workoutID: row.workoutID, exerciseIndex: row.exerciseIndex, setIndex: row.setIndex
            )
        }
        let source = sources[row.setIndex]
        let divisor = context.energyDivisorByWorkoutID[row.workoutID] ?? 1
        try db.execute(
            sql: """
                INSERT INTO workout_set_xp
                    (workout_id, exercise_index, set_index, skill, xp, user_id)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                row.workoutID, source.exerciseIndex, source.setIndex, row.skill.rawValue,
                row.xp / divisor, user.rawValue
            ]
        )
    }

    for row in state.decayEvents {
        if let anchorDay, row.evaluatedDay < anchorDay { continue }
        // Every day but the very last day of the whole replay is a full UTC
        // day, so its checkpoint is deterministically its own end (the start
        // of the next day). The last day may be only partway through, so it
        // is stamped at `now` itself — mirroring
        // `SQLiteSkillDecayStore.evaluateOneSkill`'s own per-day rule for
        // the *reported* checkpoint. An interior "last day of one skill's
        // gap" that falls strictly before the stream's final entry (rather
        // than at the overall `now`) is approximated at its day boundary
        // instead of the exact intra-day instant `Projection`'s private fold
        // used internally — `ProjectedDecayEvent` does not expose that
        // instant, and nothing reads `occurred_at` back
        // (`skill_decay_event`'s only readers sum `xp_removed` or read
        // `evaluated_day`), so this is a labelling nicety, not a correctness
        // question — see the report's Concerns.
        let occurredAtSeconds = row.evaluatedDay == epochDay(now.timeIntervalSince1970)
            ? now.timeIntervalSince1970
            : Double(row.evaluatedDay + 1) * secondsPerDay
        try db.execute(
            sql: """
                INSERT INTO skill_decay_event
                    (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, row.skill.rawValue, String(row.evaluatedDay), row.xpRemoved,
                occurredAtSeconds
            ]
        )
    }

    for (exerciseID, best) in state.rollingBests {
        try db.execute(
            sql: """
                INSERT INTO rolling_best
                    (user_id, exercise_id, peak, reference_value, last_observation)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(user_id, exercise_id) DO UPDATE SET
                    peak = excluded.peak,
                    reference_value = excluded.reference_value,
                    last_observation = excluded.last_observation
                """,
            arguments: [
                user.rawValue, exerciseID, best.peak, best.referenceValue,
                best.lastObservation.timeIntervalSince1970
            ]
        )
    }

    let afterTotals = try readTotals(in: db, for: user)
    let levelsChanged = levelsChangedBySkill(before: beforeTotals, after: afterTotals)

    // `ProjectionEntry.occurredAt` is internal to `IronroadCore`, so this
    // counts from `context`'s own per-id dates, built while reading the
    // stream, rather than from `entries` directly.
    let workoutsReplayed = context.occurredAtByWorkoutID.values.reduce(into: 0) { count, date in
        if included(date.timeIntervalSince1970, anchorSeconds) { count += 1 }
    }

    try db.execute(
        sql: """
            INSERT INTO projection_run (
                user_id, reason, from_workout_id, started_at, finished_at,
                workouts_replayed, levels_changed_json
            ) VALUES (?, ?, NULL, ?, ?, ?, ?)
            """,
        arguments: [
            user.rawValue, reason.rawValue, now.timeIntervalSince1970, now.timeIntervalSince1970,
            workoutsReplayed, try encodeLevelsChanged(levelsChanged)
        ]
    )
    let runID = db.lastInsertedRowID

    return ProjectionRunReceipt(
        runID: runID, workoutsReplayed: workoutsReplayed, levelsChanged: levelsChanged
    )
}

private func included(_ seconds: Double, _ anchorSeconds: Double?) -> Bool {
    guard let anchorSeconds else { return true }
    return seconds >= anchorSeconds
}

private let secondsPerDay: Double = 86_400

private func epochDay(_ seconds: Double) -> Int {
    Int((seconds / secondsPerDay).rounded(.down))
}

private func levelsChangedBySkill(
    before: [SkillTotals], after: [SkillTotals]
) -> [Skill: (before: Int, after: Int)] {
    let beforeBySkill = Dictionary(uniqueKeysWithValues: before.map { ($0.skill, $0.level) })
    let afterBySkill = Dictionary(uniqueKeysWithValues: after.map { ($0.skill, $0.level) })
    var result: [Skill: (before: Int, after: Int)] = [:]
    for skill in Skill.allCases {
        let beforeLevel = beforeBySkill[skill] ?? LevelCurve.minimumLevel
        let afterLevel = afterBySkill[skill] ?? LevelCurve.minimumLevel
        if beforeLevel != afterLevel {
            result[skill] = (before: beforeLevel, after: afterLevel)
        }
    }
    return result
}

private struct LevelChangeJSON: Encodable {
    let before: Int
    let after: Int
}

private func encodeLevelsChanged(_ changes: [Skill: (before: Int, after: Int)]) throws -> String {
    let payload = Dictionary(uniqueKeysWithValues: changes.map {
        ($0.key.rawValue, LevelChangeJSON(before: $0.value.before, after: $0.value.after))
    })
    let data = try JSONEncoder().encode(payload)
    return String(decoding: data, as: UTF8.self)
}

// MARK: - Deleting the materialised tables from the anchor forward

/// Decision 4's delete step. `xp_award` and `workout_log`/`workout_exercise`/
/// `workout_set`/`workout_exercise_attribution`/`derived_award` are never
/// touched here — they are the raw stream the next replay reads, not
/// materialised output. Every world-state table (`journey_spend`, `fight`,
/// `bag_item`, `session_drop`, …) is untouched by construction: nothing below
/// names one.
private func deleteMaterialisedRows(
    anchorSeconds: Double?,
    in db: Database,
    for user: UserID
) throws {
    if let anchorSeconds {
        try db.execute(
            sql: """
                DELETE FROM xp_event
                WHERE user_id = ? AND kind = 'earned' AND occurred_at >= ?
                """,
            arguments: [user.rawValue, anchorSeconds]
        )
        try db.execute(
            sql: "DELETE FROM muscle_memory_event WHERE user_id = ? AND occurred_at >= ?",
            arguments: [user.rawValue, anchorSeconds]
        )
        try db.execute(
            sql: """
                DELETE FROM workout_set_xp
                WHERE user_id = ? AND workout_id IN (
                    SELECT workout_id FROM workout_log
                    WHERE user_id = ? AND ended_at >= ?
                )
                """,
            arguments: [user.rawValue, user.rawValue, anchorSeconds]
        )
        try db.execute(
            sql: "DELETE FROM skill_decay_event WHERE user_id = ? AND CAST(evaluated_day AS INTEGER) >= ?",
            arguments: [user.rawValue, epochDay(anchorSeconds)]
        )
    } else {
        try db.execute(
            sql: "DELETE FROM xp_event WHERE user_id = ? AND kind = 'earned'",
            arguments: [user.rawValue]
        )
        try db.execute(
            sql: "DELETE FROM muscle_memory_event WHERE user_id = ?",
            arguments: [user.rawValue]
        )
        try db.execute(
            sql: "DELETE FROM workout_set_xp WHERE user_id = ?",
            arguments: [user.rawValue]
        )
        try db.execute(
            sql: "DELETE FROM skill_decay_event WHERE user_id = ?",
            arguments: [user.rawValue]
        )
    }
}

// MARK: - Reading the raw stream

/// Everything built alongside `[ProjectionEntry]` that the write-back step
/// needs but `ProjectionState`'s rows do not carry themselves: each entry's
/// `occurredAt` (for anchor filtering of rows that name only a `workoutID`),
/// the Energy divisor to undo per workout, and — because
/// `Projection.replay` reports a set-XP row's position by *array index* in
/// whatever `[LiftingXP.Exercise]` this store assembled, not by the real
/// `workout_exercise.exercise_index`/`workout_set.set_index` — the reverse
/// map back to those real coordinates.
private struct StreamContext {
    var occurredAtByWorkoutID: [String: Date] = [:]
    var energyDivisorByWorkoutID: [String: Double] = [:]
    var reverseMapsByWorkoutID: [String: ReverseSetMap] = [:]
}

/// `mergeKeyByPosition[i]` is the merge key (see `readMergedExercises`) of
/// the `i`-th `LiftingXP.Exercise` this store passed to `Projection.replay`
/// for one workout; `setSourcesByMergeKey[key][j]` is the real `(exercise
/// _index, set_index)` the `j`-th set in that merge group's `sets` array
/// came from.
private struct ReverseSetMap {
    var mergeKeyByPosition: [Int: String] = [:]
    var setSourcesByMergeKey: [String: [(exerciseIndex: Int, setIndex: Int)]] = [:]
}

/// Reads every workout and derived award this user has ever had — Decision
/// 4: "replay the whole stream every time and diff" — regardless of the
/// anchor, because the fold needs the running state (rolling bests, decay
/// anchors, level-at-entry for `P`) from the very start to score anything
/// after the anchor correctly.
private func readStream(
    from db: Database, for user: UserID
) throws -> ([ProjectionEntry], StreamContext) {
    var context = StreamContext()
    var entries: [ProjectionEntry] = []

    let derivedRows = try Row.fetchAll(
        db,
        sql: """
            SELECT award_id, source, skill, xp, occurred_at, scoring_version
            FROM derived_award WHERE user_id = ?
            """,
        arguments: [user.rawValue]
    )
    var derivedAwardIDs: Set<String> = []
    for row in derivedRows {
        let id: String = row["award_id"]
        derivedAwardIDs.insert(id)
        let rawSkill: String = row["skill"]
        guard let skill = Skill(rawValue: rawSkill) else {
            throw SQLiteProjectionStoreError.unknownStoredSkill(rawSkill)
        }
        let occurredAt = Date(timeIntervalSince1970: row["occurred_at"])
        entries.append(.derivedAward(DerivedAwardEntry(
            id: id,
            occurredAt: occurredAt,
            scoringVersion: row["scoring_version"],
            xpBySkill: [skill: row["xp"]],
            source: row["source"]
        )))
        context.occurredAtByWorkoutID[id] = occurredAt
        // A derived award never carries a `recovery_energy_xp_outcome` row
        // (`Projection.swift`'s own doc comment on `DerivedAwardEntry`), so
        // its Energy factor is always 1 — nothing to divide back out.
        context.energyDivisorByWorkoutID[id] = 1
    }

    let workoutRows = try Row.fetchAll(
        db,
        sql: """
            SELECT workout_id, ended_at, scoring_version, deleted_at
            FROM workout_log WHERE user_id = ?
            """,
        arguments: [user.rawValue]
    )
    for row in workoutRows {
        let workoutID: String = row["workout_id"]
        guard !derivedAwardIDs.contains(workoutID) else { continue }

        let occurredAt = Date(timeIntervalSince1970: row["ended_at"])
        let scoringVersion: Int = row["scoring_version"]
        let deletedAt: Double? = row["deleted_at"]

        let attributionCount = try Int.fetchOne(
            db,
            sql: """
                SELECT COUNT(*) FROM workout_exercise_attribution
                WHERE user_id = ? AND workout_id = ?
                """,
            arguments: [user.rawValue, workoutID]
        ) ?? 0
        let isFrozen = attributionCount == 0

        let (exercises, reverseMap) = try readMergedExercises(
            workoutID: workoutID, from: db, for: user
        )

        var frozenRecord: FrozenWorkoutRecord?
        if isFrozen {
            let setXPRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT exercise_index, set_index, skill, xp FROM workout_set_xp
                    WHERE user_id = ? AND workout_id = ?
                    """,
                arguments: [user.rawValue, workoutID]
            )
            frozenRecord = FrozenWorkoutRecord(setXP: try setXPRows.map { r in
                let rawSkill: String = r["skill"]
                guard let skill = Skill(rawValue: rawSkill) else {
                    throw SQLiteProjectionStoreError.unknownStoredSkill(rawSkill)
                }
                return FrozenSetXP(
                    exerciseIndex: r["exercise_index"], setIndex: r["set_index"],
                    skill: skill, xp: r["xp"]
                )
            })
        }

        let (energyMultiplier, divisor) = try readTerminalEnergyMultiplier(
            workoutID: workoutID, from: db
        )

        entries.append(.workout(WorkoutEntry(
            id: workoutID,
            occurredAt: occurredAt,
            scoringVersion: scoringVersion,
            exercises: exercises,
            energyMultiplier: energyMultiplier,
            bodyMassKilograms: nil,
            deleted: deletedAt != nil,
            frozen: frozenRecord
        )))
        context.occurredAtByWorkoutID[workoutID] = occurredAt
        // A frozen entry's `factorBySkill` is always the identity
        // (`Projection.swift`'s `apply(workout:)`), so nothing is baked in
        // to divide back out, regardless of what this workout's real
        // Energy outcome resolved to.
        context.energyDivisorByWorkoutID[workoutID] = isFrozen ? 1 : divisor
        context.reverseMapsByWorkoutID[workoutID] = reverseMap
    }

    return (entries, context)
}

/// `status`/`multiplier_numerator`/`multiplier_denominator` from
/// `recovery_energy_xp_outcome`, translated into the pair the fold and the
/// write-back step each need: `nil` while pending (the fold then treats the
/// workout as contributing nothing, "as today's SQL does"), `1` with no
/// outcome row at all (matching `recoveryEnergyXPMultiplierSQL`'s own
/// `COALESCE(…, 1.0)`), otherwise the resolved rational — used both as the
/// fold's `energyMultiplier` and, unchanged, as the divisor the write-back
/// step undoes.
private func readTerminalEnergyMultiplier(
    workoutID: String, from db: Database
) throws -> (multiplier: Double?, divisor: Double) {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT status, multiplier_numerator, multiplier_denominator
            FROM recovery_energy_xp_outcome WHERE workout_id = ?
            """,
        arguments: [workoutID]
    ) else {
        return (1, 1)
    }
    let status: String = row["status"]
    guard status != "pending" else { return (nil, 1) }

    let numerator: Int = row["multiplier_numerator"]
    let denominator: Int = row["multiplier_denominator"]
    guard denominator != 0 else {
        throw SQLiteProjectionStoreError.invalidStoredEnergyMultiplier(workoutID: workoutID)
    }
    let value = Double(numerator) / Double(denominator)
    return (value, value)
}

/// Rebuilds `[LiftingXP.Exercise]` for one workout the way `HevyKit
/// .WorkoutAdapter.adapt` built it at ingest: repeated uses of one exercise
/// template within the workout merge into a single `LiftingXP.Exercise`
/// (keyed by `template_id`, matching `rolling_best.exercise_id`'s own key —
/// merging is *required*, not cosmetic, because `LiftingXP.calculate`
/// rejects two array entries sharing one `id`), so rolling-best accumulation
/// during replay matches ingest exactly for the overwhelming common case of
/// a template reused across different sessions. An exercise with no
/// `template_id` (the adapter skipped it before it could be scored) always
/// has zero `is_scored = 1` sets and so folds to an empty, inert entry
/// either way.
///
/// Set inclusion is exactly `is_scored = 1`: every set that reached
/// `LiftingXP.calculate` during ingest and was actually scored — normal,
/// warm-up (within the per-exercise cap), drop-set or failure. A set with
/// `is_scored = 0` never reaches the calculation either way: an unrecognised
/// type or an over-cap warm-up scores zero XP and never affects the
/// exercise's e1RM (`workingSets` excludes both), and a set dropped for
/// invalid or missing data never entered `LiftingXP.calculate` at ingest at
/// all — so restricting to `is_scored = 1` reproduces byte-identical XP and
/// rolling-best output while sidestepping the need to reconstruct
/// `HevySetType.unrecognised`'s raw label or the warm-up cap's own count.
private func readMergedExercises(
    workoutID: String, from db: Database, for user: UserID
) throws -> ([LiftingXP.Exercise], ReverseSetMap) {
    let exerciseRows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise_index, template_id FROM workout_exercise
            WHERE workout_id = ? ORDER BY exercise_index ASC
            """,
        arguments: [workoutID]
    )
    let setRows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise_index, set_index, set_type, weight_kg, repetitions, is_scored
            FROM workout_set WHERE workout_id = ?
            ORDER BY exercise_index ASC, set_index ASC
            """,
        arguments: [workoutID]
    )
    let attributionRows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise_index, skill, share FROM workout_exercise_attribution
            WHERE user_id = ? AND workout_id = ?
            """,
        arguments: [user.rawValue, workoutID]
    )

    var attributionByExerciseIndex: [Int: [LiftingXP.Attribution]] = [:]
    for row in attributionRows {
        let rawSkill: String = row["skill"]
        guard let skill = Skill(rawValue: rawSkill) else {
            throw SQLiteProjectionStoreError.unknownStoredSkill(rawSkill)
        }
        let exerciseIndex: Int = row["exercise_index"]
        attributionByExerciseIndex[exerciseIndex, default: []].append(
            LiftingXP.Attribution(skill: skill, share: row["share"])
        )
    }

    var scoredSetsByExerciseIndex: [Int: [(setIndex: Int, kind: LiftingXP.SetKind, weight: Double, reps: Double)]] = [:]
    for row in setRows {
        let isScored: Int = row["is_scored"]
        guard isScored == 1 else { continue }
        let exerciseIndex: Int = row["exercise_index"]
        let setIndex: Int = row["set_index"]
        let rawType: String = row["set_type"]
        let kind = HevySetType(rawValue: rawType).liftingSetKind
        guard let weight: Double = row["weight_kg"], let reps: Double = row["repetitions"] else {
            throw SQLiteProjectionStoreError.invalidStoredSet(
                workoutID: workoutID, exerciseIndex: exerciseIndex, setIndex: setIndex
            )
        }
        scoredSetsByExerciseIndex[exerciseIndex, default: []].append(
            (setIndex: setIndex, kind: kind, weight: weight, reps: reps)
        )
    }

    var mergeKeyOrder: [String] = []
    var setsByMergeKey: [String: [LiftingXP.Set]] = [:]
    var sourcesByMergeKey: [String: [(exerciseIndex: Int, setIndex: Int)]] = [:]
    var attributionByMergeKey: [String: [LiftingXP.Attribution]] = [:]

    for row in exerciseRows {
        let exerciseIndex: Int = row["exercise_index"]
        let templateID: String? = row["template_id"]
        // No `template_id` means the adapter skipped this occurrence before
        // it could be scored (`WorkoutAdapter.adapt`), so it never
        // contributes a scored set; the synthetic key still needs to be
        // unique per occurrence so it never accidentally merges with an
        // unrelated exercise in the same workout.
        let mergeKey = templateID ?? "untemplated:\(workoutID):\(exerciseIndex)"
        if setsByMergeKey[mergeKey] == nil {
            mergeKeyOrder.append(mergeKey)
            setsByMergeKey[mergeKey] = []
            sourcesByMergeKey[mergeKey] = []
        }
        if (attributionByMergeKey[mergeKey] ?? []).isEmpty,
           let attribution = attributionByExerciseIndex[exerciseIndex], !attribution.isEmpty {
            attributionByMergeKey[mergeKey] = attribution
        }
        for scored in scoredSetsByExerciseIndex[exerciseIndex] ?? [] {
            setsByMergeKey[mergeKey]?.append(
                LiftingXP.Set(weightKilograms: scored.weight, repetitions: scored.reps, kind: scored.kind)
            )
            sourcesByMergeKey[mergeKey]?.append(
                (exerciseIndex: exerciseIndex, setIndex: scored.setIndex)
            )
        }
    }

    var reverseMap = ReverseSetMap()
    for (position, key) in mergeKeyOrder.enumerated() {
        reverseMap.mergeKeyByPosition[position] = key
    }
    reverseMap.setSourcesByMergeKey = sourcesByMergeKey

    let exercises = mergeKeyOrder.map { key in
        LiftingXP.Exercise(
            id: key, sets: setsByMergeKey[key] ?? [], attribution: attributionByMergeKey[key] ?? []
        )
    }
    return (exercises, reverseMap)
}
