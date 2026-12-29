import Foundation

/// The alert a rest has when it ends on a locked device, or a run when its time
/// is up. There is one at most of each: setting another replaces it.
@MainActor
protocol RestAlerting {
    func set(endsAt: Date, title: String, body: String)
    func cancel()
}

enum RestAlert {
    /// The app's own, set on the device. Nothing the server sends has it.
    static let category = "TRAIN_REST_OVER"
    static let request = "train.rest"
}

/// The time that a run was set to is up. The run goes on.
enum TimeAlert {
    static let category = "TRAIN_TIME_UP"
    static let request = "train.time-up"
}

enum TrainAlert {
    /// Both are this device's own, and a tap on either opens the workout.
    static let categories: Set<String> = [RestAlert.category, TimeAlert.category]
}
