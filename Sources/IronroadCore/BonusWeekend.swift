import Foundation

/// Only the live window crosses the API boundary. No seed or future dates do.
public struct BonusWeekend: Codable, Sendable, Equatable, Identifiable {
    public static let multiplier = 1.5
    public let startsAt: Date
    public let endsAt: Date
    public var id: String { "bonus-weekend-\(Int(startsAt.timeIntervalSince1970))" }
    public init(startsAt: Date) {
        self.startsAt = startsAt
        self.endsAt = startsAt.addingTimeInterval(2 * 86_400)
    }
    public func contains(_ date: Date) -> Bool { date >= startsAt && date < endsAt }

    /// When it ends on the player's own clock: "the end of Sunday" in a British
    /// winter, "01:00 on Monday" in summer, "19:00 on Sunday" in New York.
    public func endDescription(in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = timeZone
        func weekday(_ date: Date) -> String { calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1] }
        let time = calendar.dateComponents([.hour, .minute], from: endsAt)
        guard time.hour != 0 || time.minute != 0 else { return "the end of \(weekday(endsAt.addingTimeInterval(-1)))" }
        return String(format: "%02d:%02d on ", time.hour ?? 0, time.minute ?? 0) + weekday(endsAt)
    }
}

/// Server-only inputs. Exactly six uniformly sampled constrained combinations,
/// with at least four weeks between starts, including the previous year.
public enum BonusWeekendSchedule {
    public static let annualCount = 6
    public static let minimumGapWeeks = 4
    public static var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(secondsFromGMT: 0)!
        return result
    }
    public static func starts(year: Int, seed: UInt64, previousLastStart: Date?) -> [Date] {
        let cal = calendar
        guard let firstDay = cal.date(from: DateComponents(year: year, month: 1, day: 1)) else { return [] }
        let daysToSaturday = (7 - cal.component(.weekday, from: firstDay)) % 7
        let first = firstDay.addingTimeInterval(Double(daysToSaturday) * 86_400)
        var candidates: [Date] = []
        var date = first
        while cal.component(.year, from: date) == year {
            if previousLastStart.map({ date.timeIntervalSince($0) >= Double(minimumGapWeeks * 7) * 86_400 }) ?? true {
                candidates.append(date)
            }
            date = date.addingTimeInterval(7 * 86_400)
        }
        // Removing three spaces per earlier selection maps unconstrained
        // combinations one-to-one onto starts separated by at least four weeks.
        let reducedCount = candidates.count - (minimumGapWeeks - 1) * (annualCount - 1)
        guard reducedCount >= annualCount else { return [] }
        var stream = SeededStream(seed: seed ^ (UInt64(year) &* 0x9e3779b97f4a7c15), name: "bonus-weekend-v1")
        var positions = Array(0..<reducedCount)
        for index in 0..<annualCount {
            let remaining = positions.count - index
            let other = index + Int(stream.next() % UInt64(remaining))
            positions.swapAt(index, other)
        }
        return positions.prefix(annualCount).sorted().enumerated().map {
            candidates[$0.element + $0.offset * (minimumGapWeeks - 1)]
        }
    }
}
