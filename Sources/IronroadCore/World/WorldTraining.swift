/// The training that shapes the next region (world contract §4, grill decision
/// 33): the last ninety days, not a lifetime, so a player with every skill at
/// 99 still gets a world of their own and a winter of swimming brings a coast.
public enum WorldTraining {
    public static let windowDays = 90

    /// The generator's fifteen numbers, in `WorldRegistry.skillIDs` order, from
    /// the XP each skill earned inside the window.
    ///
    /// Each skill is measured against the busiest one, which counts as a 99.
    /// How much a player trains makes no difference, only what they train. The
    /// numbers go in where levels used to, so the generator itself and every
    /// region it has made stay as they are. Nothing earned gives fifteen ones,
    /// which leaves each land its least chance and the plain moor its best.
    public static func levels(xpBySkill: [Skill: Double]) -> [Int] {
        let busiest = xpBySkill.values.max() ?? 0
        return WorldRegistry.skillIDs.map { id in
            guard busiest > 0, let xp = Skill(rawValue: id).flatMap({ xpBySkill[$0] }) else { return 1 }
            return 1 + Int((98 * xp / busiest).rounded())
        }
    }
}
