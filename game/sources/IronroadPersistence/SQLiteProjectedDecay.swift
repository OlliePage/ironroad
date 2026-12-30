import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The same canonical day allocation is used by nightly evaluation and
/// source replay. Only decay rows are written here: evaluating time does
/// not rewrite original awards, source inputs, rewards, or presentations.
func evaluateProjectedDecay(at now: Date, in db: Database, for user: UserID,
                            bodyMassResolver: ProjectionBodyMassResolver) throws -> SkillDecayBatch {
    let before = try readTotals(in: db, for: user)
    try WorkoutScoring.validate(totals: Dictionary(uniqueKeysWithValues: before.map { ($0.skill, $0) }))
    let (entries, context) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
    // Atrophy's manual pause reaches this path too: the same effective
    // interval list the legacy evaluator uses, so a paused account with
    // workout history stands still exactly as one without does.
    let pauses = SkillDecay.effectiveIntervals(try skillPauseIntervals(in: db, for: user), rules: .default, now: now)
    let state = try Projection.replay(stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: now,
                                      decayPauses: pauses, decaySpeeds: try decaySpeeds(in: db, for: user))
    let result = try materializeProjectedDecay(state.decayEvents, in: db, for: user)
    guard result.changed else { return SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0) }
    let after = try readTotals(in: db, for: user)
    try WorkoutScoring.validate(totals: Dictionary(uniqueKeysWithValues: after.map { ($0.skill, $0) }))
    let beforeBySkill = Dictionary(uniqueKeysWithValues: before.map { ($0.skill, $0.level) })
    var changed: [Skill: (before: Int, after: Int)] = [:]
    for row in after {
        let oldLevel = beforeBySkill[row.skill] ?? 1
        if oldLevel != row.level { changed[row.skill] = (before: oldLevel, after: row.level) }
    }
    let receipt = try recordProjectionRun(reason: .decayEvaluation, now: now,
        workoutsReplayed: context.occurredAtByWorkoutID.count, levelsChanged: changed, in: db, for: user)
    try reconcileProtectedEnergyHistory(operation: .projection(runID: receipt.runID, at: now), in: db, for: user)
    let removedBefore = before.reduce(0) { $0 + $1.decayed }
    let removedAfter = after.reduce(0) { $0 + $1.decayed }
    return SkillDecayBatch(appendedRowCount: result.inserted, totalXPRemoved: max(0, removedAfter - removedBefore))
}

struct ProjectedDecayWriteResult {
    var inserted = 0
    var changed = false
}

/// Reconcile every canonical decay row even when a source replay is
/// anchored later. As time advances, an earlier partial day's removal can
/// move to its final checkpoint before the anchor. Retaining that prefix
/// while replacing only the suffix would silently change cumulative XP.
/// Existing row identities remain stable and unchanged values are not written.
func materializeProjectedDecay(_ rows: [ProjectedDecayEvent], in db: Database,
                               for user: UserID) throws -> ProjectedDecayWriteResult {
    struct Key: Hashable {
        let skill: Skill
        let day: Int
    }
    var existing: [Key: ProjectedDecayEvent] = [:]
    for row in try Row.fetchAll(db, sql: "SELECT skill, evaluated_day, xp_removed, occurred_at FROM skill_decay_event WHERE user_id = ?",
                               arguments: [user.rawValue]) {
        let skillText: String = row["skill"]
        let dayText: String = row["evaluated_day"]
        let amount: Double = row["xp_removed"]
        let checkpoint: Double = row["occurred_at"]
        guard let skill = Skill(rawValue: skillText), let day = Int(dayText),
              String(day) == dayText, amount.isFinite, amount >= 0, checkpoint.isFinite else {
            throw Projection.Error.invalidEntry
        }
        existing[Key(skill: skill, day: day)] = ProjectedDecayEvent(skill: skill, evaluatedDay: day,
            xpRemoved: amount, occurredAt: Date(timeIntervalSince1970: checkpoint))
    }
    var result = ProjectedDecayWriteResult()
    var seen: Set<Key> = []
    for row in rows {
        let key = Key(skill: row.skill, day: row.evaluatedDay)
        guard seen.insert(key).inserted, let checkpoint = row.occurredAt?.timeIntervalSince1970,
              checkpoint.isFinite, row.xpRemoved.isFinite, row.xpRemoved >= 0 else {
            throw Projection.Error.invalidEntry
        }
        let previous = existing.removeValue(forKey: key)
        guard previous != row else { continue }
        try db.execute(sql: """
            INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(user_id, skill, evaluated_day) DO UPDATE
                SET xp_removed = excluded.xp_removed, occurred_at = excluded.occurred_at
            """, arguments: [user.rawValue, row.skill.rawValue, String(row.evaluatedDay), row.xpRemoved, checkpoint])
        if previous == nil { result.inserted += 1 }
        result.changed = true
    }
    for key in existing.keys {
        try db.execute(sql: "DELETE FROM skill_decay_event WHERE user_id = ? AND skill = ? AND evaluated_day = ?",
                       arguments: [user.rawValue, key.skill.rawValue, String(key.day)])
        result.changed = true
    }
    return result
}
