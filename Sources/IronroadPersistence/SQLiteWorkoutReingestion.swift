import Foundation
import GRDB
import IronroadCore
import IronroadServer

extension SQLiteWorkoutScoreStore {
    public func reingestionContext(workoutID: String, causeKey: String, at now: Date) async throws -> WorkoutReingestionContext? {
        try validateProjectionCause(causeKey)
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            if try projectionCauseWasApplied(causeKey, workoutID: workoutID, in: db, for: user) { return nil }
            guard let row = try Row.fetchOne(db, sql: "SELECT scoring_version, deleted_at FROM workout_log WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID]),
                  (row["deleted_at"] as Double?) == nil else {
                try recordAppliedProjectionCause(causeKey, workoutID: workoutID, at: now, runID: nil, in: db, for: user)
                return nil
            }
            let id: Int = row["scoring_version"]
            guard let version = ScoringVersion.supported(id: id) else { throw Projection.Error.unsupportedScoringVersion(id) }
            guard let storedInput = try Row.fetchOne(db, sql: "SELECT input_json, source_revision FROM workout_scoring_input WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID]) else {
                throw SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: workoutID)
            }
            let json: String = storedInput["input_json"]
            let sourceRevision: Int = storedInput["source_revision"]
            guard sourceRevision >= 1, sourceRevision < Int.max else { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID) }
            let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8))
            try validateScoringInput(input, workoutID: workoutID)
            let rows = try Row.fetchAll(db, sql: "SELECT exercise_index, template_id FROM workout_exercise WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID])
            let templates = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (Int, String)? in
                guard let id: String = row["template_id"] else { return nil }
                return (row["exercise_index"], id)
            })
            var modifiers: [String: [Skill: Double]] = [:]
            for exercise in input.exercises {
                guard let templateID = templates[exercise.sourceExerciseIndex] else { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID) }
                if let previous = modifiers[templateID], previous != exercise.modifiersBySkill {
                    throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workoutID)
                }
                modifiers[templateID] = exercise.modifiersBySkill
            }
            return WorkoutReingestionContext(version: version, originalInput: input, modifiersByTemplateID: modifiers, sourceRevision: sourceRevision)
        }
    }

    public func replaceWorkout(_ workout: WorkoutDetailPayload, scoringVersion: Int, attribution: [Int: [Skill: Double]],
                               scoringInput: WorkoutScoringInput, expectedSourceRevision: Int, causeKey: String, at now: Date) async throws -> ProjectionRunReceipt? {
        try validateProjectionCause(causeKey)
        try validate(occurredAt: now)
        guard ScoringVersion.supported(id: scoringVersion) != nil else { throw Projection.Error.unsupportedScoringVersion(scoringVersion) }
        try validateScoringInput(scoringInput, workoutID: workout.id)
        let amounts = try workout.attributions.reduce(into: [Skill: Double]()) { amounts, row in
            guard let skill = Skill(rawValue: row.skill) else { throw SQLiteWorkoutHistoryError.unknownStoredSkill(row.skill) }
            amounts[skill, default: 0] += row.xp
        }
        try validateWorkoutHistory(workout, workoutID: workout.id, xpBySkill: amounts, occurredAt: workout.endedAt)
        return try await database.writer.write { db in
            if try projectionCauseWasApplied(causeKey, workoutID: workout.id, in: db, for: user) { return nil }
            guard let old = try Row.fetchOne(db, sql: "SELECT ended_at, scoring_version, deleted_at FROM workout_log WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workout.id]),
                  (old["deleted_at"] as Double?) == nil else { return nil }
            guard (old["scoring_version"] as Int) == scoringVersion else { throw WorkoutScoring.Error.scoringContextChanged }
            guard let storedInput = try Row.fetchOne(db, sql: "SELECT input_json, source_revision FROM workout_scoring_input WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workout.id]) else {
                throw SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: workout.id)
            }
            let original: String = storedInput["input_json"]
            guard (storedInput["source_revision"] as Int) == expectedSourceRevision else { throw WorkoutScoring.Error.scoringContextChanged }
            guard expectedSourceRevision >= 1, expectedSourceRevision < Int.max else { throw SQLiteProjectionStoreError.invalidScoringInput(workoutID: workout.id) }
            let anchor = min(Date(timeIntervalSince1970: old["ended_at"]), workout.endedAt)
            let beforeTotals = try readTotals(in: db, for: user)
            // Keep the parent row, award marker, terminal Energy and all world
            // references. Only the current raw source and its provenance move.
            try db.execute(sql: "DELETE FROM workout_exercise_attribution WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workout.id])
            try writeWorkoutHistory(workout, scoringVersion: scoringVersion, replacingExisting: true, to: db, for: user)
            try writeWorkoutExerciseAttribution(attribution, workoutID: workout.id, to: db, for: user)
            let json = String(decoding: try JSONEncoder().encode(scoringInput), as: UTF8.self)
            try db.execute(sql: "UPDATE workout_scoring_input SET input_json = ?, source_revision = source_revision + 1 WHERE user_id = ? AND workout_id = ?", arguments: [json, user.rawValue, workout.id])
            let receipt = try performReplay(anchor: anchor, reason: .hevyEdit, now: now, in: db, for: user,
                                            bodyMassResolver: bodyMassResolver, beforeTotals: beforeTotals, causeKey: causeKey,
                                            sourceWorkoutID: workout.id, deliveryCreationEnabled: deliveryCreationEnabled)
            try recordAppliedProjectionCause(causeKey, workoutID: workout.id, at: now, runID: receipt.runID,
                                              originalInput: original, in: db, for: user)
            return receipt
        }
    }

    public func markDeleted(workoutID: String, causeKey: String, at now: Date) async throws -> ProjectionRunReceipt? {
        try validateProjectionCause(causeKey)
        try validate(occurredAt: now)
        return try await database.writer.write { db in
            if try projectionCauseWasApplied(causeKey, workoutID: workoutID, in: db, for: user) { return nil }
            guard let old = try Row.fetchOne(db, sql: "SELECT ended_at, deleted_at FROM workout_log WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID]),
                  (old["deleted_at"] as Double?) == nil else {
                try recordAppliedProjectionCause(causeKey, workoutID: workoutID, at: now, runID: nil, in: db, for: user)
                return nil
            }
            let receipt = try excludeWorkout(workoutID: workoutID, endedAt: old["ended_at"],
                causeKey: causeKey, at: now, in: db, for: user,
                bodyMassResolver: bodyMassResolver, deliveryCreationEnabled: deliveryCreationEnabled)
            return receipt
        }
    }
}

/// Source deletion and in-app exclusion share the established correction fold.
/// The audit cause key distinguishes a user removal without changing the wire contract.
func excludeWorkout(workoutID: String, endedAt: Double, causeKey: String, at now: Date,
                    in db: Database, for user: UserID, bodyMassResolver: @escaping ProjectionBodyMassResolver,
                    deliveryCreationEnabled: Bool) throws -> ProjectionRunReceipt {
    let beforeTotals = try readTotals(in: db, for: user)
    let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
    try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE user_id = ? AND workout_id = ?", arguments: [now.timeIntervalSince1970, user.rawValue, workoutID])
    let knockOn = try settleAroundDeletedActivities(at: now, bodyMassResolver: bodyMassResolver, in: db, for: user)
    let anchor = min(Date(timeIntervalSince1970: endedAt), knockOn?.occurredAt ?? .distantFuture)
    let receipt = try performReplay(anchor: anchor, reason: .hevyDelete,
                    now: now, in: db, for: user, bodyMassResolver: bodyMassResolver,
                    beforeTotals: beforeTotals, causeKey: causeKey, sourceWorkoutID: workoutID,
                    deliveryCreationEnabled: deliveryCreationEnabled)
    try recordAppliedProjectionCause(causeKey, workoutID: workoutID, at: now, runID: receipt.runID, in: db, for: user)
    // A replay settles a lift's Kinetics and leaves an activity's, so those that
    // went just now give theirs back here. Any that went before keep them.
    for id in try previouslyVisible.subtracting(visibleEnergyHistoryActivityIDs(in: db, for: user)) {
        try db.execute(sql: "UPDATE kinetics_forge SET current_units = 0 WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, id])
    }
    try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: now, in: db, for: user)
    return receipt
}

func validateProjectionCause(_ causeKey: String) throws {
    guard (1...512).contains(causeKey.utf8.count), !causeKey.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
        throw ProjectionOperationError.invalidOperationID
    }
}

func projectionCauseWasApplied(_ causeKey: String, workoutID: String, in db: Database, for user: UserID) throws -> Bool {
    guard let existing = try String.fetchOne(db, sql: "SELECT workout_id FROM workout_revision_application WHERE user_id = ? AND cause_key = ?", arguments: [user.rawValue, causeKey]) else { return false }
    guard existing == workoutID else { throw ProjectionOperationError.operationConflict }
    return true
}

func recordAppliedProjectionCause(_ causeKey: String, workoutID: String, at now: Date, runID: Int64?,
                                 originalInput: String? = nil, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO workout_revision_application (user_id, cause_key, workout_id, applied_at, projection_run_id, input_before_json)
        VALUES (?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, causeKey, workoutID, now.timeIntervalSince1970, runID, originalInput])
}
