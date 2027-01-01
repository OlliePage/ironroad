import Foundation
import IronroadCore

/// What is chosen before START: the kind, and for each kind how far, how long
/// or neither. It is kept, so that the next run opens as the last one was.
public struct RunAim: Codable, Equatable, Sendable {
    public enum Choice: String, Codable, CaseIterable, Sendable { case distance, time, none }

    /// In the order of the list.
    public static let kinds = Array(WorkoutRecordingKind.exercises.joined())
    /// What may be typed. One press goes no further.
    static func metresAllowed(_ activity: ActivityType) -> ClosedRange<Double> {
        switch activity {
        case .cycling: 100...300_000
        case .swimming: 100...20_000
        default: 100...100_000
        }
    }
    static let minutesAllowed = 1.0...720.0

    /// What one kind is set to. The distance is kept while a time is chosen, and the time while a distance is.
    private struct Kept: Codable, Equatable, Sendable {
        var choice = Choice.distance
        var metres: Double
        var minutes: Double
    }

    /// What a kind opens at, and how far one press goes.
    private struct Opening {
        let metres: Double, step: Double, minutes: Double
        static let minutesStep = 5.0

        init(_ activity: ActivityType) {
            (metres, step, minutes) = switch activity {
            case .walking: (3_000, 1_000, 30)
            case .cycling: (20_000, 1_000, 20)
            case .swimming: (1_200, 100, 20)
            case .rowing: (5_000, 500, 10)
            default: (5_000, 1_000, 15)
            }
        }
    }

    public var kind = kinds[0]
    private var keptByKind: [String: Kept] = [:]

    public init() {}

    private static func key(_ kind: WorkoutRecordingKind) -> String { "\(kind.activity.rawValue).\(kind.isIndoor ? "indoor" : "outdoor")" }
    private var opening: Opening { Opening(kind.activity) }
    private var isInMetres: Bool { kind.activity.isToldInMetres }
    private var metresAllowed: ClosedRange<Double> { Self.metresAllowed(kind.activity) }
    private var kept: Kept {
        get { keptByKind[Self.key(kind)] ?? Kept(metres: opening.metres, minutes: opening.minutes) }
        set { keptByKind[Self.key(kind)] = newValue }
    }

    public var choice: Choice {
        get { kept.choice }
        set { kept.choice = newValue }
    }

    /// The distance set for this kind, which is chosen with it.
    public var metres: Double {
        get { kept.metres }
        set { (kept.metres, kept.choice) = (newValue.held(metresAllowed), .distance) }
    }

    /// The same of its time.
    public var minutes: Double {
        get { kept.minutes }
        set { (kept.minutes, kept.choice) = (newValue.held(Self.minutesAllowed), .time) }
    }

    public var target: WorkoutTarget {
        get {
            switch choice {
            case .distance: .metres(metres)
            case .time: .seconds(minutes * 60)
            case .none: .none
            }
        }
        set {
            switch newValue {
            case .metres(let metres): self.metres = metres
            case .seconds(let seconds): minutes = (seconds / 60).rounded()
            case .none: choice = .none
            }
        }
    }

    /// The app's location is only ever asked for where there is a way to measure.
    public var usesLocation: Bool { kind.isMeasured }

    // MARK: The figure

    /// The figure as it is set, in its own unit: kilometres, metres of a row or minutes. Nil with no target.
    public var drum: CrownDrum? {
        let value: Double, step: Double, most: Double
        switch choice {
        case .distance: (value, step, most) = (metres / unitMetres, opening.step / unitMetres, metresAllowed.upperBound / unitMetres)
        case .time: (value, step, most) = (minutes, Opening.minutesStep, Self.minutesAllowed.upperBound)
        case .none: return nil
        }
        // One that was typed may be less than a step.
        return CrownDrum(value: value, step: step, range: min(value, step)...most)
    }
    private var unitMetres: Double { isInMetres ? 1 : 1_000 }

    /// "km", "m" or "min", beside the figure while it is typed. Nil with no target.
    public var typedUnit: String? {
        switch choice {
        case .distance: isInMetres ? RunCopy.metresHead : RunCopy.kilometresHead
        case .time: RunCopy.minutesHead
        case .none: nil
        }
    }

    /// "5 km", "5,000 m", "15 min" or "No target".
    public var words: String { drum.map { words($0.value) } ?? RunCopy.noTarget }

