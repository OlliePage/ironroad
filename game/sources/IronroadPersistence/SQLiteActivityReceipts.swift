import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging

/// Task 2: builds a receipt from exactly what was stored — the activity's
/// own row, its records, its revisions and its credited `xp_event` rows.
/// `credited` is never re-derived from raw evidence: it is read from
/// `xp_event` rather than `activity_award_skill` because it must show what
/// the skills actually received after the level multiplier P, not the
/// pre-multiplier base share (`receiptSurfacesAgree`). `basis` only explains
/// it, and is left out unless it comes to exactly those figures.
/// Given the stored originals, an entry that has one shows what it was saved with.
func readActivityReceipt(
    activityID: String, stored: StoredEnergyHistory? = nil, in db: Database, for user: UserID
) throws -> ActivityReceiptPayload? {
    guard let activityRow = try Row.fetchOne(db, sql: """
        SELECT activity_type, method, explanation, speed_factor, scored_record_id, rules_version, scoring_version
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
    var energyMultiplier = 1.0
    for row in try Row.fetchAll(db, sql: """
        SELECT event.skill, event.xp * (\(recoveryEnergyXPProjectionSQL)) AS xp,
               (\(recoveryEnergyXPProjectionSQL)) AS energy_multiplier
        FROM xp_event event
        LEFT JOIN recovery_energy_xp_outcome outcome
          ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? AND event.workout_id = ? AND event.kind = 'earned'
        """, arguments: [user.rawValue, activityID]) {
        guard let skill = Skill(rawValue: row["skill"] as String) else {
            throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
        }
        creditedBySkill[skill] = row["xp"]
        energyMultiplier = row["energy_multiplier"]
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
    var waiting: (recordID: String, source: ActivitySource, app: LogBadge)?
    // Review fix (finding 1, PR #228 re-review, 28 Sep 2026): the exercise
    // this activity's Hevy record came from, read from that record's own
    // `record_id` (`"hevy-<workoutID>-<index>"`) and its own
    // `source_workout_id` column — never from `activityID` itself.
    // `ActivityAwards.exerciseIndex(forActivityID:hevyWorkoutID:)` only
    // parses a Hevy-*founded* id (`"activity-hevy-<workoutID>-<index>"`);
    // a Health-founded activity's id (`"activity-health-<uuid>"`) never
    // matches that shape even once a Hevy record links to or waits on it,
    // so its receipt silently failed to place under any exercise at all —
    // the header's total counted it, but no row carried it, and a pending
    // "Same activity?" question had nowhere to be answered. Carrying the
    // index on the receipt itself, computed here from the Hevy record's own
    // columns, works for every founding shape alike.
    var hevyExerciseIndex: Int?
    var recordingApps = Set<LogBadge>()
    for row in try Row.fetchAll(db, sql: """
        SELECT record_id, source, link_state, source_workout_id, \(recordedHereSQL) AS recorded_here_by_app
        FROM activity_record record
        WHERE user_id = ? AND activity_id = ? AND link_state IN ('founding', 'linked', 'pending', 'separated')
        ORDER BY rowid
        """, arguments: [user.rawValue, activityID]) {
        guard let source = ActivitySource(rawValue: row["source"] as String),
              let linkState = ActivityLinkState(rawValue: row["link_state"] as String) else {
            throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
        }
        let recordID: String = row["record_id"]
        sources.append(ActivitySourcePayload(source: source, state: linkState, isPaying: recordID == payingRecordID))
        let sourceWorkoutID: String = row["source_workout_id"]
        let localLift = source == .hevy && LoggedWorkouts.isLoggedHere(workoutID: sourceWorkoutID)
        let localOuting: Bool? = row["recorded_here_by_app"]
        let app: LogBadge = localLift || localOuting == true ? .ironroad : (source == .health ? .health : .hevy)
        if linkState != .pending {
            recordingApps.insert(app)
        } else if waiting == nil {
            waiting = (recordID, source, app)
        }
        if hevyExerciseIndex == nil, source == .hevy {
            let prefix = "hevy-\(sourceWorkoutID)-"
            if recordID.hasPrefix(prefix) {
                hevyExerciseIndex = Int(recordID.dropFirst(prefix.count))
            }
        }
    }
    let question = waiting.map { waiting in
        // Include the proposed match in the question only, until the player confirms it.
        let pair = recordingApps.union([waiting.app])
        let detail: ActivityReceiptCopy
        if pair == [.ironroad, .health] {
            detail = .questionDetailIronroad
        } else if pair == [.hevy, .health] {
            detail = .questionDetail
        } else {
            detail = .questionDetailTwoApps
        }
        return ActivityQuestionPayload(
            recordID: waiting.recordID, source: waiting.source, prompt: ActivityReceiptCopy.questionPrompt.message,
            detail: detail.message, sameLabel: ActivityReceiptCopy.answerSame.message,
            separateLabel: ActivityReceiptCopy.answerSeparate.message)
    }

    let entry = stored?.award(activityID)
    let frozen = entry?.display.activity == nil ? nil : entry
    // A frozen entry keeps the XP of the recording it was saved with,
    // whichever recording has paid since.
    let paidUntil = frozen?.capturedAt ?? .distantFuture
    var revisions: [ActivityRevisionPayload] = []
    var scored: (recordID: String, baseXPJSON: String)?
    for row in try Row.fetchAll(db, sql: """
        SELECT revision, cause, cause_key, recorded_at, scored_record_id, base_xp_json FROM activity_revision
        WHERE user_id = ? AND activity_id = ? ORDER BY revision
        """, arguments: [user.rawValue, activityID]) {
        guard let cause = ActivityRevisionCause(rawValue: row["cause"] as String) else {
            throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
        }
        let recordedAt = Date(timeIntervalSince1970: row["recorded_at"] as Double)
        let causeKey: String = row["cause_key"]
        let reason = causeKey.hasPrefix(earlierDeletionCauseKeyPrefix) ? ActivityReceiptCopy.revisedAfterDeletion.message
            : causeKey.hasPrefix(dataDeletionCauseKeyPrefix) ? ActivityReceiptCopy.revisedAfterDataDeletion.message
            : causeKey.hasPrefix(fullerReadingCauseKeyPrefix) ? ActivityReceiptCopy.revisedFullerReading.message
            : ActivityReceipts.reason(for: cause)
        revisions.append(ActivityRevisionPayload(
            revision: row["revision"], cause: cause, reason: reason, recordedAt: recordedAt
        ))
        if recordedAt <= paidUntil {
            scored = (recordID: row["scored_record_id"], baseXPJSON: row["base_xp_json"])
        }
    }

    let settled = try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM activity_settlement WHERE user_id = ? AND activity_id = ?)
        """, arguments: [user.rawValue, activityID]) ?? false
    var finds: [SessionDropItemPayload] = []
    var findsSealed: Bool?
    if settled {
        let chest = try Row.fetchAll(db, sql: """
            SELECT item_id, quantity, opened_at FROM session_drop WHERE user_id = ? AND workout_id = ? ORDER BY item_id
            """, arguments: [user.rawValue, activityID])
        finds = chest.map { SessionDropItemPayload(itemID: $0["item_id"], quantity: $0["quantity"]) }
        if chest.contains(where: { ($0["opened_at"] as Double?) == nil }) { findsSealed = true }
    }

    let original = frozen?.display.activity
    let shownMethod = original.flatMap { ActivityScoreMethod(rawValue: $0.method) } ?? method
    let shownCredit = original?.credited ?? credited
    // A recording that cannot be read costs the receipt its facts, never the receipt itself.
    let stored = scored.flatMap { try? readActivityRecord(recordID: $0.recordID, in: db, for: user) }
    let record = original?.measured.flatMap { measured in
        stored?.measuring(activeSeconds: measured.activeSeconds, distanceMetres: measured.distanceMetres,
                          averageWatts: measured.averageWatts, heartRateBaseXP: measured.heartRateBaseXP)
    } ?? stored
    let comeback = try readComeback(sourceID: activityID, in: db, for: user)
    var basis: ActivityXPBasisPayload?
    if let record, let scored {
        basis = try readActivityXPBasis(
            activityID: activityID, record: record, method: shownMethod, baseXPJSON: scored.baseXPJSON,
            rulesVersion: activityRow["rules_version"], scoringVersion: activityRow["scoring_version"],
            credited: shownCredit, comebackMultiplier: comeback?.multiplier, energyMultiplier: energyMultiplier,
            frozen: frozen, in: db, for: user)
    }
    let isMeasured = shownMethod == .performanceDistance || shownMethod == .performancePower
    if basis == nil, isMeasured, !shownCredit.isEmpty {
        Logger(label: "ironroad.activity-receipts").notice("Activity XP could not be worked back out", metadata: [
            "user_id": .string(user.rawValue), "activity_id": .string(activityID)
        ])
    }
    let title = original?.title ?? ActivityDisplayCopy.title(for: activityType)
    return ActivityReceiptPayload(
        activityID: activityID, activity: activityType,
        // Without `stored` it is about to be kept, and is kept as it was named.
        title: stored == nil ? title : try shownTitle(title, ofEntry: activityID, in: db, for: user),
        method: shownMethod, explanation: original?.explanation ?? explanationCopy.message,
        evidenceLabel: ActivityReceipts.evidenceLabel(for: shownMethod), speedFactor: speedFactor,
        credited: shownCredit, sources: sources, sourcesLine: ActivityReceipts.sourcesLine(recordingApps: recordingApps),
        revisions: revisions, question: question, settled: settled, finds: finds, findsSealed: findsSealed,
        hevyExerciseIndex: original?.hevyExerciseIndex ?? hevyExerciseIndex,
        bonusWeekend: try readBonusWeekend(workoutID: activityID, in: db, for: user),
        comeback: comeback,
        measurements: record.map(ActivityMeasurementsPayload.init(record:)), basis: basis
    )
}

