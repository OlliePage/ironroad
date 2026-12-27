import Foundation

/// One month's days laid out in weeks, for a calendar that stands open on the page.
public struct MonthGrid: Equatable, Sendable {
    public let month: Date
    /// Weeks of seven, starting on the device's own first day. Nil outside the month.
    public let weeks: [[Date?]]
    public let weekdays: [String]

    public init(containing date: Date, calendar: Calendar) {
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        month = start
        let days = calendar.range(of: .day, in: .month, for: start) ?? 1..<1
        let blank = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: blank)
            + days.map { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
        while !cells.count.isMultiple(of: 7) { cells.append(nil) }
        weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
        let names = calendar.shortWeekdaySymbols
        weekdays = (0..<7).map { names[(calendar.firstWeekday - 1 + $0) % 7].uppercased() }
    }

    /// The month `steps` away, or nil when it lies wholly after `latest`.
    public static func month(_ steps: Int, from month: Date, latest: Date, calendar: Calendar) -> Date? {
        guard let other = calendar.date(byAdding: .month, value: steps, to: month), other <= latest else { return nil }
        return other
    }

    /// `day` at the time of day `time` already had, and never after `latest`.
    public static func moment(on day: Date, at time: Date, latest: Date, calendar: Calendar) -> Date {
        let clock = calendar.dateComponents([.hour, .minute, .second], from: time)
        let moment = calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0,
                                   of: day) ?? day
        return min(moment, latest)
    }
}
