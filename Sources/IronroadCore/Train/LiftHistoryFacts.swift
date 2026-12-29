import Foundation

/// One true thing the player's own record says of an exercise. The kind is
/// text, so an app that does not know a later one leaves it out.
public struct LiftHistoryFact: Codable, Sendable, Equatable {
    public enum Kind: String, CaseIterable, Sendable {
        /// Today is a round number of days it has been logged on: `count`.
        case timesDone
        /// The best set of a day a year ago, or `count` days from it.
        case yearAgo
        /// `count` days have gone since it was last logged.
        case longGap
        /// The day's best set has beaten the day before's `count` times running.
        case risingRun
        /// The day's best set has been below the day before's `count` times running.
        case fallingRun
        /// The best set of the last day.
        case lastTime
        /// The best set of all, and its day.
        case bestSet
        /// How much heavier the last day's heaviest set was than the first day's.
        case addedSinceFirst
        /// How much lighter it was.
        case lostSinceFirst
        /// The first day, and its best set.
        case firstTime
        /// Every weight times its repetitions.
        case lifetimeWeight
    }

    public let kind: String
    public let date: Date?
    public let weightKilograms: Double?
    public let repetitions: Double?
    public let count: Int?

    public init(_ kind: Kind, date: Date? = nil, weightKilograms: Double? = nil, repetitions: Double? = nil, count: Int? = nil) {
        self.kind = kind.rawValue
        self.date = date
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.count = count
    }

    public var knownKind: Kind? { Kind(rawValue: kind) }
}

/// The one rule for what a rest may say of the player's past, on the server and
/// on the phone. Of the exercise itself: its records are shared by every version
/// of the movement, and a dumbbell's rest would name a barbell's weight.
public enum LiftHistoryFacts {
    /// The zone every date of a lift is told in.
    static var calendar: Calendar { FadingNoticeCopy.london }

    /// In the order to say them, for a workout begun at `now`. `sessions` are all
    /// there have been of a lift whose weight is all there is to it. What is news
    /// goes first. The others are nearly always true, so they take turns: each day
    /// the lift is done, the next of them leads.
    public static func facts(_ sessions: [LiftSessionPayload], now: Date, countsTonnes: Bool = true) -> [LiftHistoryFact] {
        let today = calendar.startOfDay(for: now)
        let byDay = Dictionary(grouping: sessions) { calendar.startOfDay(for: $0.endedAt) }
        let days = byDay.keys.filter { $0 < today }.sorted().map { Day(start: $0, sessions: byDay[$0] ?? []) }
        guard let last = days.last else { return [] }
        // Already done today: the last time was then.
        let isFirstToday = byDay[today] == nil
        let year = yearAgo(days, today: today), isToTheDay = year?.count == 0
        let news: [LiftHistoryFact?] = [timesDone(days.count + 1), isToTheDay ? year : nil,
                                        isFirstToday ? longGap(since: last, today: today) : nil,
                                        run(.risingRun, days) { $0 > $1 }, run(.fallingRun, days) { $0 < $1 }]
        let standing: [LiftHistoryFact?] = [isToTheDay ? nil : year, isFirstToday ? lastTime(last) : nil, bestSet(days),
                                            sinceFirst(days, today: today), firstTime(days, today: today),
                                            countsTonnes ? lifetimeWeight(days) : nil]
        let others = standing.compactMap(\.self), turn = others.isEmpty ? 0 : days.count % others.count
        return news.compactMap(\.self) + others[turn...] + others[..<turn]
    }

    /// What last time's sets say by themselves, for a server that sends no more.
    static func facts(lastSets: [LoggedSet], doneAt: Date, now: Date) -> [LiftHistoryFact] {
        let today = calendar.startOfDay(for: now)
        let working = lastSets.filter { !$0.isWarmUp }
        let day = Day(start: calendar.startOfDay(for: doneAt), sets: working.map { ($0.weightKilograms, $0.repetitions.map(Double.init)) })
        return [yearAgo([day], today: today), longGap(since: day, today: today), lastTime(day)].compactMap(\.self)
    }

    private struct Day {
        typealias Lifted = (kilograms: Double, repetitions: Double, oneRepMax: Double)
        let start: Date
        /// Those with a weight, in the order they were lifted.
        let sets: [Lifted]
        /// By one-rep max, as the records have it. The first of equals.
        let best: Lifted?

