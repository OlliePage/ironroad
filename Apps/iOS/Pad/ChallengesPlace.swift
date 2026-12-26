import Observation
import SwiftUI

/// Which diary and task are open.
@MainActor @Observable
final class ChallengesPlace {
    func clear() {}

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {}
    #endif
}
