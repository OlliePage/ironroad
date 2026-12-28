import Combine
import Foundation

/// Hands a tapped rest alert from `IronroadAppDelegate`, outside the view tree,
/// to `TrainLifecycle`, which brings the workout back. A tap on the Lock
/// Screen's panel asks for the same.
@MainActor final class PhoneWorkoutRouter: ObservableObject {
    static let shared = PhoneWorkoutRouter()
    @Published var pending = false

    /// Whether the link was the panel's. A second one never shrinks what the first opened.
    func open(_ url: URL) -> Bool {
        guard TrainPanelLink.accepts(url) else { return false }
        pending = true
        return true
    }
}
