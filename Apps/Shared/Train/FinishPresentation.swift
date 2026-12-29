import Foundation
import IronroadCore

/// The words and figures of the finish, by what has become of the workout.
struct FinishPresentation {
    /// What stands at the foot.
    enum Foot: Equatable {
        /// Nothing was logged: only back to it, or away.
        case empty
        /// Save, keep going or discard.
        case ask
        /// Saved a moment ago. Its result, or the words, come next.
        case waiting
        case saved(words: String, note: String?)
        /// Saved, and paid once the player has said what they weigh.
        case needsWeight
    }

    struct SkillRow: Equatable, Identifiable {
        let skill: Skill
        /// As they stand before the workout is paid.
        let level: Int, progress: Double
        let toPay: String
        var id: Skill { skill }
    }

    let finish: LiveWorkoutStore.Finish
    /// What the server made of it. Nil before Save, and until the first answer.
    let saved: WorkoutOutbox.Saved?
    let isSaved: Bool
    /// The result has had the time it is given (`Services.resultWait`).
    let hasWaited: Bool
    let device: String
    /// How many finished workouts this device still has to send, with this one.
    var unsent = 1

    private var workout: LiveWorkout { finish.workout }
    private var seconds: TimeInterval {
        workout.finishedAt.map { workout.endedAt(finishedAt: $0).timeIntervalSince(workout.startedAt(finishedAt: $0)) } ?? 0
    }

    var title: String { workout.title }

    /// "52 min, 16 sets", or "52 min, 16 of 20 sets" where some were left out. Without the sets when there are none.
    var size: String { [WorkoutLogCopy.minutes(seconds), sets].compactMap { $0 }.joined(separator: ", ") }

    /// Nil with nothing logged.
    var sets: String? { workout.hasLoggedSets ? WorkoutLogCopy.sets(workout.setsDone, of: workout.setsPlanned) : nil }

    /// The true total, not the figure the count had reached. Nil with nothing
    /// logged, and where this app cannot work it out.
    var total: String? { workout.hasLoggedSets ? finish.reading.map { XPFormat.whole($0.total) } : nil }

    var caption: String {
        switch saved {
        case .setAside: ""
        case .pending, .scored: hasWaited ? WorkoutLogCopy.xpOnItsWay : WorkoutLogCopy.xpWaiting
        case .needsWeight, .waitingForSignal, .alreadyInLog, nil: WorkoutLogCopy.xpWaiting
        }
    }

    var foot: Foot {
        guard isSaved else { return workout.hasLoggedSets ? .ask : .empty }
        let onThisDevice = WorkoutLogCopy.saved(on: device)
        return switch saved {
        case .waitingForSignal: .saved(words: onThisDevice, note: WorkoutLogCopy.notSentYetNote(unsent))
        case .setAside(let reason): .saved(words: onThisDevice, note: Self.reason(reason))
        case .alreadyInLog: .ask
        // Its result will not come by itself, so there is nothing to wait for.
        case .needsWeight: .needsWeight
        case .pending, .scored: hasWaited ? .saved(words: WorkoutLogCopy.saved, note: nil) : .waiting
        // No answer is no signal, as far as the player can tell.
        case nil: hasWaited ? .saved(words: onThisDevice, note: WorkoutLogCopy.notSentYetNote(unsent)) : .waiting
        }
    }

    /// The skills that are paid, in the order the workout comes to them.
    var skills: [SkillRow] {
        guard let reading = finish.reading else { return [] }
        // A run's skills are not among a lift's shares.
        let order = WorkoutFinishSummary.order(workout, finish.figures) + reading.xpBySkill.sorted { $0.value > $1.value }.map(\.key)
        var seen: Set<Skill> = []
        return order.filter { seen.insert($0).inserted }.compactMap { skill in
            guard let xp = reading.xpBySkill[skill], xp.rounded(.toNearestOrEven) != 0 else { return nil }
            let before = finish.figures.player.totalsBefore.first { $0.skill == skill.rawValue }
            let totals = SkillTotals(skill: skill, earned: before?.earned ?? 0, granted: before?.granted ?? 0,
                                     decayed: before?.decayed ?? 0, muscleMemory: before?.muscleMemory ?? 0)
            return SkillRow(skill: skill, level: totals.level,
                            progress: LevelCurve.progressThroughLevel(fromXP: Int(min(totals.total, 1e15))), toPay: XPFormat.signed(xp))
        }
    }

    /// An exercise with only the sets that were done, which is all that is saved.
    static func done(_ block: LiveWorkout.Block) -> LiveWorkout.Block {
        var block = block
        block.rows.removeAll { $0.loggedAt == nil }
        return block
    }

    /// Why the server will not take it, for a word of `UnsentWorkout`'s.
    static func reason(_ reason: String) -> String {
        switch reason {
        case UnsentWorkout.tooLarge: WorkoutLogCopy.refusedAsTooLarge
        case UnsentWorkout.conflict: WorkoutLogCopy.refusedAsConflict
        default: WorkoutLogCopy.refusedAsInvalid
        }
    }
}
