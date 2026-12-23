import IronroadCore

/// Presentation for an already credited workout bundle, never a prediction
/// from its sealed outcome, odds, kind, quantity or current bag contents.
public enum OpenedDropCelebration {
    // Only an item recorded as common in the content file gets the small one,
    // so an unknown id or a blank `rarity` keeps the casket. The common ones
    // come from the binding app spec (What drops / Lamp grades) for the
    // fragments and the Lesser Lamp, and from the approved 2026-10-14 Armoury
    // starting catalogue for the Dirk and the whey. Other discovery channels
    // keep their own independently accepted rules.
    public static func size(for drop: OpenedWorkoutDrop,
                            casket: SealedRewardReveal.Casket) -> CelebrationSize {
        guard casket == .loot, isValid(drop),
              drop.items.allSatisfy({ ItemCatalog.rarity(of: $0.itemID) == .common })
        else { return .medium }
        return .small
    }

    /// Unknown items retain the old casket; that fallback assigns no rarity.
    /// A duplicate keeps its receipt but cannot produce fresh feedback.
    public static func event(for reveal: SealedRewardReveal) -> CelebrationEvent? {
        guard case .opened(let drop) = reveal.state, isValid(drop), !drop.alreadyOpened else { return nil }
        return CelebrationEvent(sourceID: drop.workoutID,
            kind: size(for: drop, casket: reveal.casket) == .small ? .commonDrop : .casket)
    }

    private static func isValid(_ drop: OpenedWorkoutDrop) -> Bool {
        !drop.workoutID.isEmpty && !drop.items.isEmpty
            && drop.items.allSatisfy { !$0.itemID.rawValue.isEmpty && $0.quantity > 0 }
    }
}
