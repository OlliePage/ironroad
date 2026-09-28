import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Task 2: builds a receipt from exactly what was stored — the activity's
/// own row, its records, its revisions and its credited `xp_event` rows —
/// never re-derived from raw evidence. `credited` is read from `xp_event`
/// rather than `activity_award_skill` because it must show what the skills
/// actually received after the level multiplier P, not the pre-multiplier
/// base share (`receiptSurfacesAgree`).
func readActivityReceipt(activityID: String, in db: Database, for user: UserID) throws -> ActivityReceiptPayload? {
    guard let activityRow = try Row.fetchOne(db, sql: """
        SELECT activity_type, method, explanation, speed_factor, scored_record_id
        FROM activity WHERE user_id = ? AND activity_id = ?
        """, arguments: [user.rawValue, activityID]) else { return nil }
    guard let activityType = ActivityType(rawValue: activityRow["activity_type"] as String) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    guard let method = ActivityScoreMethod(rawValue: activityRow["method"] as String) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    guard let explanationCopy = ActivityScoreCopy(rawValue: activityRow["explanation"] as String) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    let speedFactor: Double? = activityRow["speed_factor"]
    let payingRecordID: String = activityRow["scored_record_id"]

    // Review fix (finding 5, PR #228, 28 Sep 2026): every other credited-XP
    // read site (`readWorkoutAttributions`, the skill ledger, Atrophy,
    // `readTotals`) projects `xp_event.xp` through the shared Energy
    // rational via `activityAwareEnergyOutcomeJoinSQL`, so a pending
    // workout's figure and a terminal one's tiered figure agree everywhere.
    // A raw read here would show a different number from the skill ledger
    // under any policy but `immediateNeutral` (today's production policy,
    // where every multiplier is 1 — this was latent). `user_id` is now
    // filtered explicitly rather than relying on `activityID` never
    // colliding across users.
    var creditedBySkill: [Skill: Double] = [:]
    for row in try Row.fetchAll(db, sql: """
        SELECT event.skill, event.xp * (\(recoveryEnergyXPProjectionSQL)) AS xp
        FROM xp_event event
        LEFT JOIN recovery_energy_xp_outcome outcome
          ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? AND event.workout_id = ? AND event.kind = 'earned'
        """, arguments: [user.rawValue, activityID]) {
        guard let skill = Skill(rawValue: row["skill"] as String) else {
            throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
        }
        creditedBySkill[skill] = row["xp"]
    }
    let credited = Skill.allCases.compactMap { skill -> WorkoutXPAttributionPayload? in
        guard let xp = creditedBySkill[skill] else { return nil }
        return WorkoutXPAttributionPayload(skill: skill, xp: xp)
    }

    // 'separated' is included: the founding record of an activity born from
    // a Separate answer carries that link state, not 'founding' — it still
    // pays and recorded the activity, exactly as `ActivitySettlement.pays`
    // treats it.
    var sources: [ActivitySourcePayload] = []
    var question: ActivityQuestionPayload?
    for row in try Row.fetchAll(db, sql: """
        SELECT record_id, source, link_state FROM activity_record
        WHERE user_id = ? AND activity_id = ? AND link_state IN ('founding', 'linked', 'pending', 'separated')
        ORDER BY rowid
        """, arguments: [user.rawValue, activityID]) {
        guard let source = ActivitySource(rawValue: row["source"] as String),
              let linkState = ActivityLinkState(rawValue: row["link_state"] as String) else {
            throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
        }
        let recordID: String = row["record_id"]
        sources.append(ActivitySourcePayload(source: source, state: linkState, isPaying: recordID == payingRecordID))
        if question == nil, linkState == .pending {
            question = ActivityQuestionPayload(
                recordID: recordID, source: source,
                prompt: ActivityReceiptCopy.questionPrompt.message,
                detail: ActivityReceiptCopy.questionDetail.message,
                sameLabel: ActivityReceiptCopy.answerSame.message,
                separateLabel: ActivityReceiptCopy.answerSeparate.message
            )
        }
    }

    var revisions: [ActivityRevisionPayload] = []
    for row in try Row.fetchAll(db, sql: """
        SELECT revision, cause, recorded_at FROM activity_revision
        WHERE user_id = ? AND activity_id = ? ORDER BY revision
        """, arguments: [user.rawValue, activityID]) {
        guard let cause = ActivityRevisionCause(rawValue: row["cause"] as String) else {
            throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
        }
        revisions.append(ActivityRevisionPayload(
            revision: row["revision"], cause: cause, reason: ActivityReceipts.reason(for: cause),
            recordedAt: Date(timeIntervalSince1970: row["recorded_at"] as Double)
        ))
    }

    let settled = try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM activity_settlement WHERE user_id = ? AND activity_id = ?)
        """, arguments: [user.rawValue, activityID]) ?? false
    var finds: [SessionDropItemPayload] = []
    if settled {
        finds = try Row.fetchAll(db, sql: """
            SELECT item_id, quantity FROM session_drop WHERE user_id = ? AND workout_id = ? ORDER BY item_id
            """, arguments: [user.rawValue, activityID]).map {
            SessionDropItemPayload(itemID: $0["item_id"], quantity: $0["quantity"])
        }
    }

    return ActivityReceiptPayload(
        activityID: activityID, activity: activityType, title: ActivityDisplayCopy.title(for: activityType),
        method: method, explanation: explanationCopy.message,
        evidenceLabel: ActivityReceipts.evidenceLabel(for: method), speedFactor: speedFactor,
        credited: credited, sources: sources, sourcesLine: ActivityReceipts.sourcesLine(for: sources),
        revisions: revisions, question: question, settled: settled, finds: finds
    )
}

/// Whether this activity has ever had a Hevy-sourced record pay, found or
/// still doubtfully match it — owner decision 6: such an activity's
/// receipt sits inside that Hevy workout's own detail, never on an entry
/// of its own. `pending` is included (review fix, finding 6, PR #228, 28
/// Sep 2026): a Hevy row waiting on "Same activity?" still names the
/// exercise it came from (`hevy-<workoutID>-<index>`), so it belongs under
/// that exercise from the moment it arrives, not only once answered —
/// otherwise the only place to see or answer the question is the other
/// app's own standalone entry, and once the window forces a `.deadline`
/// settlement with the question still unanswered, this activity's own
/// award would list separately from — and contradict — the Hevy workout
/// its Hevy record actually belongs to.
func activityHasAHevyRecord(activityID: String, in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(db, sql: """
        SELECT EXISTS(
            SELECT 1 FROM activity_record
            WHERE user_id = ? AND activity_id = ? AND source = 'hevy'
              AND link_state IN ('founding', 'linked', 'pending', 'separated')
        )
        """, arguments: [user.rawValue, activityID]) ?? false
}

/// Every activity whose founding, linked, pending or separated Hevy record
/// came from this Hevy workout, in source exercise order (owner decision
/// 6: the receipt — and any live question — sits under that exercise in
/// the workout's own detail, matching `activityHasAHevyRecord` above).
/// Hevy record ids are `"hevy-<workoutID>-<exerciseIndex>"`
/// (`ActivityAwards.hevyRecordID`), so the index is read back out of the id
/// rather than duplicated in a column.
func readActivityReceiptsForHevyWorkout(workoutID: String, in db: Database, for user: UserID) throws -> [ActivityReceiptPayload] {
    let activityIDs = try String.fetchAll(db, sql: """
        SELECT activity_id FROM activity_record
        WHERE user_id = ? AND source = 'hevy' AND source_workout_id = ?
          AND link_state IN ('founding', 'linked', 'pending', 'separated')
        ORDER BY CAST(substr(record_id, length(source_workout_id) + 7) AS INTEGER)
        """, arguments: [user.rawValue, workoutID])
    return try activityIDs.compactMap { try readActivityReceipt(activityID: $0, in: db, for: user) }
}

/// The Hevy workout that holds this activity's receipt, and its title, for
/// `SQLiteSkillLedgerStore`'s `parentWorkoutID`/`parentWorkoutTitle` (owner
/// decision 6): `nil` for an activity with no Hevy record. Falls back to
/// "Workout" exactly as `workout(id:)`'s own untitled-workout case does,
/// never `nil`, once a Hevy record exists — a titled parent is always
/// findable once the record does. Matches `activityHasAHevyRecord`'s
/// `pending` inclusion.
func activityParentHevyWorkout(activityID: String, in db: Database, for user: UserID) throws -> (id: String, title: String)? {
    guard let workoutID = try String.fetchOne(db, sql: """
        SELECT source_workout_id FROM activity_record
        WHERE user_id = ? AND activity_id = ? AND source = 'hevy'
          AND link_state IN ('founding', 'linked', 'pending', 'separated')
        LIMIT 1
        """, arguments: [user.rawValue, activityID]) else { return nil }
    let title = try String.fetchOne(db, sql: """
        SELECT title FROM workout_log WHERE user_id = ? AND workout_id = ?
        """, arguments: [user.rawValue, workoutID]) ?? "Workout"
    return (id: workoutID, title: title)
}
