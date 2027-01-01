import Foundation

/// The only evidence needed after the draft goes away. Never retain the
/// exercise notes, the name of the routine or the player's full history here.
public struct RookStory: Codable, Equatable, Sendable {
    fileprivate static let bench = "79D0BB3A"
    fileprivate static let tune = [5, 5, 5, 5, 4]
    fileprivate static let full = [5, 5, 5, 5, 5]

    fileprivate let started: Date
    fileprivate let draw: UInt8
    fileprivate let benchLoad: Double?
    fileprivate let yourFive: Bool
    fileprivate let hisFive: Bool

    public init?(_ workout: LiveWorkout) {
        guard workout.rookMatch?.accepted == true else { return nil }
        started = workout.startedAt
        draw = workout.id.uuid.12
        // Only make a claim about an exact five-set bench. No superseded
        // movement, missing set, changed load, drop set or extra working set.
        if let rows = Self.benchRows(workout), rows.allSatisfy({ $0.loggedAt != nil }),
           let weight = rows.first?.set.weightKilograms,
           let lifts = workout.rookLifts {
            let his = rows.compactMap { lifts[$0.id.uuidString] }
            if his.count == 5, his.allSatisfy({ $0.kilograms == weight }),
               [Self.tune, Self.full].contains(his.map(\.reps)) {
                benchLoad = weight
                yourFive = rows.compactMap { $0.set.repetitions } == Self.full
                hisFive = his.map(\.reps) == Self.full
                return
            }
        }
        benchLoad = nil
        yourFive = false
        hisFive = false
    }

    fileprivate static func benchRows(_ workout: LiveWorkout) -> [LiveWorkout.SetRow]? {
        let blocks = workout.blocks.filter { $0.templateID == bench }
        guard blocks.count == 1, let block = blocks.first else { return nil }
        let rows = block.rows.filter { !$0.set.isWarmUp }
        guard rows.count == 5, let kg = rows.first?.set.weightKilograms,
              kg > 0, kg <= LoggedWorkoutLimits.kilograms,
              rows.allSatisfy({ $0.set.kind == "normal" && $0.set.weightKilograms == kg }) else { return nil }
        return rows
    }
}

public enum RookReply: String, Codable, Equatable, Sendable {
    case spare, hum, wellPlayed, sing

    public var title: String {
        switch self {
        case .spare: "Spare him"
        case .hum: "Hum it back"
        case .wellPlayed: "Well played"
        case .sing: "Sing it together"
        }
    }
}

public struct RookLine: Codable, Equatable, Sendable {
    public enum Scene: String, Codable, Sendable { case offer, payback, encore }
    public let workoutID: String
    public let scene: Scene
    public let headline: String
    public let detail: String
    public let replies: [RookReply]
    /// Only the encore gets the five-set strip at the inn.
    public let benchKilograms: Double?
    public var text: String { headline + " " + detail }

    fileprivate enum Beat: String, Codable, Sendable {
        case tune, notebook, ink, duet, spared, hummed, applause, payback, encore, tie, narrow, beaten, won
        case star, spider
        case sign, painter, chalk, weather, gossip
    }
    fileprivate let beat: Beat

    /// The gap belongs to this exchange, even after its first visit leaves the archive.
    public fileprivate(set) var daysSincePayback: Int?
    public var isStoryResult: Bool { beat == .payback || beat == .encore }
}

/// One small value per player. A session's independent UUID bytes choose
/// quiet visits and lines. Re-opening a result never rerolls a conversation.
public struct RookVoice: Codable, Equatable, Sendable {
    /// A finish prompt is a separate decision from an encounter or its result.
    var finishAsideID: UUID?

    /// Keep only the facts needed for the next meeting. In particular, a
    /// custom exercise title and the player's notes stay out of the voice file.
    private struct Star: Codable, Equatable, Sendable {
        let templateID: String
        let rival: String
        let lift: RookLift

        func stillApplies(to workout: LiveWorkout, row: LiveWorkout.RowReference, since started: Date) -> Bool {
            guard rival == workout.rookName, workout.block(row.block)?.templateID == templateID,
                  workout.row(row)?.set.weightKilograms == lift.kilograms,
                  let figures = workout.rookMatch?.figures.exercises.first(where: { $0.templateID == templateID }),
                  let date = figures.lastDoneAt, date >= started.addingTimeInterval(-1), date < workout.startedAt else { return false }
            return figures.lastSets.contains {
                $0.kind == "normal" && $0.weightKilograms == lift.kilograms && $0.repetitions == lift.reps
            }
        }
    }

