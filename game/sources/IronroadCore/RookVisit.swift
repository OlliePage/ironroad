import Foundation

public struct RookVisitReply: Codable, Equatable, Sendable {
    public let id: Int64
    public let stretch: Bool

    public init(id: Int64, stretch: Bool) {
        self.id = id
        self.stretch = stretch
    }
}

/// The ordinary client proof path can never complete a rival match.
struct RookMatchTemplate: RandomEventTemplate {
    let id = RandomEventTemplateID.rookMatch
    let path = RandomEventJudgingPath.serverTrace
    func chooseSkills(stream: inout SeededStream, visitor: RandomEventVisitor, context: RandomEventContext,
                      rules: RandomEventRules) -> [Skill]? { nil }
    func parameters(skills: [Skill], targetLevel: Int, context: RandomEventContext,
                    rules: RandomEventRules) -> RandomEventParameters? { nil }
    func conditionText(params: RandomEventParameters) -> String { "Beat your rival." }
}

/// Only the public scorecard goes to devices. The server keeps the reference
/// scoring figures separately, and prices both sides against that same instant.
public struct RookVisit: Codable, Sendable, Equatable {
    public enum Scene: String, Codable, Sendable { case road, yard, inn }

    public struct Race: Codable, Sendable, Equatable {
        public let kind: ActivityType
        public let metres, seconds: Int
        public init(kind: ActivityType, metres: Int, seconds: Int) {
            self.kind = kind
            self.metres = metres
            self.seconds = seconds
        }
        var time: String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
    }

    public struct Round: Codable, Sendable, Equatable {
        public let kilograms: Double
        public let reps, roll, sides, xp: Int
        public init(kilograms: Double, reps: Int, roll: Int, sides: Int, xp: Int) {
            self.kilograms = kilograms
            self.reps = reps
            self.roll = roll
            self.sides = sides
            self.xp = xp
        }
    }

    public let name: String
    public let race: Race?
    public let templateID, lift: String?
    public let rounds: [Round]
    public let usual: Int
    private let callback: String?
    public private(set) var repliedAt: Date?
    public private(set) var stretch = false
    public private(set) var scores: [Int] = []
    public private(set) var attempt: Race?

    public init(name: String, race: Race) {
        self.name = name
        self.race = race
        templateID = nil
        lift = nil
        rounds = []
        usual = 0
        callback = nil
    }

    public init(name: String, templateID: String, lift: String, rounds: [Round], usual: Int, callback: String?) {
        self.name = name
        self.templateID = templateID
        self.lift = lift
        self.rounds = rounds
        self.usual = usual
        self.callback = callback
        race = nil
    }

    public var scene: Scene { race != nil ? .road : callback == nil ? .yard : .inn }
    public var needsReply: Bool { scene == .inn && repliedAt == nil }
    public var title: String {
        switch scene {
        case .road: "First to the arch"
        case .yard: "Elbows down"
        case .inn: "The last word"
        }
    }
    public var quote: String {
        if let callback { return callback }
        return race == nil ? "Pick a hand. I’ve got excuses for both." : "I’ll wait for you under the left flag."
    }
    public var winLine: String {
        switch scene {
        case .road: "Wrong flag. I was waiting under the other one."
        case .yard: "“Best of five?” The smith shakes his head."
        case .inn: "The innkeeper hands you the pen."
        }
    }
    public var farewellLine: String {
        switch scene {
        case .road: "I’ll take the lamp. It gets dark on the way home."
        case .yard: "The smith hands me the lamp. With both hands."
        case .inn: "I’ll read out every last number. No need to rush."
        }
    }
    public var theirTotal: Int { rounds.reduce(0) { $0 + $1.xp } }
    private var stretchTarget: Int { max(theirTotal + 1, (usual * 105 + 99) / 100) }
    public var stretchText: String { "Reach \(stretchTarget) XP. That beats \(name) and adds at least 5% to your \(usual) XP." }
    public var target: Int {
        if let race { return race.metres }
        return scene == .yard ? 2 : stretch ? stretchTarget : theirTotal + 1
    }
    public var task: String {
        if let race {
            let verb = race.kind == .walking ? "Walk" : race.kind == .cycling ? "Ride" : "Run"
            return "\(verb) \(race.metres) m in under \(race.time) in one outing."
        }
        let terms = scene == .yard ? "Win two on match XP." : "Reach \(target) match XP to beat \(theirTotal)."
        return "\(lift ?? "") · First three working sets in one workout. \(terms)"
    }
    public var progress: Int {
        if let attempt { return attempt.metres }
        if scene == .inn { return scores.reduce(0, +) }
        return zip(scores, rounds).filter { $0 > $1.xp }.count
    }
    public var won: Bool {
        if let race, let attempt { return attempt.metres >= race.metres && attempt.seconds < race.seconds }
        return scene != .road && scores.count == 3 && progress >= target
    }
    public var resultLine: String {
        if let attempt { return "\(attempt.metres) m in \(attempt.time)" }
        guard !scores.isEmpty else { return "No attempt yet." }
        if scene == .inn { return "You \(progress) · \(name) \(theirTotal) XP" }
        let lost = zip(scores, rounds).filter { $0 < $1.xp }.count
        return "You \(progress) · \(name) \(lost)"
    }
    public var roundLines: [String] {
        rounds.enumerated().map { i, mark in
            let load = String(format: "%g", mark.kilograms)
            let yours = scores.indices.contains(i) ? " · You \(scores[i]) XP" : ""
            return "\(i + 1). \(load) kg × \(mark.reps) · \(mark.roll)/\(mark.sides) · \(mark.xp) XP\(yours)"
        }
    }

