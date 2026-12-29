import Foundation

/// Board 8 of the Power forecast design: the planner's nudges. Each is worked
/// out from a forecast the server has already built, so the numbers in a
/// nudge are the numbers the screens show, except that a nudge leaves out a
/// session from earlier today that is still undone. Nothing here awards,
/// spends or schedules anything; the server decides when to ask and queues
/// the push.
public enum XPForecastNudgeKind: String, Codable, Sendable, Equatable, CaseIterable {
    /// Sunday 19:00: the coming week as planned.
    case weekAhead
    /// 07:30 on a day with a planned session.
    case trainingDay
    /// 08:00 the day after a planned session that was not done.
    case sessionSlipped
    /// The day a planned session raises Power: 17:00 for an evening
    /// session, otherwise in place of the training-day nudge.
    case powerDay
}

/// The APNs custom `"plan_nudge"` payload: the facts a tap needs to open
/// the screen the nudge names, never the copy itself.
public struct XPForecastNudgePushPayload: Codable, Sendable, Equatable {
    public let nudge: XPForecastNudgeKind
    /// The local day, `yyyy-MM-dd`, the screen opens on: the Monday of the
    /// week for the week ahead, otherwise the day the nudge is about.
    public let day: String
    /// The planned session it names, when it names one.
    public let planID: String?

    public init(nudge: XPForecastNudgeKind, day: String, planID: String?) {
        self.nudge = nudge
        self.day = day
        self.planID = planID
    }
}

public struct XPForecastNudge: Sendable, Equatable {
    public let kind: XPForecastNudgeKind
    /// When it should be sent.
    public let sendAt: Date
    public let day: String
    public let planID: String?
    public let title: String
    public let body: String
    /// The skill whose icon the notification carries, when one leads.
    public let leadSkill: Skill?
    /// The skills the nudge shows levelling, at the level each reaches.
    public let levelUps: [XPForecastLevelUpPayload]

    public var push: XPForecastNudgePushPayload { .init(nudge: kind, day: day, planID: planID) }
}

public enum XPForecastNudges {
    /// Local send times from the board.
    public static let weekAheadTime = (hour: 19, minute: 0)
    public static let trainingDayTime = (hour: 7, minute: 30)
    public static let slippedTime = (hour: 8, minute: 0)
    public static let eveningPowerTime = (hour: 17, minute: 0)
    /// A session starting at or after this hour is "tonight".
    public static let eveningStartsHour = 18
    /// Never earlier than quiet hours end, however early the session.
    public static let earliestHour = 6

    public static let weekAheadTitle = "Your week on the road"

    // MARK: Week ahead

    /// The coming week as planned, from a forecast of that Monday to the
    /// following Monday. Nil when nothing is planned in it.
    public static func weekAhead(week: XPForecastPayload, calendar: XPForecastCalendar) -> XPForecastNudge? {
        let monday = calendar.day(containing: week.from)
        let sessions = week.sessions.filter { calendar.weekOffset(of: $0.plannedAt, from: week.from) == 0 }
        guard !sessions.isEmpty else { return nil }
        let sunday = calendar.day(containing: week.from.addingTimeInterval(-12 * 3_600))
        let count = countWord(sessions.count, capitalised: true)
        let noun = sessions.count == 1 ? "session" : "sessions"
        let levels = sessions.reduce(0) { $0 + $1.levelsGained }
        let gain = levels > 0 ? "\(levels) level\(levels == 1 ? "" : "s")" : xp(of: sessions)
        var body = "\(count) \(noun) as planned" + (gain.map { ": " + $0 } ?? "")
        if let last = sessions.last(where: \.raisesPower) {
            body += ", and Power \(last.powerAfter) by \(weekday(last.plannedAt, calendar: calendar))"
        }
        return XPForecastNudge(
            kind: .weekAhead, sendAt: at(weekAheadTime, on: sunday, calendar: calendar),
            day: dayString(monday), planID: nil, title: weekAheadTitle, body: body + ".",
            leadSkill: nil, levelUps: [])
    }

    // MARK: A training day, or the day Power rises

