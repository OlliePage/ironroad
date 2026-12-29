import Foundation

extension TrialEvent {
    /// What one change to a lift did, for the trial record: when, from where, and
    /// never how much of what. Each has the time it happened at, because a hold
    /// that ended by itself is noticed later.
    public static func made(from place: From, _ before: LiveWorkout, _ after: LiveWorkout, at now: Date) -> [(at: Date, event: TrialEvent)] {
        let was = before.loggedRows, logged = after.loggedRows
        var made: [(at: Date, event: TrialEvent)] = []
        func add(_ event: TrialEvent, _ instant: Date) { made.append((at: instant, event: event)) }

        if let hold = before.hold, after.hold?.startedAt != hold.startedAt {
            add(.hold(.ended), logged.first { $0.id == hold.row.row }?.loggedAt ?? now)
        }
        if let rest = before.rest, after.rest?.startedAt != rest.startedAt {
            if rest.endsAt > now { add(.rest(.cutShort), now) } else { add(.rest(.ended), rest.endsAt) }
        }
        for row in logged where !was.contains(where: { $0.id == row.id }) { add(.setLogged(place), row.loggedAt ?? now) }
        for row in was where !logged.contains(where: { $0.id == row.id }) { add(.setTakenBack, now) }
        if let hold = after.hold, before.hold?.startedAt != hold.startedAt { add(.hold(.started), hold.tappedAt) }
        if let rest = after.rest, before.rest?.startedAt != rest.startedAt { add(.rest(.started), rest.startedAt) }
        return made
    }

    /// Rest was said to be over just now.
    public static func restIsOver(by voice: Voice, endsAt: Date, now: Date) -> TrialEvent {
        .restOver(voice, late: max(0, Int(now.timeIntervalSince(endsAt))))
    }
}

private extension LiveWorkout {
    var loggedRows: [SetRow] { blocks.flatMap(\.rows).filter { $0.loggedAt != nil } }
}
