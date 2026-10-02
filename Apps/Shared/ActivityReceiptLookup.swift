import IronroadCore

/// Review fix (finding 1, PR #187, 28 Sep 2026): a Hevy-held activity's
/// credited XP is stored under its own ledger id
/// (`SQLiteActivitySettlement`'s `awardID: activityID`, kept separate on
/// purpose so settlement stays idempotent per activity — see that file's
/// comments), so a Hevy row's own `exercise.totalXP`/the workout's own
/// `totalXP`/`attributions` never include it on the wire. Both apps fold it
/// back in for display here, so a Hevy row and the workout total it rolls
/// up into never contradict the receipt sitting right beneath (or, on the
/// watch, right after) them.
enum ActivityReceiptLookup {
    /// `detail.activities` keyed by the exercise index of each receipt's own
    /// Hevy record (owner decision 6) — shared by the phone, which places a
    /// receipt directly under its exercise, and the watch, which places it
    /// after the whole exercise list but still needs to know which row it
    /// belongs to.
    ///
    /// Review fix (finding 1, PR #228 re-review, 28 Sep 2026): this used to
    /// call `ActivityAwards.exerciseIndex(forActivityID:hevyWorkoutID:)`,
    /// which only parses a Hevy-*founded* activity id
    /// (`"activity-hevy-<workoutID>-<index>"`). A Health-founded activity's
    /// id (`"activity-health-<uuid>"`) never has that shape, even once a
    /// Hevy record has linked to it or is waiting on "Same activity?" — so
    /// that receipt silently never placed under any exercise, though the
    /// server did include it in `detail.activities` and the merged totals
    /// above already counted its XP. `receipt.hevyExerciseIndex` is read
    /// server-side from the Hevy record's own columns instead, so it works
    /// for every founding shape alike.
    static func byExerciseIndex(in detail: WorkoutDetailPayload) -> [Int: ActivityReceiptPayload] {
        guard let activities = detail.activities else { return [:] }
        var result: [Int: ActivityReceiptPayload] = [:]
        for receipt in activities {
            if let index = receipt.hevyExerciseIndex {
                result[index] = receipt
            }
        }
        return result
    }

    /// A settled receipt's total credited XP; an unsettled receipt has
    /// none yet (`credited` is read from `xp_event` rows that settlement
    /// has not written), which is exactly why a still-pending row must show
    /// a pending state rather than a number.
    static func creditedTotalXP(_ receipt: ActivityReceiptPayload?) -> Double {
        receipt?.credited.reduce(0) { $0 + $1.xp } ?? 0
    }

    /// `base` with every activity's credited XP folded in per skill, for
    /// the workout-level total and skill split shown above the exercise
    /// list — must agree with what each row below (and its own receipt)
    /// says it credited.
    static func mergedAttributions(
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

    static func totalXP(_ attributions: [WorkoutXPAttributionPayload]) -> Double {
        attributions.reduce(0) { $0 + $1.xp }
    }
}
