import Foundation

/// The kind of activity, whichever app recorded it. Hevy templates and
/// HealthKit activity types both map into this one vocabulary at their own
/// boundary; an activity neither maps is reported by that adapter as not
/// scored, so the scorer only ever sees types it has rules for.
public enum ActivityType: String, Sendable, Codable, CaseIterable {
    case rowing, running, walking, hiking, swimming, cycling
    case elliptical, stairClimbing, intervals, crossTraining, mixedCardio, jumpRope
    case tennis, badminton, golf
    case pilates, yoga
}

/// Which app supplied the evidence. Recorded for receipts and linking only:
/// decision D1 forbids the source from changing a score.
public enum ActivitySource: String, Sendable, Codable, CaseIterable {
    case hevy, health
}

/// The rules and scorer for recorded activities (the 22 September 2026
/// decisions, signed off in `qa/calibration/activity-scoring/report.md`).
public enum ActivityScoring {}
