import Observation
import SwiftUI

/// Which tab of the Log is open, and what is chosen in each.
@MainActor @Observable
final class LogPlace {
    func clear() {}

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {}
    #endif
}
