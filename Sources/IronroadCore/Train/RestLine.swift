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

extension LiveWorkout {
    /// What the player's own past has to say of an exercise at this rest, in the
    /// order to say it: the server's facts, or last time's sets when it sent none.
    func restHistory(of block: Block) -> [LiftHistoryFact] {
        // With no signal a routine starts from what was last read of it. Read on
        // another day, "last time" may be another time by now.
        guard LiftHistoryFacts.calendar.isDate(figures.player.instant, inSameDayAs: startedAt), unpriced?.contains(block.templateID) != true,
              let known = figures.exercises.first(where: { $0.templateID == block.templateID }), known.entryKind == .weighted else { return [] }
        let facts = known.marks?.history ?? known.lastDoneAt.map { LiftHistoryFacts.facts(lastSets: known.lastSets, doneAt: $0, now: startedAt) } ?? []
        let logged = blocks.filter { $0.templateID == block.templateID }.flatMap(\.rows).filter { $0.loggedAt != nil }
        // Today is one of its days once it has a set. That is worth the wait.
        if facts.first?.knownKind == .timesDone, !logged.contains(where: { !$0.set.isWarmUp }) { return [] }
        // With a set of it logged, the last time is today.
        return logged.isEmpty ? facts : facts.filter { $0.knownKind != .longGap }
    }

    /// Chooses the line for the rest just begun, or takes the old one away when
    /// there is none. What has been shown is remembered through an undo, so an
    /// exercise has one line of its past in a workout, and no two have the same
    /// words. `history` puts a fact in words, or gives none for one it cannot.
    public mutating func chooseRestLine(facts: [RestFact], timeZone: TimeZone, history: (LiftHistoryFact) -> String? = { _ in nil }) {
        restLine = nil
        guard let rest, rest.endsAt.timeIntervalSince(rest.startedAt) >= RestRoad.shortestRestWithLine,
              let next = (current?.block).flatMap(block) else { return }
        let shares = figures.exercises.first { $0.templateID == next.templateID }?.shares ?? []
        let largest = shares.map(\.share).max()
        let main = Set(shares.filter { $0.share == largest }.map(\.skill))
        let day = (startedAt.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: startedAt))) / 86_400
        let shown = Set(linesShown ?? [])
        let words = restHistory(of: next).compactMap(history).first { !shown.contains($0) }
        let past = words.map { [RestLine(id: "history:\(next.templateID)", kind: .history, text: $0)] } ?? []
        restLine = RestLine.choose(note: next.notes, history: past, muscles: Skill.allCases.filter { main.contains($0.rawValue) }, facts: facts,
                                   shown: shown, day: Int(day.rounded(.down)))
        guard let restLine else { return }
        linesShown = (linesShown ?? []) + (restLine.kind == .history ? [restLine.id, restLine.text] : [restLine.id])
    }
}