/// The sum from `record` to the XP the receipt shows, or nil when the stored
/// figures do not come to it exactly.
private func readActivityXPBasis(
    activityID: String, record: ActivityRecord, method: ActivityScoreMethod, baseXPJSON: String,
    rulesVersion: Int, scoringVersion: Int, credited: [WorkoutXPAttributionPayload],
    comebackMultiplier: Double?, energyMultiplier: Double, frozen: StoredEnergyHistorySource?, in db: Database, for user: UserID
) throws -> ActivityXPBasisPayload? {
    // A rescore moves `scoring_version`, but never the XP of an entry already saved.
    let gradingVersion = frozen == nil ? scoringVersion : rulesVersion
    guard let rules = ScoringVersion.supported(id: rulesVersion), let grading = ScoringVersion.supported(id: gradingVersion),
          let base = try? JSONDecoder().decode([String: Double].self, from: Data(baseXPJSON.utf8)) else { return nil }

    var shownEnergy = energyMultiplier
    var muscleMemory: [Skill: Double] = [:]
    if let frozen {
        let numerator = frozen.display.journeyMultiplierNumerator ?? 1
        let denominator = frozen.display.journeyMultiplierDenominator ?? 1
        shownEnergy = Double(numerator) / Double(denominator)
        muscleMemory = xpBySkill(frozen.attributions(component: "muscleMemory"))
    } else {
        // The projection `readEnergyHistoryContributions` gives the tiles' own muscle memory.
        for row in try Row.fetchAll(db, sql: """
            SELECT event.skill, event.xp * (\(recoveryEnergyXPProgressionProjectionSQL)) AS xp
            FROM (SELECT user_id, workout_id, skill, xp_bonus AS xp, 'earned' AS kind
                  FROM muscle_memory_event WHERE user_id = ? AND workout_id = ?) event
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON \(activityAwareEnergyOutcomeJoinSQL())
            """, arguments: [user.rawValue, activityID]) {
            guard let skill = Skill(rawValue: row["skill"] as String) else { return nil }
            muscleMemory[skill] = row["xp"]
        }
    }
    // A saved entry keeps the levels it was saved with, as it keeps its XP.
    let levels = if let frozen {
        frozen.display.activity?.gradedLevels
    } else {
        try readGradedLevels(activityID: activityID, in: db, for: user)
    }
    return ActivityXPBasisPayload.workingOut(
        record: record, method: method, rules: rules, grading: grading,
        baseXP: bySkill(base), earned: xpBySkill(credited), muscleMemory: muscleMemory,
        weekendMultiplier: try readBonusWeekendFactor(workoutID: activityID, in: db, for: user),
        comebackMultiplier: comebackMultiplier, energyMultiplier: shownEnergy, gradedLevels: levels.map(bySkill))
}