    /// Today's nudge from a forecast covering today. Nil when nothing is
    /// planned for the rest of today, or when today is already trained and none
    /// of its plans is among those `waiting` for a workout of their own.
    public static func sessionDay(today: XPForecastPayload, waiting: Set<String> = [], at now: Date,
                                  calendar: XPForecastCalendar) -> XPForecastNudge? {
        let day = calendar.day(containing: now)
        let key = dayString(day)
        let isTrained = today.actualDays.contains { $0.day == key }
        let sessions = today.sessions.filter { $0.day == key && $0.plannedAt >= now && (!isTrained || waiting.contains($0.planID)) }
        guard let first = sessions.first else { return nil }
        let morning = earlyEnough(trainingDayTime, before: first.plannedAt, on: day, calendar: calendar)

        if let rising = sessions.first(where: \.raisesPower) {
            let evening = calendar.calendar.component(.hour, from: rising.plannedAt) >= eveningStartsHour
            let ups = leading(rising.levelUps, limit: 2)
            var body = "\(rising.title) takes you there"
            if !ups.isEmpty {
                body += ", with " + list(ups.map { "\(name($0.skill)) \($0.to)" }) + " on the way"
            }
            return XPForecastNudge(
                kind: .powerDay,
                sendAt: evening ? at(eveningPowerTime, on: day, calendar: calendar) : morning,
                day: key, planID: rising.planID,
                title: "Power \(rising.powerAfter) is \(evening ? "tonight" : "today")",
                body: body + ".", leadSkill: ups.first.flatMap { Skill(rawValue: $0.skill) }, levelUps: ups)
        }

        let title = sessions.count == 1 ? "\(first.title) today"
            : sessions.count == 2 ? "\(first.title) and \(sessions[1].title) today"
            : "\(first.title) and \(sessions.count - 1) more today"
        let ups = merged(sessions.flatMap(\.levelUps))
        let body: String
        switch ups.count {
        case 0: body = xp(of: sessions).map { $0 + " on the way." }
            ?? "\(sessions.count == 1 ? "Its" : "Their") XP isn't estimated."
        case 1: body = "\(name(ups[0].skill)) is ready to level."
        default: body = "\(countWord(ups.count, capitalised: true)) skills are ready to level."
        }
        let shown = leading(ups, limit: 3)
        return XPForecastNudge(
            kind: .trainingDay, sendAt: morning, day: key, planID: first.planID, title: title, body: body,
            leadSkill: shown.first.flatMap { Skill(rawValue: $0.skill) }, levelUps: shown)
    }

    // MARK: A session slipped

    /// Yesterday's planned session was not done. `with` forecasts the week
    /// with it moved to today, `without` as it stands. `others` were missed the
    /// same day. A missed Sunday is told like any other day, and that the week it
    /// was planned for ended without it.
    public static func slipped(planID: String, title: String, others: [String] = [], missedOn missed: Date, with: XPForecastPayload,
                               without: XPForecastPayload, at now: Date,
                               calendar: XPForecastCalendar) -> XPForecastNudge {
        let isLastWeeks = calendar.weekOffset(of: missed, from: now) != 0
        let today = calendar.day(containing: now)
        let moved = with.sessions.first { $0.planID == planID }
        let doIt = others.isEmpty ? "Do it today" : "Do \(title) today"
        var body: String
        var ups: [XPForecastLevelUpPayload] = []
        if let power = with.nextPower, let reached = power.reachedAt,
           calendar.weekOffset(of: reached, from: now) == 0,
           (without.nextPower?.reachedAt).map({ $0 > reached || (without.nextPower?.power ?? 0) < power.power }) ?? true {
            if power.planID == planID {
                body = "\(doIt) and it takes Power to \(power.power)."
            } else {
                body = "\(doIt) and Power \(power.power) still lands on \(weekday(reached, calendar: calendar))."
            }
        } else if let moved, !moved.levelUps.isEmpty {
            ups = leading(moved.levelUps, limit: 3)
            body = moved.levelUps.count == 1
                ? "\(doIt) and \(name(moved.levelUps[0].skill)) still levels."
                : "\(doIt) and \(countWord(moved.levelUps.count, capitalised: false)) skills still level."
        } else {
            body = isLastWeeks ? "" : "\(doIt) and it still counts this week."
        }
        if isLastWeeks {
            let ended = "Last week ended without \(others.isEmpty ? "it" : "them")."
            body = body.isEmpty ? ended : ended + " " + body
        }
        return XPForecastNudge(
            kind: .sessionSlipped, sendAt: at(slippedTime, on: today, calendar: calendar),
            day: dayString(today), planID: planID, title: "You missed \(list(others + [title]))", body: body,
            leadSkill: ups.first.flatMap { Skill(rawValue: $0.skill) }, levelUps: ups)
    }

    /// Today's nudge, and what yesterday's plan was left with. A day with its
    /// own session has no other word of it.
    public static func telling(_ nudge: XPForecastNudge, missed titles: [String]) -> XPForecastNudge {
        guard !titles.isEmpty else { return nudge }
        return XPForecastNudge(
            kind: nudge.kind, sendAt: nudge.sendAt, day: nudge.day, planID: nudge.planID, title: nudge.title,
            body: "\(nudge.body) You missed \(list(titles)) yesterday.", leadSkill: nudge.leadSkill, levelUps: nudge.levelUps)
    }

    /// The instant a moved session is planned for today: the time of day it
    /// had, or 18:00 when that has already passed.
    public static func movedInstant(of planned: Date, to now: Date, calendar: XPForecastCalendar) -> Date {
        let parts = calendar.calendar.dateComponents([.hour, .minute], from: planned)
        let today = calendar.day(containing: now)
        let same = at((parts.hour ?? 18, parts.minute ?? 0), on: today, calendar: calendar)
        return same > now ? same : max(at((eveningStartsHour, 0), on: today, calendar: calendar), now.addingTimeInterval(3_600))
    }

