import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// An account's season-start checkpoint and the London dates played since.
/// Replaying at most one open season lets a late sync, deletion or Energy
/// decision correct the player's score without rerolling the rival.
struct RivalCalendar: Codable {
    private struct Day: Codable {
        let start: Date
        let difficulty: RivalDifficulty
    }

    private var checkpoint: RivalCareer
    private var nextDay: Date
    private var completed: [Day] = []
    private var wardrobe = RivalWardrobe()

    var riverLoss: String? { wardrobe.riverLoss }

    mutating func returnRiverPiece(_ token: String, in db: Database, at now: Date, for user: UserID) throws -> String? {
        try wardrobe.returnRiverPiece(token, in: db, at: now, for: user)
    }

    static func season(in db: Database, for user: UserID, at now: Date, settings: RivalSettings,
                       previous: RivalSettings?, baseline: Range<Date>, days: Int,
                       friends: SQLiteFriendStore, wager: RivalWagerRequest?) throws -> (season: RivalSeason, wager: RivalWager)? {
        guard settings.state == .active || settings.state == .paused else {
            if wager != nil { throw RivalError.unavailable }
            return nil
        }
        let calendar = SkillWeeklyXP.calendar
        let today = calendar.startOfDay(for: now)
        let saved = try String.fetchOne(db, sql: "SELECT career_json FROM rival_profile WHERE user_id = ?",
                                        arguments: [user.rawValue])
        var record: Self
        if let saved {
            record = try JSONDecoder().decode(Self.self, from: Data(saved.utf8))
        } else {
            let xp = try earnedXP(in: db, for: user, between: baseline).points.values.reduce(0, +)
            // Count quiet weeks, but never weeks before the first award.
            let oldest = try Double.fetchOne(db, sql: """
                SELECT MIN(occurred_at) FROM xp_event WHERE user_id = ? AND kind = 'earned'
                """, arguments: [user.rawValue])
            let first = oldest.map { Date(timeIntervalSince1970: $0) } ?? baseline.lowerBound
            let start = calendar.dateInterval(of: .weekOfYear, for: max(baseline.lowerBound, first))?.start
            let weeks = max(1, calendar.dateComponents([.weekOfYear], from: start ?? baseline.lowerBound,
                                                       to: baseline.upperBound).weekOfYear ?? 4)
            let levels = try friends.levels(of: user, at: now, in: db)
            let career = RivalCareer(seed: UInt64.random(in: .min ... .max),
                                     daysPerWeek: max(1, (days + weeks / 2) / weeks), weeklyXP: (xp + weeks / 2) / weeks,
                                     levels: levels.skills, difficulty: settings.difficulty)
            record = Self(checkpoint: career, nextDay: today)
        }

        // Catch up under the *previous* settings before applying an edit.
        // A paused calendar simply skips the intervening dates on resume.
        let before = previous ?? settings
        let cursor = record.nextDay
        guard cursor <= today else { throw RivalError.stale }
        if before.state == .active {
            while record.nextDay < today {
                record.completed.append(Day(start: record.nextDay, difficulty: before.difficulty))
                guard let next = calendar.date(byAdding: .day, value: 1, to: record.nextDay),
                      next > record.nextDay else { throw RivalError.unavailable }
                record.nextDay = next
            }
        } else if settings.state == .active {
            record.nextDay = today
        }
        let revoked = try record.wardrobe.reconcileDrops(in: db, at: now, for: user)
        let wasLocked = record.wardrobe.isLocked
        var season = try record.replay(in: db, for: user, at: now, difficulty: settings.difficulty)
        try record.wardrobe.finishWorkout(in: db, at: now, for: user)
        if record.wardrobe.isLocked && before.difficulty != settings.difficulty { throw RivalError.unavailable }
        if let wager {
            try record.wardrobe.accept(wager, settings: settings, season: season, in: db, at: now, for: user)
        }
        season.equipped = record.wardrobe.equipped
        if saved == nil || revoked || cursor != record.nextDay || wasLocked != record.wardrobe.isLocked || wager != nil {
            let json = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
            try db.execute(sql: "UPDATE rival_profile SET career_json = ? WHERE user_id = ?",
                           arguments: [json, user.rawValue])
        }
        return (season, try record.wardrobe.payload(in: db, for: user))
    }

    private mutating func replay(in db: Database, for user: UserID, at now: Date, difficulty: RivalDifficulty) throws -> RivalSeason {
        var career = checkpoint
        if let first = completed.first {
            let xp = try Self.earnedXP(in: db, for: user, between: first.start..<nextDay)
            var total = 0, trained = 0, closed = 0
            var unresolved = false
            for day in completed {
                let points = xp.points[day.start, default: 0]
                unresolved = unresolved || xp.pending.contains(day.start)
                total += points
                if points > 0 { trained += 1 }
                career.difficulty = day.difficulty
                let practiceXP = career.advance(playerXP: points)
                // Replays of a late player score must never buy the rival a second stake.
                if practiceXP > 0 {
                    try trainRook("career-\(Int(day.start.timeIntervalSince1970))", xp: Double(practiceXP), in: db, for: user)
                }
                if career.elapsedDays.isMultiple(of: 84) {
                    // Include quiet weeks in the average. A single good session
                    // cannot change Rook's plan during the current season.
                    career.renew(daysPerWeek: max(1, (trained + 6) / 12), weeklyXP: (total + 6) / 12)
                    if let result = career.season.previous {
                        try wardrobe.settle(result, unresolved: unresolved, in: db, at: now, for: user)
                    }
                    checkpoint = career
                    closed += 84
                    total = 0
                    trained = 0
                    unresolved = false
                }
            }
            completed.removeFirst(closed)
        }
        career.difficulty = difficulty
        return career.season
    }

    /// The same settled training XP as the weekly skill ledger. Grants and
    /// projections stay out of both the calibration and the contest.
    private static func earnedXP(in db: Database, for user: UserID, between dates: Range<Date>) throws -> (points: [Date: Int], pending: Set<Date>) {
        let rows = try Row.fetchAll(db, sql: """
            SELECT event.occurred_at, outcome.status, event.xp * (\(recoveryEnergyXPProgressionProjectionSQL)) AS xp
            FROM xp_event event
            LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
            WHERE event.user_id = ? AND event.kind = 'earned'
              AND event.occurred_at >= ? AND event.occurred_at < ?
            ORDER BY event.occurred_at, event.id
            """, arguments: [user.rawValue, dates.lowerBound.timeIntervalSince1970, dates.upperBound.timeIntervalSince1970])
        let calendar = SkillWeeklyXP.calendar
        var totals: [Date: Double] = [:]
        var pending = Set<Date>()
        for row in rows {
            let date = Date(timeIntervalSince1970: row["occurred_at"])
            let xp: Double = row["xp"]
            guard xp.isFinite, xp >= 0 else { throw RivalError.unavailable }
            let day = calendar.startOfDay(for: date)
            if row["status"] as String? == "pending" { pending.insert(day) }
            totals[day, default: 0] += xp
        }
        let points = try totals.mapValues { value in
            guard let points = Int32(exactly: value.rounded()) else { throw RivalError.unavailable }
            return Int(points)
        }
        return (points, pending)
    }
}