    /// Any figure of the drum: "15 min" where it is chosen, and "20" beside it.
    public func words(_ value: Double, isChosen: Bool = true) -> String {
        DiaryFormat.trimmed(value, maximumDecimals: 2) + (isChosen ? typedUnit.map { " " + $0 } ?? "" : "")
    }

    /// To the next whole step: from 12 minutes to 15, or to 10.
    public mutating func step(_ by: Int) {
        if let drum { set(drum.turned(by: by).value) }
    }
    public var canGoLess: Bool { drum?.above != nil }
    public var canGoMore: Bool { drum?.below != nil }

    /// Takes what was typed, in the unit beside it. False for what is no target, which changes nothing.
    @discardableResult
    public mutating func type(_ words: String) -> Bool {
        // A row's comma is of its thousands. Anywhere else it may stand for the point.
        guard let typed = DistanceEntry.metres(typedUnit == RunCopy.metresHead ? words.replacingOccurrences(of: ",", with: "") : words) else { return false }
        switch choice {
        case .distance:
            // To the ten metres that are shown, or to the whole metre of a row.
            let metres = isInMetres ? typed.rounded() : (typed * 100).rounded() * 10
            guard metresAllowed.contains(metres) else { return false }
            self.metres = metres
        case .time:
            guard Self.minutesAllowed.contains(typed), typed == typed.rounded() else { return false }
            minutes = typed
        case .none: return false
        }
        return true
    }

    private mutating func set(_ value: Double) {
        if choice == .time { minutes = value } else { metres = value * unitMetres }
    }

    /// How long the distance takes, or how far the time goes, by the player's
    /// own runs. Nil before there are two of them, and with no target.
    public func about(_ secondsPerKilometre: Double?) -> String? {
        guard let pace = secondsPerKilometre, pace > 0 else { return nil }
        switch target {
        case .metres(let metres): return RunCopy.about(RunCopy.minutes(max(60, (metres / 1_000 * pace / 60).rounded() * 60)))
        case .seconds(let seconds):
            let metres = seconds / pace * 1_000
            return RunCopy.about(isInMetres ? RunCopy.metres((metres / 50).rounded() * 50) : RaceWords.kilometres(metres))
        case .none: return nil
        }
    }

    // MARK: Kept on this device

    private enum CodingKeys: String, CodingKey { case kind, keptByKind, kilometresByKind }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(WorkoutRecordingKind.self, forKey: .kind)
        if let kept = try values.decodeIfPresent([String: Kept].self, forKey: .keptByKind) {
            for kind in Self.kinds {
                guard let one = kept[Self.key(kind)] else { continue }
                keptByKind[Self.key(kind)] = Kept(choice: one.choice, metres: one.metres.held(Self.metresAllowed(kind.activity)), minutes: one.minutes.held(Self.minutesAllowed))
            }
            return
        }
        // An older app kept steps: whole kilometres on foot, and 500 m of a row. 0 was "No distance".
        let steps = try values.decodeIfPresent([String: Int].self, forKey: .kilometresByKind) ?? [:]
        for kind in Self.kinds {
            guard let count = steps[Self.key(kind)] else { continue }
            let opening = Opening(kind.activity)
            keptByKind[Self.key(kind)] = Kept(choice: count > 0 ? .distance : .none,
                                              metres: count > 0 ? (Double(count) * opening.step).held(Self.metresAllowed(kind.activity)) : opening.metres,
                                              minutes: opening.minutes)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encode(keptByKind, forKey: .keptByKind)
    }

    private static let place = "train.run.aim"
    public static func kept(in defaults: UserDefaults) -> RunAim {
        defaults.data(forKey: place).flatMap { try? JSONDecoder().decode(RunAim.self, from: $0) } ?? RunAim()
    }
    public func keep(in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.place) }
    }
}

private extension Double {
    func held(_ range: ClosedRange<Double>) -> Double { min(max(self, range.lowerBound), range.upperBound) }
}

/// What a run is worth so far, by the scorer.
public struct RunWorth: Equatable, Sendable {
    public struct Next: Equatable, Sendable {
        public let level: Int
        public let metres: Double
        public init(level: Int, metres: Double) {
            self.level = level
            self.metres = metres
        }
    }

    public let total: Double
    public let bySkill: [Skill: Double]
    public let next: Next?

