import Foundation

/// A run, a walk, a row or a ride recorded here, from START until the server has it. It holds
/// how far and when, and never where: the route is in a file of its own.
public struct RunBody: Codable, Sendable, Equatable {
    public let runID: UUID
    public let activity: ActivityType
    public let isIndoor: Bool
    /// The distance set before START. Nil with a time, and with no target.
    public let plannedMetres: Double?
    /// The time set in its place. Missing in a run kept by an older build.
    public let plannedSeconds: Double?
    /// The plan it was started from. Nil without one, and in a run kept by an older build.
    public let planID: String?
    public var clock: ActiveClock
    public var distanceSource: ActivityDistanceSource
    /// Nil while nothing measures it.
    public private(set) var metres: Double?
    /// The total at every ten seconds of race time, pauses and all.
    public internal(set) var track: [Double] = []
    public private(set) var pace = RunSplits()
    public var zones = HeartZoneClock()
    public var finishPressedAt: Date?
    /// What the player says at the finish, where nothing measured it to the end.
    public var typedMetres: Double?
    /// The figures as they were last shown, for a moment when none can be told (`RunPreview`).
    /// They fall as the run's do. The names are of a time when they did not, and runs on the disk have them.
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
    /// Nil until the server has turned away what comes after the run itself.
    public var turnedAway: TurnedAway?
    /// The ghost, the gap and the milestones (`RunBody+Race`). Nil in a run kept by an older build.
    public var race: RaceState?
    /// Whose heart it is raced by, where nothing says how far (`HeartRace`). Which ride that was, and no heart rate.
    /// Nil in every other run, and in one kept by an older build.
    public var heartRider: HeartRider?
    /// Live recordings need the player's permission and a place in this week's
    /// meetings. Older drafts and local practice races have no profile.
    public var requiresRivalMeeting: Bool?
    /// A swimming target has no race scene in which to keep the name.
    public var swimRivalName: String?
    /// Read at START and again at Finish. Nil while neither got through.
    public var figures: TrainPlayerFigures?
    /// The player has been told once that the time is up. Missing in a run kept by an older build.
    public var toldTimeIsUp: Bool?
    /// What a ride's machine says of the effort. Nil until one that measures it is joined.
    public var power: PowerAverage?
    /// What the player read off the bike at the finish, where nothing measured it.
    public var typedWatts: Double?
    /// The turns of the pedals, for a machine that counts them.
    public var turns: TurnCount?
    /// The machine this one is joined to, and its running total (`SavedMachine`). Nil without one.
    public var machine: SavedMachine?
    /// When it was last known to go on. Nil in a run begun by an older build, which ends when Finish is pressed.
    public internal(set) var signs: OutingSigns?
    /// Finish was pressed long after it was over. Nil in every other run.
    public internal(set) var leftGoing: LeftGoing?
    /// What came on the machine long after the last press (`MachineTurn`), until the player says whose it was.
    public var unclaimed: Unclaimed?
    /// The guided list of a stretch, and how far it has got. Nil for all else.
    public var stretches: StretchSession?
    /// Race time at the last reading.
    private var reachedSeconds = 0.0
    /// The same by the reading's own time, for the Watch's and the step counter's, which come a few seconds late.
    var measuredAt: Double?
    /// The time of the run itself, without its pauses, when the metres last went up. Nil in a run begun by an older build.
    private var wentOnSeconds: Double?

    /// Metres come in steps, from a satellite, a belt and a wrist alike. For so long the time since the last step is not held against the player.
    static let waitsForMetres = 10.0

    public init(runID: UUID, activity: ActivityType, isIndoor: Bool, plannedMetres: Double?, plannedSeconds: Double? = nil, startedAt: Date,
                distanceSource: ActivityDistanceSource, figures: TrainPlayerFigures? = nil, planID: String? = nil) {
        self.planID = planID
        self.runID = runID
        self.activity = activity
        self.isIndoor = isIndoor
        self.plannedMetres = plannedMetres
        self.plannedSeconds = plannedSeconds
        clock = ActiveClock(startedAt: startedAt)
        self.distanceSource = distanceSource
        self.figures = figures
        signs = OutingSigns(startedAt: startedAt)
        pace = RunSplits(splitMetres: JourneyKit.kit(for: activity).splitMetres)
    }