        init(start: Date, sets: [(Double?, Double?)]) {
            self.start = start
            let lifted = sets.compactMap { kilograms, repetitions -> Lifted? in
                guard let kilograms, let repetitions, kilograms > 0,
                      let oneRepMax = LiftRecordRules.oneRepMax(weightKilograms: kilograms, repetitions: repetitions) else { return nil }
                return (kilograms, repetitions, oneRepMax)
            }
            self.sets = lifted
            best = lifted.max { $0.oneRepMax < $1.oneRepMax }
        }

        init(start: Date, sessions: [LiftSessionPayload]) {
            let inOrder = sessions.sorted { ($0.endedAt, $0.workoutID) < ($1.endedAt, $1.workoutID) }
            self.init(start: start, sets: inOrder.flatMap(\.sets).map { ($0.weightKilograms, $0.repetitions) })
        }
    }

    private static func days(from first: Date, to second: Date) -> Int { calendar.dateComponents([.day], from: first, to: second).day ?? 0 }

    private static func best(_ kind: LiftHistoryFact.Kind, of day: Day, count: Int? = nil) -> LiftHistoryFact? {
        day.best.map { LiftHistoryFact(kind, date: day.start, weightKilograms: $0.kilograms, repetitions: $0.repetitions, count: count) }
    }

    private static func timesDone(_ count: Int) -> LiftHistoryFact? {
        [10, 25, 50, 75].contains(count) || count >= 100 && count.isMultiple(of: 50) ? LiftHistoryFact(.timesDone, count: count) : nil
    }

    private static func yearAgo(_ all: [Day], today: Date) -> LiftHistoryFact? {
        guard let year = calendar.date(byAdding: .year, value: -1, to: today) else { return nil }
        let near = all.filter { $0.best != nil }.map { (day: $0, apart: abs(days(from: year, to: $0.start))) }.filter { $0.apart <= 3 }
        return near.min { $0.apart < $1.apart }.flatMap { best(.yearAgo, of: $0.day, count: $0.apart) }
    }

    private static func longGap(since last: Day, today: Date) -> LiftHistoryFact? {
        let gone = days(from: last.start, to: today)
        return gone >= 28 ? LiftHistoryFact(.longGap, count: gone) : nil
    }

    /// Up or down alike: three in a row or more is told.
    private static func run(_ kind: LiftHistoryFact.Kind, _ days: [Day], goesOn: (Double, Double) -> Bool) -> LiftHistoryFact? {
        var count = 0
        for (later, earlier) in zip(days.reversed(), days.reversed().dropFirst()) {
            guard let best = later.best, let before = earlier.best, goesOn(best.oneRepMax, before.oneRepMax) else { break }
            count += 1
        }
        return count >= 3 ? LiftHistoryFact(kind, count: count) : nil
    }

    private static func lastTime(_ last: Day) -> LiftHistoryFact? { best(.lastTime, of: last) }

    private static func bestSet(_ days: [Day]) -> LiftHistoryFact? {
        guard days.count >= 3 else { return nil }
        return days.filter { $0.best != nil }.max { $0.best!.oneRepMax < $1.best!.oneRepMax }.flatMap { best(.bestSet, of: $0) }
    }

    /// To the last time, for the best ever may be long lost. Lighter than the first day is told as heavier is.
    private static func sinceFirst(_ all: [Day], today: Date) -> LiftHistoryFact? {
        guard let first = all.first, days(from: first.start, to: today) >= 90, let began = first.sets.map(\.kilograms).max(),
              let now = all.last?.sets.map(\.kilograms).max(), !LiftRecordRules.agree(now, began) else { return nil }
        return LiftHistoryFact(now > began ? .addedSinceFirst : .lostSinceFirst, weightKilograms: abs(now - began))
    }

    private static func firstTime(_ all: [Day], today: Date) -> LiftHistoryFact? {
        guard let first = all.first, days(from: first.start, to: today) >= 90 else { return nil }
        return best(.firstTime, of: first)
    }

    private static func lifetimeWeight(_ days: [Day]) -> LiftHistoryFact? {
        let total = days.flatMap(\.sets).reduce(0) { $0 + $1.kilograms * $1.repetitions }
        return total.isFinite && total >= 10_000 ? LiftHistoryFact(.lifetimeWeight, weightKilograms: total) : nil
    }
}
