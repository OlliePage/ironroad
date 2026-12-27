import Foundation
import Testing
@testable import IronroadCore

@Suite("Which skills are fading")
struct SkillFadingTests {
    private let now = Date(timeIntervalSince1970: 1_798_400_000) // Sunday 27 December 2026
    private func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }
    private func fading(level: Int = 56, best: Int? = 56, started: Double? = -1, drops: Double? = 9) -> SkillFading? {
        SkillFading(level: level, peakLevel: best, decayStartsAt: started.map(days), dropsAt: drops.map(days), now: now)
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