    public init(total: Double, bySkill: [Skill: Double], next: Next?) {
        self.total = total
        self.bySkill = bySkill
        self.next = next
    }
}

/// One skill of a run, from where it stood before to where this brings it. It is the same on the way and at the finish.
public struct RunSkillRow: Equatable, Sendable, Identifiable {
    public let skill: Skill
    /// As they stand before the run is paid.
    public let level: Int, progress: Double
    /// As they stand once it is.
    public let newLevel: Int, newProgress: Double
    /// "+1,971"
    public let toPay: String
    public var id: Skill { skill }

    init(_ skill: Skill, xp: Double, _ player: TrainPlayerFigures) {
        let kept = player.totalsBefore.first { $0.skill == skill.rawValue }
        func totals(_ more: Double) -> SkillTotals {
            SkillTotals(skill: skill, earned: (kept?.earned ?? 0) + more, granted: kept?.granted ?? 0, decayed: kept?.decayed ?? 0, muscleMemory: kept?.muscleMemory ?? 0)
        }
        func progress(_ totals: SkillTotals) -> Double { LevelCurve.progressThroughLevel(fromXP: Int(min(totals.total, 1e15))) }
        let before = totals(0), after = totals(max(0, xp))
        self.skill = skill
        (level, self.progress) = (before.level, progress(before))
        (newLevel, newProgress) = (after.level, progress(after))
        toPay = XPFormat.signed(xp)
    }

    /// Always in the order the game lists them for a run, which is also the most first. A row has an order of
    /// its own, for the same reason. What only a swim trains comes after.
    public static func rows(_ xp: [Skill: Double], _ activity: ActivityType, _ player: TrainPlayerFigures) -> [RunSkillRow] {
        let order: [Skill] = activity == .rowing
            ? [.endurance, .conditioning, .quads, .back, .glutes, .hamstrings, .biceps, .core, .calves]
            : [.endurance, .conditioning, .back, .calves, .quads, .hamstrings, .glutes]
        return xp.sorted {
            (order.firstIndex(of: $0.key) ?? 99, -$0.value.rounded(), $0.key.rawValue) < (order.firstIndex(of: $1.key) ?? 99, -$1.value.rounded(), $1.key.rawValue)
        }
        .map { RunSkillRow($0.key, xp: $0.value, player) }
    }
}

extension [RunSkillRow] {
    /// "4 levels up". Nil until there is one.
    public var levelsUp: String? { RunCopy.levelsUp(reduce(0) { $0 + $1.newLevel - $1.level }) }
}

/// All that a run's pages are drawn from at one instant.
public struct RunReading: Equatable, Sendable {
    public var body: RunBody
    public var now: Date
    /// Nil where nothing measures how far it goes.
    public var signal: DistanceReading.Signal?
    public var heart: HeartRateReading?
    /// 1 to 5, by the player's own figures. Nil without a fresh heart rate, and until their highest is known.
    public var heartZone: Int?
    /// Nil while its XP cannot be known.
    public var worth: RunWorth?
    /// The newest run before this one, of the same activity and in the same place, indoors or out.
    public var before: RunHistoryItem?
    /// Strokes a minute, by the machine. Nil without one.
    public var cadence: Double?
    /// Nobody goes this far in this time, so it has no XP until the distance is put right.
    public var isTooFast: Bool
    /// The race by heart rate beside it. Nil in every other run.
    public var heartRace: HeartRace?

    public init(body: RunBody, now: Date, signal: DistanceReading.Signal?, heart: HeartRateReading? = nil, heartZone: Int? = nil,
                worth: RunWorth? = nil, before: RunHistoryItem? = nil, isTooFast: Bool = false, heartRace: HeartRace? = nil) {
        self.heartRace = heartRace
        self.body = body
        self.now = now
        self.signal = signal
        self.heart = heart
        self.heartZone = heartZone
        self.worth = worth
        self.before = before
        self.isTooFast = isTooFast
    }

    /// Something measures it, or did until the signal was lost.
    var isMeasured: Bool { signal?.measures ?? false }
    /// The link to the machine has gone, and is being made again.
    var isReconnecting: Bool { signal == .lost && body.distanceSource == .machine }
}

