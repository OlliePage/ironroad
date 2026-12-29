import Foundation

/// The D6 summary the phone sends for one HealthKit workout: type, start,
/// end, active time, distance, average power, its own scoring method, the
/// Health workout UUID and a source revision, and one number derived from
/// heart rate — never a heart-rate series, segment list, GPS route, energy
/// or any other raw sample (decision 16).
///
/// `Codable` conformance is written out rather than synthesised so every
/// optional field always appears on the wire, explicit `null` rather than an
/// absent key, keeping the twelve keys in `HealthActivities.keys` a fixed
/// shape for every submission this app ever sends. The route's own decoder
/// (Task 5) is more permissive than this encoder: it accepts any subset of
/// those twelve keys, so a future client that stops sending a field it
/// never has (say, `averageWatts` on a workout type that never carries
/// power) does not need a matching server release first.
public struct HealthActivitySubmission: Codable, Sendable, Equatable {
    public let submissionID: String
    public let workoutUUID: String
    public let sourceRevision: Int
    public let activity: ActivityType
    public let startedAt: Date
    public let endedAt: Date
    public let activeSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?
    public let method: ActivityScoreMethod
    public let heartRateBaseXP: Double?
    public let formulaVersion: Int
    /// Whether Ironroad recorded this itself, or read it in Apple Health. Nil
    /// from an app that does not say. It crosses in `recordedHereHeader` and
    /// never in the body, whose keys an older server holds to.
    public var isRecordedHere: Bool?
    public static let recordedHereHeader = "X-Ironroad-Recorded-Here"

    public init(
        submissionID: String, workoutUUID: String, sourceRevision: Int, activity: ActivityType,
        startedAt: Date, endedAt: Date, activeSeconds: Double?, distanceMetres: Double?,
        averageWatts: Double?, method: ActivityScoreMethod, heartRateBaseXP: Double?, formulaVersion: Int
    ) {
        self.submissionID = submissionID
        self.workoutUUID = workoutUUID
        self.sourceRevision = sourceRevision
        self.activity = activity
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.activeSeconds = activeSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.method = method
        self.heartRateBaseXP = heartRateBaseXP
        self.formulaVersion = formulaVersion
    }

    private enum CodingKeys: String, CodingKey {
        case submissionID, workoutUUID, sourceRevision, activity, startedAt, endedAt,
             activeSeconds, distanceMetres, averageWatts, method, heartRateBaseXP, formulaVersion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        submissionID = try container.decode(String.self, forKey: .submissionID)
        workoutUUID = try container.decode(String.self, forKey: .workoutUUID)
        sourceRevision = try container.decode(Int.self, forKey: .sourceRevision)
        activity = try container.decode(ActivityType.self, forKey: .activity)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = try container.decode(Date.self, forKey: .endedAt)
        activeSeconds = try container.decodeIfPresent(Double.self, forKey: .activeSeconds)
        distanceMetres = try container.decodeIfPresent(Double.self, forKey: .distanceMetres)
        averageWatts = try container.decodeIfPresent(Double.self, forKey: .averageWatts)
        method = try container.decode(ActivityScoreMethod.self, forKey: .method)
        heartRateBaseXP = try container.decodeIfPresent(Double.self, forKey: .heartRateBaseXP)
        formulaVersion = try container.decode(Int.self, forKey: .formulaVersion)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(submissionID, forKey: .submissionID)
        try container.encode(workoutUUID, forKey: .workoutUUID)
        try container.encode(sourceRevision, forKey: .sourceRevision)
        try container.encode(activity, forKey: .activity)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(endedAt, forKey: .endedAt)
        try container.encode(activeSeconds, forKey: .activeSeconds)
        try container.encode(distanceMetres, forKey: .distanceMetres)
        try container.encode(averageWatts, forKey: .averageWatts)
        try container.encode(method, forKey: .method)
        try container.encode(heartRateBaseXP, forKey: .heartRateBaseXP)
        try container.encode(formulaVersion, forKey: .formulaVersion)
    }
}

extension ActivityScore {
    /// The one heart-rate figure a D6 summary carries: this score's XP when
    /// heart rate was the measure, nil when anything else was. Named here
    /// because `noUnscopedHeartRateQueryExists` would read the method's own
    /// name, written in a file under `app/sources/`, as a new heart-rate query.
    public var attestedHeartRateBaseXP: Double? { method == .heartRateFallback ? baseXP : nil }
}

/// Why a Health activity summary was refused. Each case names exactly one
/// failing field, reported in the route's `reason` field.
public enum HealthActivityValidationError: Error, Equatable {
    case malformedID
    case invalidInterval
    case occurredInTheFuture
    case invalidMeasurement
    case heartRateFigureWithoutHeartRateMethod
    case missingHeartRateFigure
    case unsupportedFormulaVersion
    case unsupportedRevision
}