    // MARK: Helpers

    /// What the sessions are worth together, or nil when nothing in any of them
    /// could be estimated: "+0 XP" would read as worth nothing.
    static func xp(of sessions: [XPForecastSessionPayload]) -> String? {
        guard sessions.contains(where: { $0.coverage.estimatedExerciseCount > 0 }) else { return nil }
        return XPForecastText.earned(sessions.reduce(0) { $0 + $1.xp }) + " XP"
    }

    public static func at(_ time: (hour: Int, minute: Int), on day: XPForecastCalendar.Day,
                          calendar: XPForecastCalendar) -> Date {
        var parts = DateComponents()
        parts.year = day.year; parts.month = day.month; parts.day = day.day
        parts.hour = time.hour; parts.minute = time.minute
        return calendar.calendar.date(from: parts) ?? day.start
    }

    public static func dayString(_ day: XPForecastCalendar.Day) -> String {
        String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }

    /// The morning time, or an hour before an earlier session, never before
    /// quiet hours end.
    static func earlyEnough(_ time: (hour: Int, minute: Int), before session: Date, on day: XPForecastCalendar.Day,
                            calendar: XPForecastCalendar) -> Date {
        let usual = at(time, on: day, calendar: calendar)
        let floor = at((earliestHour, 0), on: day, calendar: calendar)
        return max(floor, min(usual, session.addingTimeInterval(-3_600)))
    }

    static func weekday(_ date: Date, calendar: XPForecastCalendar) -> String {
        calendar.dayTitle(calendar.day(containing: date)).split(separator: " ").first.map(String.init) ?? ""
    }

    static func name(_ skill: String) -> String { Skill(rawValue: skill)?.displayName ?? skill.capitalized }

    /// One row per skill, keeping the highest level reached.
    static func merged(_ ups: [XPForecastLevelUpPayload]) -> [XPForecastLevelUpPayload] {
        var bySkill: [String: XPForecastLevelUpPayload] = [:]
        var order: [String] = []
        for up in ups {
            if let seen = bySkill[up.skill] {
                bySkill[up.skill] = .init(skill: up.skill, from: min(seen.from, up.from), to: max(seen.to, up.to))
            } else {
                bySkill[up.skill] = up
                order.append(up.skill)
            }
        }
        return order.compactMap { bySkill[$0] }
    }

    /// The biggest gains first, then primary skills, then the usual order.
    static func leading(_ ups: [XPForecastLevelUpPayload], limit: Int) -> [XPForecastLevelUpPayload] {
        let order = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map { ($0.element.rawValue, $0.offset) })
        return merged(ups).sorted { lhs, rhs in
            let gain = (lhs.to - lhs.from, rhs.to - rhs.from)
            if gain.0 != gain.1 { return gain.0 > gain.1 }
            let primary = (Skill(rawValue: lhs.skill)?.powerGroup == .primary, Skill(rawValue: rhs.skill)?.powerGroup == .primary)
            if primary.0 != primary.1 { return primary.0 }
            return (order[lhs.skill] ?? .max) < (order[rhs.skill] ?? .max)
        }.prefix(limit).map { $0 }
    }

    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: ""
        case 1: items[0]
        default: items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
    }

    static func countWord(_ count: Int, capitalised: Bool) -> String {
        let words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        guard count >= 0, count < words.count else { return String(count) }
        return capitalised ? words[count].prefix(1).uppercased() + words[count].dropFirst() : words[count]
    }
}

/// The Watch's Today card from board 8: today's planned session, the skills
/// it levels, its XP, and where Power stands and lands next.
public struct XPForecastWatchTodayModel: Sendable, Equatable {
    public let heading: String
    public let title: String
    public let levelUps: [XPForecastLevelUpPayload]
    public let xp: String?
    public let power: Int
    public let nextPower: String?

    public init(forecast: XPForecastPayload, now: Date, calendar: XPForecastCalendar) {
        let key = XPForecastNudges.dayString(calendar.day(containing: now))
        let today = forecast.sessions.filter { $0.day == key && $0.plannedAt >= now }
        let done = forecast.actualDays.first { $0.day == key }
        heading = "TODAY"
        if let first = today.first {
            title = today.count == 1 ? first.title : "\(first.title) +\(today.count - 1)"
            levelUps = XPForecastNudges.leading(today.flatMap(\.levelUps), limit: 3)
            xp = XPForecastNudges.xp(of: today) ?? "Not estimated"
        } else if let done {
            title = done.titles.first ?? "Done"
            levelUps = XPForecastNudges.leading(done.levelUps, limit: 3)
            xp = XPForecastText.earned(done.xp) + " XP"
        } else {
            title = "Rest day"
            levelUps = []
            xp = nil
        }
        power = forecast.now.power
        nextPower = forecast.nextPower.flatMap { next in
            next.reachedAt.map { "\(next.power) \(XPForecastText.when($0, today: now, calendar: calendar))" }
        }
    }
}
