import ActivityKit
import Foundation
import IronroadCore

/// The workout that the Lock Screen's panel is of. Everything that changes is in
/// `TrainPanelState`. The app makes both and the extension only draws them.
struct TrainActivityAttributes: ActivityAttributes {
    typealias ContentState = TrainPanelState

    let workoutID: UUID
    let startedAt: Date
}

/// A tap on the panel, or on its Open or Finish: the workout, at the set in hand.
enum TrainPanelLink {
    static let url = URL(string: "ironroad://train/workout")!

    /// Any app can send a link, so nothing beside this one is taken.
    static func accepts(_ url: URL) -> Bool { url.absoluteString == self.url.absoluteString }
}
