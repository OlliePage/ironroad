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
