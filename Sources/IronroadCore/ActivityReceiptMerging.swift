import Foundation

/// How a Hevy workout's Health activity receipts are placed against its
/// exercises and folded into its per-skill figures. The apps' `ActivityReceiptLookup`
/// and `WorkoutSkillXPSources` both go through this one rule, so an exercise
/// page, the workout's skill tiles and a skill's source list cannot disagree
/// about which receipt belongs to which exercise.
public enum ActivityReceiptMerging {
    /// `detail.activities` keyed by the exercise index of each receipt's own
    /// Hevy record. When two receipts claim one index the later one wins,
    /// which is what the exercise page shows.
    public static func byExerciseIndex(in detail: WorkoutDetailPayload) -> [Int: ActivityReceiptPayload] {
        guard let activities = detail.activities else { return [:] }
        var result: [Int: ActivityReceiptPayload] = [:]
        for receipt in activities {
            if let index = receipt.hevyExerciseIndex {
                result[index] = receipt
            }
        }
        return result
    }

    /// `base` with every activity's credited XP folded in per skill, for the
    /// workout-level total and skill tiles.
    public static func mergedAttributions(
        _ base: [WorkoutXPAttributionPayload], activities: [ActivityReceiptPayload]?
    ) -> [WorkoutXPAttributionPayload] {
        guard let activities, !activities.isEmpty else { return base }
        var totals: [Skill: Double] = [:]
        for attribution in base {
            guard let skill = Skill(rawValue: attribution.skill) else { continue }
            totals[skill, default: 0] += attribution.xp
        }
        for receipt in activities {
            for attribution in receipt.credited {
                guard let skill = Skill(rawValue: attribution.skill) else { continue }
                totals[skill, default: 0] += attribution.xp
            }
        }
        return Skill.allCases.compactMap { skill in
            totals[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
    }
}
