import Foundation

/// Owner decision 2 (27 September 2026): an activity's loot must be the same
/// whichever app's record arrives first. Nothing is rolled at founding or at
/// a link; each activity is settled exactly once, and everything settlement
/// rolls is a pure function of its settled record set, so two arrival orders
/// that reach the same set before settlement produce identical loot.
public enum ActivitySettlement {
    /// Owner question 10 (27 September 2026): the settlement "due" window is
    /// not yet confirmed. This is the plan's default — one named constant,
    /// so the eventual answer is a one-line change here.
    /// [ASSUMPTION: six hours, per the stage 4 plan's default]
    public static let windowSeconds: Double = 6 * 3600

    /// Depends only on the settled record set (sorted, so arrival order
    /// never matters) and the user, so two databases that reach the same
    /// set before settlement seed the same loot stream.
    public static func seed(user: UserID, recordIDs: [String]) -> UInt64 {
        let key = "\(user.rawValue)|\(recordIDs.sorted().joined(separator: "|"))"
        return FNV1a64.hash(Array(key.utf8))
    }
}
