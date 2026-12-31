import Foundation

/// Where a run's distance came from.
public enum ActivityDistanceSource: String, Codable, Sendable {
    case gps, typed, machine, watch
    /// The iPhone's step counter, on a treadmill. An older server does not know it, and refuses the track.
    case steps
}

/// Who won the race that a run was, kept beside its track so that every device tells the same score.
public enum RaceWinner: String, Codable, Sendable {
    case ghost, you
    /// It was run with nobody, or against a ghost that was changed on the way.
    case nobody
}

/// `POST /activities/track`: how far a run had gone at every ten seconds of its
/// race time, which runs from START to the end and does not stop for a pause
/// (Ollie, 28 December 2026). A pause or a stop is the same figure again. It
/// says how far and when, never where, and no heart rate: the route refuses a
/// body with any other key in it.
public struct ActivityTrackSubmission: Codable, Sendable, Equatable {
    public static let stepSeconds = 10
    /// Twelve hours.
    public static let maximumPoints = 4_320
    public static let maximumBodyBytes = 65_536
    public static let keys: Set<String> = [
        "recordID", "runID", "activity", "startedAt", "endedAt", "activeSeconds", "distanceMetres", "isIndoor",
        "distanceSource", "stepSeconds", "metres",
    ]

    /// The run's ID in `POST /activities/health`: `ActivityAwards.healthRecordID`.
    public let recordID: String
    public let runID: String
    public let activity: ActivityType
    public let startedAt: Date
    public let endedAt: Date
    public let activeSeconds: Double
    public let distanceMetres: Double
    public let isIndoor: Bool
    public let distanceSource: ActivityDistanceSource
    public let stepSeconds: Int
    /// The total at `(index + 1) * stepSeconds` seconds after START. Empty
    /// for a distance that was typed.
    public let metres: [Double]
    /// What was set before START. It goes beside the track and not in it (`targetHeader`), because a server from before
    /// this refuses a key it does not know and takes no notice of a header.
    public var target = WorkoutTarget.none
    /// Who won it, beside the track for the same reason (`raceHeader`). Nil from an app that does not say.
    public var wonBy: RaceWinner?

    private enum CodingKeys: String, CodingKey {
        case recordID, runID, activity, startedAt, endedAt, activeSeconds, distanceMetres, isIndoor, distanceSource, stepSeconds, metres
    }

    public static let targetHeader = "X-Ironroad-Target"
    /// Echo the accepted meeting alongside the track. Never a claim to an item or a verdict.
    public var rowMeetingID: UUID?
    public static let rowMeetingHeader = "X-Ironroad-Row-Meeting"
    /// "ghost", "you" or "nobody". A word that is none of them says nothing, and the track is taken all the same.
    public static let raceHeader = "X-Ironroad-Race"

    /// "5000 m", "1800 s", or nil with none.
    public static func header(_ target: WorkoutTarget) -> String? {
        switch target {
        case .metres(let metres): "\(metres) m"
        case .seconds(let seconds): "\(seconds) s"
        case .none: nil
        }
    }

    /// No target for what can be none. The track is taken all the same.
    public static func target(_ header: String?) -> WorkoutTarget {
        let parts = (header ?? "").split(separator: " ")
        guard parts.count == 2, let value = Double(parts[0]), value.isFinite, value > 0 else { return .none }
        switch parts[1] {
        case "m" where value <= LoggedWorkoutLimits.metres: return .metres(value)
        case "s" where value <= LoggedWorkoutLimits.length: return .seconds(value)
        default: return .none
        }
    }

    /// Keeps `metres` to a tenth, which is what fits a long run in the body.
    public init(recordID: String, runID: String, activity: ActivityType, startedAt: Date, endedAt: Date, activeSeconds: Double,
                distanceMetres: Double, isIndoor: Bool, distanceSource: ActivityDistanceSource,
                stepSeconds: Int = ActivityTrackSubmission.stepSeconds, metres: [Double]) {
        self.recordID = recordID
        self.runID = runID
        self.activity = activity
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.activeSeconds = activeSeconds
        self.distanceMetres = distanceMetres
        self.isIndoor = isIndoor
        self.distanceSource = distanceSource
        self.stepSeconds = stepSeconds
        self.metres = metres.map { ($0 * 10).rounded() / 10 }
    }

    /// From START to the end, pauses and all: what a race is won on.
    public var raceSeconds: Double { endedAt.timeIntervalSince(startedAt) }

