import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Two devices send the mindful sittings each has read from Apple Health. No
/// minute is paid twice, the player has one daily limit, and an app from
/// before the three sitting fields is answered as it always was.
@Suite("Mindful sittings from two devices")
struct SQLiteMindfulSittingTests {
    /// 2026-08-29 10:40 UTC.
    private static let morning = Date(timeIntervalSince1970: 1_788_000_000)
    private static let source = DerivedAwardSources.source(id: "healthkit.mindful-minutes")!
    private static let today = "2026-08-29"

    private static func id(_ number: Int) -> String {
        String(format: "derived-00000000-0000-4000-8000-%012d", number)
    }

    /// The request a device builds for a sitting of `minutes`, of which it
    /// credits `credited`, when it has already counted `before` that day.
    /// `day` is nil for an app from before the sitting fields.
    private static func sitting(
        _ number: Int, endedAt: Date = morning, minutes: Double = 10, credited: Double? = nil,
        after before: Double = 0, day: String? = today, version: Int = ScoringVersion.current.id
    ) throws -> DerivedAwardRequest {
        let credited = credited ?? minutes
        let xp = try PrayerCredit.awardXP(sessionMinutes: credited, dayMinutesBefore: before,
                                          constants: #require(ScoringVersion.supported(id: version)).cardio)
        guard let day else {
            return DerivedAwardRequest(awardID: id(number), source: source.id, skill: .prayer, xp: xp,
                                       occurredAt: endedAt, formulaVersion: version)
        }
        return DerivedAwardRequest(awardID: id(number), source: source.id, skill: .prayer, xp: xp,
                                   occurredAt: endedAt, formulaVersion: version,
                                   startedAt: endedAt.addingTimeInterval(-minutes * 60), creditedMinutes: credited,
                                   localDay: day)
    }

    /// `roll` is every roll for the chest. A scroll is never found, because one
    /// that asks for sittings would put its reward in a later chest.
    @discardableResult
    private static func send(_ request: DerivedAwardRequest, to database: IronroadDatabase,
                             for user: UserID = .owner, rolling roll: Double = 0.999) async throws -> DerivedAwardRecordResult {
        var scrolls = ClueScrollRules.default
        scrolls.maximumChance = 1e-12
        return try await SQLiteDerivedAwardStore(database: database, clueScrollRules: scrolls, dropRoll: { roll },
                                                 gearRoll: { _ in roll }, pilotDropRoll: { 0.999 })
            .record(request, source: source, receivedAt: request.occurredAt.addingTimeInterval(60), for: user)
    }

    /// The XP the answer says was paid now, or nil for a conflict.
    private static func paid(_ result: DerivedAwardRecordResult) -> Double? {
        switch result {
        case .recorded(_, let xp): xp
        case .duplicate, .conflict: nil
        }
    }

    private static func repeated(_ result: DerivedAwardRecordResult) -> Double? {
        guard case .duplicate(_, let xp) = result else { return nil }
        return xp
    }

    private static func basePaid(_ database: IronroadDatabase) async throws -> Double {
        try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT TOTAL(xp) FROM derived_award") ?? 0
        }
    }

    private static func everyRow(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
    }

    private static func prayer(_ database: IronroadDatabase) async throws -> SkillTotals {
        try #require(try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .prayer })
    }