    private struct Visit: Codable, Equatable, Sendable {
        let id: String
        let started: Date
        var offer: RookLine?
        var result: RookLine?
        var finished = false
        var reply: RookReply?
        var tuneLoad: Double?
        var star: Star?
        // Older visits can still be replayed. Only a known rival gets to
        // carry a story into another workout.
        var rival: String?
        var outcome: RookScorebookEntry.Outcome?
        var speaker: String? { rival ?? star?.rival }
    }

    private var visits: [Visit] = []
    private var lastFinish: Visit? { visits.last { $0.finished } }
    public var lastWorkoutID: String? { lastFinish?.id }
    public var lastReply: RookReply? { lastFinish?.reply }

    public init() {}

    private mutating func save(_ visit: Visit) {
        visits.removeAll { $0.id == visit.id }
        visits.append(visit)
        visits.sort { $0.started < $1.started }
        visits = Array(visits.suffix(12))
    }

    private func history(with rival: String, before date: Date) -> [Visit] {
        visits.filter { $0.speaker == rival && $0.started < date }
    }

    private func recent(_ beat: RookLine.Beat, in visits: [Visit]) -> Bool {
        visits.suffix(4).contains { $0.offer?.beat == beat || $0.result?.beat == beat }
    }

    /// The book includes results earned on other devices. Its newest
    /// settlement supersedes earlier local history, including duplicates.
    private func recentBouts(_ profile: RivalProfile?, for workout: LiveWorkout,
                             history: [Visit]) -> [RookScorebookEntry.Outcome?] {
        var book: [RookScorebookEntry] = []
        if let profile, profile.settings.state == .active, profile.settings.name == workout.rookName,
           let match = workout.rivalMatch, profile.match == match,
           let collection = profile.keepsakes, collection.owned.contains(.missingPage),
           let scores = collection.scores {
            book = Array(scores.lazy.filter {
                $0.playedAt < workout.startedAt && [.practice, .gear, .kinetics].contains($0.mode)
            }.prefix(3))
        }
        let cutoff = book.first?.playedAt ?? .distantPast
        let local = history.reversed().filter { $0.finished && $0.started > cutoff }.map(\.outcome)
        return Array((local + book.map { Optional($0.outcome) }).prefix(3))
    }