    /// What may be typed. The rest is a slip of the finger.
    public static let wattsAnybodyHolds = 1.0...999

    /// Of a ride, over the seconds ridden. Nil when nobody knows, which is never nought.
    public var averageWatts: Double? { typedWatts ?? power?.averageWatts(until: leftGoing == nil ? nil : finishPressedAt) }

    /// A ride indoors is paid by its watts and its time. How far it went is the
    /// machine's own guess, is raced and kept, and is worth nothing.
    public var isPaidByPower: Bool { activity == .cycling && isIndoor }

    /// What the scorer is given of it. The one place that says which figures a workout is paid by.
    public func evidence(metres: Double?, activeSeconds: Double) -> ActivityEvidence {
        ActivityEvidence(activity: activity, source: .health, activeSeconds: activeSeconds,
                         distanceMetres: ActivityScoring.scoredDistance(metres, activity: activity, isIndoor: isIndoor).flatMap { $0 > 0 ? $0 : nil },
                         averageWatts: isPaidByPower ? averageWatts : nil, plannedSeconds: plannedMetres == nil ? plannedSeconds : nil)
    }

    public var kind: WorkoutRecordingKind { .init(activity: activity, isIndoor: isIndoor) }
    /// The road, or the river.
    public var ground: JourneyKit.Ground { JourneyKit.kit(for: activity).ground }

    /// The whole kilometres so far, or every five of a ride.
    public var splits: [RunSplit] { pace.done }

    /// The run's one distance: on screen, in Health, paid and in the track.
    public var distance: Double? { typedMetres ?? metres }

    /// Whether anything has said how far it went. Less than this reads 0.00 on every
    /// page, and is what a first fix or a machine that nobody moved comes to.
    public var isMeasured: Bool { (metres ?? 0) >= Self.leastMetres }
    private static let leastMetres = 10.0

    /// While this is false `isMeasured` is as well, so the page asks how far it was.
    public var hasDistance: Bool { (typedMetres ?? 0) > 0 || isMeasured }

    /// Worked out from the player's steps. The treadmill's own screen knows better, so at the finish it may be put right.
    public var isEstimate: Bool { distanceSource == .steps }

    /// The finish asks how far it was, or whether what the steps came to is right. A stretch goes nowhere.
    public var asksHowFar: Bool { stretches == nil && (!isMeasured || isEstimate) }

    /// When the distance was last read. START before the first reading.
    public var measuredUntil: Date { clock.startedAt.addingTimeInterval(reachedSeconds) }

    /// Whether Save waits until the player has said how far it was. A gym bike's is
    /// asked for and not needed, because it earns nothing (Ollie, 28 December 2026). A stretch goes nowhere.
    public var needsDistance: Bool { !hasDistance && !isPaidByPower && stretches == nil }

    /// Finish was pressed, and there is something to pay: a second at least, or of a stretch a second held.
    public var canBeSaved: Bool { finishPressedAt.map { paidSeconds(at: $0) >= 1 } == true && !needsDistance }

    /// When it ended, if Finish has been pressed, or now.
    public func end(at now: Date) -> Date { finishPressedAt ?? now }

    public var target: WorkoutTarget {
        plannedMetres.map(WorkoutTarget.metres) ?? plannedSeconds.map(WorkoutTarget.seconds) ?? .none
    }

    /// How much of the target is done, from 0 to 1. Nil with no target, and with a distance set that nothing has measured.
    public func reached(at now: Date) -> Double? {
        let done: Double?
        switch target {
        case .metres(let planned): done = distance.map { $0 / planned }
        case .seconds(let planned): done = clock.activeSeconds(at: end(at: now)) / planned
        case .none: done = nil
        }
        return done.map { min(max($0, 0), 1) }
    }