/// The words and figures of a run while it goes, and while it is paused. What
/// is not known is nil, and never a 0 or a dash.
public struct RunNumbers: Equatable, Sendable {
    public struct Zone: Equatable, Sendable {
        public let number: Int
        public let time: String
        /// Of the longest of the five.
        public let share: Double
        public let isNow: Bool
        public let isEmpty: Bool
    }

    public struct Split: Equatable, Sendable {
        /// The one it ended at: every one of a run, and every fifth of a ride.
        public let kilometre: Int
        /// The pace, or the speed.
        public let time: String
        /// Longer when faster, 0.2 to 1.
        public let length: Double
        public let isFast: Bool
    }

    public struct Gap: Equatable, Sendable {
        public let words: String
        public let name: String
        public let isInFront: Bool
    }

    public let title: String
    /// Nil where nothing measures it, and until the first fix.
    public let distance: String?
    /// "km", or "m" of a row.
    public let distanceHead: String
    public let isLooking: Bool
    /// Said while `isLooking`.
    public let lookingWords: String
    public let isReconnecting: Bool
    public let clock: String
    /// "5,000 m", as it was set before START. Nil with a time, and with no target.
    public let planned: String?
    /// A time was set, so the clock leads.
    public let isTimed: Bool
    /// "of 15 min", beside the clock.
    public let ofTime: String?
    /// How full the line is, from 0 to 1, where the time alone fills it. Nil
    /// once the way is measured, which has a line of its own.
    public let line: Double?
    /// "Paused 0:48". Nil while it goes.
    public let paused: String?
    public let pace: String?
    /// What its pace is told in, which is one for each of a run, a row and a ride.
    public let unit: PaceUnit
    /// "Pace /km", or "km/h": as the outing is told.
    public let paceHead: String
    public let isFast: Bool
    public let average: String?
    /// "/km", "/500" or "km/h", beside a pace on the wrist.
    public let paceMark: String
    /// Strokes a minute of a row, or turns of a ride's pedals, from a machine that says.
    public let cadence: String?
    public let cadenceHead: String
    /// "+14 m" over "Last time". Nil with nobody to race.
    public let gap: Gap?
    public let xp: String?
    public let next: String?
    /// What it has done for each skill so far. They are all there from the first step, so that nothing moves when the first XP comes.
    public let skills: [RunSkillRow]
    /// "4 levels up", in the place of `next` once there is one. They are given when the run is saved.
    public let levelsUp: String?
    public let beats: String?
    /// Empty with no fresh heart rate, and until the player's highest is known.
    public let zones: [Zone]
    public let splits: [Split]

