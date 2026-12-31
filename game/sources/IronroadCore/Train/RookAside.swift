import Foundation

public enum RookMood: Equatable, Sendable {
    case neutral, smug, impressed, amused, frustrated, defeated
}

/// A passing comment on a committed lift. No scores, payout estimates, personal
/// notes or workout actions cross the boundary into the voice.
public struct RookAside: Equatable, Sendable {
    public enum Beat: Equatable, Sendable {
        case inn, pots, escape, record, improved, ahead, behind, level
    }

    public let workoutID: UUID
    public let row: LiveWorkout.RowReference
    public let loggedAt: Date
    public let isLastSet: Bool
    public let beat: Beat
    public let mood: RookMood
    public private(set) var line: String
    public private(set) var recallsSeason = false
    public var isPayoff: Bool { beat == .pots || beat == .escape }

    private let lift: RookLift
    private let successor: LiveWorkout.RowReference?

    /// Only the opening working set can borrow a line from the book. The
    /// same draft gets the same chance and choice each time the road opens.
    public func recalling(_ profile: RivalProfile?, in workout: LiveWorkout) -> RookAside {
        guard beat == .ahead || beat == .behind || beat == .level,
              workoutID == workout.id, workoutID.uuid.0.isMultiple(of: 2),
              workout.newestLogged == row, workout.row(row)?.loggedAt == loggedAt,
              workout.blocks.allSatisfy({ $0.workingSetsDone == ($0.id == row.block ? 1 : 0) }),
              workout.rookWagerID == nil, workout.rookAgreement == nil, !workout.rookGearLocked,
              workout.pendingRookDecision == nil, workout.pendingGearDecision == nil,
              workout.rookLift(row) != nil,
              let profile, profile.settings.state == .active, profile.settings.name == workout.rookName,
              profile.match == workout.rivalMatch, let collection = profile.keepsakes else { return self }
        let lines = collection.memories(before: workout.startedAt)
        guard !lines.isEmpty else { return self }
        var recalled = self
        recalled.line = lines[Int(workoutID.uuid.1) % lines.count]
        recalled.recallsSeason = true
        return recalled
    }

