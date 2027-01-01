import Foundation
import Testing
@testable import IronroadCore

@Suite("Which skills are fading")
struct SkillFadingTests {
    private let now = Date(timeIntervalSince1970: 1_798_400_000) // Sunday 27 December 2026
    private func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }
    private func fading(level: Int = 56, best: Int? = 56, started: Double? = -1, drops: Double? = 9) -> SkillFading? {
        SkillFading(level: level, best: best, decayStartsAt: started.map(days), dropsAt: drops.map(days), now: now)
    }

    @Test("The crumbling edge only appears before a confirmed drop on the local day")
    func deadline() {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(secondsFromGMT: 3600)!
        let midnight = local.date(byAdding: .day, value: 1, to: local.startOfDay(for: now))!
        let morning = midnight.addingTimeInterval(4 * 3600)
        let due = SkillFading(level: 36, best: 41, decayStartsAt: now, dropsAt: morning, now: now)!
        #expect(!due.isDueToday(at: midnight.addingTimeInterval(-1), calendar: local))
        #expect(due.isDueToday(at: midnight, calendar: local))
        #expect(due.isDueToday(at: morning.addingTimeInterval(-60), calendar: local))
        #expect(!due.isDueToday(at: morning, calendar: local))
        #expect(!due.isDueToday(at: morning.addingTimeInterval(90), calendar: local))
        #expect(fading(level: 51, drops: nil)?.isDueToday(at: now) == false)
        #expect(fading(drops: 2)?.isDueToday(at: now) == false)
    }

    @Test("A skill inside its wait is not fading, even below its best")
    func waiting() {
        #expect(fading(started: 1) == nil)
        #expect(fading(level: 50, started: 1) == nil)
        #expect(fading(started: nil, drops: nil) == nil)
    }

    @Test("A skill whose wait is over is fading before it has lost a level")
    func atBest() { #expect(fading()?.wear == .plain) }

    @Test("At its floor it stays rusty; one that never had anything to lose does not")
    func floor() {
        #expect(fading(level: 44, drops: nil)?.wear == .broken)
        #expect(fading(level: 1, best: 1, drops: nil) == nil)
    }

    @Test("One crack from one level lost, heavy cracks from four", arguments: [(1, 1), (3, 1), (4, 2), (12, 2)])
    func cracks(lost: Int, wear: Int) {
        #expect(fading(level: 56 - lost)?.wear.rawValue == wear)
    }

    @Test("A day is said as today, tomorrow, its weekday inside a week, then its date",
          arguments: [(-1, "today", "today"), (0.1, "today", "today"), (1, "tomorrow", "tomorrow"), (2, "Tuesday", "in 2 days"),
                      (6, "Saturday", "in 6 days"), (7, "3 Jan", "in 7 days")])
    func dayNames(ahead: Double, name: String, wait: String) throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        #expect(FadingDay.name(of: days(ahead), now: now, calendar: london) == name)
        #expect(FadingDay.wait(until: days(ahead), now: now, calendar: london) == wait)
    }

    @Test("The day is named only when the drop is two days away or less")
    func day() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        #expect(fading(drops: 2.1)?.dropDay(at: now, calendar: london) == nil)
        let tuesday = try #require(fading(drops: 2)?.dropDay(at: now, calendar: london))
        #expect(london.component(.weekday, from: tuesday) == 3)
        // A drop already due is today's until the night has worked it out.
        #expect(fading(drops: -0.5)?.dropDay(at: now, calendar: london) == london.startOfDay(for: now))
    }
}
