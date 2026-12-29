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

    /// The muscle-memory XP that the tiles above add, summed. A workout's headline
    /// total and its Log badge add this to the earned total so they equal the sum
    /// of the tiles. It counts only skills that have a tile, exactly as `figures`
    /// does, so the bonus is never counted twice or without a tile to show it.
    public static func bonusXP(
        attributions: [WorkoutXPAttributionPayload],
        bonus: [WorkoutXPAttributionPayload]?
    ) -> Double {
        let boosted = figures(attributions: attributions, bonus: bonus)
        return zip(attributions, boosted).reduce(0) { $0 + ($1.1.attribution.xp - $1.0.xp) }
    }
}

extension WorkoutSummaryPayload {
    /// The one total every screen shows for a workout: earned XP plus the
    /// muscle-memory bonus on the skills the workout's tiles show.
    public var totalXPIncludingMuscleMemory: Double {
        totalXP + WorkoutSkillTileFigure.bonusXP(attributions: attributions, bonus: bonusAttributions)
    }
}

extension WorkoutDetailPayload {
    /// The same total from the workout's own page, where the runs, rows and
    /// rides inside it are still receipts of their own: the sum of its tiles.
    public var totalXPIncludingMuscleMemory: Double {
        WorkoutSkillTileFigure.figures(
            attributions: ActivityReceiptMerging.mergedAttributions(attributions, activities: activities),
            bonus: bonusAttributions
        ).reduce(0) { $0 + $1.attribution.xp }
    }
}