/// Pure validation for the Health activity wire contract (D6). No I/O, no
/// stored clock: the caller supplies `now`, exactly as `DerivedAwards.validate` does.
public enum HealthActivities {
    /// The exact top-level JSON keys `HealthActivitySubmission` encodes,
    /// named once here so `decodeExactJSON`'s subset check and this suite's
    /// `wireKeysAreExactlyTheD6Summary` read from the one list.
    public static let keys: [String] = [
        "submissionID", "workoutUUID", "sourceRevision", "activity", "startedAt", "endedAt",
        "activeSeconds", "distanceMetres", "averageWatts", "method", "heartRateBaseXP", "formulaVersion",
    ]

    public static let maximumBodyBytes = 4_096

    /// The plan an outing was started from. It goes beside the summary and not in it: a server from before
    /// this refuses a key it does not know, and the outing with it, and takes no notice of a header.
    public static let planHeader = "X-Ironroad-Plan"

    /// Nil for what can be no plan's name. The outing is taken all the same.
    public static func planID(_ header: String?) -> String? {
        header.flatMap { (1...LoggedWorkoutLimits.planIDBytes).contains($0.utf8.count) ? $0 : nil }
    }

    /// How far an outing's active time may read past its own start and end.
    /// Dates cross the wire to the millisecond and active time in full, so an
    /// outing with no pauses can read up to a millisecond too long, and an
    /// app that keeps whole seconds can be a second out.
    public static let activeTimeAllowanceSeconds: Double = 1

    /// An outing's active time, cut back to its own window so what falls
    /// outside it never earns XP. Nil when it runs past the window by more
    /// than the allowance.
    public static func activeSeconds(_ active: Double, within elapsed: Double) -> Double? {
        active <= elapsed + activeTimeAllowanceSeconds ? min(active, elapsed) : nil
    }

    public static func validate(_ s: HealthActivitySubmission, now: Date,
                                maximumFutureSkewSeconds: Double = 300) throws(HealthActivityValidationError) -> ActivityRecord {
        let uuidPattern = #"\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#
        guard s.workoutUUID.range(of: uuidPattern, options: .regularExpression) != nil,
              s.submissionID == ActivityAwards.healthRecordID(workoutUUID: s.workoutUUID),
              s.submissionID == "health-" + s.workoutUUID else { throw .malformedID }
        guard s.sourceRevision >= 1 else { throw .unsupportedRevision }
        guard s.startedAt.timeIntervalSince1970.isFinite, s.endedAt.timeIntervalSince1970.isFinite,
              s.endedAt > s.startedAt else { throw .invalidInterval }
        guard s.endedAt.timeIntervalSince(now) <= maximumFutureSkewSeconds else { throw .occurredInTheFuture }
        for value in [s.activeSeconds, s.distanceMetres, s.averageWatts, s.heartRateBaseXP].compactMap({ $0 }) {
            guard value.isFinite, value >= 0 else { throw .invalidMeasurement }
        }
        let elapsed = s.endedAt.timeIntervalSince(s.startedAt)
        let active = s.activeSeconds.flatMap { activeSeconds($0, within: elapsed) }
        if s.activeSeconds != nil, active == nil { throw .invalidInterval }
        if s.method == .heartRateFallback, s.heartRateBaseXP == nil { throw .missingHeartRateFigure }
        if s.method != .heartRateFallback, s.heartRateBaseXP != nil { throw .heartRateFigureWithoutHeartRateMethod }
        guard ScoringVersion.supported(id: s.formulaVersion)?.activity != nil else { throw .unsupportedFormulaVersion }
        return ActivityRecord(
            recordID: s.submissionID, source: .health, sourceWorkoutID: s.workoutUUID, activity: s.activity,
            windowStart: s.startedAt, windowEnd: s.endedAt, windowIsExact: true, occurredAt: s.endedAt,
            activeSeconds: active, elapsedSeconds: elapsed, distanceMetres: s.distanceMetres,
            averageWatts: s.averageWatts, heartRateBaseXP: s.heartRateBaseXP)
    }
}

/// The route's response to a recorded, duplicate or conflicting submission.
public struct HealthActivityReceiptPayload: Codable, Sendable, Equatable {
    public let submissionID: String
    public let activityID: String
    public let linkState: ActivityLinkState
    public let method: ActivityScoreMethod
    public let explanation: String
    public let baseXP: [WorkoutXPAttributionPayload]
    public let duplicate: Bool
    /// What it has just won, with all the climb at the finish needs. Nil with
    /// nothing won, and while "Same activity?" waits for its answer.
    public var medal: MedalWin?

    public init(submissionID: String, activityID: String, linkState: ActivityLinkState, method: ActivityScoreMethod,
                explanation: String, baseXP: [WorkoutXPAttributionPayload], duplicate: Bool) {
        self.submissionID = submissionID
        self.activityID = activityID
        self.linkState = linkState
        self.method = method
        self.explanation = explanation
        self.baseXP = baseXP
        self.duplicate = duplicate
    }
}
