import Foundation

/// Whether the wrist is still to be tapped for the end of a rest. A Watch that
/// was asleep and wakes late says nothing: the set has been on screen since.
public enum RestTap {
    public static let within: TimeInterval = 5

    public static func isDue(at now: Date, endsAt: Date) -> Bool {
        (0...within).contains(now.timeIntervalSince(endsAt))
    }
}
