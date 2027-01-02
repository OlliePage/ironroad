import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Version two checkpoints the last settled day, including private draws.
/// Only the human score is recomputed for late sync and Energy changes.
struct RivalCalendar: Codable {
    private struct Day: Codable {
        let start: Date
        let difficulty: RivalDifficulty
    }

    private struct Shared: Codable {
        let date, endedAt: Date
        let lifts: [String: [RookLift]]
    }

    private var version: Int?
    private var original: String?
    private var history: [RivalSession]?
    private var receipts: [RivalReceipt]?
    private var shared: [Shared]?
    private var checkpoint: RivalCareer
    private var nextDay: Date
    private var completed: [Day] = []
    private var wardrobe = RivalWardrobe()

    var riverLoss: String? { wardrobe.riverLoss }

    mutating func returnRiverPiece(_ token: String, in db: Database, at now: Date, for user: UserID) throws -> String? {
        try wardrobe.returnRiverPiece(token, in: db, at: now, for: user)
    }

    /// Called by the accepted workout's settlement, never by an invitation.
    static func remember(_ lifts: [String: [RookLift]], endedAt: Date,
                         in db: Database, for user: UserID) throws {
        guard !lifts.isEmpty, let saved = try String.fetchOne(db, sql: """
            SELECT career_json FROM rival_profile WHERE user_id = ? AND state = 'active'
            """, arguments: [user.rawValue]) else { return }
        var record = try JSONDecoder().decode(Self.self, from: Data(saved.utf8))
        try record.upgrade(from: saved)
        guard record.enqueue(lifts, endedAt: endedAt) else { return }
        try record.write(in: db, for: user)
    }

    /// The first joint lift replaces that day's plan. A delayed submission
    /// cannot reopen an already scored day or reroll any of its drops.
    @discardableResult
    private mutating func enqueue(_ lifts: [String: [RookLift]], endedAt: Date) -> Bool {
        let date = SkillWeeklyXP.calendar.startOfDay(for: endedAt)
        guard date >= nextDay, shared?.contains(where: { $0.date == date }) != true else { return false }
        if shared == nil { shared = [] }
        shared?.append(Shared(date: date, endedAt: endedAt, lifts: lifts))
        return true
    }

    private func write(in db: Database, for user: UserID) throws {
        let json = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        try db.execute(sql: "UPDATE rival_profile SET career_json = ? WHERE user_id = ?",
                       arguments: [json, user.rawValue])
    }

    /// Keep the original account record for audit. Materialise its old
    /// season-start checkpoint once, without issuing any new receipts.
    private mutating func upgrade(from saved: String) throws {
        guard version == nil else {
            guard version == 2 else { throw RivalError.unavailable }
            return
        }
        original = saved
        for day in completed {
            checkpoint.difficulty = day.difficulty
            checkpoint.advance(playerXP: 0)
        }
        wardrobe.retireStarterKit()
        wardrobe.dress(at: checkpoint.season.levels)
        version = 2
    }

    /// A quiet month must not erase the baseline for a lift. Link the
    /// newest set per exercise as well as recent days and worn/reserve finds.
    private func visibleSessions() -> [RivalSession] {
        let recent = SkillWeeklyXP.calendar.date(byAdding: .day, value: -28, to: nextDay) ?? nextDay
        let linked = Set(wardrobe.sources.values)
        var seen = Set<String>()
        return (history ?? []).reversed().filter { session in
            var baseline = false
            for (name, lifts) in session.lifts ?? [:] where !lifts.isEmpty {
                if seen.insert(name).inserted { baseline = true }
            }
            return baseline || session.date >= recent || linked.contains(session.id)
        }.reversed()
    }

    private static func savedCalendar(in db: Database, for user: UserID) throws -> Self? {
        guard let saved = try String.fetchOne(db, sql: "SELECT career_json FROM rival_profile WHERE user_id = ?",
                                             arguments: [user.rawValue]) else { return nil }
        var record = try JSONDecoder().decode(Self.self, from: Data(saved.utf8))
        try record.upgrade(from: saved)
        return record
    }

    /// Use the last settled levels and the same wardrobe as Friends. Looking
    /// at a visitor never runs a training day or writes to the rival's career.
    static func visitBody(in db: Database, for user: UserID) -> OwnBody? {
        guard let record = try? savedCalendar(in: db, for: user) else { return nil }
        return OwnBody(friendLevels: record.checkpoint.season.levels, equipped: record.wardrobe.equipped)
    }

    static func preview(in db: Database, for user: UserID, at now: Date, settings: RivalSettings) throws -> (season: RivalSeason, confirmed: Date?)? {
        guard settings.state == .active, var record = try savedCalendar(in: db, for: user) else { return nil }
        let calendar = SkillWeeklyXP.calendar
        let today = calendar.startOfDay(for: now)
        guard let elapsed = calendar.dateComponents([.day], from: record.nextDay, to: today).day,
              elapsed >= 0 else { return nil }
        record.checkpoint.difficulty = settings.difficulty
        var season = record.checkpoint.season
        season.equipped = record.wardrobe.equipped
        season.sessions = record.visibleSessions()
        season.plan = record.checkpoint.forecast(from: record.nextDay, days: elapsed + 42, sessionOffset: 12 * 3600).filter { $0.date >= today }
        return (season, record.shared?.first { $0.date == today }?.endedAt)
    }

