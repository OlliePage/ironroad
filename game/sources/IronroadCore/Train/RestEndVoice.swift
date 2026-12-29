import Foundation

/// Who says that rest is over, so that it is said once: the Lock Screen's panel
/// if the app can stay awake until then, else an ordinary notice, which the
/// system gives by itself. A Watch that helps taps the wrist, and iOS would pass
/// either of the others on to that same wrist, so then neither speaks. That is
/// only for a Watch whose heart rate is still fresh as the rest ends: one that is
/// said to help may be gone, and an end that nobody tells is worse than two taps.
public enum RestEndVoice: Equatable, Sendable {
    case none, panel, notice

    /// Kept clear at the end of the time the system lets the app run.
    public static let margin = 2.0

    public static func choose(endsAt: Date?, now: Date, appIsActive: Bool, panelIsShown: Bool, awakeFor seconds: Double,
                              watchIsHeard: Bool = false) -> RestEndVoice {
        guard let endsAt, endsAt > now, !appIsActive, !watchIsHeard else { return .none }
        return panelIsShown && endsAt.timeIntervalSince(now) + margin <= seconds ? .panel : .notice
    }
}
