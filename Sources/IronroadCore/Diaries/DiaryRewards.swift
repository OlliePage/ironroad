import Foundation

/// What finishing a tier pays, claimed from the diary as OSRS pays its
/// antique lamps: one lamp a tier, one grade a tier, and at Elite the
/// diary's signature cosmetic. Across all 28 tiers the lamps come to about
/// three levels' worth of XP over a career, small on purpose beside
/// training (product record, *Rewards*).
public enum DiaryRewards {

    public static func lamp(for tier: DiaryTier) -> ItemID {
        switch tier {
        case .easy: "lamp_lesser"
        case .medium: "lamp_standard"
        case .hard: "lamp_greater"
        case .elite: "lamp_radiant"
        }
    }

    /// A diary outside the legacy seven has no cosmetic yet, hence the nil
    /// default — `items` drops it rather than paying a placeholder.
    public static func cosmetic(for diary: DiaryID) -> ItemID? {
        switch diary {
        case .barbell: "knurled_tabard"
        case .dumbbell: "twinbell_bracers"
        case .calisthenics: "chalked_cape"
        case .road: "mile_eaters_leggings"
        case .hills: "summit_hood"
        case .water: "tidewater_amulet"
        case .mobility: "lotus_band"
        default: nil
        }
    }

    public static func items(diary: DiaryID, tier: DiaryTier) -> [ItemID] {
        tier == .elite ? [lamp(for: tier), cosmetic(for: diary)].compactMap { $0 } : [lamp(for: tier)]
    }
}
