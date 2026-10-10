import Foundation

/// What one Adventure Log skill tile shows. The stored per-skill split
/// (`attributions`) is the earned XP only; muscle-memory bonus is stored and
/// sent separately (`bonusAttributions`), so the tile adds the two here and
/// never anywhere else.
public struct WorkoutSkillTileFigure: Equatable, Identifiable, Sendable {
    public let attribution: WorkoutXPAttributionPayload
    public let isMuscleMemoryBoosted: Bool

    public var id: String { attribution.id }

    public static func figures(
        attributions: [WorkoutXPAttributionPayload],
        bonus: [WorkoutXPAttributionPayload]?
    ) -> [WorkoutSkillTileFigure] {
        var bonusBySkill: [String: Double] = [:]
        for entry in bonus ?? [] where entry.xp > 0 { bonusBySkill[entry.skill, default: 0] += entry.xp }
        return attributions.map { attribution in
            guard let extra = bonusBySkill[attribution.skill] else {
                return WorkoutSkillTileFigure(attribution: attribution, isMuscleMemoryBoosted: false)
            }
            return WorkoutSkillTileFigure(
                attribution: .init(skill: attribution.skill, displayName: attribution.displayName, xp: attribution.xp + extra),
                isMuscleMemoryBoosted: true)
        }
    }
}
