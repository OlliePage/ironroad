import SwiftUI

/// The one way the grid, Energy, fight and road surfaces ask whether they may
/// move (rule M, docs/superpowers/specs/2026-09-23-accessibility-design.md).
/// Read it with `@Environment(\.motion)`; `ReduceMotionGateTests` fails any
/// motion call on those surfaces that does not go through it.
///
/// Under Reduce Motion nothing travels (VS-07): no animation unless a reduced
/// one is named, fades instead of slides, numbers change in place, loops and
/// clips hold still.
struct MotionGate: Equatable {
    let isReduced: Bool

    /// `animation`, or `reduced` (by default none) under Reduce Motion.
    func animation(_ animation: Animation, reduced: Animation? = nil) -> Animation? {
        isReduced ? reduced : animation
    }

    /// `transition`, or a fade under Reduce Motion.
    func transition(_ transition: AnyTransition) -> AnyTransition {
        isReduced ? .opacity : transition
    }

    func contentTransition(_ transition: ContentTransition) -> ContentTransition {
        isReduced ? .identity : transition
    }

    /// True when a timeline that only drives ambient motion (idle loops,
    /// motes, pulses) should stop ticking.
    var pausesLoops: Bool { isReduced }
}

extension EnvironmentValues {
    var motion: MotionGate { MotionGate(isReduced: accessibilityReduceMotion) }
}
