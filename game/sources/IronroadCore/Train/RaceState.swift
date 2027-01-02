import Foundation

/// One runner of a race other than you, at one moment.
public struct JourneyGhost: Sendable, Equatable {
    public let metres: Double
    /// The one whose name and gap are told. The others are medals.
    public let isMain: Bool
    public let medal: Medal?
    public let isStanding: Bool
    /// Seconds since you went past it, for a medal that is turning over.
    public let passedFor: Double?

    public init(metres: Double, isMain: Bool, medal: Medal? = nil, isStanding: Bool = false, passedFor: Double? = nil) {
        self.metres = metres
        self.isMain = isMain
        self.medal = medal
        self.isStanding = isStanding
        self.passedFor = passedFor
    }
}

/// Everything one picture of the road is made from. Any moment can be drawn by
/// itself, without the run before it.
public struct RaceInstant: Sendable, Equatable {
    public struct Stone: Sendable, Equatable {
        public let skill: Skill
        public let level: Int
        public let atMetres: Double

        public init(skill: Skill, level: Int, atMetres: Double) {
            self.skill = skill
            self.level = level
            self.atMetres = atMetres
        }
    }

    public struct Burst: Sendable, Equatable {
        public let atMetres: Double
        public let seconds: Double

        public init(atMetres: Double, seconds: Double) {
            self.atMetres = atMetres
            self.seconds = seconds
        }
    }

    /// As drawn, which runs on between readings.
    public var you: Double
    public var isStanding = false
    public var ghosts: [JourneyGhost] = []
    public var rival: RowRivalInstant?
    public var rivalName: String?
    public var rivalBody: OwnBody?
    public var pet: Skill?
    public var name: String?
    /// Beside the name: you minus the ghost, by the readings.
    public var gap = 0.0
    /// In place of the metres, where the race is by something else (`HeartRace`).
    public var gapWords: String?
    /// In front, and not by enough to win.
    public var isTie = false
    /// How dark it has grown since you stopped, from 0 to 1.
    public var dusk = 0.0
    public var stones: [Stone] = []
    public var bursts: [Burst] = []
    /// Seconds since you went past.
    public var inFrontFor: Double?
    /// Seconds since the ghost went past you.
    public var behindFor: Double?

    public init(you: Double) { self.you = you }

    /// Where the main ghost is.
    public var ghost: Double? { ghosts.first(where: \.isMain)?.metres }
    /// You minus a ghost, as the picture has it: below nothing when it is in front.
    public func gap(to ghost: JourneyGhost) -> Double { you - ghost.metres }
    /// The medals that run besides the main ghost, gold first.
    public var medals: [JourneyGhost] { ghosts.filter { !$0.isMain } }
}

/// A race as it is run. It is told each reading and each press, and says what
/// the road, the strip and the figures show. One list of metres feeds them all,
/// so nobody is in front on one and behind on another. It goes by race time,
/// which never stops, and it is kept with the run so that a closed app goes on.
public struct RaceState: Codable, Sendable, Equatable {
    private struct Burst: Codable, Sendable, Equatable {
        let raceSeconds: Double
        let atMetres: Double
    }

    private struct Slide: Codable, Sendable, Equatable {
        let raceSeconds: Double
        let fromGap: Double
    }

    /// A medal that runs along, and whether you have gone past it.
    private struct Pacer: Codable, Sendable, Equatable {
        let runs: MedalGhost
        var lead = GhostGap()
        var passedAt: Double?
    }

    /// How long a changed ghost takes to its new place.
    public static let slideSeconds = 0.45
    public static let duskSeconds = 0.3
    /// Fireworks last this long, one level's after another's.
    public static let burstSeconds = 2.35
    /// The Watch hears how far it has gone every few seconds, and between two
    /// figures the ghost must not seem to get away. After this long without
    /// one you may have stopped.
    public static let runsOn = 6.0
    /// Two who run side by side go past each other again and again, and it is said no more often than this.
    public static let secondsBetweenTurns = 20.0

