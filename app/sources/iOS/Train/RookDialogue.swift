import Foundation
import IronroadCore
import Observation

/// Lives with the workout page, across the road and the log. Only committed
/// visits go into RookVoice. Leaving a draft discards these transient lines.
@MainActor @Observable
final class RookDialogue {
    private var heard: RookAside?
    private var prepared: String?
    private var lastShown: RookAside?
    private var ending: String?
    private(set) var current: RookAside?

    func follow(_ workout: LiveWorkout) {
        if let opening = heard, opening.workoutID != workout.id ||
            workout.row(opening.row)?.loggedAt != opening.loggedAt {
            heard = nil
            ending = nil
        }
        let next = RookAside.latest(in: workout, heard: heard)
        guard current != next else { return }
        if next?.isPayoff != true && next != heard {
            heard = nil
            ending = nil
        }
        current = next
        prepared = nil
    }

    func words(for aside: RookAside) -> String {
        if aside.beat == .pots { return ending ?? aside.line }
        return current == aside ? prepared ?? aside.line : aside.line
    }

    func displayed(_ aside: RookAside) {
        guard current == aside else { return }
        lastShown = aside
        if aside.beat == .inn { heard = aside }
    }

    func prepare(_ value: RookAside?, using write: (RookAside.Beat) async -> String? = RookLocalVoice.prepare) async {
        guard let value, current == value, !value.isPayoff, value.beat != .improved,
              value != lastShown || value.beat == .inn else { return }
        guard let line = await write(value.beat), !Task.isCancelled, current == value else { return }
        if value.beat == .inn {
            ending = line
        } else if value != lastShown {
            prepared = line
        }
    }

    func restLine(_ rest: LiveWorkout.Rest, workout: LiveWorkout, now: Date) -> RookAside? {
        guard let current, current.workoutID == workout.id, current.row == rest.after,
              workout.restLine?.kind != .note, RestRoad.showsLine(rest, now: now),
              now.timeIntervalSince(rest.startedAt) < RestRoad.lineAfter + 12 else { return nil }
        return current
    }
}