    /// How far off the flag stands: the distance set, or as far as the pace of
    /// the last half minute goes in what is left of the time set. Nil with no target, and with a time
    /// while nothing measures the way.
    public func flagMetres(at now: Date) -> Double? {
        guard let planned = plannedSeconds, plannedMetres == nil else { return plannedMetres }
        return metres.flatMap { metres in
            // The first metres are too few to foretell anything by.
            guard metres >= 50 else { return JourneyKit.kit(for: activity).usualSpeed * planned }
            let active = clock.activeSeconds(at: end(at: now))
            guard active > 0 else { return nil }
            return metres + max(0, planned - active) * (pace.pace.map { 1_000 / $0 } ?? metres / active)
        }
    }

    /// How far the whole run goes at a pace of so many metres in so many seconds.
    func wholeMetres(metres: Double, seconds: Double) -> Double? {
        plannedMetres ?? plannedSeconds.flatMap { seconds > 0 ? metres * $0 / seconds : nil }
    }

    /// When the time set will be up. Nil while the clock stands, once the
    /// player has been told, and for a moment that is already past.
    public func timeIsUp(from now: Date) -> Date? {
        guard let planned = plannedSeconds, toldTimeIsUp != true, finishPressedAt == nil, !clock.isPaused else { return nil }
        let left = planned - clock.activeSeconds(at: now)
        return left > 0 ? now.addingTimeInterval(left) : nil
    }

    /// Remembers what was shown.
    public mutating func keep(_ shown: RunPreviewFigures) {
        (highestXP, highestTotal, lead) = (shown.bySkill, shown.total, shown.lead)
    }

    /// The time that the metres so far took: up to the last of them, or up to now once no more have come for a while.
    func secondsPaid(at now: Date) -> Double {
        let active = clock.activeSeconds(at: end(at: now))
        return wentOnSeconds.map { active - $0 < Self.waitsForMetres ? min($0, active) : active } ?? active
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
        if [.watch, .steps].contains(distanceSource), metres == nil || to > from { measuredAt = min(seconds, max(0, now.timeIntervalSince(clock.startedAt))) }
        let active = clock.activeSeconds(at: now)
        if metres == nil || to > from { wentOnSeconds = active }
        metres = to
        signs?.reach(to, at: now)
        advanceRival(from: from, at: reachedSeconds, to: to, at: seconds, active: active)
        reachedSeconds = max(reachedSeconds, seconds)
        pace.add(metres: to, activeSeconds: active)
    }
}

/// Metres on a machine that may be the next person's. They are not in the workout, which stands still.
public struct Unclaimed: Codable, Sendable, Equatable {
    /// 0 on a machine that tells no distance.
    public var metres: Double
    /// When the workout stood still for them. More than one when the player went on without an answer.
    public var since: [Date]

    public init(metres: Double, since: [Date]) {
        self.metres = metres
        self.since = since
    }
}

extension RunBody {
    /// The player's answer. Theirs, they had gone on all the time, and are at `total` now.
    public mutating func settle(isOurs: Bool, total: Double?, at now: Date) {
        guard let asked = unclaimed else { return }
        unclaimed = nil
        guard isOurs else { return }
        takeBackTheEnd()
        asked.since.forEach { clock.countAfterAll(from: $0) }
        // Finish was pressed over the question, and ended it then.
        if let end = finishPressedAt { clock.pause(at: end) }
        guard let total else { return }
        // Its track lay level for that long, and now rises over it.
        if let metres, total > metres, let first = asked.since.first {
            let from = max(0, first.timeIntervalSince(clock.startedAt)), step = Double(ActivityTrackSubmission.stepSeconds)
            while Double(track.count) * step > from, track.last == metres { track.removeLast() }
            reachedSeconds = min(reachedSeconds, max(from, Double(track.count) * step))
        }
        reach(total, at: end(at: now))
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
