import Foundation

/// Whether whoever is on the machine is still the player.
///
/// A phone stays joined to a machine that its owner has walked away from, and
/// nothing the machine sends tells the next person's metres from theirs. So
/// once the player's own piece is over, or the machine has stood still, five
/// minutes with no press are enough for doubt, and what it counts from then on
/// waits for the player's word.
public struct MachineTurn: Codable, Equatable, Sendable {
    static let longestQuiet = 300.0
    /// Out of reach, with a machine whose clock did not go on: somebody else may have sat down sooner.
    private static let longestAway = 180.0

    /// Seconds since anything was done on it, or pressed.
    private var still = 0.0
    /// Seconds since the player's own piece ended or another was begun. Nil during it.
    private var over: Double?
    private var hasWorked = false
    private var takenAt: Date?
    /// From the first thing done in doubt until the next press.
    public private(set) var isInDoubt = false

    public init() {}

    /// The player is here, so whatever goes on is theirs.
    public mutating func press(at now: Date) { (still, over, isInDoubt, takenAt) = (0, nil, false, now) }

    /// - Parameters:
    ///   - isWorked: something was done on the machine since the last reading.
    ///   - isOver: its piece has ended, or has begun again. An interval that the machine itself counts is no end.
    ///   - machineSeconds: how far its own clock has gone on since the last reading.
    mutating func take(isWorked: Bool, isOver: Bool, machineSeconds: Double, at now: Date) {
        let away = takenAt.map { max(0, now.timeIntervalSince($0)) } ?? 0, idle = max(0, away - max(0, machineSeconds))
        takenAt = now
        over = over.map { $0 + away }
        // Nothing done yet is no piece of the player's to end.
        if isOver, hasWorked, over == nil { over = still + idle }
        guard isWorked else { return still += away }
        if still + idle >= Self.longestQuiet || idle > Self.longestAway || (over ?? 0) >= Self.longestQuiet { isInDoubt = true }
        (still, hasWorked) = (0, true)
    }
}
