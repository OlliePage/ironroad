import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Stage 1 of `nt-source-neutral-outcomes`: the result of one Apple Health
/// session, opened and finished inside the caller's write transaction by the
/// same finaliser a Hevy workout uses. A Health session has no Energy
/// evidence and writes no Energy rows, so its terminal Energy is the existing
/// neutral outcome, built here rather than stored (`Projection.swift`'s "no
/// outcome row for a derived award" stays true).

func makeWorkoutOutcomeEventID() -> String {
    "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
}

func insertPendingHealthOutcomeShell(
    eventID: String,
    workoutID: String,
    workoutTitle: String,
    occurredAt: Date,
    createdAt: Date,
    to db: Database,
    for user: UserID
) throws {
    guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
        throw SQLiteStoreValidationError.invalidWorkoutEventID
    }
    try db.execute(sql: """
        INSERT INTO game_event (
            user_id, event_id, schema_version, source, source_workout_id,
            workout_id, workout_title, occurred_at, created_at, state
        ) VALUES (?, ?, 1, ?, ?, ?, ?, ?, ?, 'pending')
        """, arguments: [user.rawValue, eventID, WorkoutOutcomeSource.healthKit.rawValue, workoutID, workoutID,
                         WorkoutOutcomeText.sanitizedWorkoutTitle(workoutTitle),
                         occurredAt.timeIntervalSince1970, createdAt.timeIntervalSince1970])
}

func neutralHealthOutcomeEnergy(
    workoutID: String,
    for user: UserID,
    in db: Database
) throws -> RecoveryEnergyXPOutcomePayload {
    let baseXP = try Double.fetchOne(db, sql: """
        SELECT COALESCE(SUM(xp), 0) FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'
        """, arguments: [user.rawValue, workoutID]) ?? 0
    let rules = RecoveryEnergyXPRules.default
    return try RecoveryEnergyXPOutcomePayload(
        status: .neutralUnavailable, preWorkoutBalance: nil, tier: nil,
        multiplier: rules.normalMultiplier, formulaVersion: rules.formulaVersion,
        baseXP: baseXP, awardedXP: rules.normalMultiplier.applying(to: baseXP),
        finalizationPolicy: .immediateNeutral
    ).validated()
}

/// Only the owner's switches are seeded (v10). Another account gets the same
/// defaults the first time a Health session is finished; a no-op for the owner.
func provisionDefaultNotificationPreferences(for user: UserID, at date: Date, in db: Database) throws {
    try db.execute(sql: """
        INSERT INTO notification_preference (
            user_id, singleton_id, schema_version, workout_summaries, level_ups, loot_ready,
            zero_xp_diagnostics, decay_warnings, bonus_events, revision, updated_at
        ) VALUES (?, 1, 1, 1, 1, 1, 1, 1, 1, 1, ?)
        ON CONFLICT (user_id, singleton_id) DO NOTHING
        """, arguments: [user.rawValue, date.timeIntervalSince1970])
}

@discardableResult
func openAndFinishHealthOutcome(
    awardID: String,
    title: String,
    occurredAt: Date,
    receivedAt: Date,
    beforeTotals: [SkillTotals],
    eventID: String,
    finalizer: SQLiteWorkoutOutcomeFinalizer,
    in db: Database,
    for user: UserID
) throws -> WorkoutOutcomePayload {
    // A phone clock may run up to five minutes ahead of the server's; a
    // result is never final before the session it describes.
    let finalizedAt = max(receivedAt, occurredAt)
    try provisionDefaultNotificationPreferences(for: user, at: receivedAt, in: db)
    try insertPendingHealthOutcomeShell(eventID: eventID, workoutID: awardID, workoutTitle: title,
                                        occurredAt: occurredAt, createdAt: receivedAt, to: db, for: user)
    let energy = try neutralHealthOutcomeEnergy(workoutID: awardID, for: user, in: db)
    // Old news is finished in full and announced to nobody.
    var finalizer = finalizer
    if WorkoutOutcomeNotices.isTooLate(source: .healthKit, occurredAt: occurredAt, finalizedAt: finalizedAt) {
        finalizer.deliveryCreationEnabled = false
    }
    guard let outcome = try finalizer.finalizeOutcome(source: .healthKit, workoutID: awardID, terminalEnergy: energy,
            finalizedAt: finalizedAt, for: user, in: db, beforeTotals: beforeTotals) else {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(workoutID: awardID)
    }
    return outcome
}
