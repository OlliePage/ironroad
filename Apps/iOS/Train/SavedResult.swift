import IronroadCore

/// Save, and what the inbox is told round it: the result of the workout on the
/// finish belongs to that page, so no banner and no cover may show it as well.
@MainActor
struct FinishResult {
    let store: LiveWorkoutStore
    let inbox: PhoneOutcomeInbox

    private var workoutID: String? { store.finish.map { LoggedWorkouts.workoutID(for: LiveWorkoutStore.sentID($0.workout)) } }

    /// The claim comes first. The server can have paid the workout, and told
    /// this device, before its answer to the request is here.
    func save() async {
        guard let workoutID else { return }
        inbox.claimResult(workoutID: workoutID)
        _ = await store.save()
        // It could not be written, so nothing was sent.
        if !store.isSaved { inbox.releaseClaim(workoutID: workoutID) }
    }

    /// Which to keep, where the Log has one like it.
    func answer(saveBoth: Bool) async {
        guard let finish = store.finish, let workoutID else { return }
        if saveBoth { inbox.claimResult(workoutID: workoutID) }
        _ = await store.answer(LiveWorkoutStore.sentID(finish.workout), saveBoth: saveBoth)
    }

    /// The finish is done with, by its button or by any other way out. The
    /// result it showed is handed on; one still to come comes as any other does.
    func close(_ closed: (WorkoutOutcomePayload) -> Void) {
        guard let workoutID, store.isSaved else { return store.leaveFinish() }
        let shown = inbox.claimedResult?.outcome
        store.leaveFinish()
        inbox.releaseClaim(workoutID: workoutID)
        if let shown { closed(shown) }
    }
}

/// Finds the result of the workout just saved, for the finish that waits for it.
@MainActor
struct SavedResult {
    let inbox: PhoneOutcomeInbox
    let refresh: () async -> Void
    /// False once the player has gone on: the result then comes as any other does.
    let isAwaited: () -> Bool
    var pause: Duration = .seconds(5)

    func find(_ saved: WorkoutOutbox.Saved, workoutID: String) async {
        switch saved {
        case .scored(_, let result):
            if let result, await inbox.fetchClaimedResult(eventID: result) { return }
        case .pending: break
        // The claim is kept: it pours here if the signal, or a weight given on
        // another device, comes in time.
        case .waitingForSignal, .needsWeight: return
        case .alreadyInLog, .setAside: return inbox.releaseClaim(workoutID: workoutID)
        }
        // The server has it and has not paid it yet, or its result could not be
        // read. It is asked for a few times, and after that the app's own round
        // is enough: whatever brings the result gives it to the claim.
        for _ in 0..<8 where isAwaited() && inbox.claimedResult == nil {
            await refresh()
            guard isAwaited(), inbox.claimedResult == nil else { return }
            do { try await Task.sleep(for: pause) } catch { return }
        }
    }
}