    public let activity: ActivityType
    public let plannedMetres: Double?
    public private(set) var race: GhostRace
    public private(set) var lead = GhostGap()
    public private(set) var stones: LevelStones
    /// False with no distance to go by: the road still moves, and nobody is on it with you.
    public private(set) var isMeasured = false
    public private(set) var isPaused = false
    /// The gap as it is told, where the race is not by how far (`HeartRace`).
    public var gapSeconds: Double?
    /// How much of the gap is drawn, and how long a lead wins, in the same race.
    public var gapScale: Double?
    public var winsAt: Double?
    private var metres = 0.0
    private var glide = RoadGlide()
    /// Race time at the moment you last went past. Nil once the ghost has been changed.
    public private(set) var passedAt: Double?
    /// The same for the last time it went past you. Missing in a run that an older app began.
    public private(set) var wasPassedAt: Double?
    /// Who the player was last told is in front, and when.
    private var toldInFront: Bool?
    private var toldAtTurn: Double?
    /// Race time of the last reading the gap was told by, where they are seconds apart.
    private var toldAt: Double?
    private var bursts: [Burst] = []
    private var slide: Slide?
    /// When you last stopped or went on.
    private var turnedAt: Double?
    /// Missing in a run that an older app began.
    private var pacers: [Pacer]?
    /// Only a caller that can present a second boat opts in. Older rows omit this key.
    var allowsRowRival: Bool?
    public private(set) var rivalName: String?
    /// Frozen on admission. An older run or a local pacer has no private kit.
    public private(set) var rivalBody: OwnBody?
    var rivalFactor: Double?
    private(set) var rowMeeting: RivalRowMeeting?

    mutating func bind(_ meeting: RivalRowMeeting, name: String, season: RivalSeason?) {
        rowMeeting = meeting
        rivalName = name
        rivalBody = season?.rivalBody
        rivalFactor = meeting.factor
        allowsRowRival = true
    }

    public mutating func meetRival(_ settings: RivalSettings, id: UUID, season: RivalSeason? = nil) {
        guard settings.state == .active, rowMeeting == nil, rivalFactor == nil, rival == nil else { return }
        rivalName = settings.name
        rivalBody = season?.rivalBody
        let centre = settings.difficulty == .easy ? 0.97 : settings.difficulty == .normal ? 1.03 : 1.09
        rivalFactor = centre + (Double(id.uuid.14) / 255 - 0.5) * 0.16
        if activity == .rowing { allowsRowRival = true }
    }
    var rival: RowRival?
    /// The active companion belongs to the player. It has no effect on a race or any stake.
    public var pet: Skill?
    /// The link to what measures you has gone, and it is still counting.
    private var isCut: Bool?

    public init(activity: ActivityType, plannedMetres: Double?, ghost: Ghost?, medals: [MedalGhost] = [], levels: [Skill: Int] = [:],
                allowsRowRival: Bool = false) {
        self.allowsRowRival = activity == .rowing && allowsRowRival ? true : nil
        self.activity = activity
        self.plannedMetres = plannedMetres
        race = GhostRace(ghost: ghost)
        stones = LevelStones(levels: levels, stretch: JourneyKit.kit(for: activity).splitMetres)
        race(medals: medals)
    }

    public var kit: JourneyKit { .kit(for: activity) }
    /// The medals that are switched on, gold first.
    public var medals: [MedalGhost] { (pacers ?? []).map(\.runs) }
    /// The one that whoever you run with holds. They are one figure.
    public var medalWithYou: Medal? { race.ghost?.medal ?? medals.first(where: isWithYou)?.medal }

    private func isWithYou(_ medal: MedalGhost) -> Bool { race.ghost?.runID.map { $0 == medal.ghost.runID } ?? false }

    // MARK: - What it is told

    /// A reading, about once a second. `speed` is metres a second just now.
    /// `metres` is nil while nothing measures it, and the road then goes by the
    /// pace that was set, or an ordinary one. `measuredAt` is the race time at
    /// which `metres` was true, where that is not now.
    @discardableResult
    public mutating func read(metres: Double?, raceSeconds: Double, activeSeconds: Double, speed: Double, measuredAt: Double? = nil,
                              ahead: [LevelAhead] = [], reached: [(skill: Skill, level: Int)] = []) -> [LevelPassed] {
        guard let metres else {
            guard !isMeasured else { return [] }
            let pace = race.ghost.flatMap { $0.kind == .setPace ? kit.pace.metresPerSecond($0.secondsPerKilometre) : nil } ?? kit.usualSpeed
            glide.read(metres: activeSeconds * pace, at: raceSeconds, speed: isPaused ? 0 : pace)
            return []
        }
        isCut = nil
        if !isMeasured {
            // The first real figure. What was drawn until now was no distance.
            glide = RoadGlide()
            isMeasured = true
        }
        self.metres = max(self.metres, metres)
        let old = measuredAt.map { max(0, raceSeconds - $0) } ?? 0, isQuiet = old >= Self.runsOn
        if !isQuiet { glide.read(metres: self.metres + (isPaused ? 0 : speed * old), at: raceSeconds, speed: isPaused ? 0 : speed) }
        let isNews = measuredAt == nil || measuredAt != toldAt || isQuiet
        toldAt = measuredAt
        if isNews {
            let measured = isQuiet ? raceSeconds : raceSeconds - old
            if let gap = gap(at: measured) {
                _ = lead.update(gap: gap, raceSeconds: raceSeconds)
                tellWhoPassed(at: raceSeconds)
            }
            pacers = pacers?.map { pacer in
                var pacer = pacer
                let gap = self.metres - pacer.runs.ghost.metres(atRaceSeconds: measured, you: self.metres)
                if pacer.lead.update(gap: gap, raceSeconds: raceSeconds) == .passed { pacer.passedAt = raceSeconds }
                return pacer
            }
        }
        let passed = stones.update(metres: self.metres, ahead: ahead, reached: reached)
        for level in passed {
            // Two at once go up one after the other.
            let free = bursts.last.map { $0.raceSeconds + Self.burstSeconds } ?? raceSeconds
            bursts.append(Burst(raceSeconds: max(raceSeconds, free), atMetres: level.atMetres))
        }
        bursts.removeAll { raceSeconds - $0.raceSeconds > Self.burstSeconds }
        return passed
    }

