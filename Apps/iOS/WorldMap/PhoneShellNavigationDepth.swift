import SwiftUI

/// Semantic depth within one retained phone-shell destination tree.
///
/// The overlay is partial at its root and becomes full-screen after the first
/// push. Names keep the view call sites tied to navigation structure rather
/// than scattering depth literals through individual screens.
enum PhoneShellNavigationDepth {
    static let root = 1
    static let firstPush = 2
    static let secondPush = 3
    static let thirdPush = 4
}

enum PhoneShellRetainedDestinationLayout {
    static let activeZIndex = 1.0
    static let inactiveZIndex = 0.0
}

/// Reports the deepest destination currently presented by one NavigationStack.
///
/// A stack with no pushed destination contributes the root depth. During a
/// push, every mounted destination can contribute, so reduction keeps the
/// deepest value. Popping removes that contribution and returns to the next
/// shallower value automatically.
struct PhoneShellNavigationDepthPreferenceKey: PreferenceKey {
    static let defaultValue = PhoneShellNavigationDepth.root

    static func reduce(value: inout Int, nextValue: () -> Int) {
        value = max(value, nextValue())
    }
}

extension View {
    func phoneShellNavigationDepth(_ depth: Int) -> some View {
        preference(
            key: PhoneShellNavigationDepthPreferenceKey.self,
            value: depth
        )
    }
}