    public init(_ reading: RunReading) {
        let body = reading.body, active = body.clock.activeSeconds(at: reading.now)
        // "Run" on a treadmill too, and a machine by its own name.
        title = body.isIndoor && [.rowing, .cycling].contains(body.activity) ? body.kind.name : body.kind.family
        let kit = JourneyKit.kit(for: body.activity), unit = kit.pace, isRow = body.activity == .rowing
        distanceHead = isRow ? RunCopy.metresHead : RunCopy.kilometresHead
        self.unit = unit
        paceHead = RunCopy.head(unit)
        paceMark = RunCopy.mark(unit)
        lookingWords = body.distanceSource == .machine ? MachineCopy.joining : body.isEstimate ? RunCopy.countingSteps : RunCopy.lookingForYou
        isReconnecting = reading.isReconnecting
        // In a pause a bike keeps its last, as every other figure keeps its own (board `RidePause`).
        let perMinute = isRow ? reading.cadence : body.clock.isPaused ? body.turns?.held : body.turns?.perMinute(at: reading.now)
        cadence = body.distanceSource != .machine || !reading.isMeasured ? nil
            : reading.isReconnecting ? RunCopy.noPace : perMinute.map { String(Int($0.rounded())) }
        cadenceHead = isRow ? RunCopy.strokes : RunCopy.rpm
        clock = WorkoutLogCopy.clock(active)
        planned = body.plannedMetres.map { body.activity.isToldInMetres ? RunCopy.metres($0) : RunCopy.kilometres($0 / 1_000) }
        let time = body.target.seconds
        isTimed = time != nil
        ofTime = time.map { RunCopy.of(RunCopy.minutes($0)) }
        paused = body.clock.pausedFor(at: reading.now).map { RunCopy.paused(WorkoutLogCopy.clock($0)) }
        let metres = reading.isMeasured ? body.metres : nil
        isLooking = reading.isMeasured && metres == nil
        line = metres == nil && time != nil ? body.reached(at: reading.now) : nil
        distance = metres.map { RunCopy.distance($0, body.activity) }
        // As long to settle as the pace has.
        let own: Double? = metres.flatMap { $0 >= 50 && active >= 15 ? active / $0 * 1_000 : nil }
        average = metres == nil ? nil : own.map(unit.figure) ?? RunCopy.noPace
        pace = metres == nil ? nil : body.pace.pace.map(unit.figure) ?? RunCopy.noPace
        // One pace to be quick by: the ghost's, whoever is in front, or your own with none.
        let ghost = body.race?.race.ghost, usual = ghost.flatMap { $0.kind == .justAhead ? nil : $0.secondsPerKilometre } ?? own
        gap = if let ghost, let race = body.race, race.isMeasured, metres != nil {
            {
                let metres = race.instant(atRaceSeconds: body.clock.raceSeconds(at: reading.now)).gap
                return Gap(words: RaceWords.gap(metres), name: race.isCutOff ? MachineCopy.reconnecting : ghost.name, isInFront: metres.rounded() >= 0)
            }()
        } else { nil }
        isFast = if let now = body.pace.pace, let own = usual { unit.isAsQuick(now, as: own) } else { false }
        xp = metres == nil ? nil : reading.worth.map { RunCopy.xp(XPFormat.whole($0.total)) } ?? RunCopy.xpWaiting
        next = metres.flatMap { Self.level(reading, at: $0) }
        skills = metres == nil ? [] : Self.skills(reading)
        levelsUp = skills.levelsUp

        if let heart = reading.heart, heart.isFresh(at: reading.now) {
            beats = String(Int(heart.beats.rounded()))
            zones = Self.zones(body.zones.seconds, now: reading.heartZone)
        } else {
            (beats, zones) = (nil, [])
        }
        // As the outing is told: a run's by the kilometre, a ride's by every five, and a row's only on a machine (`RowPlain`).
        splits = metres == nil || isRow && body.distanceSource != .machine ? [] : body.splits.map { split in
            let each = split.seconds * 1_000 / kit.splitMetres, reference = usual ?? each
            return Split(kilometre: split.kilometre, time: unit.figure(each),
                         length: min(1, max(0.2, 0.62 + (reference - each) * 0.026)), isFast: unit.isAsQuick(each, as: reference))
        }
    }
}

extension RunNumbers {
    /// None without a zone to be in now.
    static func zones(_ seconds: [Double], now: Int?) -> [Zone] {
        guard let now else { return [] }
        let most = max(1, seconds.max() ?? 1)
        return seconds.enumerated().map { index, time in
            Zone(number: index + 1, time: WorkoutLogCopy.clock(time), share: time / most, isNow: now == index + 1, isEmpty: time < 0.5)
        }
    }

    private static func skills(_ reading: RunReading) -> [RunSkillRow] {
        guard let worth = reading.worth, let player = reading.body.figures else { return [] }
        var xp = worth.bySkill.filter { $0.value > 0 }
        if xp.isEmpty { xp = Dictionary(uniqueKeysWithValues: RunPreview.trained(by: reading.body).map { ($0, 0) }) }
        return RunSkillRow.rows(xp, reading.body.activity, player)
    }

    /// The next level, or the last one reached while no other is on the way in this run.
    private static func level(_ reading: RunReading, at metres: Double) -> String? {
        guard let worth = reading.worth else { return nil }
        let reached = reading.body.race?.stones.passed.last.map { (level: $0.level, atMetres: $0.atMetres) }
        return level(next: worth.next, reached: reached, at: metres, planned: reading.body.flagMetres(at: reading.now), reading.body.activity)
    }

    static func level(next: RunWorth.Next?, reached: (level: Int, atMetres: Double)?, at metres: Double, planned: Double?, _ activity: ActivityType) -> String? {
        if let reached {
            let isBeyond = if let next, let planned { metres < planned && metres + next.metres > planned } else { next == nil }
            // One just reached is told first, whatever comes after it.
            if isBeyond || metres - reached.atMetres < 100 { return RunCopy.waiting(level: reached.level) }
        }
        return next.map { RunCopy.next(level: $0.level, metres: $0.metres, activity) }
    }
}

