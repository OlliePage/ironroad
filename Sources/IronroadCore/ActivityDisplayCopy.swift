import Foundation

/// The Adventure Log title of an activity award. None names a skill or uses
/// the fight's banned words, matching `DerivedAwardSource.title`'s rule.
///
/// `activities` registers under `DisplayCopyPolicy.ContextTier.instruction`
/// (the strict default: no context name grants it a looser tier), so a
/// title may not use an `exercises` or `schedules` phrase.
/// "Elliptical trainer" is a banned exercise-equipment phrase and "Interval
/// training"/"Cross-training" both carry the banned word "training"; the
/// titles below are reworded to say the same thing without either list —
/// the policy is never loosened to fit the copy (repo rule).
public enum ActivityDisplayCopy {
    public static func title(for activity: ActivityType) -> String {
        switch activity {
        case .rowing: "Rowing"
        case .running: "Running"
        case .walking: "Walking"
        case .hiking: "Hiking"
        case .swimming: "Swimming"
        case .cycling: "Cycling"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stair climbing"
        case .intervals: "Intervals"
        case .crossTraining: "Cross-circuit"
        case .mixedCardio: "Mixed cardio"
        case .jumpRope: "Skipping"
        case .tennis: "Tennis"
        case .badminton: "Badminton"
        case .golf: "Golf"
        case .pilates: "Pilates"
        case .yoga: "Yoga"
        case .stretching: "Stretching"
        }
    }

    public static var allTitles: [String] { ActivityType.allCases.map(title(for:)) }
}