    /// Going past is told at once, and so is being passed. A turn that comes too soon after another waits, and then it is told who is in front by now.
    private mutating func tellWhoPassed(at seconds: Double) {
        guard let isInFront = lead.isInFront, isInFront != toldInFront else { return }
        // Whoever leads first has gone past nobody.
        guard toldInFront != nil else { return toldInFront = isInFront }
        if let last = toldAtTurn, seconds - last < Self.secondsBetweenTurns { return }
        (toldInFront, toldAtTurn) = (isInFront, seconds)
        if isInFront { passedAt = seconds } else { wasPassedAt = seconds }
    }

    /// Another ghost, or its own place again: nobody has gone past anybody.
    private mutating func startLead(at gap: Double) {
        lead.changed(to: gap)
        (toldInFront, toldAtTurn) = (lead.isInFront, nil)
    }

    /// Who has gone past whom since `before`, which is this race a moment ago.
    public func turn(since before: RaceState?) -> GhostTurn? {
        if let wasPassedAt, wasPassedAt != before?.wasPassedAt { return .itPassed }
        if let passedAt, passedAt != before?.passedAt { return .youPassed }
        return nil
    }

    /// Until the next reading nobody is told to be nearer or further than they
    /// last were. Then the truth is told at once.
    public mutating func cutOff() { isCut = true }
    public var isCutOff: Bool { isCut == true }

    public mutating func pause(atRaceSeconds seconds: Double) {
        isPaused = true
        turnedAt = seconds
        glide.read(metres: glide.drawn(at: seconds), at: seconds, speed: 0)
    }

    public mutating func resume(atRaceSeconds seconds: Double) {
        isPaused = false
        turnedAt = seconds
        slide = nil
        let isJoining = race.isWaiting
        race.resume(atRaceSeconds: seconds, you: metres)
        if isJoining { startLead(at: gap(at: seconds) ?? 0) }
    }

    public mutating func choose(_ ghost: Ghost, atRaceSeconds seconds: Double) {
        change(at: seconds) { $0.choose(ghost) }
    }

    public mutating func step(isFaster: Bool, present: Double?, atRaceSeconds seconds: Double) {
        change(at: seconds) { [kit] in $0.step(isFaster: isFaster, present: present, kit: kit) }
    }

    /// Which medals run along from now on. Each is where its own run has got to,
    /// and one that is here already goes on as it was.
    public mutating func race(medals: [MedalGhost]) {
        let here = pacers ?? []
        pacers = medals.map { medal in here.first { $0.runs.medal == medal.medal && $0.runs.ghost.runID == medal.ghost.runID } ?? Pacer(runs: medal) }
    }

    private mutating func change(at seconds: Double, _ change: (inout GhostRace) -> Void) {
        let from = shownGap(at: seconds, you: metres), was = gap(at: seconds)
        change(&race)
        let now = gap(at: seconds)
        guard now != was else { return }
        slide = from.map { Slide(raceSeconds: seconds, fromGap: $0) }
        (passedAt, wasPassedAt) = (nil, nil)
        startLead(at: now ?? 0)
    }

    // MARK: - What it says

    /// You minus the ghost, by the readings. Nil with nobody, or with no distance.
    public func gap(at raceSeconds: Double) -> Double? {
        guard isMeasured else { return nil }
        return race.metres(atRaceSeconds: raceSeconds, you: metres).map { metres - $0 }
    }

