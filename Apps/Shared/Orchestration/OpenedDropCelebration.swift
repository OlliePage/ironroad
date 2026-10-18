import IronroadCore

/// Presentation for an already credited workout bundle, never a prediction
/// from its sealed outcome, odds, kind, quantity or current bag contents.
public enum OpenedDropCelebration {
    // Binding app spec: What drops / Lamp grades; IDs joined by the completed
    // 2026-09-06 session-drop plan. The current gear-drop Dirk's explicit
    // Common label is in the approved 2026-10-14 Armoury starting catalogue.
    // Other discovery channels keep their own independently accepted rules.
    private static let commonIDs: Set<ItemID> = [
        "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette",
        "lamp_lesser", "stack_pin_dirk"
    ]

    public static func size(for drop: OpenedWorkoutDrop,
                            casket: SealedRewardReveal.Casket) -> CelebrationSize {
        guard casket == .loot, isValid(drop), drop.items.allSatisfy({ commonIDs.contains($0.itemID) })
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
