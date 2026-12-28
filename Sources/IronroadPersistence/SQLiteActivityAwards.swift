import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum ActivityDay {
    /// [ASSUMPTION] The flexibility day curve resets at local midnight in
    /// this zone for every source until a per-user zone is decided.
    public static let timeZoneIdentifier = "Europe/London"

    static func bounds(containing date: Date) -> (start: Date, end: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
        let start = calendar.startOfDay(for: date)
        return (start, calendar.date(byAdding: .day, value: 1, to: start)!)
    }
}

enum SQLiteActivityAwardError: Error, Equatable {
    case unknownStoredActivity(String)
}

/// Addendum Task A3, owner decision 1 (a Hevy-founded activity takes its
/// workout's Energy tier and keeps it through links): an activity's
/// `xp_event`, `muscle_memory_event` and `workout_base_award` rows, and its
/// `activity` row itself, are keyed by its own id, which never appears in
/// `recovery_energy_xp_outcome` (that table is keyed by real Hevy workout
/// ids). Every live read that joins a workout's Energy outcome to its XP
/// rows — `SQLiteSkillXPStore.totals`, the skill ledger detail, Atrophy's
/// legacy pre-projection evaluator, the decay digest's legacy fallback, the
/// workout list's own attribution, and the Journey/Move Points award list —
/// must resolve this the same way, or the same activity reads a different
/// Energy tier depending which one answered. This is that one shared join
/// condition, so the sites cannot drift back apart: it resolves the join key
/// through `activity.energy_workout_id` first, so a Hevy-founded activity's
/// Energy status and multiplier read exactly like its founding workout's. A
/// Health-founded activity (that column NULL) and every ordinary,
/// non-activity workout id fall back to matching on the row's own
/// `workout_id`, unchanged from before this addendum. `eventAlias` names
/// whatever the caller's driving row is aliased as (default `event`; the
/// Journey award list uses `bases`, its own CTE alias) — it must carry a
/// `user_id` and a `workout_id` (or, for the Journey list, an
/// activity-shaped id under that name) column for this to bind against.
func activityAwareEnergyOutcomeJoinSQL(eventAlias: String = "event") -> String {
    """
    outcome.user_id = \(eventAlias).user_id
    AND outcome.workout_id = COALESCE(
        (SELECT a.energy_workout_id FROM activity a WHERE a.user_id = \(eventAlias).user_id AND a.activity_id = \(eventAlias).workout_id),
        \(eventAlias).workout_id
    )
    """
}

/// SQL: this row's activity was deleted from the Adventure Log, so it never
/// happened. It earns nothing, uses up none of its day, takes no later match
/// and ticks no achievement. `alias` names a row with a `user_id` and an
/// `activity_id`.
func activityIsDeletedSQL(_ alias: String) -> String {
    """
    EXISTS (SELECT 1 FROM workout_log removed
            WHERE removed.user_id = \(alias).user_id AND removed.workout_id = \(alias).activity_id
              AND removed.deleted_at IS NOT NULL)
    """
}

func flexibilityMinutesEarlier(than occurredAt: Date, excludingActivityID: String?,
                               in db: Database, for user: UserID) throws -> Double {
    let day = ActivityDay.bounds(containing: occurredAt)
    let seconds = try Double.fetchOne(db, sql: """
        SELECT COALESCE(SUM(COALESCE(r.active_seconds, r.elapsed_seconds, 0)), 0)
        FROM activity a JOIN activity_record r
          ON r.user_id = a.user_id AND r.record_id = a.scored_record_id
        WHERE a.user_id = ? AND a.method = 'flexibilityMinutes'
          AND a.occurred_at >= ? AND a.occurred_at < ?
          AND (? IS NULL OR a.activity_id != ?)
          AND NOT \(activityIsDeletedSQL("a"))
        """, arguments: [user.rawValue, day.start.timeIntervalSince1970, occurredAt.timeIntervalSince1970,
                         excludingActivityID, excludingActivityID]) ?? 0
    return seconds / 60
}

