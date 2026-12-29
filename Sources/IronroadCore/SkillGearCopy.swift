import Foundation

/// What the app says about the Prayer and Endurance gear. Every number comes
/// from the rules, so the words cannot drift from what the server pays.
public enum SkillGearCopy {
    /// One piece, on its own details and on a find.
    public static func piece(_ piece: SkillGearRules.Piece) -> String {
        gain(piece.multiplier, piece.skill.displayName + " XP", in: piece.activity)
    }

    /// What finishing its outfit brings, beside `piece`.
    public static func allFive(_ outfit: SkillGearRules.Outfit, _ rules: SkillGearRules = .live) -> String {
        "\(OutfitCopy.percent(rules.fullMultiplier(outfit))) with all five \(outfit.displayName) pieces on"
    }

    /// Everything worn for one skill, on the Equipment screen. Nil for a skill
    /// or an activity this app does not know.
    public static func worn(_ boost: SkillGearBoost) -> String? {
        guard let known = known(boost) else { return nil }
        return "\(title(known.skill)) " + gain(boost.multiplier, "XP", in: known.activity)
    }

    public static func title(_ skill: Skill) -> String { "\(skill.displayName) gear" }

    /// Everything worn, on the skill's own page.
    public static func skillEffect(_ boost: SkillGearBoost) -> String? {
        known(boost).map { gain(boost.multiplier, $0.skill.displayName + " XP", in: $0.activity) }
    }

    /// Beside whatever puts a piece on or takes it off.
    public static func whatCounts(_ piece: SkillGearRules.Piece) -> String {
        "What you have on when your \(piece.skill == .prayer ? "mindful minutes arrive" : "activity arrives") is what counts."
    }

    /// The guide's paragraphs.
    public static func guide(_ rules: SkillGearRules = .live) -> [String] {
        let outfits = rules.outfits.map { outfit in
            let level = outfit.itemIDs.compactMap { rules.piece($0)?.level }.min() ?? LevelCurve.minimumLevel
            return "\(outfit.displayName) · \(outfit.skill.displayName) · from level \(level): \(allFive(outfit, rules))"
        }
        let others = rules.pieces.filter { rules.outfit(of: $0.itemID) == nil }
            .map { "\(ItemCatalog.name(of: $0.itemID)): \(piece($0))" }
        return [
            "Some gear raises the XP that Prayer or Endurance earns, as a lifting outfit does for your lifts. Pieces multiply together, and an outfit pays a little more once all five are on.",
            (outfits + others).joined(separator: "\n"),
            "All of a day's sittings share the same finds, so three of ten minutes find no more than one of thirty.",
            "Prayer gear is found only in mindful minutes, and Endurance gear only in activities that earn Endurance XP. Each piece asks for a level you have reached in the skill it names. A lost fight never takes them.",
            GearWearCopy.guide,
            "What you have on when your mindful minutes or your activity arrive is what counts."
        ]
    }

    private static func gain(_ multiplier: Double, _ what: String, in activity: ActivityType?) -> String {
        "\(OutfitCopy.percent(multiplier)) \(what)"
            + (activity.map { " from \(ActivityDisplayCopy.title(for: $0).lowercased())" } ?? "")
    }

    private static func known(_ boost: SkillGearBoost) -> (skill: Skill, activity: ActivityType?)? {
        guard let skill = Skill(rawValue: boost.skill) else { return nil }
        guard let raw = boost.activity else { return (skill, nil) }
        return ActivityType(rawValue: raw).map { (skill, $0) }
    }
}
