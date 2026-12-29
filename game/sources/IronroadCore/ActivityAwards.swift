import Foundation

/// Identity for recorded activities (stages 2–5 of activity scoring). A
/// record is one source's recording; a canonical activity is what is paid,
/// once, whichever sources recorded it (decision D4).
public enum ActivityAwards {
    /// Distinct from `DerivedAwardConstants.awardIDPrefix`, so an activity's
    /// `workout_log` row can never collide with a Hevy workout id or a
    /// legacy Health award on the shared `(workout_id, kind)` marker.
    public static let idPrefix = "activity-"

    public static func isActivityAwardID(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    /// Hevy sets carry no stable id. Hevy edits never re-found activities
    /// (D4: edits stay detection-only), so the exercise's position in the
    /// workout at first ingest is a stable key for that record.
    public static func hevyRecordID(workoutID: String, exerciseIndex: Int) -> String {
        "hevy-\(workoutID)-\(exerciseIndex)"
    }

    public static func healthRecordID(workoutUUID: String) -> String {
        "health-\(workoutUUID.lowercased())"
    }

    /// Derived from the founding record, never generated, so a retried
    /// commit reaches the same row instead of minting a second activity.
    public static func activityID(foundingRecordID: String) -> String {
        idPrefix + foundingRecordID
    }

    /// The workout an activity began in, from its own ID. Nil for one that began in Apple Health.
    public static func workoutID(foundingActivityID id: String) -> String? {
        let prefix = idPrefix + "hevy-"
        guard id.hasPrefix(prefix), let end = id.lastIndex(of: "-"), Int(id[id.index(after: end)...]) != nil else { return nil }
        let from = id.index(id.startIndex, offsetBy: prefix.count)
        return from < end ? String(id[from..<end]) : nil
    }
}

/// One source's recording of one activity, in the scorer's units.
public struct ActivityRecord: Sendable, Equatable {
    public let recordID: String
    public let source: ActivitySource
    public let sourceWorkoutID: String
    public let activity: ActivityType
    public let windowStart: Date
    public let windowEnd: Date
    /// False for Hevy: the window is the enclosing workout, not the row.
    public let windowIsExact: Bool
    public let occurredAt: Date
    public let activeSeconds: Double?
    public let elapsedSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?
    /// Stage 3: present only for a Health record scored by heart rate on the
    /// phone, since the samples behind it never leave it (decision 16).
    public let heartRateBaseXP: Double?
    /// The plan it was started from (`HealthActivities.planHeader`). It pays nothing, and is told by nobody but Ironroad.
    public var planID: String?
    /// The time set before it (`ActivityTrackSubmission.targetHeader`). Nil with none, and where nobody has said.
    public var plannedSeconds: Double?

    public init(
        recordID: String, source: ActivitySource, sourceWorkoutID: String, activity: ActivityType,
        windowStart: Date, windowEnd: Date, windowIsExact: Bool, occurredAt: Date,
        activeSeconds: Double?, elapsedSeconds: Double?, distanceMetres: Double?, averageWatts: Double?,
        heartRateBaseXP: Double? = nil
    ) {
        self.recordID = recordID
        self.source = source
        self.sourceWorkoutID = sourceWorkoutID
        self.activity = activity
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.windowIsExact = windowIsExact
        self.occurredAt = occurredAt
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.heartRateBaseXP = heartRateBaseXP
    }

    public func evidence(flexibilityMinutesEarlierToday: Double = 0) -> ActivityEvidence {
        ActivityEvidence(
            activity: activity, source: source, activeSeconds: activeSeconds,
            elapsedSeconds: elapsedSeconds, distanceMetres: distanceMetres, averageWatts: averageWatts,
            attestedHeartRateBaseXP: heartRateBaseXP,
            flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday, plannedSeconds: plannedSeconds
        )
    }
}

/// What an ingest asks the store to record. The store scores it inside its
/// write transaction, so the flexibility day curve reads committed state.
public struct ActivityAwardRequest: Sendable, Equatable {
    public let record: ActivityRecord
    /// The version whose `activity` rules price the base XP.
    public let rulesVersion: Int

    public init(record: ActivityRecord, rulesVersion: Int) {
        self.record = record
        self.rulesVersion = rulesVersion
    }

    public var activityID: String { ActivityAwards.activityID(foundingRecordID: record.recordID) }
    public var title: String { ActivityDisplayCopy.title(for: record.activity) }
}

public enum ActivityRevisionCause: String, Sendable, Codable, CaseIterable {
    case initial, linked, confirmedSame, separated, correction
}

public enum ActivityLinkState: String, Sendable, Codable, CaseIterable {
    /// The record that created the activity.
    case founding
    /// A sure match (D4), attached to another record's activity.
    case linked
    /// A doubtful match awaiting "Same activity?"; contributes nothing.
    case pending
    /// Answered "Separate": it founded its own activity.
    case separated
}