/// What each skill of an activity was graded at. Nil for one graded before that
/// was kept.
func readGradedLevels(activityID: String, in db: Database, for user: UserID) throws -> [String: GradedLevel]? {
    let json = try String.fetchOne(db, sql: """
        SELECT graded_levels_json FROM workout_base_award WHERE user_id = ? AND workout_id = ?
        """, arguments: [user.rawValue, activityID])
    return json.flatMap { try? JSONDecoder().decode([String: GradedLevel].self, from: Data($0.utf8)) }
}

/// Keys in order, so that grading an activity again writes the same text.
func gradedLevelsJSON(_ levels: [Skill: GradedLevel]) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let named = Dictionary(uniqueKeysWithValues: levels.map { ($0.key.rawValue, $0.value) })
    return String(decoding: try encoder.encode(named), as: UTF8.self)
}

private func bySkill<Value>(_ stored: [String: Value]) -> [Skill: Value] {
    Dictionary(uniqueKeysWithValues: stored.compactMap { name, value in Skill(rawValue: name).map { ($0, value) } })
}

private func xpBySkill(_ attributions: [WorkoutXPAttributionPayload]) -> [Skill: Double] {
    var result: [Skill: Double] = [:]
    for attribution in attributions {
        guard let skill = Skill(rawValue: attribution.skill) else { continue }
        result[skill, default: 0] += attribution.xp
    }
    return result
}

