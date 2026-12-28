import Foundation
import HevyKit
import IronroadCore

/// A Health activity as it was recorded, kept on a plan that repeats it: the
/// summary the phone sent (decision 16), never raw samples.
public struct XPForecastPastActivity: Codable, Sendable, Equatable {
    public let activity: ActivityType
    public let activeSeconds: Double?
    public let elapsedSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?
    public let heartRateBaseXP: Double?
    /// How the recorded session was scored.
    public let method: ActivityScoreMethod

    public init(activity: ActivityType, activeSeconds: Double?, elapsedSeconds: Double?, distanceMetres: Double?,
                averageWatts: Double?, heartRateBaseXP: Double?, method: ActivityScoreMethod) {
        self.activity = activity
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.heartRateBaseXP = heartRateBaseXP
        self.method = method
    }

    public var title: String { ActivityDisplayCopy.title(for: activity) }

    /// The scorer's own input, as `ActivityRecord.evidence()` builds it.
    public func evidence() -> ActivityEvidence {
        ActivityEvidence(activity: activity, source: .health, activeSeconds: activeSeconds, elapsedSeconds: elapsedSeconds,
                         distanceMetres: distanceMetres, averageWatts: averageWatts,
                         attestedHeartRateBaseXP: heartRateBaseXP)
    }
}

/// One session already done, as the store reads it for planning again.
public struct XPForecastPastSession: Sendable, Equatable {
    public enum Content: Sendable, Equatable {
        /// The workout's own exercises and sets, as a routine the unchanged
        /// adapter can plan.
        case workout(HevyRoutine)
        case activity(XPForecastPastActivity)
    }

    /// `workout:<workout id>` or `activity:<activity id>`.
    public let id: String
    public let title: String
    public let occurredAt: Date
    public let content: Content
    /// The plan it was started from and the routine it was done from. Only a
    /// workout logged in Ironroad says either; Hevy's and Health's have none.
    public let planID: String?
    public let routineID: String?

    public init(id: String, title: String, occurredAt: Date, content: Content, planID: String? = nil, routineID: String? = nil) {
        self.id = id
        self.title = title
        self.occurredAt = occurredAt
        self.content = content
        self.planID = planID
        self.routineID = routineID
    }

    public static func workoutID(_ workoutID: String) -> String { "workout:\(workoutID)" }
    public static func activityID(_ activityID: String) -> String { "activity:\(activityID)" }

    public var source: XPForecastPastSessionSource {
        if case .activity = content { return .activity }
        return .workout
    }

    /// Workouts are told apart by title, activities by their type, so the
    /// list holds one "Swimming" and one "Push A", each the latest.
    var distinctKey: String {
        switch content {
        case .workout: "workout:" + title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        case .activity(let activity): "activity:" + activity.activity.rawValue
        }
    }

    /// The latest of each distinct session, newest first.
    public static func latestOfEach(_ sessions: [XPForecastPastSession]) -> [XPForecastPastSession] {
        var seen: Set<String> = []
        return sessions.sorted { ($0.occurredAt, $1.id) > ($1.occurredAt, $0.id) }
            .filter { seen.insert($0.distinctKey).inserted }
    }

    /// A stored workout's exercises and sets as a routine. Stored sets have
    /// plain rep counts, never ranges, so no range assumption follows.
    public static func routine(workoutID: String, title: String, exercises: [(title: String, templateID: String?, sets: [HevyRoutineSet])]) -> HevyRoutine {
        HevyRoutine(id: Self.workoutID(workoutID), title: title, exercises: exercises.enumerated().map { index, exercise in
            HevyRoutineExercise(index: Double(index), title: exercise.title, exerciseTemplateID: exercise.templateID,
                                sets: exercise.sets)
        })
    }

    /// A stored set type back to Hevy's, with the ingest placeholder for a
    /// missing type read as missing again.
    public static func setType(stored raw: String) -> HevySetType? {
        raw == WorkoutAdapter.missingSetTypeLabel ? nil : HevySetType(rawValue: raw)
    }
}

/// The past session a plan repeats, kept on the plan as it was when planned.
public struct XPForecastPastSessionSnapshot: Codable, Sendable, Equatable {
    public let source: XPForecastPastSessionSource
    public let occurredAt: Date
    /// Activities only; a workout's exercises are the plan's routine copy.
    public let activity: XPForecastPastActivity?

    public init(source: XPForecastPastSessionSource, occurredAt: Date, activity: XPForecastPastActivity?) {
        self.source = source
        self.occurredAt = occurredAt
        self.activity = activity
    }
}
