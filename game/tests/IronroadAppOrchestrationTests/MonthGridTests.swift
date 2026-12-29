import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Month calendar")
struct MonthGridTests {
    private static func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = firstWeekday
        return calendar
    }
    private let london = calendar(firstWeekday: 2)
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        london.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    private func days(_ week: [Date?]) -> [Int?] { week.map { $0.map { london.component(.day, from: $0) } } }

    @Test("October 2026 starts on a Thursday and takes five weeks")
    func october() {
        let grid = MonthGrid(containing: date(2026, 10, 7, 14, 26), calendar: london)
        #expect(grid.month == date(2026, 10, 1))
        #expect(grid.weekdays == ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"])
        #expect(grid.weeks.count == 5)
        #expect(days(grid.weeks[0]) == [nil, nil, nil, 1, 2, 3, 4])
        #expect(days(grid.weeks[4]) == [26, 27, 28, 29, 30, 31, nil])
    }

    @Test("The week starts on the device's own first day")
    func sundayFirst() {
        let grid = MonthGrid(containing: date(2026, 10, 7), calendar: Self.calendar(firstWeekday: 1))
        #expect(grid.weekdays.first == "SUN")
        #expect(days(grid.weeks[0]) == [nil, nil, nil, nil, 1, 2, 3])
    }

    @Test("Every day of every month is there once", arguments: 1...12)
    func complete(month: Int) {
        let grid = MonthGrid(containing: date(2026, month, 15), calendar: london)
        let shown = grid.weeks.flatMap { $0 }.compactMap { $0 }.map { london.component(.day, from: $0) }
        #expect(shown == Array(london.range(of: .day, in: .month, for: date(2026, month, 1))!))
        #expect(grid.weeks.allSatisfy { $0.count == 7 })
        #expect(grid.weeks.count <= 6)
    }

    @Test("The arrows never reach a month that has not begun")
    func turning() {
        let latest = date(2026, 10, 7, 14, 26)
        #expect(MonthGrid.month(1, from: date(2026, 10, 1), latest: latest, calendar: london) == nil)
        #expect(MonthGrid.month(-1, from: date(2026, 10, 1), latest: latest, calendar: london) == date(2026, 9, 1))
        #expect(MonthGrid.month(1, from: date(2026, 9, 1), latest: latest, calendar: london) == date(2026, 10, 1))
    }

    @Test("Another day keeps the time of day, and today never runs ahead of the clock")
    func moments() {
        let latest = date(2026, 10, 7, 9, 0)
        #expect(MonthGrid.moment(on: date(2026, 10, 5), at: date(2026, 10, 7, 7, 10), latest: latest, calendar: london)
            == date(2026, 10, 5, 7, 10))
        #expect(MonthGrid.moment(on: date(2026, 10, 7), at: date(2026, 10, 5, 22, 0), latest: latest, calendar: london)
            == latest)
    }
}
