import Foundation
import Testing
@testable import IronroadCore

@Suite("Twelve-week training XP calendar")
struct SkillWeeklyXPTests {
    private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    @Test("The current London Monday and eleven previous Mondays cross the ISO year correctly")
    func mondayAndYearBoundary() {
        let weeks = SkillWeeklyXP.weekStarts(containing: instant("2027-01-03T23:59:59Z"))
        #expect(weeks.count == 12)
        #expect(weeks.last == instant("2026-12-28T00:00:00Z"))
        #expect(SkillWeeklyXP.weekStarts(containing: instant("2027-01-04T00:00:00Z")).last
            == instant("2027-01-04T00:00:00Z"))
        #expect(SkillWeeklyXP.calendar.timeZone.identifier == DiaryRules.default.weekTimeZoneIdentifier)
        #expect(weeks == weeks.sorted())
    }

    @Test("Calendar arithmetic preserves midnight Mondays across both DST changes", arguments: [
        ("2026-03-30T12:00:00Z", "2026-03-29T23:00:00Z", 167.0),
        ("2026-10-26T12:00:00Z", "2026-10-26T00:00:00Z", 169.0)
    ])
    func daylightSaving(_ now: String, _ start: String, _ hours: Double) {
        let weeks = SkillWeeklyXP.weekStarts(containing: instant(now))
        #expect(weeks.last == instant(start))
        #expect(weeks[11].timeIntervalSince(weeks[10]) == hours * 3_600)
        #expect(weeks.allSatisfy { SkillWeeklyXP.calendar.component(.hour, from: $0) == 0 })
    }

    @Test("An old server remains unknown after a payload cache round trip")
    func legacyPayload() throws {
        let old = Data(#"{"skill":"chest","displayName":"Chest","activeEffects":[],"entries":[],"hasMore":false}"#.utf8)
        let decoded = try JSONDecoder().decode(SkillLedgerPayload.self, from: old)
        #expect(decoded.weeklyXP == nil)
        let cached = try JSONDecoder().decode(SkillLedgerPayload.self, from: JSONEncoder().encode(decoded))
        #expect(cached.weeklyXP == nil)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? [String: Any])
        #expect(object["weeklyXP"] == nil)
    }

    @Test("Known zero history and fractional earned XP survive the wire")
    func knownWeeklyPayload() throws {
        let weeks = SkillWeeklyXP.weekStarts(containing: instant("2026-10-15T12:00:00Z"))
        let expected = weeks.enumerated().map { WeeklyXPPayload(weekStart: $0.element, xp: $0.offset == 11 ? 125.5 : 0) }
        let payload = SkillLedgerPayload(skill: "chest", displayName: "Chest",
            activeEffects: [], entries: [], hasMore: false, weeklyXP: expected)
        let roundTrip = try JSONDecoder().decode(SkillLedgerPayload.self, from: JSONEncoder().encode(payload))
        #expect(roundTrip.weeklyXP == expected)
    }

    @Test("Today's XP keeps a known zero apart from an old server's silence")
    func todayPayload() throws {
        for today in [412.5, 0] {
            let sent = SkillLedgerPayload(skill: "chest", displayName: "Chest",
                activeEffects: [], entries: [], hasMore: false, todayXP: today)
            let received = try JSONDecoder().decode(SkillLedgerPayload.self, from: JSONEncoder().encode(sent))
            #expect(received.todayXP == today)
        }
        let old = Data(#"{"skill":"chest","displayName":"Chest","activeEffects":[],"entries":[],"hasMore":false}"#.utf8)
        let decoded = try JSONDecoder().decode(SkillLedgerPayload.self, from: old)
        #expect(decoded.todayXP == nil)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? [String: Any])
        #expect(object["todayXP"] == nil)
    }
}
