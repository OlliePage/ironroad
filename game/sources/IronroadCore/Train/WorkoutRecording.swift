import Foundation

// What a workout recorded here says to Apple Health, and what distance and
// heart rate say to it. The parts that hear and speak for Apple are behind the
// protocols in `app/sources/Shared/Train`; nothing here knows of them.

public struct WorkoutRecordingKind: Codable, Sendable, Hashable {
    public let activity: ActivityType
    public let isIndoor: Bool

    public init(activity: ActivityType, isIndoor: Bool) {
        self.activity = activity
        self.isIndoor = isIndoor
    }
}

/// What a run is set to before START. It fills the line and never ends the run.
public enum WorkoutTarget: Codable, Sendable, Equatable {
    case metres(Double), seconds(Double), none

    public var metres: Double? {
        guard case .metres(let metres) = self else { return nil }
        return metres
    }

    public var seconds: Double? {
        guard case .seconds(let seconds) = self else { return nil }
        return seconds
    }
}

/// A workout as Apple Health now holds it.
public struct SavedWorkout: Codable, Sendable, Equatable {
    /// Health's own, in lower case, as `HealthActivitySubmission.workoutUUID` is.
    public let id: String
    public let start: Date
    public let end: Date

    public init(id: String, start: Date, end: Date) {
        self.id = id
        self.start = start
        self.end = end
    }
}

public enum WorkoutRecorderSave: Codable, Sendable, Equatable {
    case saved(SavedWorkout)
    case refused
    /// Ten seconds went by. Health may still save it.
    case noAnswer
}

public enum WorkoutRecorderState: Sendable, Equatable {
    public enum Loss: String, Codable, Sendable { case refused, anotherApp, failed }

    case idle, running, paused
    /// Health is not recording it. The run goes on without.
    case lost(Loss)
}

/// A ride's watts over a few seconds, as Health keeps them.
public struct PowerSample: Sendable, Equatable {
    public let start: Date, end: Date
    public let watts: Double

    public init(start: Date, end: Date, watts: Double) {
        self.start = start
        self.end = end
        self.watts = watts
    }
}

/// What the finish gives to Health.
public struct RecordedFigures: Sendable, Equatable {
    /// Ironroad's own ID for it, which Health keeps with it.
    public let workoutID: String
    public let kind: WorkoutRecordingKind
    public let clock: ActiveClock
    /// Nil when nothing was measured or typed.
    public let metres: Double?
    /// The total at every ten seconds of race time (`ActivityTrackSubmission`).
    public let track: [Double]
    /// Nil when there is no route to draw.
    public let routeFile: URL?
    /// Of a ride on a machine that measures them.
    public let power: [PowerSample]

    public init(workoutID: String, kind: WorkoutRecordingKind, clock: ActiveClock, metres: Double?, track: [Double], routeFile: URL?,
                power: [PowerSample] = []) {
        self.workoutID = workoutID
        self.kind = kind
        self.clock = clock
        self.metres = metres
        self.track = track
        self.routeFile = routeFile
        self.power = power
    }
}

public struct DistanceReading: Sendable, Equatable {
    /// `notShared`: a machine is joined and moves, and never says how far.
    public enum Signal: String, Codable, Sendable {
        case looking, good, lost, refused, notShared
        /// Something measures it, or will, or did until it was lost.
        public var measures: Bool { self != .refused && self != .notShared }
    }

    /// The total since START.
    public let metres: Double
    public let at: Date
    public let signal: Signal

    public init(metres: Double, at: Date, signal: Signal) {
        self.metres = metres
        self.at = at
        self.signal = signal
    }
}

public struct HeartRateReading: Sendable, Equatable {
    public static let freshSeconds = 10.0

    public let beats: Double
    public let at: Date

    public init(beats: Double, at: Date) {
        self.beats = beats
        self.at = at
    }

    /// An older one is not shown: it is not the player's heart now.
    public func isFresh(at now: Date) -> Bool { now.timeIntervalSince(at) <= Self.freshSeconds }
}
