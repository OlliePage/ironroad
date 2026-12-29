/// Where a set's XP went, as the figures under it are written: whole numbers, the most first, that add up to the whole number above them.
public enum SetXPShares {
    public struct Share: Equatable, Sendable {
        public let skill: Skill
        public let xp: Int

        public init(skill: Skill, xp: Int) {
            self.skill = skill
            self.xp = xp
        }
    }

    /// `gains` say how it was divided, and `total` how much there was. A skill whose part rounds to nothing is left out.
    public static func shown(total: Double, gains: [Skill: Double]) -> [Share] {
        let parts = gains.filter { $0.value > 0 }.sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }
        let sum = parts.reduce(0) { $0 + $1.value }, whole = total.rounded(.toNearestOrEven)
        guard sum > 0, whole > 0, whole < Double(Int32.max) else { return [] }
        let figures = WorkoutSkillXPSources.apportion(parts.map { $0.value / sum * whole }, to: Int(whole))
        return zip(parts, figures).filter { $0.1 > 0 }.map { Share(skill: $0.0.key, xp: $0.1) }
    }
}