    /// The gap in the picture, which slides to a changed ghost's place.
    private func shownGap(at raceSeconds: Double, you: Double) -> Double? {
        guard isMeasured, let ghost = race.metres(atRaceSeconds: raceSeconds, you: you) else { return nil }
        guard let slide, raceSeconds < slide.raceSeconds + Self.slideSeconds else { return you - ghost }
        let left = 1 - max(0, raceSeconds - slide.raceSeconds) / Self.slideSeconds
        return GhostScale.between(slide.fromGap / kit.metresToOne, (you - ghost) / kit.metresToOne, part: 1 - left * left * left) * kit.metresToOne
    }

    public func instant(atRaceSeconds seconds: Double) -> RaceInstant {
        let you = glide.drawn(at: seconds)
        var instant = RaceInstant(you: you)
        instant.pet = pet
        instant.rivalBody = rivalBody
        let turned = turnedAt.map { min(max((seconds - $0) / Self.duskSeconds, 0), 1) } ?? 1
        instant.dusk = isPaused ? turned : 1 - turned
        instant.isStanding = isPaused || !glide.isMoving(at: seconds)
        guard isMeasured else { return instant }
        instant.rivalName = rivalName
        if !isCutOff {
            instant.rival = rival?.instant(at: seconds, pausedAt: isPaused ? metres : nil)
        }
        if let shown = isCutOff ? race.ghost.map({ _ in lead.gap }) : shownGap(at: seconds, you: you) {
            let isStill = race.isStanding(atRaceSeconds: seconds) || race.ghost?.kind == .justAhead && instant.isStanding
            instant.ghosts = [JourneyGhost(metres: you - shown * (gapScale ?? 1), isMain: true, medal: medalWithYou, isStanding: isStill)]
            instant.name = isCutOff ? gapSeconds == nil ? MachineCopy.reconnecting : HeartWords.noHeart : race.ghost?.name
            instant.gapWords = gapSeconds.map(HeartWords.gap)
            if let gapSeconds, let winsAt { instant.isTie = gapSeconds >= 0 && gapSeconds < winsAt }
            // While you stand, the ghost still moves away between readings.
            instant.gap = isPaused && !isCutOff ? gap(at: seconds) ?? 0 : lead.gap
        }
        let others = isCutOff ? [] : (pacers ?? []).filter { !isWithYou($0.runs) }
        instant.ghosts += others.map { pacer in
            let ghost = pacer.runs.ghost, passedFor = pacer.passedAt.map { seconds - $0 }
            return JourneyGhost(metres: ghost.metres(atRaceSeconds: seconds, you: you), isMain: false, medal: pacer.runs.medal,
                                isStanding: ghost.isStanding(atRaceSeconds: seconds),
                                passedFor: passedFor.flatMap { (0..<MedalTurn.seconds).contains($0) ? $0 : nil })
        }
        instant.stones = stones.passed.map { .init(skill: $0.skill, level: $0.level, atMetres: $0.atMetres) }
            + stones.ahead.map { .init(skill: $0.skill, level: $0.level, atMetres: max($0.atMetres, you)) }
        instant.bursts = bursts.filter { seconds >= $0.raceSeconds && seconds < $0.raceSeconds + Self.burstSeconds }
            .map { .init(atMetres: $0.atMetres, seconds: seconds - $0.raceSeconds) }
        if let passedAt, !isPaused, seconds < passedAt + FrontWords.seconds { instant.inFrontFor = max(0, seconds - passedAt) }
        if let wasPassedAt, !isPaused, seconds < wasPassedAt + FrontWords.seconds { instant.behindFor = max(0, seconds - wasPassedAt) }
        return instant
    }

    /// The strip under the road, from the same metres as the picture. The flag
    /// stands where the run says (`RunBody.flagMetres`). With a time set, `done` is how much of it has gone.
    public func strip(_ instant: RaceInstant, flagMetres: Double?, done: Double? = nil) -> RunStrip {
        var strip = RunStrip(you: instant.you, ghosts: instant.ghosts, plannedMetres: flagMetres, done: done, stones: stones, every: kit.splitMetres)
        if instant.rival != nil, kit.figure != .boat { strip.hasFlag = false }
        return strip
    }
}

/// "You are past it" and "Your ghost is past you": it pops up, stays, and floats away.
public struct FrontWords: Sendable, Equatable {
    public static let seconds = 1.5
    public let scale: Double
    public let opacity: Double
    /// Points up from its place.
    public let lift: Double

    public init(at second: Double) {
        func part(_ from: Double, _ to: Double) -> Double {
            let t = min(max((second - from) / (to - from), 0), 1)
            return t * t * (3 - 2 * t)
        }
        let grown = part(0, 0.225), gone = part(1.05, 1.5)
        scale = 0.6 + 0.4 * grown
        opacity = grown * (1 - gone)
        lift = 34 * gone - 10 * (1 - grown)
    }
}
