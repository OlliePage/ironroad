import Foundation

/// Calendar rules for the XP Forecast planner: weeks run Monday to Sunday,
/// paging moves a whole calendar week or month, and only today or a later
/// day can be planned. Pure, so the phone screens and their tests share it.
public struct XPForecastCalendar: Sendable {
    public let calendar: Calendar

    /// `timeZone` is the player's display zone; days are local days.
    public init(timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2 // Monday
        calendar.minimumDaysInFirstWeek = 4
        calendar.locale = Locale(identifier: "en_GB")
        self.calendar = calendar
    }

    /// One local day: its start instant and its position in the week.
    public struct Day: Sendable, Equatable, Hashable {
        public let start: Date
        public let year: Int
        public let month: Int
        public let day: Int
    }

    public func day(containing date: Date) -> Day {
        let start = calendar.startOfDay(for: date)
        let parts = calendar.dateComponents([.year, .month, .day], from: start)
        return Day(start: start, year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// Monday to Sunday containing `date`, `offset` weeks away.
    public func week(containing date: Date, offset: Int = 0) -> [Day] {
        let monday = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        let first = calendar.date(byAdding: .weekOfYear, value: offset, to: monday)!
        return (0..<7).map { day(containing: calendar.date(byAdding: .day, value: $0, to: first)!) }
    }

    /// Every day of the month containing `date`, `offset` months away.
    public func month(containing date: Date, offset: Int = 0) -> [Day] {
        let first = calendar.dateInterval(of: .month, for: date)!.start
        let shifted = calendar.date(byAdding: .month, value: offset, to: first)!
        let count = calendar.range(of: .day, in: .month, for: shifted)!.count
        return (0..<count).map { day(containing: calendar.date(byAdding: .day, value: $0, to: shifted)!) }
    }

    /// The instant a day ends: the start of the next local day. Week and
    /// month forecasts use the last day's end as their horizon.
    public func end(of day: Day) -> Date {
        // Where the clocks go forward at midnight, that day starts at 01:00, and
        // so does the time a day after it.
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: day.start)!)
    }

    /// Weeks between the week containing `today` and the week containing
    /// `date`; zero means "this week", so the house button dims.
    public func weekOffset(of date: Date, from today: Date) -> Int {
        let a = week(containing: today)[0].start
        let b = week(containing: date)[0].start
        return calendar.dateComponents([.weekOfYear], from: a, to: b).weekOfYear ?? 0
    }

    /// "This week · 5–11 Oct", "Next week · 12–18 Oct", "28 Sep – 4 Oct".
    public func weekLabel(_ week: [Day], today: Date) -> String {
        guard let first = week.first, let last = week.last else { return "" }
        let range = first.month == last.month
            ? "\(first.day)–\(last.day) \(monthName(last.month))"
            : "\(first.day) \(monthName(first.month)) – \(last.day) \(monthName(last.month))"
        switch weekOffset(of: first.start, from: today) {
        case 0: return "This week · \(range)"
        case 1: return "Next week · \(range)"
        case -1: return "Last week · \(range)"
        default: return range
        }
    }

    /// "October 2026", with "This month" for the current one.
    public func monthLabel(_ month: [Day], today: Date) -> String {
        guard let first = month.first else { return "" }
        let name = "\(fullMonthName(first.month)) \(first.year)"
        return calendar.isDate(first.start, equalTo: today, toGranularity: .month) ? "This month · \(name)" : name
    }

    /// Today and later days can be planned; past days cannot.
    public func canPlan(_ day: Day, today: Date) -> Bool {
        day.start >= calendar.startOfDay(for: today)
    }

    public func isToday(_ day: Day, today: Date) -> Bool {
        day.start == calendar.startOfDay(for: today)
    }

    /// How a day tile reads. A day is done once something finished on it and
    /// nothing is still ahead on it, and then shows only what was earned. A past
    /// day whose plan was not done is missed, and stays so
    /// (docs/product/2026-12-28-no-soft-landings.md).
    public enum DayState: Sendable, Equatable {
        case done
        case missed
        case past
        case planned
        case free
    }

    public func state(of day: Day, today: Date, hasActual: Bool, plannedCount: Int, missedCount: Int = 0) -> DayState {
        guard canPlan(day, today: today) else { return hasActual ? .done : missedCount > 0 ? .missed : .past }
        if plannedCount > 0 { return .planned }
        return hasActual ? .done : .free
    }

    /// "Wednesday 7" for the day panel.
    public func dayTitle(_ day: Day) -> String {
        "\(weekdayName(day.start)) \(day.day)"
    }

    /// "Mon", "Tue"… for the tiles.
    public func shortWeekday(_ day: Day) -> String {
        String(weekdayName(day.start).prefix(3))
    }

    private func weekdayName(_ date: Date) -> String {
        let index = calendar.component(.weekday, from: date) // 1 = Sunday
        return ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][index - 1]
    }

    private func monthName(_ month: Int) -> String {
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][month - 1]
    }

    private func fullMonthName(_ month: Int) -> String {
        ["January", "February", "March", "April", "May", "June", "July",
         "August", "September", "October", "November", "December"][month - 1]
    }
}
