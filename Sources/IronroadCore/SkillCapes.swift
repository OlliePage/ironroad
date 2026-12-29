import Foundation

/// The three capes that are given, never found. The server gives one when XP
/// lands in its skill and the skill stands at level 99, to anybody who does not
/// have it already.
public enum SkillCapes {
    public static let level = LevelCurve.maximumLevel

    /// In the order the skills are shown.
    public static let all: [(skill: Skill, itemID: ItemID)] = [
        (.chest, "cape_of_the_iron_bar"), (.endurance, "cape_of_the_long_road"), (.prayer, "cape_of_the_still_hour")
    ]

    public static let itemIDs = Set(all.map(\.itemID))

    public static func cape(for skill: Skill) -> ItemID? { all.first { $0.skill == skill }?.itemID }

    /// The skill a cape stands for. Nil for anything that is not one.
    public static func skill(of itemID: ItemID) -> Skill? { all.first { $0.itemID == itemID }?.skill }

    /// The capes to give somebody who stands at `levelsBySkill` today. A skill
    /// that has faded below 99 gives nothing, whatever it once was.
    public static func due(levelsBySkill: [Skill: Int], held: Set<ItemID>) -> [ItemID] {
        all.filter { (levelsBySkill[$0.skill] ?? LevelCurve.minimumLevel) >= level && !held.contains($0.itemID) }.map(\.itemID)
    }
}