/// The finish of a run before Save. A run has no sets, so nothing here is about them.
public struct RunFinish: Equatable, Sendable {
    public enum Figure: Equatable, Sendable {
        case distance(String, per: PaceUnit = .perKilometre), time(String, caption: String = RunCopy.time), pace(String, per: PaceUnit = .perKilometre), lastTime(String, isAhead: Bool)

        public var words: String {
            switch self {
            case .distance(let words, _), .time(let words, _), .pace(let words, _), .lastTime(let words, _): words
            }
        }
        public var caption: String {
            switch self {
            case .distance(_, let unit): unit == .per500Metres ? RunCopy.metresHead : RunCopy.kilometresHead
            case .time(_, let caption): caption
            case .pace(_, let unit): RunCopy.head(unit)
            case .lastTime: RunCopy.lastTime
            }
        }
    }

    public let name: String
    public let figures: [Figure]
    /// "33:48 running, 35:48 in all", after a pause.
    public let bothTimes: String?
    /// It ended before the distance or the time that was set. Nil where it did not, with no target, and until the
    /// player has said how far it was.
    public let stopped: StoppedShort?
    /// Nothing measured it, so the player says how far it was. It is asked wherever Save waits for the answer, and of a gym bike, where it does not.
    /// What their steps came to stands in the field already, to be put right.
    public let asksHowFar: Bool
    /// Beside the field.
    public let howFar: String
    /// Of a ride indoors that no machine told the watts of: there is room for the average the bike's screen shows.
    public let asksWatts: Bool
    /// It was left going: what is said of it, and on the wrist. The player can then say how long it was.
    public let leftGoing: String?, leftGoingOnWatch: String?
    /// The time as that field has it.
    public let minutes: String
    /// What the field shows until something is typed.
    public let suggested: String?
    /// Beside the field. A row and a swim are told in metres.
    public let unit: String
    /// Nil where it cannot be known: "XP waiting" then stands alone.
    public let total: String?
    public let skills: [RunSkillRow]
    /// With no distance it waits until the player has said how far, but for a gym bike's. Less than a second is no workout.
    public let canSave: Bool
    /// Under the total, and alone where there is none.
    public let caption: String?

    /// As the field has it. No comma, which some keyboards have for a point.
    public static func typed(_ metres: Double, _ activity: ActivityType) -> String {
        activity.isToldInMetres ? "\(Int(metres.rounded()))" : RunCopy.distance(metres, activity)
    }
    /// Nil for what nobody holds, and for an empty field.
    public static func watts(_ typed: String) -> Double? { Double(typed).flatMap { RunBody.wattsAnybodyHolds.contains($0) ? $0 : nil } }
    /// Seconds, of whole minutes. Nil for an empty field, and for more than a day.
    public static func seconds(_ typed: String) -> Double? { Double(typed).flatMap { (1...1_440).contains($0) ? $0 * 60 : nil } }
    /// Metres. Nil for what is no distance, or is further than anybody goes.
    public static func metres(_ typed: String, _ activity: ActivityType) -> Double? {
        DistanceEntry.metres(typed).map { activity.isToldInMetres ? $0 : $0 * 1_000 }.flatMap { $0 <= 1_000_000 ? $0 : nil }
    }

    private static func leftGoing(_ body: RunBody, end: Date) -> (String?, String?) {
        guard body.asksHowLong, let left = body.leftGoing else { return (nil, nil) }
        let ended = RunCopy.timeOfDay(end)
        return switch left.reason {
        case .paused: (nil, nil)
        case .neverMeasured: (RunCopy.neverMeasured(body.activity), RunCopy.howLongWasIt)
        case .aDay: (RunCopy.leftForADay(body.activity, until: ended), RunCopy.ended(at: ended))
        case .silent: (RunCopy.leftGoing(after: RunCopy.timeOfDay(left.last ?? end), until: ended), RunCopy.ended(at: ended))
        }
    }

    /// A pause shorter than this says nothing about the run.
    private static let leastPause = 1.0

