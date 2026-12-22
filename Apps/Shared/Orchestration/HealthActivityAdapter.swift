import Foundation
import IronroadCore

/// What becomes of one workout recorded in Apple Health.
public enum HealthActivityOutcome: Sendable, Equatable {
    /// Send this summary. The score is the phone's own reading of it, for the
    /// record it keeps.
    case submit(HealthActivitySubmission, score: ActivityScore)
    /// Only its length is known, and the Watch's heart rate may still arrive.
    case waitForHeartRate
    /// Heart rate is its only measure, and there is no maximum to read it by.
    case needsMaximumHeartRate
    case cannotBeScored
}

/// Turns a workout recorded in Apple Health into the summary the server
/// scores, as `HevyActivityAdapter` does for Hevy. Pure: the caller reads
/// Health and supplies the clock.
public enum HealthActivityAdapter {
    /// How long a Watch workout known only by its length waits for its heart
    /// rate. A summary is never revised once sent, so one sent on time alone
    /// stays at half pay however soon the readings follow.
    public static let heartRateWaitSeconds: TimeInterval = 3_600

    public static func outcome(
        for workout: RecordedCardioWorkout, maximumHeartRate: Double?, restingHeartRate: Double?,
        version: ScoringVersion, now: Date
    ) throws -> HealthActivityOutcome {
        guard let activity = workout.activityType else { return .cannotBeScored }
        let segments = CardioWorkoutScoring.segments(for: workout)
        // More than a rounding over is passed on whole, for the scorer to refuse.
        let active = workout.activeSeconds.map { HealthActivities.activeSeconds($0, within: workout.duration) ?? $0 }
        let reference = maximumHeartRate.map { maximum in
            // A resting rate at or above the maximum leaves no reserve; the
            // version's assumed rate stands in for it.
            CardioXP.HeartRateReference(
                maximumHeartRate: maximum, restingHeartRate: restingHeartRate.flatMap { $0 < maximum ? $0 : nil })
        }
        let score = try ActivityScoring.score(
            ActivityEvidence(
                activity: activity, source: .health, activeSeconds: active, elapsedSeconds: workout.duration,
                distanceMetres: workout.scoredDistanceMetres, averageWatts: workout.averageWatts,
                heartRateSegments: segments, heartRateReference: reference),
            version: version)
        switch score.method {
        case .invalid, .insufficientEvidence:
            return .cannotBeScored
        case .durationEstimate where !segments.isEmpty && reference == nil:
            return .needsMaximumHeartRate
        case .durationEstimate where segments.isEmpty && workout.isFromWatch
            && now.timeIntervalSince(workout.end) < heartRateWaitSeconds:
            return .waitForHeartRate
        default:
            return .submit(
                HealthActivitySubmission(
                    submissionID: ActivityAwards.healthRecordID(workoutUUID: workout.id), workoutUUID: workout.id,
                    sourceRevision: 1, activity: activity, startedAt: workout.start, endedAt: workout.end,
                    activeSeconds: active, distanceMetres: workout.scoredDistanceMetres,
                    averageWatts: workout.averageWatts, method: score.method,
                    heartRateBaseXP: score.attestedHeartRateBaseXP, formulaVersion: version.id),
                score: score)
        }
    }
}
