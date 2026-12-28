#if DEBUG
import Foundation
import IronroadCore

@MainActor
enum BesideTrialLift {
    static func begin(store: LiveWorkoutStore, beside: WatchBeside?) {}
}
#endif
