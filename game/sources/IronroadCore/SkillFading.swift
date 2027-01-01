import Foundation

/// How a fading skill stands, for every screen that shows one. Nil from
/// `init?` means the skill is not fading: its wait is still running, or it was
/// never trained.
public struct SkillFading: Codable, Equatable, Sendable {
    /// How worn its stone is drawn.
    public enum Wear: Int, Codable, Sendable {
        case plain, cracked, broken

        public init(levelsLost: Int) {
            self = levelsLost <= 0 ? .plain : levelsLost < 4 ? .cracked : .broken
        }
    }

    public let levelsLost: Int
    /// When it next loses a level. Nil at its floor, and while fading is paused.
    public let dropsAt: Date?
    /// The levels after that one, in order, down to its floor. Nil from an older server.
    public var laterDropsAt: [Date]?
    /// Every level still to go, soonest first.
    public var drops: [Date] { (dropsAt.map { [$0] } ?? []) + (laterDropsAt ?? []) }

    public var wear: Wear { Wear(levelsLost: levelsLost) }

    /// A skill fades once its wait is over, as long as it can still fall or has
    /// fallen already. One that has reached its floor stays rusty, because
    /// training is still what brings it back.
    public init?(level: Int, best: Int?, decayStartsAt: Date?, dropsAt: Date?, laterDropsAt: [Date]? = nil, now: Date) {
        guard let decayStartsAt, decayStartsAt <= now else { return nil }
        levelsLost = max(0, (best ?? level) - level)
        self.dropsAt = dropsAt
        self.laterDropsAt = laterDropsAt
        guard levelsLost > 0 || dropsAt != nil else { return nil }
    }

    /// The grid must not show an overdue drop as a new deadline after midnight.
    public func isDueToday(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let dropsAt, dropsAt > now else { return false }
        return calendar.isDate(dropsAt, inSameDayAs: now)
    }

    /// The day to name while a drop is two days away or less. It is a day and
    /// not an hour, because the drop itself is worked out once a night.
    public func dropDay(at now: Date, calendar: Calendar = .current) -> Date? {
        guard let dropsAt, dropsAt.timeIntervalSince(now) <= 2 * 86_400 else { return nil }
        return calendar.startOfDay(for: max(dropsAt, now))
    }
}

extension SkillPayload {
    public func fading(at now: Date) -> SkillFading? {
        SkillFading(level: level, best: bestLevel, decayStartsAt: decayStartsAt,
                    dropsAt: dropsAt, laterDropsAt: laterDropsAt, now: now)
    }
}

/// How a day of fading is said in a sentence.
public enum FadingDay {
    /// "today", "tomorrow", "Tuesday" within the week, and "9 Jan" after it.
    public static func name(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = days(from: now, to: date, calendar)
        if days <= 0 { return "today" }
        if days == 1 { return "tomorrow" }
        var style = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone)
        style = days < 7 ? style.weekday(.wide) : style.day().month(.abbreviated)
        return date.formatted(style)
    }

    /// "today", "tomorrow", or "in 5 days".
    public static func wait(until date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = days(from: now, to: date, calendar)
        return days < 2 ? name(of: date, now: now, calendar: calendar) : "in \(days) days"
    }

    private static func days(from now: Date, to date: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }
}