    public mutating func offer(for workout: LiveWorkout, previewWager: Bool = false, profile: RivalProfile? = nil) -> RookLine? {
        let invitation: RookInvitation
        let row: LiveWorkout.RowReference
        if previewWager {
            // A quote precedes even the warm-up. Use the player's first agreed
            // working row, without advancing to it or reading any opponent roll.
            guard let offer = workout.rookWagerInvitation, let slot = workout.rookMatch?.scheduled?.first,
                  let block = workout.blocks.first(where: { $0.rows.contains { $0.id == slot.row } }) else { return nil }
            invitation = offer
            row = .init(block: block.id, row: slot.row)
        } else {
            guard let current = workout.current, let offer = workout.rookInvitation(at: current) else { return nil }
            invitation = offer
            row = current
        }
        let id = LoggedWorkouts.workoutID(for: workout.id.uuidString.lowercased())
        if let previous = visits.first(where: { $0.id == id }) {
            return previous.speaker == nil || previous.speaker == workout.rookName ? previous.offer : nil
        }
        let past = history(with: workout.rookName, before: workout.startedAt)
        let last = past.last { $0.finished }
        var visit = Visit(id: id, started: workout.startedAt, rival: workout.rookName)
        let draw = workout.id.uuid.13
        func line(_ beat: RookLine.Beat, _ headline: String, _ detail: String) -> RookLine {
            RookLine(workoutID: id, scene: .offer, headline: headline, detail: detail,
                     replies: [], benchKilograms: nil, beat: beat)
        }
        let bouts = recentBouts(profile, for: workout, history: past)
        if draw < 180, last?.result?.beat == .painter, !past.contains(where: { $0.offer?.beat == .chalk }) {
            visit.offer = line(.chalk, "The innkeeper’s sacked the signwriter.",
                               "He’s bought a blackboard and a stick of chalk.")
        } else if draw < 180, bouts.count == 3, bouts.allSatisfy({ $0 == .won }),
                  !past.contains(where: { $0.offer?.beat == .weather }) {
            visit.offer = line(.weather, "I’ve stopped mentioning you at the inn.",
                               "We talk about the weather now.")
        } else if draw < 90, !past.contains(where: { $0.offer?.beat == .tune }),
           let weight = tuneWeight(workout, block: row.block) {
            visit.tuneLoad = weight
            visit.offer = line(.tune, "Five, five, five, five… four.",
                               "Sorry. I’ve had your last bench session stuck in my head all week.")
        } else if draw < 180, !recent(.spider, in: past), let last, let star = last.star,
                  star.stillApplies(to: workout, row: row, since: last.started) {
            visit.offer = line(.spider, "That star I drew by your \(Self.kg(star.lift.kilograms)) × \(star.lift.reps)?",
                               "The lads at the inn reckon it’s a spider.")
        } else if draw < 180 {
            let lift = "\(Self.kg(invitation.last.kilograms)) × \(invitation.last.reps)"
            switch last?.reply {
            case .hum where !recent(.hummed, in: past):
                visit.offer = line(.hummed, "I heard you humming.", "Even with both hands over my ears. Shall we go again?")
            case .spare where !recent(.spared, in: past):
                visit.offer = line(.spared, "You kept my secret.", "So I’ve told the lads your last set is classified.")
            case .sing where !recent(.duet, in: past):
                visit.offer = line(.duet, "The innkeeper sent a note.", "We can come back. Separately.")
            case .wellPlayed where !recent(.applause, in: past):
                visit.offer = line(.applause, "You said ‘well played’.", "I’ve written it in the margin. In ink.")
            default:
                if draw < 90, !past.contains(where: { $0.offer?.beat == .sign }),
                   let outcome = bouts.first ?? nil {
                    switch outcome {
                    case .won:
                        visit.offer = line(.sign, "Your win’s up at the inn.", "Your name in gold, right above my usual seat.")
                    case .lost:
                        visit.offer = line(.sign, "My win’s up at the inn.", "The signwriter ran out of gold leaf.")
                    case .draw:
                        visit.offer = line(.sign, "That draw’s up at the inn.", "Two names on one sign. Mine’s a shade taller.")
                    }
                } else if draw.isMultiple(of: 2), !recent(.notebook, in: past) {
                    visit.offer = line(.notebook, "\(lift) last time.", "I’ve left room underneath for my victory speech.")
                } else if !recent(.ink, in: past) {
                    visit.offer = line(.ink, "Is that a new pen?", "You’ll want it handy. There’s a \(lift) in here to beat.")
                }
            }
        }
        save(visit)
        return visit.offer
    }

    private func tuneWeight(_ workout: LiveWorkout, block: UUID) -> Double? {
        guard workout.block(block)?.templateID == RookStory.bench,
              let rows = RookStory.benchRows(workout), let weight = rows.first?.set.weightKilograms,
              let match = workout.rookMatch, rows.allSatisfy({ match.previous[$0.id.uuidString] != nil }),
              let known = match.figures.exercises.first(where: { $0.templateID == RookStory.bench }),
              let last = known.lastDoneAt, (6.0..<10.0).contains(workout.startedAt.timeIntervalSince(last) / 86_400)
        else { return nil }
        let sets = known.lastSets.filter { !$0.isWarmUp }
        guard sets.count == 5, sets.allSatisfy({ $0.kind == "normal" && $0.weightKilograms == weight }),
              sets.compactMap(\.repetitions) == RookStory.tune else { return nil }
        return weight
    }

