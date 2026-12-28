import Foundation
import IronroadCore

/// What is chosen before START: the kind, and for each kind how far. It is
/// kept, so that the next run opens as the last one was.
public struct RunAim: Codable, Equatable, Sendable {
    /// In the order of the panel.
    public static let kinds: [WorkoutRecordingKind] = [
        .init(activity: .running, isIndoor: false), .init(activity: .running, isIndoor: true),
        .init(activity: .walking, isIndoor: false), .init(activity: .walking, isIndoor: true),
        .init(activity: .rowing, isIndoor: true),
    ]
    public static let furthest = 42
    static let first = 5

    public var kind = kinds[0]
    /// By kind, in steps of its own: whole kilometres, or 500 m of a row. 0 is "No distance".
    private var kilometresByKind: [String: Int] = [:]

    public init() {}

    private var key: String { "\(kind.activity.rawValue).\(kind.isIndoor ? "indoor" : "outdoor")" }

    private var isRow: Bool { kind.activity == .rowing }
    private var stepMetres: Double { isRow ? 500 : 1_000 }
    /// 42 km in either.
    private var mostSteps: Int { isRow ? Self.furthest * 2 : Self.furthest }
    private var steps: Int {
        get { min(mostSteps, max(0, kilometresByKind[key] ?? (isRow ? Self.first * 2 : Self.first))) }
        set { kilometresByKind[key] = min(mostSteps, max(0, newValue)) }
    }

    /// Nil for "No distance". On foot it is set in whole kilometres.
    public var kilometres: Int? {
        get { steps == 0 ? nil : Int(Double(steps) * stepMetres / 1_000) }
        set { steps = Int(Double(newValue ?? 0) * 1_000 / stepMetres) }
    }
    public var plannedMetres: Double? { steps == 0 ? nil : Double(steps) * stepMetres }
    public var words: String { plannedMetres.map { isRow ? RunCopy.metres($0) : RunCopy.kilometres(Int($0 / 1_000)) } ?? RunCopy.noDistance }
    public var canGoNearer: Bool { steps > 0 }
    public var canGoFurther: Bool { steps < mostSteps }
    /// The app's location is only ever asked for where there is a way to measure.
    public var usesLocation: Bool { !kind.isIndoor }

    public mutating func step(_ by: Int) { steps += by }

    // MARK: Kept on this device

    private static let place = "train.run.aim"
    public static func kept(in defaults: UserDefaults) -> RunAim {
        defaults.data(forKey: place).flatMap { try? JSONDecoder().decode(RunAim.self, from: $0) } ?? RunAim()
    }
    public func keep(in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.place) }
    }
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

/// All that a run's pages are drawn from at one instant.
public struct RunReading: Equatable, Sendable {
    public var body: RunBody
    public var now: Date
    /// Nil where nothing measures how far it goes.
    public var signal: DistanceReading.Signal?
    public var heart: HeartRateReading?
    /// 1 to 5, by the player's own figures.
    public var heartZone: Int?
    /// Nil while its XP cannot be known.
    public var worth: RunWorth?
    /// The newest run before this one, of the same activity.
    public var before: RunHistoryItem?
    /// Strokes a minute, by the machine. Nil without one.
    public var cadence: Double?
    /// Nobody goes this far in this time, so it has no XP until the distance is put right.
    public var isTooFast: Bool

