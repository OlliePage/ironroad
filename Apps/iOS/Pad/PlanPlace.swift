import Observation
import SwiftUI

/// Whether the week is being planned, which is a page over Home on iPad.
@MainActor @Observable
final class PlanPlace {
    /// Set while the plan is open: the day it opens on.
    private(set) var openedOn: Date?
    var isOpen: Bool { openedOn != nil }

    func open(on day: Date) { openedOn = day }
    func close() { openedOn = nil }

    func clear() { close() }

    #if DEBUG
    /// The words after `plan` in `--ironroad-open=`, for a picture or a screen
    /// test that starts with something already open.
    func open(_ words: [String]) { open(on: .now) }
    #endif
}
