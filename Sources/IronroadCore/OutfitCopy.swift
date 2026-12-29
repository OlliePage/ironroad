import Foundation

/// What the app says about lifting outfits. Every number comes from the rules,
/// so the words cannot drift from what the server pays.
public enum OutfitCopy {
    /// One piece, on its own details and on a find.
    public static func piece(_ multiplier: Double) -> String { "\(percent(multiplier)) XP from every lift" }

    /// Everything worn, on the Equipment screen.
    public static func worn(_ multiplier: Double) -> String { "Lifting outfit \(percent(multiplier)) XP on every lift" }

    /// Everything worn, on a lifting skill's own page.
    public static func skillEffect(_ multiplier: Double, on skill: Skill) -> String {
        "\(percent(multiplier)) \(skill.displayName) XP from every lift"
    }

    /// Beside whatever puts a piece on or takes it off, and in the guide.
    public static let whatCounts = "What you have on when your lifts arrive is what counts."

    /// One outfit in the guide's table.
    public struct GuideRow: Equatable, Sendable, Identifiable {
        public let grade: OutfitGrade
        public let opensAt: String
        public let piece: String
        public let allFive: String
        public var id: OutfitGrade { grade }
    }

    public static func guideRows(_ rules: OutfitRules = .v1) -> [GuideRow] {
        OutfitGrade.allCases.compactMap { grade in
            rules.grades[grade].map {
                GuideRow(grade: grade, opensAt: "from level \($0.opensAtLevel)",
                         piece: "\(percent($0.pieceMultiplier)) a piece",
                         allFive: "\(percent($0.fullOutfitMultiplier)) for all five")
            }
        }
    }

    /// The guide's paragraphs.
    public static func guide(_ rules: OutfitRules = .v1) -> [String] {
        let outfits = guideRows(rules).map { "\($0.grade.displayName) · \($0.opensAt): \($0.piece), \($0.allFive)" }
        return [
            "Wearing a lifting outfit raises the XP you earn from every lift. Each outfit has five pieces: head, body, legs, hands and feet. You can mix pieces from different outfits, and their boosts multiply together.",
            outfits.joined(separator: "\n"),
            "Each piece asks for a level you have reached in any lifting skill. Lifts still earn XP without an outfit, but much less. \(whatCounts)",
            GearWearCopy.guide,
            "You find pieces by lifting: the more you lift at once, the better your chance. A lost fight never takes them."
        ]
    }

    /// Never reaches a thousand, so it needs no comma for the house face to draw.
    static func percent(_ multiplier: Double) -> String { "+\(String(format: "%.0f", (multiplier - 1) * 100))%" }
}
