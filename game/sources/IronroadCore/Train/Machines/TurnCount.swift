import Foundation

/// How often the pedals have gone round, from the turns a minute that a machine
/// sends about once a second. The rider's legs go by it, and the road goes by the metres.
public struct TurnCount: Codable, Equatable, Sendable {
    /// After this long without a word the pedals stop. The bike may have been left.
    private static let holds = 3.0

    private var turns = 0.0
    private var at: Date?
    /// Turns a minute as last heard.
    private var cadence = 0.0
    /// What was heard before a pause, which stays to be read in it. Nil on the way, and in a run kept by an older copy.
    public private(set) var held: Double?

    public init() {}

    public mutating func take(_ cadence: Double, at now: Date) {
        turns = count(at: now)
        held = nil
        self.at = max(at ?? now, now)
        self.cadence = cadence.isFinite ? min(max(cadence, 0), 250) : 0
    }

    /// Nothing goes round in a pause. It may be told so many times in one.
    public mutating func pause(at now: Date) {
        let before = held ?? perMinute(at: now)
        take(0, at: now)
        held = before
    }

    public func count(at now: Date) -> Double {
        guard let at else { return turns }
        return turns + cadence / 60 * min(max(now.timeIntervalSince(at), 0), Self.holds)
    }

    /// Turns a minute now. Nil when the last word of it is old.
    public func perMinute(at now: Date) -> Double? { at.flatMap { now.timeIntervalSince($0) <= Self.holds ? cadence : nil } }
}