@discardableResult
func writeFoundingActivity(_ request: ActivityAwardRequest, cause: ActivityRevisionCause = .initial,
                           causeKey: String, recordedAt: Date,
                           in db: Database, for user: UserID) throws -> ActivityScore? {
    let record = request.record
    if try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)",
                         arguments: [user.rawValue, record.recordID]) == true {
        return nil
    }
    let version = ScoringVersion.supported(id: request.rulesVersion)
    guard let version, version.activity != nil else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: request.rulesVersion)
    }
    let activityID = request.activityID
    let earlier = (record.activity == .yoga || record.activity == .pilates)
        ? try flexibilityMinutesEarlier(than: record.occurredAt, excludingActivityID: activityID, in: db, for: user)
        : 0
    let score = try ActivityScoring.score(record.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    try stampBonusWeekend(workoutID: activityID, startedAt: record.windowStart, occurredAt: record.occurredAt, receivedAt: recordedAt, in: db, for: user)
    try stampComebackActivity(activityID, foundedBy: record, in: db, for: user)
    try claimAward(workoutID: activityID, kind: .earned, occurredAt: record.occurredAt, in: db, for: user)
    try writeWorkoutHistory(
        WorkoutDetailPayload(id: activityID, title: request.title,
                             startedAt: record.windowIsExact ? record.windowStart : nil,
                             endedAt: record.occurredAt, attributions: [], exercises: [],
                             detailsAvailable: true, detailMessage: nil),
        scoringVersion: version.id, to: db, for: user)
    // Addendum Task A3, owner decision 1: a Hevy-founded activity takes its
    // workout's Energy tier and keeps it through every later link (D5); a
    // Health-founded activity never gets one, and stays at the neutral 1.
    let energyWorkoutID: String? = record.source == .hevy ? record.sourceWorkoutID : nil
    try db.execute(sql: """
        INSERT INTO activity (user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version,
            revision, scored_record_id, method, explanation, speed_factor, founding_base_xp, settle_after, energy_workout_id)
        VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, record.activity.rawValue, record.occurredAt.timeIntervalSince1970,
                         version.id, version.id, record.recordID, score.method.rawValue,
                         score.explanation.rawValue, score.speedFactor, score.baseXP,
                         record.occurredAt.addingTimeInterval(ActivitySettlement.windowSeconds).timeIntervalSince1970,
                         energyWorkoutID])
    try insertActivitySkills(score.skillShares, activityID: activityID, in: db, for: user)
    try insertActivityRecord(record, activityID: activityID, rulesVersion: version.id,
                             linkState: .founding, heartRateBaseXP: record.heartRateBaseXP,
                             recordedAt: recordedAt, in: db, for: user)
    try insertActivityRevision(activityID: activityID, revision: 1, cause: cause, causeKey: causeKey,
                               scoredRecordID: record.recordID, score: score, recordedAt: recordedAt, in: db, for: user)
    return score
}

func insertActivitySkills(_ shares: [Skill: Double], activityID: String, in db: Database, for user: UserID) throws {
    for (skill, base) in shares.sorted(by: { $0.key.rawValue < $1.key.rawValue }) where base > 0 {
        try db.execute(sql: "INSERT INTO activity_award_skill (user_id, activity_id, skill, base_xp) VALUES (?, ?, ?, ?)",
                       arguments: [user.rawValue, activityID, skill.rawValue, base])
    }
}

func insertActivityRecord(_ record: ActivityRecord, activityID: String, rulesVersion: Int,
                          linkState: ActivityLinkState, heartRateBaseXP: Double? = nil,
                          recordedAt: Date, in db: Database, for user: UserID) throws {
    try stampBonusWeekend(workoutID: "activity-record:" + record.recordID, startedAt: record.windowStart, occurredAt: record.occurredAt, receivedAt: recordedAt, in: db, for: user)
    try stampComebackRecord(record, activityID: activityID, linkState: linkState, in: db, for: user)
    try db.execute(sql: """
        INSERT INTO activity_record (user_id, record_id, activity_id, source, source_workout_id, activity_type,
            window_start, window_end, window_is_exact, occurred_at, active_seconds, elapsed_seconds,
            distance_metres, average_watts, heart_rate_base_xp, rules_version, link_state, recorded_at, plan_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, record.recordID, activityID, record.source.rawValue, record.sourceWorkoutID,
                         record.activity.rawValue, record.windowStart.timeIntervalSince1970,
                         record.windowEnd.timeIntervalSince1970, record.windowIsExact,
                         record.occurredAt.timeIntervalSince1970, record.activeSeconds, record.elapsedSeconds,
                         record.distanceMetres, record.averageWatts, heartRateBaseXP, rulesVersion,
                         linkState.rawValue, recordedAt.timeIntervalSince1970, record.planID])
}