    /// Pass the opening only if the player saw it. A last set may have no
    /// rest at all, or a rest belonging to the next exercise.
    public static func latest(in workout: LiveWorkout, heard: Self? = nil) -> Self? {
        guard workout.reopened == nil,
              workout.pendingRookDecision == nil, workout.pendingGearDecision == nil,
              let ref = workout.newestLogged, let block = workout.block(ref.block),
              let row = workout.row(ref), let at = row.loggedAt,
              row.target?.kind == "normal", row.set.kind == "normal",
              let kg = row.set.weightKilograms, kg > 0, let reps = row.set.repetitions,
              reps >= (row.target?.repetitions ?? 1) else { return nil }

        let hidden = workout.rookWagerID != nil || workout.rookGearLocked || workout.rookAgreement != nil
        let opponent = hidden ? nil : workout.rookLift(ref)
        let match = workout.rookMatch
        if let schedule = match?.scheduled {
            guard schedule.contains(.init(templateID: block.templateID, row: ref.row)) else { return nil }
        }
        let previous = match?.previous[ref.row.uuidString]
        guard opponent != nil || (match?.accepted == true && previous != nil) else { return nil }

        let lift = RookLift(kilograms: kg, reps: reps)
        func say(_ beat: Beat, _ mood: RookMood, _ line: String) -> Self {
            Self(workoutID: workout.id, row: ref, loggedAt: at, isLastSet: block.isFinished,
                 beat: beat, mood: mood, line: line, lift: lift, successor: workout.current)
        }

        // Only a visible opponent can be compared. The player’s own history
        // stays available in a sealed match, independent of the opponent.
        let margin = hidden ? nil : workout.repsAheadOfRook(ref)
        if !hidden, let heard, heard.beat == .inn, heard.workoutID == workout.id,
           heard.successor == ref, heard.loggedAt < at, heard.lift.kilograms == kg,
           let opening = workout.row(heard.row), opening.loggedAt == heard.loggedAt,
           opening.set.kind == "normal", opening.set.weightKilograms == kg,
           opening.set.repetitions == heard.lift.reps {
            if reps >= heard.lift.reps {
                return say(.pots, .defeated, "I told them you couldn’t do it twice. I’m washing pots till Friday.")
            }
            if margin == 0 {
                return say(.escape, .amused, "A draw. I might just get away with it.")
            }
        }

        let fresh = LiftHistoryFacts.calendar.isDate(workout.figures.player.instant, inSameDayAs: workout.startedAt)
            && workout.unpriced?.contains(block.templateID) != true
        let baselineDay = match?.figures.player.instant ?? workout.figures.player.instant
        let improved = fresh && LiftHistoryFacts.calendar.isDate(baselineDay, inSameDayAs: workout.startedAt)
            && previous.map { $0.kilograms == kg && reps > $0.reps } == true
        if improved, !hidden, let next = workout.current, next.block == block.id,
           block.loggedCount == block.rows.count - 1, block.rows.last?.id == next.row,
           let following = workout.row(next), following.target?.kind == "normal",
           following.set.kind == "normal", following.set.weightKilograms == kg,
           workout.rookLift(next) != nil {
            let words = ["Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"]
            let count = words.indices.contains(reps) ? words[reps] : String(reps)
            return say(.inn, .frustrated, "\(count). I really should’ve kept my mouth shut at the inn.")
        }
        if fresh, !LiveRecords(workout).hits(for: row.id).isEmpty {
            return say(.record, .impressed, "A personal best. I’m glad I saw that.")
        }
        if improved, let previous {
            return say(.improved, .impressed, "\(previous.reps) last time. \(reps) today. That’s going in ink.")
        }

        // Ordinary banter gets one opportunity per lift. Never fill every rest.
        guard block.workingSetsDone == 1, let margin else { return nil }
        switch margin {
        case 1...: return say(.ahead, .defeated, "That set’s yours. There goes my victory speech.")
        case 0: return say(.level, .neutral, "All square on that one. Half the applause each.")
        case -1: return say(.behind, .smug, "Mine by a rep. I’ll be unbearable at supper.")
        default: return nil
        }
    }
}

private extension RookCollection {
    /// Ownership survives a change of holder. Only the server's Knot state
    /// says who wears it, and only the Missing Page opens the scorebook.
    func memories(before start: Date) -> [String] {
        var lines: [String] = []
        if owned.contains(.plumKnot), let plumKnot {
            switch plumKnot {
            case .active: lines.append("You’ve got the Plum Knot. My arm looks bare.")
            case .resting: lines.append("A draw and you kept the Plum Knot. Clever.")
            case .rival: lines.append("I’m wearing the Plum Knot. I’ve rolled both sleeves up.")
            }
        }
        if owned.contains(.lastLaugh) {
            lines.append("You got the Last Laugh. I’m still working on the joke.")
        }
        guard owned.contains(.missingPage) else { return lines }
        lines.append("The Missing Page is back. I blame the bookbinder.")
        // Newest first. A row can have a verdict without times, and a
        // stretch at the inn can require more than beating the rival's XP.
        guard let scores, let last = scores.first, last.playedAt < start else { return lines }
        let event = switch last.mode {
        case .kinetics: "Kinetics wager"
        case .practice: "practice match"
        default: last.mode.title.lowercased()
        }
        switch last.outcome {
        case .won: lines.append("You won the \(event). Took me ages to write that.")
        case .lost: lines.append("I won the \(event). Looks even better in gold ink.")
        case .draw: lines.append("We drew the \(event). I’ve ordered half a medal.")
        }
        if let prior = scores.dropFirst().first, prior.playedAt <= last.playedAt, prior.outcome == last.outcome {
            switch last.outcome {
            case .won: lines.append("Your winning streak’s getting its own chapter.")
            case .lost: lines.append("My winning streak’s in the book. Double underlined.")
            case .draw: lines.append("Another draw. Between us we’ve won a whole medal.")
            }
        }
        return lines
    }
}