    public mutating func reply(stretch: Bool, at date: Date) {
        guard needsReply else { return }
        self.stretch = stretch
        repliedAt = date
    }

    /// A fresh sitting replaces the card. Never combine sets across attempts.
    @discardableResult
    public mutating func record(_ effort: Race) -> Bool {
        guard !won, let race, effort.kind == race.kind, effort.metres > 0, effort.seconds > 0 else { return false }
        attempt = effort
        return true
    }

    @discardableResult
    public mutating func record(_ lifts: [RookLift], using figures: TrainFiguresPayload) -> Bool {
        guard !won, !needsReply, let templateID, lifts.count >= 3, let scorer = LiveWorkoutScorer(figures) else { return false }
        let marks = lifts.prefix(3).compactMap { Self.score($0, id: templateID, scorer: scorer) }
        guard marks.count == 3 else { return false }
        scores = marks
        return true
    }

    private static func score(_ lift: RookLift, id: String, scorer: LiveWorkoutScorer) -> Int? {
        guard lift.kilograms >= 0.5, lift.kilograms <= LoggedWorkoutLimits.kilograms,
              (1...50).contains(lift.reps) else { return nil }
        let set = LoggedSet(kind: "normal", weightKilograms: lift.kilograms, repetitions: lift.reps)
        return try? scorer.rivalXP([(id, set)])
    }

    public static func yard(settings: RivalSettings, figures: TrainFiguresPayload, baseline: [RookLift],
                            stream: inout SeededStream) -> RookVisit? {
        guard let exercise = figures.exercises.first, let scorer = LiveWorkoutScorer(figures),
              baseline.count == 3 else { return nil }
        let id = exercise.templateID
        var rounds = [Round]()
        var usual = 0
        for last in baseline {
            let faces = RivalRoll.faces(last: last, maximum: LoggedWorkoutLimits.kilograms) {
                score($0, id: id, scorer: scorer)
            }
            guard !faces.isEmpty, let xp = score(last, id: id, scorer: scorer) else { return nil }
            usual += xp
            let first = stream.draw(0, faces.count - 1), second = stream.draw(0, faces.count - 1)
            let index: Int
            switch settings.difficulty {
            case .easy: index = stream.passes(percent: 50) ? min(first, second) : first
            case .normal: index = stream.passes(percent: 25) ? max(first, second) : first
            case .hardcore: index = max(first, second)
            }
            let face = faces[index]
            rounds.append(.init(kilograms: face.lift.kilograms, reps: face.lift.reps, roll: index + 1,
                                sides: faces.count, xp: face.xp))
        }
        return RookVisit(name: settings.name, templateID: id, lift: exercise.title, rounds: rounds, usual: usual, callback: nil)
    }

    public func rematch(name: String) -> RookVisit? {
        guard scene == .yard, scores.count == 3, rounds.count == 3, let templateID, let lift else { return nil }
        let lead = rounds[1].xp - scores[1]
        let line = lead > 0 && won ? "\(lead) XP clear on set two. The rest of the page got wet."
            : "I scored \(theirTotal) XP. Funny how the ink stops just before your total."
        return RookVisit(name: name, templateID: templateID, lift: lift, rounds: rounds, usual: usual, callback: line)
    }
}
