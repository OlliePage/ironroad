import Foundation

/// The press-and-hold that replaces the confirmation dialog. Times come from
/// a monotonic clock (`ProcessInfo.systemUptime`), so a clock change cannot
/// complete or stall a hold. Submission latches: a repeated gesture callback
/// or a finger still down cannot send a second request.
public struct LampHoldGate: Sendable, Equatable {
    public static let duration: TimeInterval = 1.0
    public private(set) var startedAt: TimeInterval?
    public private(set) var hasSubmitted = false

    public init() {}

    public mutating func begin(at time: TimeInterval) {
        guard !hasSubmitted, startedAt == nil else { return }
        startedAt = time
    }

    public func progress(at time: TimeInterval) -> Double {
        if hasSubmitted { return 1 }
        guard let startedAt else { return 0 }
        return min(1, max(0, (time - startedAt) / Self.duration))
    }

    public mutating func cancel() {
        guard !hasSubmitted else { return }
        startedAt = nil
    }

    public mutating func shouldSubmit(at time: TimeInterval) -> Bool {
        guard !hasSubmitted, let startedAt, time - startedAt >= Self.duration else { return false }
        hasSubmitted = true
        return true
    }

    /// Submission without a timed hold: the accessible Rub after its
    /// confirmation dialog, or the gesture system reporting a completed long
    /// press. Latches like `shouldSubmit`, so whichever path comes first wins.
    public mutating func confirm() -> Bool {
        guard !hasSubmitted else { return false }
        hasSubmitted = true
        return true
    }

    public mutating func reset() {
        startedAt = nil
        hasSubmitted = false
    }
}