    static func season(in db: Database, for user: UserID, at now: Date, settings: RivalSettings,
                       previous: RivalSettings?, baseline: Range<Date>, days: Int,
                       friends: SQLiteFriendStore, wager: RivalWagerRequest?) throws -> (season: RivalSeason, wager: RivalWager, reserve: [String], sources: [String: String], confirmed: Date?)? {
        guard settings.state == .active || settings.state == .paused else {
            if wager != nil { throw RivalError.unavailable }
            return nil
        }
        let calendar = SkillWeeklyXP.calendar
        let today = calendar.startOfDay(for: now)
        let saved = try String.fetchOne(db, sql: "SELECT career_json FROM rival_profile WHERE user_id = ?",
                                        arguments: [user.rawValue])
        var record: Self
        let upgraded: Bool
        if let saved {
            record = try JSONDecoder().decode(Self.self, from: Data(saved.utf8))
            upgraded = record.version == nil
            try record.upgrade(from: saved)
        } else {
            upgraded = true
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
                                     daysPerWeek: max(1, (days + weeks / 2) / weeks), weeklyXP: 0,
                                     levels: levels.skills, difficulty: settings.difficulty)
            record = Self(version: 2, checkpoint: career, nextDay: today)
            record.wardrobe.dress(at: levels)
        }

        // Catch up under the *previous* settings before applying an edit.
        // A paused calendar simply skips the intervening dates on resume.
        let before = previous ?? settings
        let cursor = record.nextDay
        guard cursor <= today else { throw RivalError.stale }
        if before.state != .active && settings.state == .active {
            record.nextDay = today
        }
        // Recover a finished wager while its day is still open. Advancing
        // nextDay first would reject yesterday's lifts on a morning refresh.
        let revoked = try record.wardrobe.reconcileDrops(in: db, at: now, for: user)
        let wasLocked = record.wardrobe.isLocked
        if let (end, match) = try record.wardrobe.finishWorkout(in: db, at: now, for: user) {
            record.enqueue(match.careerLifts, endedAt: end)
        }
        if before.state == .active {
            while record.nextDay < today {
                record.completed.append(Day(start: record.nextDay, difficulty: before.difficulty))
                guard let next = calendar.date(byAdding: .day, value: 1, to: record.nextDay),
                      next > record.nextDay else { throw RivalError.unavailable }
                record.nextDay = next
            }
        }
        try record.settle(from: cursor, in: db, for: user, at: now)
        record.checkpoint.difficulty = settings.difficulty
        var season = record.checkpoint.season
        if record.wardrobe.isLocked && before.difficulty != settings.difficulty { throw RivalError.unavailable }
        if let wager {
            try record.wardrobe.accept(wager, settings: settings, season: season, in: db, at: now, for: user)
        }
        season.equipped = record.wardrobe.equipped
        if settings.state == .active {
            season.plan = record.checkpoint.forecast(from: today, days: 42, sessionOffset: 12 * 3600)
        }
        let sources = record.wardrobe.sources
        season.sessions = record.visibleSessions()
        if upgraded || revoked || cursor != record.nextDay || wasLocked != record.wardrobe.isLocked || wager != nil {
            try record.write(in: db, for: user)
        }
        let confirmed = settings.state == .active ? record.shared?.first { $0.date == today }?.endedAt : nil
        return (season, try record.wardrobe.payload(in: db, for: user), record.wardrobe.reserve, sources, confirmed)
    }

    private mutating func settle(from cursor: Date, in db: Database, for user: UserID, at now: Date) throws {
        guard let first = completed.first else { return }
        let xp = try Self.earnedXP(in: db, for: user, between: first.start..<nextDay)
        var total = 0, trained = 0, closed = 0
        var unresolved = false
        for day in completed {
            let points = xp.points[day.start, default: 0]
            unresolved = unresolved || xp.pending.contains(day.start)
            total += points
            if points > 0 { trained += 1 }
            guard day.start >= cursor else { continue }
            checkpoint.difficulty = day.difficulty
            let visit = shared?.first { $0.date == day.start }
            // The weekend window is UTC. Score a solo session near midday
            // instead of accidentally giving it Friday's rate in summer.
            let instant = visit?.endedAt ?? day.start.addingTimeInterval(12 * 3600)
            let bonus = try rivalBonusWeekend(at: instant, in: db)
            let result = try checkpoint.advance(playerXP: points, at: instant, equipped: wardrobe.equipped,
                                                sharedLifts: visit?.lifts, bonusWeekend: bonus)
            if let workout = result.workout {
                if history == nil { history = [] }
                history?.append(workout)
                if let worn = workout.wornDown, try gearWears(in: db) { wardrobe.wear(worn) }
                if let receipt = checkpoint.lastReceipt {
                    if receipts == nil { receipts = [] }
                    receipts?.append(receipt)
                }
            }
            wardrobe.dress(at: checkpoint.season.levels, after: result.workout)
            if result.xp > 0 {
                try trainRook("career-\(Int(day.start.timeIntervalSince1970))", xp: Double(result.xp), in: db, for: user)
            }
            if checkpoint.elapsedDays.isMultiple(of: 84) {
                checkpoint.updatePlayerXP(total)
                checkpoint.renew(daysPerWeek: max(1, (trained + 6) / 12), weeklyXP: 0)
                if let result = checkpoint.season.previous {
                    try wardrobe.settle(result, unresolved: unresolved, in: db, at: now, for: user)
                }
                closed += 84
                total = 0
                trained = 0
                unresolved = false
            }
        }
        checkpoint.updatePlayerXP(total)
        completed.removeFirst(closed)
        shared?.removeAll { $0.date < nextDay }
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

extension RivalMatch {
    var careerLifts: [String: [RookLift]] {
        Dictionary(grouping: turns, by: \.templateID).mapValues { $0.map(\.lift) }
    }
}
