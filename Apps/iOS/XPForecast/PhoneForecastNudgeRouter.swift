import IronroadCore
import SwiftUI

/// Hands a tapped planner nudge from `IronroadAppDelegate`, outside the
/// view tree, to whichever `PhoneRootScreen` is mounted, which opens Home's
/// forecast on the screen the nudge names.
@MainActor
final class PhoneForecastNudgeRouter: ObservableObject {
    static let shared = PhoneForecastNudgeRouter()

    @Published var pending: XPForecastNudgePushPayload?

    func open(_ open: (XPForecastNudgePushPayload) async -> Void) async {
        guard let nudge = pending else { return }
        await open(nudge)
        finish(nudge)
    }

    /// `nudge` has been opened. One tapped meanwhile is still to come.
    func finish(_ nudge: XPForecastNudgePushPayload) {
        if pending == nudge { pending = nil }
    }
}
