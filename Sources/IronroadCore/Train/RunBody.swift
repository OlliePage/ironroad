import Foundation

/// A run, a walk, a row or a ride recorded here, from START until the server has it. It holds
/// how far and when, and never where: the route is in a file of its own.
public struct RunBody: Codable, Sendable, Equatable {
    public let runID: UUID
    public let activity: ActivityType
    public let isIndoor: Bool
    /// The distance set before START. Nil for "No distance".
    public let plannedMetres: Double?
    public var clock: ActiveClock
    public var distanceSource: ActivityDistanceSource
    /// Nil while nothing measures it.
    public private(set) var metres: Double?
    /// The total at every ten seconds of race time, pauses and all.
    public private(set) var track: [Double] = []
    public private(set) var pace = RunSplits()
    public var zones = HeartZoneClock()
    public var finishPressedAt: Date?
    /// What the player says at the finish, where nothing measured it to the end.
    public var typedMetres: Double?
    /// The figures on screen never tick down (`RunPreview`).
    public private(set) var highestXP: [Skill: Double] = [:]
    public private(set) var highestTotal = 0.0
    /// The skill `highestXP` was mostly paid to.
    public private(set) var lead: Skill?
    public var save = RunSaveStep.running {
        didSet { if case .healthAnswered(let answer) = save { healthAnswer = answer } }
    }
    /// Kept beside the step, because the steps after it need it too.
    public private(set) var healthAnswer: WorkoutRecorderSave?
    /// Why the server will never take it. It is kept, and not sent again.
    public var setAsideReason: String?
    /// The ghost, the gap and the milestones (`RunBody+Race`). Nil in a run kept by an older build.
    public var race: RaceState?
    /// Read at START and again at Finish. Nil while neither got through.
    public var figures: TrainPlayerFigures?
    /// What a ride's machine says of the effort. Nil until one that measures it is joined.
    public var power: PowerAverage?
    /// What the player read off the bike at the finish, where nothing measured it.
    public var typedWatts: Double?
    /// The turns of the pedals, for a machine that counts them.
    public var turns: TurnCount?
    /// Race time at the last reading.
    private var reachedSeconds = 0.0
    /// The same by the reading's own time, on the Watch, which has it a few seconds late.
    var measuredAt: Double?

    public init(runID: UUID, activity: ActivityType, isIndoor: Bool, plannedMetres: Double?, startedAt: Date,
                distanceSource: ActivityDistanceSource, figures: TrainPlayerFigures? = nil) {
        self.runID = runID
        self.activity = activity
        self.isIndoor = isIndoor
        self.plannedMetres = plannedMetres
        clock = ActiveClock(startedAt: startedAt)
        self.distanceSource = distanceSource
        self.figures = figures
        pace = RunSplits(splitMetres: JourneyKit.kit(for: activity).splitMetres)
    }

    /// What may be typed. The rest is a slip of the finger.
    public static let wattsAnybodyHolds = 1.0...999

    /// Of a ride, over the seconds ridden. Nil when nobody knows, which is never nought.
    public var averageWatts: Double? { typedWatts ?? power?.averageWatts }

    /// A ride indoors is paid by its watts and its time. How far it went is the
    /// machine's own guess, is raced and kept, and is worth nothing.
    public var isPaidByPower: Bool { activity == .cycling && isIndoor }

    /// What the scorer is given of it. The one place that says which figures a workout is paid by.
    public func evidence(metres: Double?, activeSeconds: Double) -> ActivityEvidence {
        ActivityEvidence(activity: activity, source: .health, activeSeconds: activeSeconds,
                         distanceMetres: ActivityScoring.scoredDistance(metres, activity: activity, isIndoor: isIndoor),
                         averageWatts: isPaidByPower ? averageWatts : nil)
    }

    public var kind: WorkoutRecordingKind { .init(activity: activity, isIndoor: isIndoor) }
    /// The road, or the river.
    public var ground: JourneyKit.Ground { JourneyKit.kit(for: activity).ground }

    /// The whole kilometres so far, or every five of a ride.
    public var splits: [RunSplit] { pace.done }

    /// The run's one distance: on screen, in Health, paid and in the track.
    public var distance: Double? { typedMetres ?? metres }

    /// When it ended, if Finish has been pressed, or now.
    public func end(at now: Date) -> Date { finishPressedAt ?? now }

    /// Remembers what was shown, so that it is never shown lower.
    public mutating func keep(_ shown: RunPreviewFigures) {
        (highestXP, highestTotal, lead) = (shown.bySkill, shown.total, shown.lead)
    }

    /// Takes in the total as it stands. The ten-second points passed since the
    /// last reading lie on the straight line between the two, which is what
    /// fills the time the app was closed. A total never falls.
    public mutating func reach(_ total: Double, at now: Date) {
        clock.reach(now)
        let from = metres ?? 0, to = max(from, total), step = Double(ActivityTrackSubmission.stepSeconds)
        let seconds = clock.raceSeconds(at: now)
        while track.count < ActivityTrackSubmission.maximumPoints, Double(track.count + 1) * step <= seconds {
            let point = Double(track.count + 1) * step
            let share = seconds > reachedSeconds ? max(0, (point - reachedSeconds) / (seconds - reachedSeconds)) : 1
            track.append(from + share * (to - from))
        }
        if distanceSource == .watch, metres == nil || to > from { measuredAt = min(seconds, max(0, now.timeIntervalSince(clock.startedAt))) }
        metres = to
        reachedSeconds = max(reachedSeconds, seconds)
        pace.add(metres: to, activeSeconds: clock.activeSeconds(at: now))
    }
}

/// `LiveWorkoutDraft`'s envelope with a run in it. The same file on the disk
/// holds one or the other, so a device has one live workout.
public struct RunDraft: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let run = "run"

    public let schemaVersion: Int
    public let kind: String
    /// An install, not a person.
    public let deviceID: String
    public let revision: Int
    public let updatedAt: Date
    public let body: RunBody

    public init(deviceID: String, revision: Int, updatedAt: Date, body: RunBody) {
        schemaVersion = Self.currentSchemaVersion
        kind = Self.run
        self.deviceID = deviceID
        self.revision = revision
        self.updatedAt = updatedAt
        self.body = body
    }

    /// Dates are written as plain numbers, which come back exactly.
    public func data() throws -> Data { try JSONEncoder().encode(self) }
}
