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
    /// How long an iPad waits instead, from when it first saw the workout: its
    /// Health comes over iCloud, where the readings can follow hours behind.
    public static let syncedHeartRateWaitSeconds: TimeInterval = 12 * 3_600

    /// Dates cross the wire in whole milliseconds, and active time in full.
    private static let wireStepSeconds: TimeInterval = 0.001

    /// How long a workout reads from start to end once it has been sent.
    static func windowAsSent(_ workout: RecordedCardioWorkout) -> TimeInterval? {
        guard let body = try? APIJSONCoding.encode([workout.start, workout.end]),
              let sent = try? APIJSONCoding.decode([Date].self, from: body) else { return nil }
        return sent[1].timeIntervalSince(sent[0])
    }

    public static func outcome(
        for workout: RecordedCardioWorkout, maximumHeartRate: Double?, restingHeartRate: Double?,
        version: ScoringVersion, now: Date, firstSeenOverSyncAt: Date? = nil
    ) throws -> HealthActivityOutcome {
        guard let activity = workout.activityType else { return .cannotBeScored }
        let mayStillArrive = firstSeenOverSyncAt.map {
            now.timeIntervalSince(max($0, workout.end)) < syncedHeartRateWaitSeconds
        } ?? (workout.isFromWatch && now.timeIntervalSince(workout.end) < heartRateWaitSeconds)
        let segments = CardioWorkoutScoring.segments(for: workout)
        let active = workout.activeSeconds.map { seconds in
            // More than a rounding over is passed on whole, for the scorer to refuse.
            guard let within = HealthActivities.activeSeconds(seconds, within: workout.duration) else { return seconds }
            // A server without the allowance in `HealthActivities` refuses any
            // more than the times beside it, so what runs past those stops a
            // step inside them.
            guard let window = windowAsSent(workout), within > window else { return within }
            return max(0, window - wireStepSeconds)
        }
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
        case .durationEstimate where segments.isEmpty && mayStillArrive:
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

/// One more try for an outing the server refused because its active time read
/// a rounding past its own window, before `HealthActivities` allowed for that.
/// The phone had given each of them up for good.
public enum HealthActivitySecondTry {
    /// Saved with every activity the server refuses. It does not say why:
    /// `wasRefusedForRounding` works that out again.
    public static let refusalNote = "The server rejected this workout's XP claim."

    /// Whether a saved workout is a refused activity not yet looked at again.
    /// One skipped for any other reason never is.
    public static func isDue(
        savedAwardID: String?, workoutID: String, isSkipped: Bool, note: String?, hadSecondTry: Bool?
    ) -> Bool {
        isSkipped && note == refusalNote && hadSecondTry != true
            && CardioWorkoutScoring.isValidWorkoutID(workoutID)
            && savedAwardID == ActivityAwards.healthRecordID(workoutUUID: workoutID)
    }

    /// Whether the times as sent, in whole milliseconds, leave this workout's
    /// window short of its active time by no more than is now allowed.
    public static func wasRefusedForRounding(_ workout: RecordedCardioWorkout) -> Bool {
        guard let active = workout.activeSeconds, let window = HealthActivityAdapter.windowAsSent(workout)
        else { return false }
        return active > window && HealthActivities.activeSeconds(active, within: window) != nil
    }
}
