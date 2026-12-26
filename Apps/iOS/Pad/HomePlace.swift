import Observation
import SwiftUI

/// What the right-hand side of Home is showing.
@MainActor @Observable
final class HomePlace {
    func clear() {}

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {}
    #endif
}
