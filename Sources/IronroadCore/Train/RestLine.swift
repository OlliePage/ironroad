import Foundation

/// The one line on the strip across the rest road.
public struct RestLine: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case note, history, fact }

    public let id: String
    public let kind: Kind
    public let text: String

    public init(id: String, kind: Kind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }

    /// The first that fits and has not been shown in this workout: the player's
    /// own note, a line from their history, a fact about a main muscle, then a
    /// fact that suits any. `day` moves on where the facts begin, or the same
    /// few would greet every session.
    public static func choose(note: String?, history: [RestLine] = [], muscles: [Skill], facts: [RestFact],
                              shown: Set<String>, day: Int) -> RestLine? {
        let note = (note ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let own = note.isEmpty ? [] : [RestLine(id: "note:\(note)", kind: .note, text: note)]
        let groups: [Skill?] = muscles + [nil]
        let suited = groups.flatMap { muscle -> [RestLine] in
            let group = facts.filter { $0.muscle == muscle }
            return group.indices.map { index in
                let fact = group[(index + abs(day)) % group.count]
                return RestLine(id: fact.id, kind: .fact, text: fact.text)
            }
        }
        return (own + history + suited).first { !shown.contains($0.id) }
    }
}

/// What the player's own past has to say of the exercise that comes next. Only
/// what the workout already holds: last time's sets, and their day.
public enum RestHistory: Equatable, Sendable {
    /// The best set of last time, which was a year ago today or within three days of it.
    case yearAgo(LoggedSet, isToday: Bool)
    /// It has not been done for four weeks or more.
    case longGap(days: Int)
    /// The best set of last time.
    case lastTime(LoggedSet)
}

extension LiveWorkout {
    /// Only for a lift whose weight is all there is to it. The lift's records are
    /// not said: every version of a movement shares them, and a dumbbell's rest
    /// would name a barbell's weight.
    func restHistory(of block: Block, timeZone: TimeZone) -> RestHistory? {
        guard let known = figures.exercises.first(where: { $0.templateID == block.templateID }), known.entryKind == .weighted,
              let doneAt = known.lastDoneAt else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: startedAt), day = calendar.startOfDay(for: doneAt)
        func days(from first: Date, to second: Date) -> Int { calendar.dateComponents([.day], from: first, to: second).day ?? 0 }
        let best = known.lastSets.compactMap { set -> (set: LoggedSet, figure: Double)? in
            guard !set.isWarmUp, let kilograms = set.weightKilograms, let count = set.repetitions,
                  let figure = LiftRecordRules.oneRepMax(weightKilograms: kilograms, repetitions: Double(count)) else { return nil }
            return (set, figure)
        }.max { $0.figure < $1.figure }?.set
        if let best, let year = calendar.date(byAdding: .year, value: -1, to: today) {
            let apart = abs(days(from: year, to: day))
            if apart <= 3 { return .yearAgo(best, isToday: apart == 0) }
        }
        let gone = days(from: day, to: today)
        // With a set of it logged, the last time is today.
        if gone >= 28, !blocks.contains(where: { $0.templateID == block.templateID && $0.loggedCount > 0 }) { return .longGap(days: gone) }
        return best.map(RestHistory.lastTime)
    }

    /// Chooses the line for the rest just begun, or takes the old one away when
    /// there is none. What has been shown is remembered through an undo, so an
    /// exercise has one line of its past in a workout. `history` puts it in words.
    public mutating func chooseRestLine(facts: [RestFact], timeZone: TimeZone, history: (RestHistory) -> String? = { _ in nil }) {
        restLine = nil
        guard let rest, rest.endsAt.timeIntervalSince(rest.startedAt) >= RestRoad.shortestRestWithLine,
              let next = (current?.block).flatMap(block) else { return }
        let shares = figures.exercises.first { $0.templateID == next.templateID }?.shares ?? []
        let largest = shares.map(\.share).max()
        let main = Set(shares.filter { $0.share == largest }.map(\.skill))
        let day = (startedAt.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: startedAt))) / 86_400
        let past = restHistory(of: next, timeZone: timeZone).flatMap(history)
            .map { [RestLine(id: "history:\(next.templateID)", kind: .history, text: $0)] } ?? []
        restLine = RestLine.choose(note: next.notes, history: past, muscles: Skill.allCases.filter { main.contains($0.rawValue) }, facts: facts,
                                   shown: Set(linesShown ?? []), day: Int(day.rounded(.down)))
        if let restLine { linesShown = (linesShown ?? []) + [restLine.id] }
    }
}
