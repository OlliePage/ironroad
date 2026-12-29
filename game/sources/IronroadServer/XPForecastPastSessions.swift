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
    /// The time that was set for it. Missing in a plan from before this, and with none.
    public let plannedSeconds: Double?

    public init(activity: ActivityType, activeSeconds: Double?, elapsedSeconds: Double?, distanceMetres: Double?,
                averageWatts: Double?, heartRateBaseXP: Double?, method: ActivityScoreMethod, plannedSeconds: Double? = nil) {
        self.plannedSeconds = plannedSeconds
        self.activity = activity
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.heartRateBaseXP = heartRateBaseXP
        self.method = method
    }

    /// What a planned exercise would leave behind, so that it is stored, shown
    /// and priced as an activity already done. `usualSpeed` is the player's own
    /// at that kind, in metres a second. Without it a time stands alone, and a
    /// distance goes at the speed the scorer measures the activity by.
    init(planning exercise: PlannedExercisePayload, usualSpeed: Double?) {
        let activity = exercise.kind.activity, version = ScoringVersion.current
        let seconds: Double?, metres: Double?
        switch exercise.target {
        case .seconds(let target): (seconds, metres) = (target, usualSpeed.map { ($0 * target).rounded() })
        case .metres(let target):
            let speed = usualSpeed ?? version.activity?.registry[activity]?.referenceSpeedMetresPerSecond
            (seconds, metres) = (speed.map { (target / $0).rounded() }, target)
        case .none: (seconds, metres) = (nil, nil)
        }
        // A gym bike is paid by its time, however far it says it went.
        let paid = ActivityScoring.scoredDistance(metres, activity: activity, isIndoor: exercise.kind.isIndoor)
        let evidence = ActivityEvidence(activity: activity, source: .health, activeSeconds: seconds, distanceMetres: paid)
        self.init(activity: activity, activeSeconds: seconds, elapsedSeconds: nil, distanceMetres: paid, averageWatts: nil,
                  heartRateBaseXP: nil, method: (try? ActivityScoring.score(evidence, version: version).method) ?? .insufficientEvidence)
    }

    public var title: String { ActivityDisplayCopy.title(for: activity) }

    /// The scorer's own input, as `ActivityRecord.evidence()` builds it.
    public func evidence() -> ActivityEvidence {
        ActivityEvidence(activity: activity, source: .health, activeSeconds: activeSeconds, elapsedSeconds: elapsedSeconds,
                         distanceMetres: distanceMetres, averageWatts: averageWatts,
                         attestedHeartRateBaseXP: heartRateBaseXP, plannedSeconds: plannedSeconds)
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

    /// The ID a planned exercise is stored under, which no session has: one for
    /// each target, for two of the same kind are not the same workout.
    static func exerciseID(_ exercise: PlannedExercisePayload) -> String {
        let target = switch exercise.target {
        case .metres(let metres): "-\(Int(metres.rounded()))m"
        case .seconds(let seconds): "-\(Int(seconds.rounded()))s"
        case .none: ""
        }
        return activityID("exercise-\(exercise.kind.activity.rawValue)-\(exercise.kind.isIndoor ? "indoor" : "outdoor")\(target)")
    }

    /// The same for a lift planned by itself.
    static func liftID(_ templateID: String) -> String { workoutID("exercise-\(templateID)") }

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

/// The past session a plan repeats, kept on the plan as it was when planned. An
/// exercise planned by itself is kept as one that was done the moment it was
/// planned, so that a server older than it reads, names and prices it too.
public struct XPForecastPastSessionSnapshot: Codable, Sendable, Equatable {
    public let source: XPForecastPastSessionSource
    public let occurredAt: Date
    /// Activities only; a workout's exercises are the plan's routine copy.
    public let activity: XPForecastPastActivity?
    /// What was planned, where nothing is repeated. The evidence cannot say it:
    /// not indoors or out, nor whether the time or the distance was set. An
    /// older server passes over the key.
    public let exercise: PlannedExercisePayload?
    /// Set for a lift planned by itself, whose sets are the plan's routine copy.
    /// An older server takes it for a workout already done.
    public let templateID: String?

    /// Nothing is repeated, so it has no day that it was done on.
    var isByItself: Bool { exercise != nil || templateID != nil }

    public init(source: XPForecastPastSessionSource, occurredAt: Date, activity: XPForecastPastActivity?,
                exercise: PlannedExercisePayload? = nil, templateID: String? = nil) {
        self.exercise = exercise
        self.templateID = templateID
        self.source = source
        self.occurredAt = occurredAt
        self.activity = activity
    }
}
