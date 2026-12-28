import Foundation
import GRDB
import IronroadCore

/// What an account trained in the ninety days up to `now`, as the generator
/// reads it. Read it in the transaction that opens a region and store it there:
/// a workout that arrives later must not change a region already begun (§8.3).
///
/// Only training counts. A lamp's XP goes to a skill the player picked, and
/// says nothing of what they did. The Energy multiplier is the one every total
/// on screen carries.
func readWorldTraining(in db: Database, for user: UserID, at now: Date) throws -> [Skill: Int] {
    let start = now.addingTimeInterval(-Double(WorldTraining.windowDays) * 86_400)
    let rows = try Row.fetchAll(db, sql: """
        SELECT event.skill, SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS xp
        FROM xp_event event
        LEFT JOIN recovery_energy_xp_outcome outcome
          ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? AND event.kind = 'earned'
          AND event.occurred_at > ? AND event.occurred_at <= ?
        GROUP BY event.skill
        """, arguments: [user.rawValue, start.timeIntervalSince1970, now.timeIntervalSince1970])
    var xpBySkill: [Skill: Double] = [:]
    for row in rows {
        let (name, xp): (String, Double) = (row["skill"], row["xp"])
        guard let skill = Skill(rawValue: name), xp.isFinite, xp >= 0 else { throw Projection.Error.invalidEntry }
        xpBySkill[skill] = xp
    }
    return WorldTraining.levels(xpBySkill: xpBySkill)
}
