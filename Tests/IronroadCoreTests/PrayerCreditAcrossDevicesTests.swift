import Foundation
import Testing

@testable import IronroadCore

/// What the server pays for a sitting once every device's sittings are counted
/// together: no minute twice, one daily curve for the player, and one device
/// alone paid the figure it sent.
@Suite("Prayer credit across devices")
struct PrayerCreditAcrossDevicesTests {
    private static let v5 = ScoringVersion.v5.cardio
    private static let morning = Date(timeIntervalSince1970: 1_800_000_000)

    /// A day of awards as the server stores them.
    private struct Ledger {
        var constants = PrayerCreditAcrossDevicesTests.v5
        private(set) var paid: [PrayerCredit.Paid] = []
        private(set) var total = 0.0

        /// Pays a sitting `from` one minute `to` another, asked for as a device
        /// asks that has already counted `before` minutes that day.
        mutating func pay(_ from: Double, _ to: Double, credited: Double? = nil, after before: Double = 0) throws -> Double {
            let minutes = credited ?? to - from
            return try pay(from, to, credited: minutes, asking: PrayerCredit.awardXP(
                sessionMinutes: minutes, dayMinutesBefore: before, constants: constants))
        }

        mutating func pay(_ from: Double, _ to: Double, credited: Double, asking asked: Double,
                          counts: Bool = true) throws -> Double {
            let start = PrayerCreditAcrossDevicesTests.morning.addingTimeInterval(from * 60)
            let end = PrayerCreditAcrossDevicesTests.morning.addingTimeInterval(to * 60)
            let payable = try PrayerCredit.payable(asked: asked, creditedMinutes: credited, startedAt: start,
                                                   endedAt: end, paid: paid, constants: constants)
            #expect(payable.xp >= 0 && payable.xp <= asked)
            guard payable.xp > 0 else { return 0 }
            paid.append(.init(interval: DateInterval(start: start, end: end), dayMinutes: counts ? payable.minutes : 0,
                              dayFullRateMinutes: counts ? payable.xp / constants.prayerXPPerMinute : 0))
            total += payable.xp
            return payable.xp
        }
    }

    @Test("A sitting pays once, and a copy of it pays nothing, even read almost two seconds apart")
    func aCopyPaysNothing() throws {
        var day = Ledger()
        #expect(try day.pay(0, 10) == 1_360)
        #expect(try day.pay(0, 10) == 0)
        #expect(try day.pay(1.9 / 60, 10 + 1.9 / 60, credited: 10) == 0)
        #expect(try day.pay(-1.9 / 60, 10 + 1.9 / 60, credited: 10) == 0)
        #expect(day.total == 1_360)
    }

    @Test("A sitting with sleep in it is covered whole, so a copy cannot be paid for the part slept through")
    func sleepIsCoveredToo() throws {
        var day = Ledger()
        #expect(try day.pay(0, 20, credited: 12) == 1_632)
        #expect(try day.pay(0, 20, credited: 12) == 0)
    }

    @Test("Two sittings back to back both pay, however short")
    func backToBackBothPay() throws {
        var day = Ledger()
        #expect(try day.pay(0, 10) == 1_360)
        #expect(try day.pay(10, 20, after: 10) == 1_360)
        // Four seconds is less than a copy's leftover, and is still its own.
        #expect(try day.pay(20, 20 + 4.0 / 60, after: 20) > 0)
    }

    @Test("A longer sitting around one already paid brings only its new minutes")
    func aLongerSittingPaysItsNewMinutes() throws {
        var day = Ledger()
        #expect(try day.pay(10, 20) == 1_360)
        #expect(abs(try day.pay(0, 20) - 1_360) < 1e-6)
        #expect(try day.pay(0, 20) == 0)
    }

    @Test("Two devices that each think theirs is the day's first hour share one daily limit")
    func oneDailyLimit() throws {
        var hours = Ledger()
        #expect(try hours.pay(0, 60) == 8_160)
        #expect(try hours.pay(120, 180) == 2_040)
        #expect(try hours.pay(240, 300) == 0)
        #expect(hours.total == 10_200)

        var shorter = Ledger()
        #expect(try shorter.pay(0, 40) == 5_440)
        #expect(try shorter.pay(120, 160) == 4_080)
        #expect(shorter.total == 9_520)
    }

    @Test("A sitting paid at half rate first leaves the day's full hour to the one that asked for it")
    func theOrderOfArrivalTakesNothingAway() throws {
        // The device counted the evening's hour first, so asks half for the
        // morning; with no signal both waited, and the morning is sent first.
        var day = Ledger()
        #expect(try day.pay(0, 30, after: 60) == 2_040)
        #expect(try day.pay(600, 660) == 8_160)
        #expect(day.total == 10_200)
    }

    @Test("Before the half-rate band the day stops dead at its first hour")
    func noHalfRateBand() throws {
        var day = Ledger(constants: ScoringVersion.v1.cardio)
        #expect(try day.pay(0, 50) == 3_000)
        #expect(try day.pay(120, 170) == 600)
        #expect(try day.pay(240, 250) == 0)
    }

    @Test("A sitting from another day, or a deleted one, covers its minutes and uses up none of the day")
    func anotherDayTakesNothing() throws {
        var day = Ledger()
        #expect(try day.pay(0, 60, credited: 60, asking: 8_160, counts: false) == 8_160)
        #expect(try day.pay(120, 180) == 8_160)
        #expect(try day.pay(0, 60) == 0)
    }

