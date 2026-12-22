import IronroadCore
import SwiftUI

/// Hands a tapped planner nudge from `IronroadAppDelegate`, outside the
/// view tree, to whichever `PhoneRootScreen` is mounted, which opens Home's
/// forecast on the screen the nudge names.
@MainActor
final class PhoneForecastNudgeRouter: ObservableObject {
    static let shared = PhoneForecastNudgeRouter()

    @Published var pending: XPForecastNudgePushPayload?

    /// `nudge` has been opened. One tapped meanwhile is still to come.
    func finish(_ nudge: XPForecastNudgePushPayload) {
        if pending == nudge { pending = nil }
    }
}