/// Whether this activity has ever had a Hevy-sourced record pay, found or
/// still doubtfully match it, from a Hevy workout that still exists —
/// owner decision 6: such an activity's receipt sits inside that Hevy
/// workout's own detail, never on an entry of its own. `pending` is
/// included (review fix, finding 6, PR #228, 28 Sep 2026): a Hevy row
/// waiting on "Same activity?" still names the exercise it came from
/// (`hevy-<workoutID>-<index>`), so it belongs under that exercise from
/// the moment it arrives, not only once answered — otherwise the only
/// place to see or answer the question is the other app's own standalone
/// entry, and once the window forces a `.deadline` settlement with the
/// question still unanswered, this activity's own award would list
/// separately from — and contradict — the Hevy workout its Hevy record
/// actually belongs to.
///
/// Review fix (finding 5, PR #228 re-review, 28 Sep 2026): requiring the
/// referenced `workout_log` row to exist and carry no `deleted_at` closes
/// a display gap the plan's own D4 ("Hevy edits and deletions remain
/// detection-only") makes visible: deleting the Hevy workout after the
/// switch-on does not retroactively un-happen the activity it detected —
/// `readActivityEntries`/skill totals keep its XP exactly as scored — but
/// with no live parent workout to nest inside, keeping this `true` would
/// hide the activity from the Adventure Log altogether (both the parent
/// row, correctly gone, and this activity's own row, wrongly excluded).
/// Once its only Hevy touch belongs to a deleted workout, this activity
/// reverts to listing on its own, exactly like a Health-only activity —
/// XP and visible rows agree again.
func activityHasAHevyRecord(activityID: String, in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(db, sql: """
        SELECT EXISTS(
            SELECT 1 FROM activity_record record
            JOIN workout_log history
              ON history.user_id = record.user_id AND history.workout_id = record.source_workout_id
            WHERE record.user_id = ? AND record.activity_id = ? AND record.source = 'hevy'
              AND record.link_state IN ('founding', 'linked', 'pending', 'separated')
              AND history.deleted_at IS NULL
        )
        """, arguments: [user.rawValue, activityID]) ?? false
}

