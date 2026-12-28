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
    /// Chooses the line for the rest just begun, or takes the old one away when
    /// there is none. What has been shown is remembered through an undo.
    public mutating func chooseRestLine(facts: [RestFact], timeZone: TimeZone) {
        restLine = nil
        guard let rest, rest.endsAt.timeIntervalSince(rest.startedAt) >= RestRoad.shortestRestWithLine,
              let next = (current?.block).flatMap(block) else { return }
        let shares = figures.exercises.first { $0.templateID == next.templateID }?.shares ?? []
        let largest = shares.map(\.share).max()
        let main = Set(shares.filter { $0.share == largest }.map(\.skill))
        let day = (startedAt.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: startedAt))) / 86_400
        restLine = RestLine.choose(note: next.notes, muscles: Skill.allCases.filter { main.contains($0.rawValue) }, facts: facts,
                                   shown: Set(linesShown ?? []), day: Int(day.rounded(.down)))
        if let restLine { linesShown = (linesShown ?? []) + [restLine.id] }
    }
}