    /// Nil when it can be kept, or the reason it cannot.
    public func validate() -> String? {
        guard stepSeconds == Self.stepSeconds else { return "invalid_step" }
        guard metres.count <= Self.maximumPoints else { return "too_many_points" }
        guard (1...128).contains(recordID.utf8.count), (1...128).contains(runID.utf8.count), endedAt > startedAt,
              activeSeconds.isFinite, activeSeconds > 0,
              HealthActivities.activeSeconds(activeSeconds, within: endedAt.timeIntervalSince(startedAt)) != nil,
              distanceMetres.isFinite, distanceMetres >= 0, metres.allSatisfy({ $0.isFinite && $0 >= 0 })
        else { return "invalid_figures" }
        guard zip(metres, metres.dropFirst()).allSatisfy({ $0 <= $1 }) else { return "not_rising" }
        guard let last = metres.last else { return nil }
        guard abs(Double(metres.count) - (raceSeconds / Double(stepSeconds)).rounded(.down)) <= 1 else { return "wrong_length" }
        return last > distanceMetres * 1.05 ? "past_the_distance" : nil
    }
}

/// `POST /activities/races`: who won the runs that the server has already and
/// was never told of, because they were run before it could keep that. What it
/// knows stands, and a run it does not have is passed over.
public struct RaceWinnersSubmission: Codable, Sendable, Equatable {
    public struct Race: Codable, Sendable, Equatable {
        /// `RunHistoryItem.recordID`.
        public let recordID: String
        public let wonBy: RaceWinner

        public init(recordID: String, wonBy: RaceWinner) {
            self.recordID = recordID
            self.wonBy = wonBy
        }
    }

    public static let most = 200
    public static let maximumBodyBytes = 65_536
    public static let keys: Set<String> = ["races"]

    public let races: [Race]

    public init(races: [Race]) { self.races = races }

    public var isValid: Bool { (1...Self.most).contains(races.count) && races.allSatisfy { (1...128).contains($0.recordID.utf8.count) } }
}

/// One earlier run, for choosing what to race.
public struct RunHistoryItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    /// What `GET /activities/track/:recordID` is asked for. Optional because
    /// older runs will have none.
    public let recordID: String?
    public let title: String
    public let startedAt: Date
    public let activeSeconds: Double
    /// From start to end, pauses and all. The pace beside a run to race, and
    /// its medal, come from this. The active time when nothing longer is known.
    public let raceSeconds: Double
    public let distanceMetres: Double
    /// Whether there are points to race. A typed distance has none.
    public let hasTrack: Bool
    /// A `LogBadge`, as the word that was sent.
    public let source: String
    /// The workout it was part of: two sets of one never both have a medal.
    public let workoutID: String?
    public let medal: Medal?
    /// The distance it is ranked at (`MedalKind.distance`). Nil when too short.
    public let distance: Double?
    /// A treadmill, a gym bike, a pool or a rowing machine, where that is
    /// known. One indoors is never raced against one outdoors. Nil from an older server.
    public let isIndoor: Bool?
    /// Who won its race. Nil from an older server, and for a run that nobody told it of.
    public var wonBy: RaceWinner?

    public init(id: String, recordID: String?, title: String, startedAt: Date, activeSeconds: Double, raceSeconds: Double,
                distanceMetres: Double, hasTrack: Bool, source: String, workoutID: String? = nil, medal: Medal? = nil, distance: Double? = nil,
                isIndoor: Bool? = nil, wonBy: RaceWinner? = nil) {
        self.id = id
        self.recordID = recordID
        self.title = title
        self.startedAt = startedAt
        self.activeSeconds = activeSeconds
        self.raceSeconds = raceSeconds
        self.distanceMetres = distanceMetres
        self.hasTrack = hasTrack
        self.source = source
        self.workoutID = workoutID
        self.medal = medal
        self.distance = distance
        self.isIndoor = isIndoor
        self.wonBy = wonBy
    }
}

/// `GET /activities/history`, newest first.
public struct RunHistoryPayload: Codable, Sendable, Equatable {
    public static let defaultLimit = 100
    public static let limits = 1...200

    public let items: [RunHistoryItem]
    /// Sent back as `before` for the next page. Missing on the last one.
    public let next: String?

    public init(items: [RunHistoryItem], next: String?) {
        self.items = items
        self.next = next
    }
}

/// `GET /activities/track/:recordID`.
public struct ActivityTrackPayload: Codable, Sendable, Equatable {
    public let activeSeconds: Double
    public let raceSeconds: Double
    public let distanceMetres: Double
    public let stepSeconds: Int
    public let metres: [Double]

    public init(activeSeconds: Double, raceSeconds: Double, distanceMetres: Double, stepSeconds: Int, metres: [Double]) {
        self.activeSeconds = activeSeconds
        self.raceSeconds = raceSeconds
        self.distanceMetres = distanceMetres
        self.stepSeconds = stepSeconds
        self.metres = metres
    }
}