/// The workout an activity is kept inside, by the rule the Log lists by
/// (`recentWorkouts`): a saved entry keeps the place it was saved with, any
/// other goes by its Hevy record. Nil while the activity has an entry of its
/// own, which it gets back when that workout is deleted.
func logEntryHolding(activityID: String, in db: Database, for user: UserID) throws -> String? {
    let isSaved = try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM energy_history_source WHERE user_id = ? AND source_kind = 'award' AND source_id = ?)
        """, arguments: [user.rawValue, activityID]) ?? false
    return try String.fetchOne(db, sql: isSaved ? """
        SELECT parent.workout_id FROM energy_history_source saved
        JOIN workout_log parent ON parent.user_id = saved.user_id
          AND parent.workout_id = json_extract(saved.display_json, '$.activity.parentWorkoutID')
        WHERE saved.user_id = ? AND saved.source_kind = 'award' AND saved.source_id = ? AND parent.deleted_at IS NULL
        """ : """
        SELECT parent.workout_id FROM activity_record record
        JOIN workout_log parent ON parent.user_id = record.user_id AND parent.workout_id = record.source_workout_id
        WHERE record.user_id = ? AND record.activity_id = ? AND record.source = 'hevy'
          AND record.link_state IN ('founding', 'linked', 'pending', 'separated') AND parent.deleted_at IS NULL
        ORDER BY record.link_state = 'pending', record.record_id LIMIT 1
        """, arguments: [user.rawValue, activityID])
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

/// What the runs, rides and rows in a Hevy workout mean for the workout's own notice.
/// `brought` came with it: each is paid under an id of its own, and the Log's row for the
/// workout adds its XP, muscle memory and Energy included. `sentBefore` had come from Apple
/// Health, was paid and announced then, and keeps a line of its own in the Log
/// (`logEntryHolding`); it is filled only when the workout holds nothing else. One still
/// waiting on "Same activity?" is neither.
func readActivitiesForNotice(ofHevyWorkout workoutID: String, in db: Database, for user: UserID) throws
    -> (xp: Double, forged: Int64, brought: [ActivityType], sentBefore: [ActivityType]) {
    var found = (xp: 0.0, forged: Int64(0), brought: [ActivityType](), sentBefore: [ActivityType]())
    for row in try Row.fetchAll(db, sql: """
        SELECT activity.activity_id, activity.activity_type, record.link_state FROM activity_record record
        JOIN activity ON activity.user_id = record.user_id AND activity.activity_id = record.activity_id
        WHERE record.user_id = ? AND record.source = 'hevy' AND record.source_workout_id = ?
          AND record.link_state IN ('founding', 'linked', 'separated')
        ORDER BY CAST(substr(record.record_id, length(record.source_workout_id) + 7) AS INTEGER)
        """, arguments: [user.rawValue, workoutID]) {
        let activityID: String = row["activity_id"]
        let xp = try kineticsEligibleXP(workoutID: activityID, in: db, for: user)
        guard xp > 0, let type = ActivityType(rawValue: row["activity_type"]) else { continue }
        guard row["link_state"] as String != ActivityLinkState.linked.rawValue else {
            found.sentBefore.append(type)
            continue
        }
        found.xp += xp
        found.forged += try readKineticsReceipt(workoutID: activityID, in: db, for: user)?.forged ?? 0
        found.brought.append(type)
    }
    // Beside sets that earned nothing, the usual sentence must lead to the Log, which says why.
    let held = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_exercise WHERE user_id = ? AND workout_id = ?",
                                arguments: [user.rawValue, workoutID]) ?? 0
    if found.sentBefore.count < held { found.sentBefore = [] }
    return found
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