    /// What is in a sitting's chest.
    private static func finds(_ number: Int, in database: IronroadDatabase, for user: UserID = .owner) async throws -> [String] {
        let award = id(number)
        return try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE user_id = ? AND workout_id = ? ORDER BY item_id",
                                arguments: [user.rawValue, award])
        }
    }

    private static func replay(_ database: IronroadDatabase) async throws {
        _ = try await SQLiteProjectionStore(database: database)
            .replay(fromDate: nil, reason: .devReplay, now: morning.addingTimeInterval(2 * 86_400), for: .owner)
    }

    private static func remove(_ number: Int, from database: IronroadDatabase) async throws {
        #expect(try await SQLiteWorkoutHistoryStore(database: database, now: { morning.addingTimeInterval(86_400) })
            .removeWorkout(id: id(number), for: .owner))
    }

    @Test("The same sitting under another ID pays nothing and leaves nothing behind", arguments: [0, 1.9, -1.9])
    func theSameSittingUnderAnotherIDPaysNothing(secondsApart: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(Self.paid(try await Self.send(Self.sitting(1), to: database)) == 1_360)
        let first = try await Self.prayer(database)
        let before = try await Self.everyRow(database)

        let copy = try Self.sitting(2, endedAt: Self.morning.addingTimeInterval(secondsApart))
        let answer = try await Self.send(copy, to: database)

        guard case .duplicate(let totals, let xp) = answer else {
            Issue.record("The copy was answered \(answer)")
            return
        }
        #expect(xp == 0)
        #expect(totals == first)
        #expect(try await Self.everyRow(database) == before)

        // Another player sat at the same time.
        let other = try UserID("other")
        #expect(Self.paid(try await Self.send(Self.sitting(3), to: database, for: other)) == 1_360)
    }

    @Test("The same ID with another figure keeps the first, and says what was paid")
    func theSameIDWithAnotherFigureKeepsTheFirst() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1), to: database)
        let before = try await Self.everyRow(database)

        // The second device had already counted an hour that day.
        let half = try Self.sitting(1, endedAt: Self.morning.addingTimeInterval(1), after: 60)
        #expect(Self.repeated(try await Self.send(half, to: database)) == 1_360)

        #expect(try await Self.send(Self.sitting(1, endedAt: Self.morning.addingTimeInterval(3)), to: database) == .conflict)
        #expect(try await Self.everyRow(database) == before)
    }

    @Test("Two devices share one daily limit, whichever sends first", arguments: [false, true])
    func twoDevicesShareOneDailyLimit(tabletFirst: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        // Neither has seen the other's sitting, so each asks for its first hour in full.
        let phone = try Self.sitting(1, minutes: 60)
        let tablet = try Self.sitting(2, endedAt: Self.morning.addingTimeInterval(7_200), minutes: 60)
        let order = tabletFirst ? [tablet, phone] : [phone, tablet]

        #expect(Self.paid(try await Self.send(order[0], to: database)) == 8_160)
        #expect(Self.paid(try await Self.send(order[1], to: database)) == 2_040)
        let full = try Self.sitting(3, endedAt: Self.morning.addingTimeInterval(14_400), minutes: 60)
        #expect(Self.repeated(try await Self.send(full, to: database)) == 0)

        #expect(try await Self.basePaid(database) == 10_200)
        // Tomorrow has a limit of its own.
        let tomorrow = try Self.sitting(4, endedAt: Self.morning.addingTimeInterval(86_400), minutes: 60, day: "2026-08-30")
        #expect(Self.paid(try await Self.send(tomorrow, to: database)) == 8_160)
    }

    @Test("One device that sends its day out of order is still paid all it asks")
    func oneDeviceIsPaidWhatItAsks() async throws {
        let database = try IronroadDatabase.inMemory()
        // The evening was read first and the morning came late, before either could be sent.
        let evening = try Self.sitting(1, endedAt: Self.morning.addingTimeInterval(30_000), minutes: 60)
        let early = try Self.sitting(2, minutes: 30, after: 60)
        #expect(Self.paid(try await Self.send(early, to: database)) == 2_040)
        #expect(Self.paid(try await Self.send(evening, to: database)) == 8_160)
    }

    @Test("Two sittings back to back both pay")
    func backToBackSittingsBothPay() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(Self.paid(try await Self.send(Self.sitting(1), to: database)) == 1_360)
        let next = try Self.sitting(2, endedAt: Self.morning.addingTimeInterval(600), after: 10)
        #expect(Self.paid(try await Self.send(next, to: database)) == 1_360)
    }

    @Test("A longer sitting around one already paid brings only its new minutes")
    func aLongerSittingPaysOnlyItsNewMinutes() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1), to: database)
        let longer = try Self.sitting(2, minutes: 25)
        let xp = try #require(Self.paid(try await Self.send(longer, to: database)))
        #expect(abs(xp - 15 * 136) < 1e-6)

        // Prayer grew by what was paid, not by what was asked.
        let fifteen = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1), to: fifteen)
        try await Self.send(Self.sitting(2, minutes: 15, day: nil), to: fifteen)
        #expect(abs(try await Self.prayer(database).total - Self.prayer(fifteen).total) < 1e-6)
        let stored = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: """
                SELECT xp, started_at, local_day, credited_minutes FROM derived_award WHERE award_id = ?
                """, arguments: [Self.id(2)])!
        }
        #expect((stored["xp"] as Double) == xp)
        #expect((stored["started_at"] as Double) == longer.startedAt?.timeIntervalSince1970)
        #expect((stored["local_day"] as String) == Self.today)
        #expect(abs((stored["credited_minutes"] as Double) - 15) < 1e-9)
    }

    @Test("A sitting deleted from the Log is not paid again by another device")
    func aDeletedSittingIsNotPaidAgain() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1), to: database)
        try await Self.remove(1, from: database)
        #expect(Self.repeated(try await Self.send(Self.sitting(2), to: database)) == 0)
        #expect(try await Self.prayer(database).earned == 0)
    }

    @Test("Three sittings of ten minutes find what one of thirty does, and the next London day finds again")
    func aDaySharesItsFinds() async throws {
        let split = try IronroadDatabase.inMemory(), whole = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1, minutes: 30), to: whole, rolling: 0.001)
        for number in 1...3 {
            let before = Double(number - 1)
            try await Self.send(Self.sitting(number, endedAt: Self.morning.addingTimeInterval(before * 3_600), after: before * 10),
                                to: split, rolling: 0.001)
        }
        // Half past midnight in London, and still the evening before in UTC.
        try await Self.send(Self.sitting(4, endedAt: Self.morning.addingTimeInterval(46_200), day: "2026-08-30"), to: split, rolling: 0.001)

        let chest = try await Self.finds(1, in: whole)
        #expect(chest.contains("lamp_radiant"))
        for replayed in [false, true] {
            if replayed { try await Self.replay(split) }
            var found: [[String]] = []
            for number in 1...4 { found.append(try await Self.finds(number, in: split)) }
            #expect(found == [chest, [], [], chest], "replayed: \(replayed)")
        }
    }

    @Test("A short sitting draws for what the day has left, and a replay adds nothing to it")
    func aShortSittingDrawsForTheRest() async throws {
        let database = try IronroadDatabase.inMemory()
        // 0.10 finds a lesser lamp in five minutes, and not in the five after them.
        for number in 1...2 {
            let before = Double(number - 1)
            try await Self.send(Self.sitting(number, endedAt: Self.morning.addingTimeInterval(before * 3_600), minutes: 5, after: before * 5),
                                to: database, rolling: 0.10)
        }
        for replayed in [false, true] {
            if replayed { try await Self.replay(database) }
            let first = try await Self.finds(1, in: database), second = try await Self.finds(2, in: database)
            #expect(first.contains("lamp_lesser") && !second.contains("lamp_lesser"), "replayed: \(replayed)")
            #expect(!second.isEmpty, "a fragment is likelier than that, so it is still found")
        }
    }

    @Test("Deleting a sitting buys no new draw, and one player's sittings use up none of another's")
    func aDeletedSittingWasDrawnFor() async throws {
        let database = try IronroadDatabase.inMemory()
        let first = try Self.sitting(1)
        try await Self.send(first, to: database, rolling: 0.001)
        let chest = try await Self.finds(1, in: database)
        #expect(!chest.isEmpty)
        #expect(Self.repeated(try await Self.send(first, to: database, rolling: 0.001)) == 1_360)
        #expect(try await Self.finds(1, in: database) == chest)

        try await Self.remove(1, from: database)
        try await Self.send(first, to: database, rolling: 0.001)
        let next = try Self.sitting(2, endedAt: Self.morning.addingTimeInterval(7_200))
        #expect(Self.paid(try await Self.send(next, to: database, rolling: 0.001)) == 1_360)
        #expect(try await Self.finds(1, in: database).isEmpty)
        #expect(try await Self.finds(2, in: database).isEmpty)

        let other = try UserID("other")
        try await Self.send(Self.sitting(3, endedAt: Self.morning.addingTimeInterval(10_800)), to: database, for: other, rolling: 0.001)
        #expect(try await Self.finds(3, in: database, for: other) == chest)
    }

    @Test("A sitting deleted from the Log gives its part of the day back")
    func aDeletedSittingFreesItsDay() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1, minutes: 60), to: database)
        try await Self.remove(1, from: database)
        let next = try Self.sitting(2, endedAt: Self.morning.addingTimeInterval(7_200), minutes: 60)
        #expect(Self.paid(try await Self.send(next, to: database)) == 8_160)
    }

    @Test("The day is the player's own, not London's")
    func localDayNotLondonDecidesTheLimit() async throws {
        let database = try IronroadDatabase.inMemory()
        // 23:00 and 02:00 in London are one evening in New York.
        let lateEvening = Date(timeIntervalSince1970: 1_788_040_800)
        let evening = try Self.sitting(1, endedAt: lateEvening, minutes: 60)
        let night = try Self.sitting(2, endedAt: lateEvening.addingTimeInterval(3 * 3_600), minutes: 60)
        #expect(Self.paid(try await Self.send(evening, to: database)) == 8_160)
        #expect(Self.paid(try await Self.send(night, to: database)) == 2_040)

        // One London day holds the end of one Sydney day and the start of the next.
        let sydney = try IronroadDatabase.inMemory()
        let before = try Self.sitting(1, minutes: 60)
        let after = try Self.sitting(2, endedAt: Self.morning.addingTimeInterval(6 * 3_600), minutes: 60, day: "2026-08-30")
        #expect(Self.paid(try await Self.send(before, to: sydney)) == 8_160)
        #expect(Self.paid(try await Self.send(after, to: sydney)) == 8_160)
    }

    @Test("An award that kept no start still covers its sitting, sleep and half rate included")
    func anAwardFromBeforeCountsAsCovered() async throws {
        let sittings: [(minutes: Double, credited: Double, before: Double)] = [(10, 10, 0), (20, 12, 0), (40, 40, 40)]
        for (minutes, credited, before) in sittings {
            let database = try IronroadDatabase.inMemory()
            try await Self.send(Self.sitting(1, minutes: minutes, credited: credited, after: before, day: nil), to: database)
            for (number, seconds) in [(2, 0), (3, 1.9)] {
                let copy = try Self.sitting(number, endedAt: Self.morning.addingTimeInterval(seconds),
                                            minutes: minutes, credited: credited, after: before)
                #expect(Self.repeated(try await Self.send(copy, to: database)) == 0, "\(minutes) minutes, \(seconds) s apart")
            }
            // It covers no more than that: the sitting before it is new.
            let earlier = try Self.sitting(4, endedAt: Self.morning.addingTimeInterval(-minutes * 60))
            #expect(Self.paid(try await Self.send(earlier, to: database)) == 1_360)
        }
    }

    @Test("A request without the three fields is answered as it always was")
    func aRequestWithoutTheFieldsIsAsBefore() async throws {
        let database = try IronroadDatabase.inMemory()
        let first = try Self.sitting(1, minutes: 60, day: nil)
        #expect(Self.paid(try await Self.send(first, to: database)) == 8_160)
        #expect(Self.repeated(try await Self.send(first, to: database)) == 8_160)
        #expect(try await Self.send(Self.sitting(1, minutes: 60, after: 60, day: nil), to: database) == .conflict)
        // Another ID is another award, and the day is the device's to count.
        #expect(Self.paid(try await Self.send(Self.sitting(2, minutes: 60, day: nil), to: database)) == 8_160)

        let kept = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM derived_award
                WHERE started_at IS NOT NULL OR local_day IS NOT NULL OR credited_minutes IS NOT NULL
                """)
        }
        #expect(kept == 0)
    }

    @Test("A rescore keeps the figure that was paid")
    func rescoreAndReplayKeepTheTrimmedFigure() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.send(Self.sitting(1, minutes: 60), to: database)
        try await Self.send(Self.sitting(2, endedAt: Self.morning.addingTimeInterval(7_200), minutes: 60), to: database)
        let before = try await Self.prayer(database)

        _ = try await SQLiteProjectionStore(database: database).rescore(
            toScoringVersion: ScoringVersion.current.id, operationID: "sitting-test",
            now: Self.morning.addingTimeInterval(86_400), for: .owner)

        #expect(try await Self.basePaid(database) == 10_200)
        #expect(try await Self.prayer(database) == before)
    }
}
