import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// A stale offer must never prevent the underlying workout from being saved.
/// Validate it once with the original submission. A retry uses the stored bytes
/// and a later plan edit cannot change a pending Energy outcome.
func bindPlannedPractice(_ sent: LoggedWorkoutSubmission, receivedAt: Date, in db: Database, for user: UserID) throws {
    guard let planID = sent.planID, let receipt = sent.rookPlanReceipt, let id = UUID(uuidString: sent.id),
          sent.rookSlots == nil, let slots = sent.rookPracticeSlots, slots.contains(where: { $0 >= 0 }),
          let row = try Row.fetchOne(db, sql: """
            SELECT week_start, joined_at, match_json, revision FROM rival_meeting m JOIN rival_profile p USING (user_id)
            WHERE m.user_id = ? AND m.workout_id = ? AND m.staked = 0 AND p.state = 'active'
              AND m.joined_at BETWEEN ? AND ? AND m.joined_at <= ?
              AND m.match_json IS NOT NULL
            ORDER BY m.joined_at DESC LIMIT 1
            """, arguments: [user.rawValue, id.uuidString, sent.startedAt.timeIntervalSince1970 - LoggedWorkoutLimits.ahead,
                              sent.endedAt.timeIntervalSince1970, receivedAt.timeIntervalSince1970]),
          var match = try? JSONDecoder().decode(RivalMatch.self, from: row["match_json"]),
          let visit = match.plannedVisit, visit.plan.id == planID, visit.receipt == receipt,
          visit.workoutID == id, visit.revision == (row["revision"] as Int), sent.routineID == match.routineID,
          try visit.plan.isCurrent(in: db, for: user, on: Date(timeIntervalSince1970: row["joined_at"])),
          (try? match.scores(sent.exercises, finished: true, slots: slots)) != nil else { return }
    match.savedPlannedPractice = true
    try db.execute(sql: """
        UPDATE rival_meeting SET match_json = ? WHERE user_id = ? AND workout_id = ? AND week_start = ?
        """, arguments: [try JSONEncoder().encode(match), user.rawValue, id.uuidString, row["week_start"] as Double])
}

/// Free play needs both consent in the finished draft and the server's original
/// turns. An ignored invitation, a local preview or a paid decision cannot win.
func recordRookPractice(workoutID: String, at now: Date, in db: Database, for user: UserID) throws {
    guard LoggedWorkouts.isLoggedHere(workoutID: workoutID),
          let row = try Row.fetchOne(db, sql: """
            SELECT body, received_at FROM logged_workout WHERE user_id = ? AND workout_id = ?
            """, arguments: [user.rawValue, workoutID]),
          let sent = try? APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: row["body"]),
          let slots = sent.rookPracticeSlots, sent.rookSlots == nil,
          LoggedWorkouts.workoutID(for: sent.id) == workoutID, let id = UUID(uuidString: sent.id),
          let turns = try Data.fetchOne(db, sql: """
            SELECT match_json FROM rival_meeting m
            WHERE m.user_id = ? AND m.workout_id = ? AND m.staked = 0 AND m.match_json IS NOT NULL
              AND m.joined_at BETWEEN ? AND ? AND m.joined_at <= ?
              AND NOT EXISTS (SELECT 1 FROM rook_wager w WHERE w.user_id = m.user_id
                              AND w.workout_id = ? AND w.accepted_at IS NOT NULL)
            ORDER BY m.joined_at DESC LIMIT 1
            """, arguments: [user.rawValue, id.uuidString, sent.startedAt.timeIntervalSince1970 - LoggedWorkoutLimits.ahead,
                             sent.endedAt.timeIntervalSince1970, row["received_at"] as Double, workoutID]),
          let match = try? JSONDecoder().decode(RivalMatch.self, from: turns),
          match.routineID == sent.routineID, !match.turns.isEmpty,
          sent.planID == match.plannedVisit?.plan.id, sent.rookPlanReceipt == match.plannedVisit?.receipt,
          match.plannedVisit.map({ $0.workoutID == id && match.savedPlannedPractice == true }) ?? true,
          let score = try? match.scores(sent.exercises, finished: true, slots: slots) else { return }
    try RivalCalendar.remember(match.careerLifts, endedAt: sent.endedAt, in: db, for: user)
    guard match.isFirstSession != true else { return }
    try saveRookResult(workoutID: workoutID, mode: "practice", player: score.player, rival: score.rival,
                       won: score.player > score.rival, at: now, in: db, for: user)
}

