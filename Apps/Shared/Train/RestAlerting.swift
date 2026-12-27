import Foundation

/// The alert a rest has when it ends on a locked device. There is one at most:
/// setting another replaces it.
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
