import Foundation

/// The press-and-hold that replaces the confirmation dialog. Times come from
/// a monotonic clock (`ProcessInfo.systemUptime`), so a clock change cannot
/// complete or stall a hold. Submission latches: a repeated call or a finger
/// still down cannot send a second request.
///
/// Only time the app has watched the finger counts. A frozen app draws no
/// frames and hears of no release, so the first frame after a freeze can come
/// before the lift that ended a short tap. Each frame therefore adds at most
/// `longestFrame`, however long ago the last one was.
public struct LampHoldGate: Sendable, Equatable {
    public static let duration: TimeInterval = 1.0
    /// For the gesture that reports the finger. SwiftUI lets go of a press when
    /// the gesture's own time is up, and that clock runs on through a freeze,
    /// so it must outlast every hold. The gate alone says when one is full.
    public static let gestureDuration: TimeInterval = 60
    /// The most one frame can add to a hold. A healthy app draws one every
    /// sixtieth of a second, so this only bites when the app has stalled.
    static let longestFrame: TimeInterval = 0.2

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

    /// Asked at every frame, and once more at the release for a hold that filled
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

    private func watched(until time: TimeInterval) -> TimeInterval {
        guard let lastSeen else { return held }
        return held + min(max(0, time - lastSeen), Self.longestFrame)
    }
}

#if DEBUG
/// For the tests that press a lamp.
extension LampHoldGate {
    /// `IRONROAD_LAMP_REVIEW_FREEZE` stops the app for that many seconds, 0.3
    /// seconds into every press.
    public static func freezeForReview() {
        guard let seconds = reviewSeconds("IRONROAD_LAMP_REVIEW_FREEZE") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Thread.sleep(forTimeInterval: seconds) }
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
