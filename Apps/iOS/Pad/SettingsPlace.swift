import Observation
import SwiftUI

/// Which settings page is open, and anything half typed on it.
@MainActor @Observable
final class SettingsPlace {
    func clear() {}

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {}
    #endif
}
