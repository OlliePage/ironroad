import Foundation

/// Authoritative training XP for one calendar week, including a known zero.
/// Missing weekly metadata on an older server is represented by nil on the
/// enclosing ledger payload, rather than a fabricated series of zeroes.
public struct WeeklyXPPayload: Codable, Sendable, Equatable {
    public let weekStart: Date
    public let xp: Double

    public init(weekStart: Date, xp: Double) {
        self.weekStart = weekStart
        self.xp = xp
    }
}

/// Matches the diaries' ISO Monday weeks in Europe/London. Calendar arithmetic
/// matters: a week spanning the clock change is not always 168 hours.
public enum SkillWeeklyXP {
    public static let weekCount = 12

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: DiaryRules.default.weekTimeZoneIdentifier)
            ?? TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// Oldest first, including the current incomplete week.
    public static func weekStarts(containing date: Date) -> [Date] {
        let calendar = calendar
        guard let current = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return [] }
        return (1 - weekCount...0).compactMap {
            calendar.date(byAdding: .weekOfYear, value: $0, to: current)
        }
    }
}
