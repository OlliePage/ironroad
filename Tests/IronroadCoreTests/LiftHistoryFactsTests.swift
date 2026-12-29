import Foundation
import Testing

@testable import IronroadCore

struct LiftHistoryFactsTests {
    /// Sunday 27 December 2026, six in the evening in London.
    private static let now = Date(timeIntervalSince1970: 1_798_394_400)

    private static func session(_ daysAgo: Int, _ sets: [(Double?, Double?)], hour: Int = 18, id: String = "") -> LiftSessionPayload {
        let calendar = LiftHistoryFacts.calendar
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now)) ?? now
        return LiftSessionPayload(workoutID: "\(daysAgo)-\(id)", endedAt: calendar.date(byAdding: .hour, value: hour, to: day) ?? day, sets: sets.map {
            LiftSessionSetPayload(mark: nil, loadKind: .load, weightKilograms: $0.0, repetitions: $0.1)
        })
    }

    private static func facts(_ sessions: [LiftSessionPayload], at now: Date = LiftHistoryFactsTests.now) -> [LiftHistoryFact] {
        LiftHistoryFacts.facts(sessions, now: now)
    }

    private static func fact(_ kind: LiftHistoryFact.Kind, _ sessions: [LiftSessionPayload]) -> LiftHistoryFact? {
        facts(sessions).first { $0.knownKind == kind }
    }

    /// Days a week apart, the last of them a week ago, all with the same set.
    private static func weeks(_ count: Int) -> [LiftSessionPayload] { (1...count).map { session($0 * 7, [(80, 8)]) } }

    @Test("A round number of days, counting today, and two workouts of one day as one")
    func timesDone() {
        let round = [9, 24, 49, 74, 99, 149].map { Self.fact(.timesDone, Self.weeks($0))?.count }
        #expect(round == [10, 25, 50, 75, 100, 150])
        #expect([8, 10, 124].allSatisfy { Self.fact(.timesDone, Self.weeks($0)) == nil })
        #expect(Self.fact(.timesDone, Self.weeks(8) + [Self.session(7, [(80, 8)], hour: 9, id: "again")]) == nil)
        // Today's own does not count twice.
        #expect(Self.fact(.timesDone, Self.weeks(9) + [Self.session(0, [(80, 8)], hour: 9)])?.count == 10)
    }

    @Test("A year ago is the very day, or the nearest within three")
    func yearAgo() throws {
        #expect([362, 365, 368].map { Self.fact(.yearAgo, [Self.session($0, [(62.5, 8)])])?.count } == [3, 0, 3])
        #expect([361, 369].allSatisfy { Self.fact(.yearAgo, [Self.session($0, [(62.5, 8)])]) == nil })
        let two = Self.fact(.yearAgo, [Self.session(363, [(70, 8)]), Self.session(366, [(60, 8), (62.5, 8)])])
        #expect(two?.count == 1 && two?.weightKilograms == 62.5 && two?.repetitions == 8)
        // Twenty past midnight in London, where the clocks went back that night, and ten past a year later, where they already had.
        let late = LiftSessionPayload(workoutID: "late", endedAt: try Date("2025-10-25T23:20:00Z", strategy: .iso8601), sets: [
            .init(mark: nil, loadKind: .load, weightKilograms: 62.5, repetitions: 8)])
        let now = try Date("2026-10-26T00:10:00Z", strategy: .iso8601)
        #expect(Self.facts([late], at: now).first { $0.knownKind == .yearAgo }?.count == 0)
    }

    @Test("A gap is four weeks or more, and neither it nor last time is said of a lift already done today")
    func longGap() {
        #expect(Self.fact(.longGap, [Self.session(28, [(80, 8)])])?.count == 28)
        #expect(Self.fact(.longGap, [Self.session(27, [(80, 8)])]) == nil)
        let twice = Self.facts([Self.session(28, [(80, 8)]), Self.session(0, [(85, 8)], hour: 9)])
        #expect(twice.isEmpty)
        #expect(Self.facts([]).isEmpty && Self.facts([Self.session(0, [(80, 8)], hour: 9)]).isEmpty)
    }

    @Test("A run is three rises or more up to the last time, by one-rep max, and a day with no weight ends it")
    func risingRun() {
        func run(_ days: [[(Double?, Double?)]]) -> Int? {
            Self.fact(.risingRun, days.enumerated().map { Self.session((days.count - $0) * 7, $1) })?.count
        }
        #expect(run([[(90, 8)], [(80, 8)], [(80, 9)], [(82.5, 9)], [(85, 9), (60, 8)]]) == 3)
        #expect(run([[(80, 8)], [(80, 9)], [(82.5, 9)]]) == nil)
        #expect(run([[(80, 8)], [(80, 9)], [(82.5, 9)], [(85, 9)], [(85, 9)]]) == nil)
        #expect(run([[(80, 8)], [(nil, 9)], [(82.5, 9)], [(85, 9)], [(87.5, 9)]]) == nil)
    }

    @Test("Three falls or more are told as three rises are, and a day as good as the last ends them")
    func fallingRun() {
        func run(_ kilograms: [Double]) -> LiftHistoryFact? {
            Self.facts(kilograms.enumerated().map { Self.session((kilograms.count - $0) * 7, [($1, 8)]) }).first
        }
        let four = run([80, 90, 87.5, 85, 82.5, 80])
        #expect(four?.knownKind == .fallingRun && four?.count == 4)
        #expect(run([90, 87.5, 85])?.knownKind != .fallingRun && run([90, 87.5, 85, 82.5, 82.5])?.knownKind != .fallingRun)
    }

    @Test("The best set needs three days, and the first of equals has it")
    func bestSet() {
        let days = [Self.session(21, [(90, 5)]), Self.session(14, [(90, 5)]), Self.session(7, [(80, 8), (60, 5)])]
        #expect(Self.fact(.bestSet, days)?.date == LiftHistoryFacts.calendar.startOfDay(for: days[0].endedAt))
        #expect(Self.fact(.bestSet, days)?.weightKilograms == 90)
        #expect(Self.fact(.bestSet, Array(days.dropFirst())) == nil)
    }

    @Test("What was added is counted to the last time, never to a best since lost, and needs ninety days")
    func sinceTheFirst() {
        func added(_ first: Int, _ last: Double) -> Double? {
            Self.fact(.addedSinceFirst, [Self.session(first, [(40, 10), (35, 12)]), Self.session(30, [(90, 3)]), Self.session(7, [(last, 8)])])?.weightKilograms
        }
        #expect(added(90, 62.5) == 22.5)
        #expect(added(89, 62.5) == nil && added(90, 40) == nil && added(90, 30) == nil)
        // Lighter than on the first day is told in its place.
        func lost(_ first: Int, _ last: Double) -> Double? {
            Self.fact(.lostSinceFirst, [Self.session(first, [(40, 10)]), Self.session(30, [(90, 3)]), Self.session(7, [(last, 8)])])?.weightKilograms
        }
        #expect(lost(90, 32.5) == 7.5 && lost(89, 32.5) == nil && lost(90, 40) == nil && lost(90, 45) == nil)
        let first = Self.fact(.firstTime, [Self.session(90, [(40, 10), (35, 12)]), Self.session(7, [(60, 8)])])
        #expect(first?.weightKilograms == 40 && first?.repetitions == 10)
        #expect(Self.fact(.firstTime, [Self.session(89, [(40, 10)])]) == nil)
    }

    @Test("Ten tonnes or more, and none where the weight typed is not all of it")
    func lifetimeWeight() {
        let ten = [Self.session(7, [(100, 10), (nil, 8), (80, nil)]), Self.session(14, Array(repeating: (100, 10), count: 9))]
        #expect(Self.fact(.lifetimeWeight, ten)?.weightKilograms == 10_000)
        #expect(Self.fact(.lifetimeWeight, Array(ten.dropFirst())) == nil)
        #expect(!LiftHistoryFacts.facts(ten, now: Self.now, countsTonnes: false).contains { $0.knownKind == .lifetimeWeight })
    }

    @Test("What is news goes first, and the others take turns, so that no two days running begin with the same")
    func turns() {
        // Seven days apart for a year and more: a year ago is one of them each time.
        let kinds = (60...65).map { Self.facts(Self.weeks($0)).compactMap(\.knownKind) }
        let all: Set<LiftHistoryFact.Kind> = [.yearAgo, .lastTime, .bestSet, .firstTime, .lifetimeWeight]
        #expect(kinds.allSatisfy { Set($0) == all && $0.count == 5 })
        #expect(Set(kinds.prefix(5).compactMap(\.first)) == all && kinds[0] == kinds[5])
        // The very day a year ago, a round number and a rise all come before them.
        let days = (0..<9).map { Self.session(365 - $0 * 40, [(60 + Double($0) * 2.5, 8)]) }
        #expect(Self.facts(days).prefix(4).map(\.kind) == ["timesDone", "yearAgo", "longGap", "risingRun"])
    }
}
