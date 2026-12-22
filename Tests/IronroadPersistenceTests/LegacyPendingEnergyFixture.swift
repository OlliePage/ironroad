import Foundation
import GRDB
import IronroadCore
import IronroadServer
@testable import IronroadPersistence

/// Historical v68 pending shape. New commitScore calls intentionally cannot
/// create this state; protocol tests must seed the history they exercise.
func insertLegacyPendingEnergyFixture(database: IronroadDatabase, workout: WorkoutDetailPayload,
    xpBySkill: [Skill: Double], committedAt: Date,
    eventID: String = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
    user: UserID = .owner, equipmentDrops: [WorkoutEquipmentDrop] = [],
    petRolls: [Skill: Double] = [:], sessionDrops: [SessionDropRoll] = [], pilotRoll: Double = 0.999,
    scoringInput: WorkoutScoringInput? = nil, scoringResult: WorkoutScoring.Result? = nil,
    activities: [ActivityAwardRequest] = [],
    scoringVersion: Int = ScoringVersion.current.id, attribution: [Int: [Skill: Double]] = [:], unitRolls: [Double] = [],
    rollingBests: [String: LiftingXP.RollingBest] = [:]) async throws {
    guard committedAt.timeIntervalSince1970.isFinite else { throw SQLiteStoreValidationError.invalidEnergyXPCommitDate }
    try await database.writer.write { db in
        try claimAward(workoutID: workout.id, kind: .earned, occurredAt: workout.endedAt, in: db, for: user)
        try writeAward(xpBySkill: xpBySkill, workoutID: workout.id, kind: .earned, occurredAt: workout.endedAt,
            muscleMemoryRules: .default, to: db, for: user)
        try writeWorkoutHistory(workout, scoringVersion: scoringVersion, to: db, for: user)
        try writeEquipmentPilotRolls(workoutID: workout.id, baseWorkoutXP: xpBySkill.values.reduce(0, +),
            acquiredAt: workout.endedAt, pilotDropRoll: { pilotRoll }, in: db, for: user)
        for drop in equipmentDrops { try writeEquipmentDrop(drop, workoutID: workout.id, to: db, for: user) }
        _ = try writeSkillPetDrops(petRolls, xpBySkill: xpBySkill, workoutID: workout.id,
            acquiredAt: workout.endedAt, to: db, for: user)
        try writeSessionDrops(sessionDrops, workoutID: workout.id, occurredAt: workout.endedAt, to: db, for: user)
        try writeSessionDropRolls(unitRolls, workoutID: workout.id, to: db, for: user)
        try writeWorkoutExerciseAttribution(attribution, workoutID: workout.id, to: db, for: user)
        for activity in activities {
            _ = try resolveActivity(activity, causeKey: "legacy-fixture:" + activity.record.recordID,
                recordedAt: committedAt, settleImmediately: false, bodyMassResolver: { _, _, _ in 80 },
                in: db, for: user)
        }
        if let scoringInput, let scoringResult {
            let json = String(decoding: try JSONEncoder().encode(scoringInput), as: UTF8.self)
            try db.execute(sql: "INSERT INTO workout_scoring_input (user_id, workout_id, input_json) VALUES (?, ?, ?)",
                arguments: [user.rawValue, workout.id, json])
            try db.execute(sql: "INSERT INTO workout_base_award (user_id, workout_id, base_xp_before_p, unmodified_base_xp) VALUES (?, ?, ?, ?)",
                arguments: [user.rawValue, workout.id, scoringResult.baseBeforeP.xpBySkill.values.reduce(0, +),
                    scoringResult.unmodified.xpBySkill.values.reduce(0, +)])
        }
        guard let debit = workout.recoveryEnergyDebit else { throw Projection.Error.invalidEntry }
        try writeRecoveryEnergyWorkoutDebit(debit, pendingXPDeadlineAt: committedAt.addingTimeInterval(86400),
            finalizationPolicy: .energyEvidence, to: db, for: user)
        for (id, best) in rollingBests {
            try db.execute(sql: "INSERT INTO rolling_best (user_id, exercise_id, peak, reference_value, last_observation) VALUES (?, ?, ?, ?, ?) ON CONFLICT(user_id, exercise_id) DO UPDATE SET peak = excluded.peak, reference_value = excluded.reference_value, last_observation = excluded.last_observation",
                arguments: [user.rawValue, id, best.peak, best.referenceValue, best.lastObservation.timeIntervalSince1970])
        }
        try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET event_schema_version = 1 WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workout.id])
        try db.execute(sql: """
            INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id,
                workout_id, workout_title, occurred_at, created_at, state)
            VALUES (?, ?, 1, 'hevy', ?, ?, ?, ?, ?, 'pending')
            """, arguments: [user.rawValue, eventID, workout.id, workout.id, workout.title, workout.endedAt.timeIntervalSince1970, committedAt.timeIntervalSince1970])
        if !activities.isEmpty {
            _ = try performReplay(anchor: nil, reason: .hevyImport, now: committedAt, in: db, for: user,
                bodyMassResolver: { _, _, _ in 80 })
        }
    }
}

/// Synthetic accounts need the same preference row account provisioning creates.
func seedEnergyTestNotificationPreferences(_ database: IronroadDatabase, user: UserID) async throws {
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT OR IGNORE INTO notification_preference (user_id, singleton_id, schema_version,
                workout_summaries, level_ups, loot_ready, zero_xp_diagnostics, decay_warnings,
                bonus_events, revision, updated_at) VALUES (?, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0)
            """, arguments: [user.rawValue])
    }
}

/// Supplies genuine pre-v70 persistence to replay protocol tests. It never calls
/// the new terminal commit, emits receipts, or populates Energy history sidecars.
struct LegacyPendingEnergyScoreStore: WorkoutScoreStore {
    let database: IronroadDatabase
    let committedAt: Date
    var eventID: String = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    func bests(forExerciseIDs ids: [String]) async throws -> [String: LiftingXP.RollingBest] {
        try await SQLiteWorkoutScoreStore(database: database, user: .owner).bests(forExerciseIDs: ids)
    }
    func scoringContext(workoutID: String, at date: Date, exerciseIDs: [String]) async throws -> WorkoutScoringContext {
        try await SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner)
            .scoringContext(workoutID: workoutID, at: date, exerciseIDs: exerciseIDs)
    }
    func commit(workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
                rollingBests: [String: LiftingXP.RollingBest]) async throws {
        throw Projection.Error.invalidEntry
    }
    func commit(workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        guard clueScrollRoll == nil else { throw Projection.Error.invalidEntry }
        try await insertLegacyPendingEnergyFixture(database: database, workout: workout, xpBySkill: xpBySkill,
            committedAt: committedAt, eventID: eventID, equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
            scoringInput: scoringInput, scoringResult: scoringResult, activities: activities, scoringVersion: scoringVersion,
            attribution: attribution, unitRolls: unitRolls, rollingBests: rollingBests)
        return ([], .lost)
    }
}