func insertActivityRevision(activityID: String, revision: Int, cause: ActivityRevisionCause, causeKey: String,
                            scoredRecordID: String, score: ActivityScore, recordedAt: Date,
                            // Review finding 10 (PR #187, 28 Sep 2026): the
                            // original pending activity a Separate answer
                            // left behind, captured here because
                            // `activity_record.activity_id` is overwritten
                            // to point at the new activity and cannot be
                            // read back on a retried answer. Nil for every
                            // other cause.
                            relatedActivityID: String? = nil,
                            in db: Database, for user: UserID) throws {
    let sorted = score.skillShares.filter { $0.value > 0 }
        .sorted { $0.key.rawValue < $1.key.rawValue }
        .map { "\"\($0.key.rawValue)\":\($0.value)" }.joined(separator: ",")
    try db.execute(sql: """
        INSERT INTO activity_revision (user_id, activity_id, revision, cause, cause_key, scored_record_id,
            method, base_xp_json, recorded_at, related_activity_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, revision, cause.rawValue, causeKey, scoredRecordID,
                         score.method.rawValue, "{\(sorted)}", recordedAt.timeIntervalSince1970, relatedActivityID])
}

/// `wornGear` says what the player had on when each was first recorded. A later
/// recording of the same outing moves nothing.
func readActivityEntries(wornGear: inout WornGearHistory, in db: Database, for user: UserID) throws -> [DerivedAwardEntry] {
    let rows = try Row.fetchAll(db, sql: """
        SELECT activity.activity_id, activity.activity_type, activity.occurred_at, activity.scoring_version,
               activity.energy_workout_id, arrival.arrived_at
        FROM activity LEFT JOIN (
            SELECT activity_id, MIN(recorded_at) AS arrived_at FROM activity_record WHERE user_id = ? GROUP BY activity_id
        ) arrival ON arrival.activity_id = activity.activity_id
        WHERE activity.user_id = ? AND NOT \(activityIsDeletedSQL("activity"))
        """, arguments: [user.rawValue, user.rawValue])
    return try rows.map { row in
        let id: String = row["activity_id"]
        let skills = try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                                      arguments: [user.rawValue, id])
        var xp: [Skill: Double] = [:]
        for skillRow in skills {
            guard let skill = Skill(rawValue: skillRow["skill"]) else { throw SQLiteActivityAwardError.unknownStoredActivity(id) }
            xp[skill] = skillRow["base_xp"]
        }
        // Addendum Task A3, owner decision 1: a Hevy-founded activity takes
        // its workout's Energy tier and keeps it through links; a
        // Health-founded activity (`energy_workout_id` NULL) stays at the
        // neutral 1. A link never updates this column (D5).
        let energyWorkoutID: String? = row["energy_workout_id"]
        let energyMultiplier: Double?
        if let energyWorkoutID {
            energyMultiplier = try terminalEnergy(workoutID: energyWorkoutID, db: db, user: user)
        } else {
            energyMultiplier = 1
        }
        let arrivedAt: Double? = row["arrived_at"]
        return DerivedAwardEntry(id: id, occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
                                 scoringVersion: row["scoring_version"], xpBySkill: xp, source: "activity",
                                 energyMultiplier: energyMultiplier,
                                 trainingMultiplier: try readBonusWeekendFactor(workoutID: id, in: db, for: user),
                                 comebackMultiplier: try readComeback(sourceID: id, in: db, for: user)?.multiplier ?? 1,
                                 worn: try arrivedAt.map { try wornGear.worn(at: Date(timeIntervalSince1970: $0)) } ?? [:],
                                 activity: ActivityType(rawValue: row["activity_type"]))
    }
}
