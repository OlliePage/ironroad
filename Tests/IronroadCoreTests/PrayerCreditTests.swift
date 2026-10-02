import Foundation
import Testing

@testable import IronroadCore

/// `docs/superpowers/specs/2026-09-15-prayer-xp-design.md`, decision 8's
/// credited-minute curve: the first 60 minutes of a day in full, the next
/// 30 at half, nothing beyond 90, with sleep-overlapping minutes excluded
/// before the curve ever sees them.
@Suite("Prayer credit")
struct PrayerCreditTests {

    @Test("Previously processed and sleep intervals exclude their union, never twice")
    func processedIntervalsAndSleepShareOneUnion() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: UUID().uuidString, start: start,
            end: start.addingTimeInterval(1200))
        let processed = DateInterval(start: start, duration: 600)
        let sleep = DateInterval(start: start.addingTimeInterval(300), duration: 600)
        #expect(PrayerCredit.creditableMinutes(of: session,
            excludingSleep: [sleep], previouslyProcessed: [processed, processed]) == 5)
        #expect(PrayerCredit.creditableMinutes(of: session,
            excludingSleep: [], previouslyProcessed: [DateInterval(start: start, duration: 1200)]) == 0)
    }

    // v5's cardio constants: 136 XP a credited minute, a 60-minute full-rate
    // cap, a 30-minute half-rate band above it.
    private let v5 = ScoringVersion.v5.cardio

    // MARK: - awardXP: every row of "The numbers"

    @Test("0 to 10 minutes: 0 → 10 credited, 1,360 base XP")
    func tableRowZeroToTen() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 10, dayMinutesBefore: 0, constants: v5) == 1_360)
    }

    @Test("0 to 60 minutes: 0 → 60 credited, 8,160 base XP")
    func tableRowZeroToSixty() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 60, dayMinutesBefore: 0, constants: v5) == 8_160)
    }

    @Test("0 to 70 minutes: 0 → 65 credited, 8,840 base XP")
    func tableRowZeroToSeventy() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 70, dayMinutesBefore: 0, constants: v5) == 8_840)
    }

    @Test("50 plus 20 minutes: 50 → 65 credited, 2,040 base XP")
    func tableRowFiftyPlusTwenty() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 20, dayMinutesBefore: 50, constants: v5) == 2_040)
    }

    @Test("60 plus 30 minutes: 60 → 75 credited, 2,040 base XP")
    func tableRowSixtyPlusThirty() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 30, dayMinutesBefore: 60, constants: v5) == 2_040)
    }

    @Test("90 plus 20 minutes: 75 → 75 credited, no award")
    func tableRowNinetyPlusTwenty() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 20, dayMinutesBefore: 90, constants: v5) == 0)
    }

    @Test("The sleep-overlap row: 20 minutes with 8 asleep credits 12, awarding 1,632")
    func sleepOverlapRow() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: "s1", start: start, end: start.addingTimeInterval(20 * 60))
        // The last 8 minutes of the session were asleep.
        let asleep = DateInterval(start: start.addingTimeInterval(12 * 60), end: start.addingTimeInterval(20 * 60))
        let credited = PrayerCredit.creditableMinutes(of: session, excludingSleep: [asleep])
        #expect(abs(credited - 12) < 1e-9)

        let award = try PrayerCredit.awardXP(sessionMinutes: credited, dayMinutesBefore: 0, constants: v5)
        #expect(abs(award - 1_632) < 1e-6)
    }

    // MARK: - awardXP: never negative, zero past 90

    @Test("awardXP is never negative and is zero once the day is already at its ceiling")
    func awardNeverNegativeZeroPast90() throws {
        #expect(try PrayerCredit.awardXP(sessionMinutes: 0, dayMinutesBefore: 0, constants: v5) == 0)
        #expect(try PrayerCredit.awardXP(sessionMinutes: 20, dayMinutesBefore: 90, constants: v5) == 0)
        #expect(try PrayerCredit.awardXP(sessionMinutes: 20, dayMinutesBefore: 200, constants: v5) == 0)
        // A day already past the ceiling followed by more time still never
        // goes negative, whatever the input.
        for dayMinutesBefore in stride(from: 0.0, through: 200, by: 10) {
            for sessionMinutes in stride(from: 0.0, through: 60, by: 10) {
                let award = try PrayerCredit.awardXP(
                    sessionMinutes: sessionMinutes, dayMinutesBefore: dayMinutesBefore, constants: v5
                )
                #expect(award >= 0)
            }
        }
    }

    @Test("Negative session minutes are rejected")
    func negativeSessionMinutesRejected() {
        #expect(throws: CardioXP.Error.invalidDuration) {
            try PrayerCredit.awardXP(sessionMinutes: -1, dayMinutesBefore: 0, constants: v5)
        }
    }

    // MARK: - creditableMinutes

    @Test("No sleep overlap: the full session is creditable")
    func creditableMinutesNoOverlap() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: "s1", start: start, end: start.addingTimeInterval(15 * 60))
        let minutes = PrayerCredit.creditableMinutes(of: session, excludingSleep: [])
        #expect(abs(minutes - 15) < 1e-9)
    }

    @Test("Full overlap: nothing is creditable")
    func creditableMinutesFullOverlap() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: "s1", start: start, end: start.addingTimeInterval(15 * 60))
        // The sleep interval wholly contains the session.
        let asleep = DateInterval(start: start.addingTimeInterval(-60), end: start.addingTimeInterval(20 * 60))
        let minutes = PrayerCredit.creditableMinutes(of: session, excludingSleep: [asleep])
        #expect(minutes == 0)
    }

    @Test("Partial overlap: only the non-overlapping minutes are creditable")
    func creditableMinutesPartialOverlap() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: "s1", start: start, end: start.addingTimeInterval(20 * 60))
        // The first 5 minutes of the session overlap sleep.
        let asleep = DateInterval(start: start.addingTimeInterval(-10 * 60), end: start.addingTimeInterval(5 * 60))
        let minutes = PrayerCredit.creditableMinutes(of: session, excludingSleep: [asleep])
        #expect(abs(minutes - 15) < 1e-9)
    }

    @Test("Two overlapping sleep samples never subtract the same minute twice")
    func creditableMinutesUnionsOverlappingSleepSamples() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: "s1", start: start, end: start.addingTimeInterval(20 * 60))
        // Two sleep samples (a phone and a Watch reading of the same stretch)
        // both cover roughly the first 10 minutes, overlapping each other.
        let phoneReading = DateInterval(start: start, end: start.addingTimeInterval(10 * 60))
        let watchReading = DateInterval(start: start.addingTimeInterval(4 * 60), end: start.addingTimeInterval(12 * 60))
        let minutes = PrayerCredit.creditableMinutes(of: session, excludingSleep: [phoneReading, watchReading])
        // The union covers minutes 0 to 12, not 0 to 10 plus 4 to 12 (18
        // minutes), so 8 of the 20 are creditable.
        #expect(abs(minutes - 8) < 1e-9)
    }

    @Test("A session that does not end after it starts is not creditable")
    func degenerateSessionCreditsNothing() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = PrayerCredit.Session(id: "s1", start: start, end: start)
        #expect(PrayerCredit.creditableMinutes(of: session, excludingSleep: []) == 0)
    }

    // MARK: - dayKey

    @Test("dayKey reads the phone's local calendar day, across a midnight boundary")
    func dayKeyCrossesABoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        calendar.timeZone = zone

        // 2026-09-14T23:30:00 and 2026-09-15T00:30:00 in America/New_York.
        var beforeMidnight = DateComponents()
        beforeMidnight.year = 2_026; beforeMidnight.month = 9; beforeMidnight.day = 14
        beforeMidnight.hour = 23; beforeMidnight.minute = 30
        beforeMidnight.timeZone = zone
        var afterMidnight = DateComponents()
        afterMidnight.year = 2_026; afterMidnight.month = 9; afterMidnight.day = 15
        afterMidnight.hour = 0; afterMidnight.minute = 30
        afterMidnight.timeZone = zone

        let before = try #require(calendar.date(from: beforeMidnight))
        let after = try #require(calendar.date(from: afterMidnight))

        #expect(PrayerCredit.dayKey(for: before, calendar: calendar) == "2026-09-14")
        #expect(PrayerCredit.dayKey(for: after, calendar: calendar) == "2026-09-15")
    }

    @Test("dayKey zero-pads month and day")
    func dayKeyZeroPads() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        var components = DateComponents()
        components.year = 2_026; components.month = 1; components.day = 5
        components.hour = 12
        components.timeZone = calendar.timeZone
        let date = try #require(calendar.date(from: components))
        #expect(PrayerCredit.dayKey(for: date, calendar: calendar) == "2026-01-05")
    }
}
