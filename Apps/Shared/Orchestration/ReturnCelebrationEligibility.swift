import Foundation
import IronroadCore

/// Dormant until the real game opens and its presentation is approved. A
/// bounded recent-workout list cannot prove an authoritative predecessor.
public enum ReturnCelebrationEligibility {
    public static func candidate(workout: WorkoutSummaryPayload, earlierWorkouts: [WorkoutSummaryPayload],
                                 predecessorIsAuthoritative: Bool, gameIsOpen: Bool) -> String? {
        guard gameIsOpen, predecessorIsAuthoritative, !workout.id.isEmpty,
              let start = workout.startedAt, start.timeIntervalSince1970.isFinite,
              workout.endedAt.timeIntervalSince1970.isFinite, start <= workout.endedAt,
              !earlierWorkouts.isEmpty,
              Set(earlierWorkouts.map(\.id)).count == earlierWorkouts.count,
              earlierWorkouts.allSatisfy({ prior in
                  !prior.id.isEmpty && prior.id != workout.id && prior.endedAt.timeIntervalSince1970.isFinite
                    && prior.endedAt <= start
                    && prior.startedAt.map { $0.timeIntervalSince1970.isFinite && $0 <= prior.endedAt } != false
              }), let latest = earlierWorkouts.map(\.endedAt).max(),
              start.timeIntervalSince(latest) >= 7 * 86_400 else { return nil }
        // Stable candidate only: a future presenter must persist its own
        // account-scoped once-only acknowledgement after actually showing it.
        return workout.id
    }
}
