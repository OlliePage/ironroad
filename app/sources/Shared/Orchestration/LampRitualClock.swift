import Foundation

/// How far one rub's light and result have played. It outlives the screen that
/// shows them, so one drawn afresh carries on instead of playing them again.
struct LampRitualClock: Equatable, Sendable {
    private var lightBegan: TimeInterval?
    /// The gain and the card have reached their places beside the result.
    private(set) var hasSettled = false

    /// The light is, or has been, on screen.
    var hasBegun: Bool { lightBegan != nil }

    /// How long the light has been playing: nothing the first time it is asked.
    mutating func elapsed(at now: TimeInterval) -> TimeInterval {
        guard let lightBegan else { lightBegan = now; return 0 }
        return max(0, now - lightBegan)
    }

    mutating func settle() { hasSettled = true }

    static func remaining(after elapsed: TimeInterval) -> TimeInterval { max(0, LampRitualStage.lightDuration - elapsed) }
}