    public init(_ reading: RunReading) {
        let body = reading.body, end = body.end(at: reading.now)
        let active = body.paidSeconds(at: end), all = body.clock.raceSeconds(at: end), isStretch = body.stretches != nil
        name = body.kind.name
        asksHowFar = body.asksHowFar
        howFar = body.isMeasured ? RunCopy.bySteps : RunCopy.howFarDidYouGo
        asksWatts = body.isPaidByPower && body.power?.averageWatts == nil
        (leftGoing, leftGoingOnWatch) = Self.leftGoing(body, end: end)
        minutes = "\(max(1, Int((active / 60).rounded())))"
        suggested = asksHowFar ? (body.isMeasured ? body.metres : body.plannedMetres).map { Self.typed($0, body.activity) } : nil
        unit = body.activity.isToldInMetres ? RunCopy.metresHead : RunCopy.kilometresHead
        let metres = body.distance
        canSave = active >= 1 && !body.needsDistance
        var figures: [Figure] = []
        if let metres, body.isMeasured, !asksHowFar {
            figures.append(.distance(RunCopy.distance(metres, body.activity), per: JourneyKit.kit(for: body.activity).pace))
        }
        if isStretch {
            // Only what was held is paid, so both are said.
            figures = [.time(WorkoutLogCopy.clock(active), caption: StretchCopy.held), .time(WorkoutLogCopy.clock(all), caption: StretchCopy.inAll)]
        } else {
            figures.append(.time(WorkoutLogCopy.clock(active)))
        }
        if let metres, metres > 0, body.hasDistance {
            let unit = JourneyKit.kit(for: body.activity).pace
            figures.append(.pace(unit.figure(active / metres * 1_000), per: unit))
            // Both by race time, which is what a ghost and a medal go by.
            if let before = reading.before, before.distanceMetres > 0, before.raceSeconds > 0 {
                // Raced against it, the gap is the one the road showed, by how that run went and not by its average.
                let race = body.race?.race.ghost.flatMap { $0.kind == .lastTime && $0.joined == nil ? body.race?.gap(at: all) : nil }
                let ahead = Int((race ?? metres - before.distanceMetres / before.raceSeconds * all).rounded())
                figures.append(.lastTime(RunCopy.ahead(ahead), isAhead: ahead >= 0))
            }
        }
        self.figures = figures
        bothTimes = !isStretch && all - active >= Self.leastPause
            ? RunCopy.bothTimes(body.activity, active: WorkoutLogCopy.clock(active), all: WorkoutLogCopy.clock(all)) : nil
        stopped = body.target.metres != nil && !body.hasDistance ? nil
            : StoppedShort(body.activity, target: body.target, metres: metres, activeSeconds: active)
        caption = !canSave ? nil : reading.isTooFast ? RunCopy.checkDistance : RunCopy.xpWaiting
        total = canSave ? reading.worth.map { XPFormat.whole($0.total) } : nil

        guard canSave, let worth = reading.worth, let player = body.figures else {
            skills = []
            return
        }
        skills = RunSkillRow.rows(worth.bySkill.filter { $0.value.rounded(.toNearestOrEven) != 0 }, body.activity, player)
    }
}

/// "Next Kinetic", under the skills. It is made of the server's receipt and
/// nothing else, so with no receipt there is no card and no forge.
public struct KineticCard: Equatable, Sendable {
    public let title: String
    /// Towards the next one, 0 to 1.
    public let progress: Double
    public let words: String
    public let hasForged: Bool

    public init?(_ receipt: KineticsForgeReceipt?, isForged: Bool) {
        guard let receipt, receipt.eligibleUnits > 0 else { return nil }
        let units = isForged ? receipt.remainderAfter : receipt.remainderBefore
        hasForged = isForged && receipt.forged > 0
        title = hasForged ? RunCopy.kinetics(receipt.forged) : RunCopy.nextKinetic
        progress = Double(units) / Double(Kinetics.unitsPerCoin)
        words = RunCopy.towards(XPFormat.whole(KineticsWallet(balance: 0, remainderUnits: units).wholeXP))
    }

    /// The order the forge is given a run's skills in. It strikes the smallest
    /// first and leaves equal ones as they come.
    public static func striking(_ awards: [WorkoutOutcomeSkillAward]) -> [WorkoutOutcomeSkillAward] {
        let order: [Skill] = [.conditioning, .calves, .biceps, .quads, .core, .hamstrings, .back, .glutes, .endurance]
        return awards.sorted { (order.firstIndex(of: $0.skill) ?? 99) < (order.firstIndex(of: $1.skill) ?? 99) }
    }
}
