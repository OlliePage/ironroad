import Observation
import SwiftUI

/// Which skill is open, and what is open beside it.
@MainActor @Observable
final class SkillsPlace {
    func clear() {}

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) {}
    #endif
}
