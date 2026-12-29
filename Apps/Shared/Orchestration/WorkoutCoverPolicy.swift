/// Everything that can come up over the app, or change it, by itself.
public enum WorkoutInterruption: CaseIterable, Sendable {
    case visitor, diary, foundItem, launchResult, resultBanner, waitingBanner, equipmentToast, smallXP, levelsLost
    /// The keyboard's keys that open a tab, and the ones for the page behind.
    case tabKeys, pageKeys
}

/// A workout on screen is left alone. One function answers every gate in the
/// shell, so what may interrupt lifting is decided here and nowhere else.
public enum WorkoutCoverPolicy {
    public static func allows(_ what: WorkoutInterruption, workoutInFront: Bool, railShows: Bool) -> Bool {
        // The iPad's rail stands beside the workout, so its keys still work.
        !workoutInFront || (what == .tabKeys && railShows)
    }
}
