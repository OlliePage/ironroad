import IronroadCore

/// The result of the workout just saved, in the place of its finish. It is
/// opened while the finish is still up, which then closes behind it, so that
/// neither the page beneath nor a banner is seen on the way.
@MainActor
struct SavedResult {
    let inbox: PhoneOutcomeInbox
    let connection: () -> PhoneOutcomeConnectionIdentity
    let refresh: () async -> Void
    /// False once the player has gone on: the result then comes as any other does.
    let isAwaited: () -> Bool
    var pause: Duration = .seconds(5)

    func open(_ saved: WorkoutOutbox.Saved) async {
        let workoutID: String
        switch saved {
        case .scored(let workout, let result):
            if let result, await inbox.openResult(id: result) { return }
            workoutID = workout
        case .pending(let workout): workoutID = workout
        case .waitingForSignal, .alreadyInLog, .setAside: return
        }
        // The server has it and has not paid it yet, or its result could not be
        // read. It is asked for a few times, and after that the app's own round is enough.
        var tries = 0
        while isAwaited() {
            if tries < 4 { await refresh() }
            guard isAwaited() else { return }
            if let outcome = inbox.canonicalWorkout(for: workoutID, connection: connection()) { return inbox.open(outcome) }
            tries += 1
            do { try await Task.sleep(for: pause) } catch { return }
        }
    }
}
