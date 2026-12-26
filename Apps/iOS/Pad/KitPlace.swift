import Observation
import SwiftUI

/// What is chosen in the bag or on the body, and what is under way with it.
@MainActor @Observable
final class KitPlace {
    func clear() {}

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {}
    #endif
}