    /// Invoke only after personal XP and forging. No transfer is inferred
    /// from the score. A plain match can earn a joke but never a coin.
    public mutating func afterForge(_ summary: WorkoutFinishSummary) -> RookLine? {
        guard let score = summary.rook, score.count > 0, score.you >= 0, score.rook >= 0,
              (summary.rookWagerID == nil) == (score.transfer == nil),
              let story = summary.rookStory else { return nil }
        let id = summary.workoutID
        var visit = visits.first { $0.id == id } ?? Visit(id: id, started: story.started)
        guard visit.speaker == nil || visit.speaker == score.rookName else { return nil }
        if visit.finished {
            guard let line = visit.result, visit.reply != nil else { return visit.result }
            return RookLine(workoutID: id, scene: line.scene, headline: line.headline, detail: line.detail,
                            replies: [], benchKilograms: line.benchKilograms, beat: line.beat,
                            daysSincePayback: line.daysSincePayback)
        }
        let past = history(with: score.rookName, before: story.started)
        let outcome: RookScorebookEntry.Outcome = score.you == score.rook ? .draw : score.you > score.rook ? .won : .lost
        visit.finished = true
        visit.rival = score.rookName
        visit.outcome = outcome
        func line(_ beat: RookLine.Beat, _ scene: RookLine.Scene, _ headline: String, _ detail: String,
                  replies: [RookReply] = [], kg: Double? = nil) -> RookLine {
            RookLine(workoutID: id, scene: scene, headline: headline, detail: detail,
                     replies: replies, benchKilograms: kg, beat: beat)
        }
        if let kg = story.benchLoad, story.yourFive, !story.hisFive, score.you > score.rook,
           visit.offer?.beat == .tune, visit.tuneLoad == kg {
            let first: String
            if let amount = score.transfer, amount > 0 {
                let value = amount == 6 ? "six" : String(amount)
                first = "Take your \(value) \(amount == 1 ? "Kinetic" : "Kinetics")."
            } else {
                first = "You got all twenty-five."
            }
            visit.result = line(.payback, .payback, "Yes, I got four on the last set.",
                                first + "\nDon’t you dare start humming.", replies: [.spare, .hum])
        } else if visit.offer?.beat == .weather {
            switch outcome {
            case .won:
                visit.result = line(.gossip, .payback, "They’ve started asking about you anyway.", "Even the cook.")
            case .lost:
                visit.result = line(.gossip, .encore, "I’ve got news for the inn.", "The weather can wait.")
            case .draw:
                visit.result = line(.gossip, .offer, "A draw.", "I’ll lead with the weather.")
            }
        } else if visit.offer?.beat == .sign {
            switch outcome {
            case .won:
                visit.result = line(.painter, .payback, "Your name gets the gold.", "I’ve been handed a ladder and a brush.")
            case .lost:
                visit.result = line(.painter, .encore, "My name in gold!", "I’m paying the painter by the inch.")
            case .draw:
                visit.result = line(.painter, .offer, "A draw.", "Two names. The painter’s doubled his fee.")
            }
        } else if let kg = story.benchLoad, story.hisFive,
                  !past.contains(where: { $0.result?.beat == .encore }),
                  let prior = past.last(where: { $0.result?.beat == .payback && $0.tuneLoad == kg && $0.reply != nil }),
                  story.started.timeIntervalSince(prior.started) >= 86_400 {
            let first = prior.reply == .hum ? "I’ve changed the ending." : "Remember that last set?"
            visit.result = line(.encore, .encore, first + "\nAll twenty-five at \(Self.kg(kg)).",
                                "I was going to tell you first.\nBut the pub was on the way.",
                                replies: [.wellPlayed, .sing], kg: kg)
            visit.result?.daysSincePayback = Int(exactly: (story.started.timeIntervalSince(prior.started) / 86_400).rounded(.down))
        } else if story.draw < 180, !recent(.star, in: past), let lift = summary.improvedLift {
            visit.star = Star(templateID: lift.templateID, rival: score.rookName,
                              lift: RookLift(kilograms: lift.kilograms, reps: lift.reps))
            visit.result = line(.star, .offer, "\(Self.kg(lift.kilograms)) × \(lift.reps).",
                                "I’ve put a star by that set. Don’t get used to it.")
        } else if story.draw < 180 {
            if score.you == score.rook, !recent(.tie, in: past) {
                visit.result = line(.tie, .offer, "Exactly level.", "I suppose we’ll have to share the applause.")
            } else if score.you > score.rook {
                let margin = score.you - score.rook
                if margin < 250, !recent(.narrow, in: past) {
                    visit.result = line(.narrow, .payback, "\(XPFormat.whole(margin)) XP.", "Could you tell them it was close? I’m staying here.")
                } else if !recent(.beaten, in: past) {
                    visit.result = line(.beaten, .payback, "I concede.", "I said it once. You’ll have to get the smith to swear he heard it.")
                }
            } else if score.rook > score.you, !recent(.won, in: past) {
                visit.result = line(.won, .encore, "One for me.", "I’ll keep it quiet. How far does the sound carry from here?")
            }
        }
        save(visit)
        return visit.result
    }

    @discardableResult
    public mutating func reply(_ reply: RookReply, to line: RookLine) -> Bool {
        guard line.replies.contains(reply), let index = visits.firstIndex(where: { $0.id == line.workoutID }),
              visits[index].result == line, visits[index].reply == nil else { return false }
        visits[index].reply = reply
        return true
    }

    private static func kg(_ value: Double) -> String {
        (Int(exactly: value).map(String.init) ?? String(value)) + " kg"
    }
}
