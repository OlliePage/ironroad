import Combine

/// Hands a tapped rest alert from `IronroadAppDelegate`, outside the view tree,
/// to `TrainLifecycle`, which brings the workout back.
@MainActor final class PhoneWorkoutRouter: ObservableObject {
    static let shared = PhoneWorkoutRouter()
    @Published var pending = false
}