    @Test("Awards priced by two scoring versions in one day are counted in minutes, not XP")
    func twoVersionsInOneDay() throws {
        let hour = PrayerCredit.Paid(
            interval: DateInterval(start: Self.morning, duration: 3_600), dayMinutes: 60,
            dayFullRateMinutes: 3_600 / ScoringVersion.v1.cardio.prayerXPPerMinute)
        let start = Self.morning.addingTimeInterval(7_200)
        let payable = try PrayerCredit.payable(asked: 4_080, creditedMinutes: 30, startedAt: start,
            endedAt: start.addingTimeInterval(1_800), paid: [hour], constants: Self.v5)
        #expect(payable == .init(xp: 2_040, minutes: 30))
    }

    @Test("An asked figure is never raised, and nothing is paid for a sitting that does not end after it starts")
    func neverMoreThanAsked() throws {
        var day = Ledger()
        #expect(try day.pay(0, 10, credited: 10, asking: 700) == 700)
        #expect(try day.pay(20, 20, credited: 0, asking: 100) == 0)
        #expect(try day.pay(40, 30, credited: 10, asking: 100) == 0)
    }

    /// One phone or tablet: what it has read, and the awards it has still to send.
    private struct Device {
        var processed: [DateInterval] = []
        var minutes = 0.0
        var outbox: [(session: PrayerCredit.Session, credited: Double, xp: Double)] = []

        mutating func read(_ sessions: [PrayerCredit.Session], sleep: [DateInterval]) throws {
            for session in sessions.sorted(by: { $0.start < $1.start }) {
                let credited = PrayerCredit.creditableMinutes(of: session, excludingSleep: sleep, previouslyProcessed: processed)
                let xp = try PrayerCredit.awardXP(sessionMinutes: credited, dayMinutesBefore: minutes, constants: v5)
                processed.append(DateInterval(start: session.start, end: session.end))
                minutes += credited
                if xp > 0 { outbox.append((session, credited, xp)) }
            }
        }
    }

    private static func randomDay(_ draws: inout SplitMix64, overlapping: Bool) -> (sessions: [PrayerCredit.Session], sleep: [DateInterval]) {
        func draw(_ upperBound: Double) -> Double {
            Double(draws.next() % 1_000_000) / 1_000_000 * upperBound
        }
        var cursor = 0.0
        var sessions: [PrayerCredit.Session] = []
        for index in 0..<Int(1 + draw(6)) {
            let start = overlapping ? draw(400) : cursor + draw(60)
            let length = 0.05 + draw(70)
            cursor = start + length
            sessions.append(.init(id: "\(index)", start: morning.addingTimeInterval((start * 60_000).rounded() / 1_000),
                                  end: morning.addingTimeInterval((cursor * 60_000).rounded() / 1_000)))
        }
        let sleep = (0..<Int(draw(3))).map { _ in
            DateInterval(start: morning.addingTimeInterval(draw(400) * 60), duration: draw(40) * 60)
        }
        return (sessions, sleep)
    }

    private static func send(_ outboxes: [(session: PrayerCredit.Session, credited: Double, xp: Double)],
                             to paid: inout [PrayerCredit.Paid]) throws -> [Double] {
        try outboxes.map { award in
            let payable = try PrayerCredit.payable(
                asked: award.xp, creditedMinutes: award.credited, startedAt: award.session.start,
                endedAt: award.session.end, paid: paid, constants: v5)
            if payable.xp > 0 {
                paid.append(.init(interval: DateInterval(start: award.session.start, end: award.session.end),
                                  dayMinutes: payable.minutes, dayFullRateMinutes: payable.xp / v5.prayerXPPerMinute))
            }
            return payable.xp
        }
    }

    @Test("One device alone is paid exactly what it asks, on any day it can have")
    func oneDeviceIsNeverCut() throws {
        var draws = SplitMix64(state: 20_261_226)
        for day in 0..<4_000 {
            let overlapping = day.isMultiple(of: 2)
            let (sessions, sleep) = Self.randomDay(&draws, overlapping: overlapping)
            var device = Device()
            if overlapping {
                try device.read(sessions, sleep: sleep)
            } else {
                // Some of the day synced late, while nothing had been sent.
                let late = sessions.filter { _ in draws.next().isMultiple(of: 2) }
                try device.read(sessions.filter { session in !late.contains(session) }, sleep: sleep)
                try device.read(late, sleep: sleep)
            }
            var paid: [PrayerCredit.Paid] = []
            let outbox = device.outbox.sorted { $0.session.end < $1.session.end }
            #expect(try Self.send(outbox, to: &paid) == outbox.map(\.xp), "day \(day)")
        }
    }

    @Test("Two devices are never paid more between them than one device that read everything")
    func twoDevicesNeverBeatOne() throws {
        var draws = SplitMix64(state: 12_262_026)
        for day in 0..<4_000 {
            let overlapping = day.isMultiple(of: 2)
            let (sessions, asleep) = Self.randomDay(&draws, overlapping: overlapping)
            // The server is told how much of a sitting was slept through, not which part.
            let sleep = overlapping ? [] : asleep
            var alone = Device()
            try alone.read(sessions, sleep: sleep)
            let most = alone.outbox.reduce(0) { $0 + $1.xp }

            // Each reads the day in two parts of its own, so neither prices it as the other does.
            var devices = [Device(), Device()]
            for index in devices.indices {
                let first = sessions.filter { _ in draws.next().isMultiple(of: 2) }
                try devices[index].read(first, sleep: sleep)
                try devices[index].read(sessions.filter { session in !first.contains(session) }, sleep: sleep)
            }
            var queue = devices.flatMap(\.outbox)
            for index in queue.indices.reversed() where index > 0 {
                queue.swapAt(index, Int(draws.next() % UInt64(index + 1)))
            }
            var paid: [PrayerCredit.Paid] = []
            let total = try Self.send(queue, to: &paid).reduce(0, +)
            #expect(total <= most + 1e-6, "day \(day)")
        }
    }
}