/// Settle a victory separately from the workout, *after* the contest and forge.
/// Replay keeps grants immutable. Neither a later acquisition nor a corrected
/// workout can turn the frozen result into a second or larger award.
func grantPlumKnot(workoutID: String, at now: Date, in db: Database, for user: UserID) throws {
    guard try plumEligible(workoutID: workoutID, in: db, for: user) else { return }
    let awardID = "plum-knot-" + SHA256.hexDigest(Array((user.rawValue + "\0" + workoutID).utf8))
    guard try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM xp_award WHERE user_id = ? AND workout_id = ? AND kind = 'granted')
        """, arguments: [user.rawValue, awardID]) != true else { return }

    var bonuses = [Skill: Double]()
    var occurredAt: Double
    if let event = try Row.fetchOne(db, sql: """
        SELECT event_id, state, occurred_at FROM game_event WHERE user_id = ? AND source_workout_id = ?
        """, arguments: [user.rawValue, workoutID]) {
        // A pending Energy outcome will call us again when it becomes terminal.
        guard event["state"] as String == "terminal" else { return }
        occurredAt = event["occurred_at"]
        for row in try Row.fetchAll(db, sql: """
            SELECT skill, xp_awarded FROM game_event_skill_award WHERE user_id = ? AND event_id = ?
            """, arguments: [user.rawValue, event["event_id"] as String]) {
            guard let skill = Skill(rawValue: row["skill"]) else { throw Projection.Error.invalidEntry }
            bonuses[skill] = (row["xp_awarded"] as Double) / 20
        }
    } else {
        // Only a linked Hevy activity settles without a game_event of its own.
        // A Health-only visit can be judged before its outcome shell exists.
        guard let date = try Double.fetchOne(db, sql: """
            SELECT a.occurred_at FROM activity a
            JOIN activity_settlement s USING (user_id, activity_id)
            WHERE a.user_id = ? AND a.activity_id = ? AND s.cause <> 'waived' AND s.loot_base_xp > 0
              AND NOT \(activityIsDeletedSQL("a"))
              AND EXISTS (SELECT 1 FROM activity_record r WHERE r.user_id = a.user_id AND r.activity_id = a.activity_id
                          AND r.source = 'hevy' AND r.link_state IN ('founding', 'linked', 'separated'))
            """, arguments: [user.rawValue, workoutID]) else { return }
        occurredAt = date
        let earned = try Row.fetchAll(db, sql: """
            SELECT event.skill, SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS amount
            FROM xp_event event LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
            WHERE event.user_id = ? AND event.workout_id = ? AND event.kind = 'earned'
            GROUP BY event.skill
            """, arguments: [user.rawValue, workoutID])
        let memory = try readMuscleMemoryRows(in: db, for: user, workoutID: workoutID)
        for row in earned + memory {
            guard let skill = Skill(rawValue: row["skill"]) else { throw Projection.Error.invalidEntry }
            bonuses[skill, default: 0] += (row["amount"] as Double) / 20
        }
    }
    bonuses = bonuses.filter { $0.value > 0 }
    guard !bonuses.isEmpty else { return }
    // Projection sorts grants before earnings at a tie. Keep this one later.
    let date = max(now, Date(timeIntervalSince1970: occurredAt + 0.001))
    try claimAward(workoutID: awardID, kind: .granted, occurredAt: date, in: db, for: user)
    try writeAward(xpBySkill: bonuses, workoutID: awardID, kind: .granted, occurredAt: date,
                   muscleMemoryRules: .default, to: db, for: user)
}
