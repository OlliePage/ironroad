import Foundation

/// Owner decision 2 (27 September 2026): an activity's loot must be the same
/// whichever app's record arrives first. Nothing is rolled at founding or at
/// a link; each activity is settled exactly once, and everything settlement
/// rolls is a pure function of its settled record set, so two arrival orders
/// that reach the same set before settlement produce identical loot.
public enum ActivitySettlement {
    /// Owner question 10, answered 15 October 2026: no window. Ollie's first
    /// Watch ride under the six-hour default kept its push, Kinetics and
    /// drops back until the evening; the player checks for them the moment
    /// a workout ends. An activity now settles as soon as it is recorded
    /// (only an Energy hold on its Hevy workout still delays it), and a
    /// matching record from the other app that arrives later still links,
    /// re-pricing XP while the loot already rolled stands (D5). A real
    /// duplicate is put right by deleting it from the Adventure Log.
    /// `settle_after` is still written from this, so the sweep's ordering
    /// is unchanged.
    public static let windowSeconds: Double = 0

    /// Depends only on the settled record set (sorted, so arrival order
    /// never matters) and the user, so two databases that reach the same
    /// set before settlement seed the same loot stream.
    public static func seed(user: UserID, recordIDs: [String]) -> UInt64 {
        let key = "\(user.rawValue)|\(recordIDs.sorted().joined(separator: "|"))"
        return FNV1a64.hash(Array(key.utf8))
    }
}
