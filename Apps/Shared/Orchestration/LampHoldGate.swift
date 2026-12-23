import Foundation

/// The press-and-hold that replaces the confirmation dialog. Times come from
/// a monotonic clock (`ProcessInfo.systemUptime`), so a clock change cannot
/// complete or stall a hold. Submission latches: a repeated gesture callback
/// or a finger still down cannot send a second request.
///
/// Only time the app has watched the finger counts. A frozen app draws no
/// frames and hears of no release, so the first frame after a freeze can come
/// before the lift that ended a short tap. Each frame therefore adds at most
/// `longestFrame`, however long ago the last one was.
public struct LampHoldGate: Sendable, Equatable {
    public static let duration: TimeInterval = 1.0
    /// The most one frame can add to a hold. A healthy app draws one every
    /// sixtieth of a second, so this only bites when the app has stalled.
    static let longestFrame: TimeInterval = 0.2
    /// How much of the hold must have been watched before the gesture system's
    /// own word that a long press completed is taken for the rest.
    static let watchedShare = 0.75

    /// When the finger was last seen down; nil while nothing is pressed.
    private var lastSeen: TimeInterval?
    /// What this press has counted so far. A release keeps it until the next
    /// press, because the Watch can report the release before the long press.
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

    /// Asked at every frame, and once more by the Watch at the release.
    public mutating func shouldSubmit(at time: TimeInterval) -> Bool {
        guard !hasSubmitted, lastSeen != nil else { return false }
        held = watched(until: time)
        lastSeen = time
        guard held >= Self.duration else { return false }
        hasSubmitted = true
        return true
    }

    /// The gesture system reporting a completed long press. Its clock runs on
    /// through a freeze as well, so most of the hold must have been watched.
    /// Latches like `shouldSubmit`, so whichever path comes first wins.
    public mutating func confirm() -> Bool {
        guard !hasSubmitted, held >= Self.duration * Self.watchedShare else { return false }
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
