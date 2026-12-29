import Foundation

/// Every sentence the activity scorer can give as the reason for an award,
/// shown on the workout receipt. Gathered into one enumerable type, like
/// `IngestCopy`, so `DisplayCopyRegistry`'s "ingest" context scans every one
/// and `DisplayCopyPolicy` holds them to the app's speech rules. Figures such
/// as the speed factor travel beside the explanation in `ActivityScore`,
/// never interpolated into it, so each message stays a fixed string.
public enum ActivityScoreCopy: String, Sendable, Equatable, CaseIterable {
    case scoredFromDistance
    case scoredFromPower
    case scoredFromHeartRate
    case estimatedFromDuration
    case scoredFromFlexibilityMinutes
    case noDurationRecorded
    case noEvidenceRecorded
    case invalidMeasurement
    case zeroActiveTime
    case distanceWithoutActiveTime
    case activeLongerThanElapsed
    /// Fix round 1, ruling 3: the raw speed, or power's cube-rooted speed
    /// factor, is past `Rules.implausibleSpeedFactor` times the reference —
    /// too fast to be a real reading, so the record is refused rather than
    /// scored at the speed factor's cap.
    case implausiblePace
    /// Stage 3, Task 1: an attested heart-rate figure outside the band it
    /// could plausibly have come from — a buggy or hostile client, never a
    /// real session — is refused rather than paid or recomputed.
    case heartRateUnscoreable

    public var message: String {
        switch self {
        case .scoredFromDistance:
            "Scored from distance and time against this activity's reference pace."
        case .scoredFromPower:
            "Scored from recorded power against this activity's reference pace."
        case .scoredFromHeartRate:
            "No distance or power was recorded, so this was scored from heart rate."
        case .estimatedFromDuration:
            "Estimated from duration, at half the rate a measured activity earns."
        case .scoredFromFlexibilityMinutes:
            "Scored from minutes practised, on the Flexibility curve."
        case .noDurationRecorded:
            "No duration was recorded, so this activity could not be scored."
        case .noEvidenceRecorded:
            "No distance, power, heart rate or duration was recorded, so this activity could not be scored."
        case .invalidMeasurement:
            "A measurement was negative or unreadable, so this activity was not scored."
        case .zeroActiveTime:
            "The active time was recorded as zero, so this activity was not scored."
        case .distanceWithoutActiveTime:
            "Distance was recorded without an active time, so this activity was not scored."
        case .activeLongerThanElapsed:
            "The active time was longer than the whole activity, so this activity was not scored."
        case .implausiblePace:
            "The recorded pace is faster than this activity allows, so this was not scored."
        case .heartRateUnscoreable:
            "The attested heart-rate figure is outside what this activity could plausibly earn, so it was not scored."
        }
    }
}