    public init(body: RunBody, now: Date, signal: DistanceReading.Signal?, heart: HeartRateReading? = nil, heartZone: Int? = nil,
                worth: RunWorth? = nil, before: RunHistoryItem? = nil, isTooFast: Bool = false) {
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
        public let kilometre: Int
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
    /// "5,000 m", as it was set before START. Nil for "No distance".
    public let planned: String?
    /// "Paused 0:48". Nil while it goes.
    public let paused: String?
    public let pace: String?
    public let isFast: Bool
    public let average: String?
    /// "Pace /km", or "Pace /500 m".
    public let paceHead: String
    /// "/km", or "/500", beside a pace on the wrist.
    public let paceMark: String
    /// Strokes a minute, for a row on a machine that says.
    public let cadence: String?
    /// "+14 m" over "Last time". Nil with nobody to race.
    public let gap: Gap?
    public let xp: String?
    public let next: String?
    public let beats: String?
    /// Empty with no fresh heart rate.
    public let zones: [Zone]
    public let splits: [Split]

    public init(_ reading: RunReading) {
        let body = reading.body, active = body.clock.activeSeconds(at: reading.now)
        title = switch body.activity {
        case .walking: RunCopy.walk
        case .rowing: RunCopy.rowingMachine
        default: RunCopy.run
        }
        let unit = JourneyKit.kit(for: body.activity).pace, isRow = unit == .per500Metres
        (distanceHead, paceHead) = isRow ? (RunCopy.metresHead, RunCopy.rowPace) : (RunCopy.kilometresHead, RunCopy.pace)
        paceMark = isRow ? RunCopy.each500 : RunCopy.eachKilometre
        lookingWords = body.distanceSource == .machine ? MachineCopy.joining : RunCopy.lookingForYou
        isReconnecting = reading.isReconnecting
        cadence = body.distanceSource != .machine || !reading.isMeasured ? nil
            : reading.isReconnecting ? RunCopy.noPace : reading.cadence.map { String(Int($0.rounded())) }
        clock = WorkoutLogCopy.clock(active)
        planned = body.plannedMetres.map { body.activity == .rowing ? RunCopy.metres($0) : RunCopy.kilometres(Int($0 / 1_000)) }
        paused = body.clock.pausedFor(at: reading.now).map { RunCopy.paused(WorkoutLogCopy.clock($0)) }
        let metres = reading.isMeasured ? body.metres : nil
        isLooking = reading.isMeasured && metres == nil
        distance = metres.map { isRow ? RunCopy.wholeMetres($0) : RunCopy.distance($0) }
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
        isFast = if let now = body.pace.pace, let own = usual { now.rounded() <= own.rounded() } else { false }
        xp = metres == nil ? nil : reading.worth.map { RunCopy.xp(XPFormat.whole($0.total)) } ?? RunCopy.xpWaiting
        next = metres.flatMap { Self.level(reading, at: $0) }

        if let heart = reading.heart, heart.isFresh(at: reading.now) {
            beats = String(Int(heart.beats.rounded()))
            let seconds = body.zones.seconds, most = max(1, seconds.max() ?? 1)
            zones = seconds.enumerated().map { index, time in
                Zone(number: index + 1, time: WorkoutLogCopy.clock(time), share: time / most, isNow: reading.heartZone == index + 1, isEmpty: time < 0.5)
            }
        } else {
            (beats, zones) = (nil, [])
        }
        splits = metres == nil ? [] : body.splits.map { split in
            let reference = usual ?? split.seconds
            return Split(kilometre: split.kilometre, time: unit.figure(split.seconds),
                         length: min(1, max(0.2, 0.62 + (reference - split.seconds) * 0.026)), isFast: split.seconds.rounded() <= reference.rounded())
        }
    }
}

extension RunNumbers {
    /// The next level, or the last one reached while no other is on the way in this run.
    private static func level(_ reading: RunReading, at metres: Double) -> String? {
        guard let worth = reading.worth else { return nil }
        let next = worth.next, planned = reading.body.plannedMetres
        if let reached = reading.body.race?.stones.passed.last {
            let isBeyond = if let next, let planned { metres < planned && metres + next.metres > planned } else { next == nil }
            // One just reached is told first, whatever comes after it.
            if isBeyond || metres - reached.atMetres < 100 { return RunCopy.waiting(level: reached.level) }
        }
        return next.map { RunCopy.next(level: $0.level, metres: $0.metres) }
    }
}

/// The finish of a run before Save. A run has no sets, so nothing here is about them.
public struct RunFinish: Equatable, Sendable {
    public enum Figure: Equatable, Sendable {
        case distance(String, per: PaceUnit = .perKilometre), time(String), pace(String, per: PaceUnit = .perKilometre), lastTime(String, isAhead: Bool)

        public var words: String {
            switch self {
            case .distance(let words, _), .time(let words), .pace(let words, _), .lastTime(let words, _): words
            }
        }
        public var caption: String {
            switch self {
            case .distance(_, let unit): unit == .perKilometre ? RunCopy.kilometresHead : RunCopy.metresHead
            case .time: RunCopy.time
            case .pace(_, let unit): unit == .perKilometre ? RunCopy.pace : RunCopy.rowPace
            case .lastTime: RunCopy.lastTime
            }
        }
    }

    public struct SkillRow: Equatable, Sendable, Identifiable {
        public let skill: Skill
        /// As they stand before the run is paid.
        public let level: Int, progress: Double
        public let toPay: String
        public var id: Skill { skill }
    }

