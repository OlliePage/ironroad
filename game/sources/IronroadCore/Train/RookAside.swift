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
    public let line: String
    public var isPayoff: Bool { beat == .pots || beat == .escape }

    private let lift: RookLift
    private let successor: LiveWorkout.RowReference?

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
