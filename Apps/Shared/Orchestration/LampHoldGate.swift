import Foundation
import Observation

/// The press-and-hold that replaces the confirmation dialog. Times come from
/// a monotonic clock (`ProcessInfo.systemUptime`), so a clock change cannot
/// complete or stall a hold. Submission latches: a repeated call or a finger
/// still down cannot send a second request.
///
/// Only time the app has watched the finger counts. An app that stands still
/// hears of no release, so its first look at the finger afterwards can come
/// before the lift that ended a short tap. Each look therefore adds at most
/// `longestLook`, however long ago the last one was.
public struct LampHoldGate: Sendable, Equatable {
    public static let duration: TimeInterval = 1.0
    /// For the gesture that reports the finger. SwiftUI lets go of a press when
    /// the gesture's own time is up, and that clock runs on through a freeze,
    /// so it must outlast every hold. The gate alone says when one is full.
    public static let gestureDuration: TimeInterval = 60
    /// The most one look can add to a hold. A healthy app looks every sixtieth
    /// of a second, so this only bites when the app has stalled.
    static let longestLook: TimeInterval = 0.2

    /// When the finger was last seen down; nil while nothing is pressed.
    private var lastSeen: TimeInterval?
    /// What this press has counted so far.
    private var held: TimeInterval = 0
    public private(set) var hasSubmitted = false

    public init() {}

    public mutating func begin(at time: TimeInterval) {
        guard !hasSubmitted, lastSeen == nil else { return }
        lastSeen = time
        held = 0
    }

    public func progress(at time: TimeInterval) -> Double {
        if hasSubmitted { return 1 }
        guard lastSeen != nil else { return 0 }
        return min(1, watched(until: time) / Self.duration)
    }

    public mutating func cancel() {
        guard !hasSubmitted else { return }
        lastSeen = nil
    }

    /// Asked at every look, and once more at the release for a hold that filled
    /// up after the last one.
    public mutating func shouldSubmit(at time: TimeInterval) -> Bool {
        guard !hasSubmitted, lastSeen != nil else { return false }
        held = watched(until: time)
        lastSeen = time
        guard held >= Self.duration else { return false }
        hasSubmitted = true
        return true
    }

    public mutating func reset() {
        lastSeen = nil
        held = 0
        hasSubmitted = false
    }

    /// Whether the finger has slid off the button, which is how a player changes
    /// their mind. Rubbing along it is still a hold. `slack` is how far outside
    /// the button counts as on it.
    public static func hasLeft(_ button: CGSize, finger: CGPoint, slack: CGFloat) -> Bool {
        finger.x < -slack || finger.x > button.width + slack || finger.y < -slack || finger.y > button.height + slack
    }

    private func watched(until time: TimeInterval) -> TimeInterval {
        guard let lastSeen else { return held }
        return held + min(max(0, time - lastSeen), Self.longestLook)
    }

    /// Calls `look` about sixty times a second until its task is cancelled.
    ///
    /// The pause after each look is what lets the app hear of a finger that has
    /// lifted. A redraw clock (`TimelineView`) gives none: a step that changes
    /// what is drawn starts the next redraw within the same one, and in an app
    /// that draws slowly that goes on until the hold is full.
    @MainActor
    public static func keepLooking(_ look: @MainActor () -> Void) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            if !Task.isCancelled { look() }
        }
    }
}

#if DEBUG
/// For the tests that press a lamp.
extension LampHoldGate {
    /// How often the app has stopped with the finger down. The lamp's page shows
    /// it, because a press that met no freeze proves nothing about one.
    @MainActor public static var reviewFreezes: Int { Freezes.seen.count }
    /// Observed: a press that ends in a freeze may leave nothing else to draw again.
    @MainActor @Observable fileprivate final class Freezes {
        static let seen = Freezes()
        var count = 0
    }

    /// `IRONROAD_LAMP_REVIEW_FREEZE` stops the app for that many seconds, a tenth
    /// of a second into every press.
    @MainActor
    public static func freezeForReview(whilePressed isPressed: @escaping @MainActor () -> Bool) {
        guard let seconds = reviewSeconds("IRONROAD_LAMP_REVIEW_FREEZE") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            MainActor.assumeIsolated {
                guard isPressed() else { return }
                Freezes.seen.count += 1
                Thread.sleep(forTimeInterval: seconds)
            }
        }
    }

    /// `IRONROAD_LAMP_REVIEW_SLOW` makes each drawing of a held lamp take that
    /// many seconds, as in an app that is hot or busy.
    public static func drawSlowlyForReview(whileHeld isHeld: Bool) {
        guard isHeld, let seconds = reviewSeconds("IRONROAD_LAMP_REVIEW_SLOW") else { return }
        Thread.sleep(forTimeInterval: seconds)
    }

    private static func reviewSeconds(_ name: String) -> TimeInterval? {
        ProcessInfo.processInfo.environment[name].flatMap { TimeInterval($0) }
    }
}
#endif