    public let name: String
    public let figures: [Figure]
    /// "33:48 running, 35:48 in all", after a pause.
    public let bothTimes: String?
    /// Nothing measured it, so the player says how far it was.
    public let asksHowFar: Bool
    /// What the field shows until something is typed.
    public let suggested: String?
    /// Beside the field. A row is told in metres.
    public let unit: String
    /// Nil where it cannot be known: "XP waiting" then stands alone.
    public let total: String?
    public let skills: [SkillRow]
    /// Without a distance there is nothing to save.
    public let canSave: Bool
    /// Under the total, and alone where there is none.
    public let caption: String?

    /// As the field has it. No comma, which some keyboards have for a point.
    public static func typed(_ metres: Double, _ activity: ActivityType) -> String {
        activity == .rowing ? "\(Int(metres.rounded()))" : RunCopy.distance(metres)
    }
    /// Metres. Nil for what is no distance, or is further than anybody goes.
    public static func metres(_ typed: String, _ activity: ActivityType) -> Double? {
        DistanceEntry.metres(typed).map { activity == .rowing ? $0 : $0 * 1_000 }.flatMap { $0 <= 1_000_000 ? $0 : nil }
    }

    /// A pause shorter than this says nothing about the run.
    private static let leastPause = 1.0

    public init(_ reading: RunReading) {
        let body = reading.body, end = body.end(at: reading.now)
        let active = body.clock.activeSeconds(at: end), all = body.clock.raceSeconds(at: end)
        name = RunCopy.name(body.kind)
        asksHowFar = body.metres == nil
        suggested = body.metres == nil ? body.plannedMetres.map { Self.typed($0, body.activity) } : nil
        unit = body.activity == .rowing ? RunCopy.metresHead : RunCopy.kilometresHead
        let metres = body.distance
        canSave = (metres ?? 0) > 0
        var figures: [Figure] = []
        if let metres, body.metres != nil {
            let unit = JourneyKit.kit(for: body.activity).pace
            figures.append(.distance(unit == .per500Metres ? RunCopy.wholeMetres(metres) : RunCopy.distance(metres), per: unit))
        }
        figures.append(.time(WorkoutLogCopy.clock(active)))
        if let metres, metres > 0 {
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
        bothTimes = all - active >= Self.leastPause
            ? RunCopy.bothTimes(body.activity, active: WorkoutLogCopy.clock(active), all: WorkoutLogCopy.clock(all)) : nil
        caption = !canSave ? nil : reading.isTooFast ? RunCopy.checkDistance : RunCopy.xpWaiting
        total = canSave ? reading.worth.map { XPFormat.whole($0.total) } : nil

        guard canSave, let worth = reading.worth, let player = body.figures else {
            skills = []
            return
        }
        // Always in the order the game lists them for a run, which is also the most first. A row pays the back before the legs.
        let order: [Skill] = [.endurance, .conditioning, .back, .calves, .quads, .hamstrings, .glutes, .core]
        skills = worth.bySkill.filter { $0.value.rounded(.toNearestOrEven) != 0 }
            .sorted { (order.firstIndex(of: $0.key) ?? 99) < (order.firstIndex(of: $1.key) ?? 99) }
            .map { skill, xp in
                let kept = player.totalsBefore.first { $0.skill == skill.rawValue }
                let totals = SkillTotals(skill: skill, earned: kept?.earned ?? 0, granted: kept?.granted ?? 0,
                                         decayed: kept?.decayed ?? 0, muscleMemory: kept?.muscleMemory ?? 0)
                return SkillRow(skill: skill, level: totals.level, progress: LevelCurve.progressThroughLevel(fromXP: Int(min(totals.total, 1e15))),
                                toPay: XPFormat.signed(xp))
            }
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
        // Cut and not rounded: 4,000 of 4,000 would be a Kinetic.
        words = RunCopy.towards(XPFormat.whole((Double(units) / Double(Kinetics.unitsPerXP)).rounded(.down)))
    }

    /// The order the forge is given a run's skills in. It strikes the smallest
    /// first and leaves equal ones as they come.
    public static func striking(_ awards: [WorkoutOutcomeSkillAward]) -> [WorkoutOutcomeSkillAward] {
        let order: [Skill] = [.conditioning, .calves, .quads, .core, .hamstrings, .back, .glutes, .endurance]
        return awards.sorted { (order.firstIndex(of: $0.skill) ?? 99) < (order.firstIndex(of: $1.skill) ?? 99) }
    }
}
