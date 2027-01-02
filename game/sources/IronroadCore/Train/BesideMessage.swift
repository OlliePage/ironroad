import Foundation

// What an iPhone and a Watch say to each other while the Watch helps with a
// workout that is going on the iPhone. Each message is whole, so one that is
// lost is mended by the next. Neither is written down, and neither goes to a server.

/// iPhone to Watch: the workout as it stands.
public struct BesideState: Codable, Equatable, Sendable {
    public static let version = 1
    public static let mostBytes = 1_024
    /// In letters, and in bytes for a name whose letters are long ones.
    static let longestName = (letters: 80, bytes: 90), longestGhost = (letters: 60, bytes: 80)
    static let mostLevels = 4

    public enum Kind: String, Codable, Sendable { case lift, run, walk, row, ride }

    public struct Rest: Codable, Equatable, Sendable {
        public let startedAt: Date
        public let endsAt: Date

        public init(startedAt: Date, endsAt: Date) {
            self.startedAt = startedAt.toTheMillisecond
            self.endsAt = endsAt.toTheMillisecond
        }
    }

    /// Of a row or a ride on an iPhone, while it goes (`Race.init(_:at:)`). Nil for all else, and from an older app.
    public struct Race: Codable, Equatable, Sendable {
        public struct Mark: Codable, Equatable, Sendable {
            public let skill: Skill
            public let level: Int
            public let atMetres: Double
            public let isReached: Bool

            public init(skill: Skill, level: Int, atMetres: Double, isReached: Bool) {
                self.skill = skill
                self.level = level
                self.atMetres = atMetres.toTheHundredth
                self.isReached = isReached
            }
        }

        /// Where the line under the road ends.
        public let plannedMetres: Double?
        /// Set before START in place of a distance. The clock then leads.
        public let plannedSeconds: Double?
        public let metresPerSecond: Double?
        /// The one speed to be quick by: the ghost's over its whole run, or the player's own with nobody to race.
        public let usualSpeed: Double?
        /// Strokes or pedal turns per minute, when the machine supplies them.
        public let cadence: Double?
        public let ghostName: String?
        public let ghostMetres: Double?
        /// Just now, so that it can be drawn until the next message.
        public let ghostMetresPerSecond: Double?
        public let levels: [Mark]
        public let rival: RowRivalInstant?

        /// Of the levels the four nearest to `metres` are kept, in the order they are reached.
        public init(plannedMetres: Double? = nil, plannedSeconds: Double? = nil, metresPerSecond: Double? = nil, usualSpeed: Double? = nil,
                    cadence: Double? = nil, ghostName: String? = nil, ghostMetres: Double? = nil, ghostMetresPerSecond: Double? = nil,
                    rival: RowRivalInstant? = nil, levels: [Mark] = [], at metres: Double = 0) {
            self.plannedMetres = plannedMetres?.toTheHundredth
            self.plannedSeconds = plannedSeconds?.toTheHundredth
            self.metresPerSecond = metresPerSecond?.toTheThousandth
            self.usualSpeed = usualSpeed?.toTheThousandth
            self.cadence = cadence?.toTheHundredth
            self.ghostName = ghostName?.cut(to: BesideState.longestGhost)
            self.ghostMetres = ghostMetres?.toTheHundredth
            self.ghostMetresPerSecond = ghostMetresPerSecond?.toTheThousandth
            self.rival = rival.map {
                RowRivalInstant(metres: $0.metres.toTheHundredth, gap: $0.gap.toTheHundredth, metresPerSecond: $0.metresPerSecond.toTheThousandth,
                                joinedFor: $0.joinedFor.toTheHundredth, passedFor: $0.passedFor?.toTheHundredth,
                                fellFor: $0.fellFor?.toTheHundredth, isStanding: $0.isStanding)
            }
            let nearest = levels.sorted { abs($0.atMetres - metres) < abs($1.atMetres - metres) }.prefix(BesideState.mostLevels)
            self.levels = nearest.sorted { $0.atMetres < $1.atMetres }
        }
    }

    public let v: Int
    /// Ironroad's own ID for the workout. Empty in `nothing`, which is of none.
    public let workoutID: String
    /// Goes up with every message (`numbered`). An older one that comes late is passed over.
    public let revision: Int
    public let kind: Kind
    /// A lift and a row always are; a run, a walk or a ride as it was set.
    public let isIndoor: Bool
    public let startedAt: Date
    public let pausedAt: Date?
    /// The time shown is the time since this instant, for as long as it runs. A
    /// pause moves it on. So nothing need be sent only because a second went by.
    public let countsFrom: Date
    public let rest: Rest?
    /// The exercise of the next set.
    public let next: String?
    public let metres: Double?
    /// Counts, and not events, so that one that is missed is not told late. They
    /// are to be compared and not shown: all they do is go up.
    public let records: Int
    public let overtakes: Int
    /// How often the ghost has gone past the player, in the same way. Nil from an older app.
    public let overtaken: Int?
    public let race: Race?
    /// The finish can be paused while Save is on screen, when there is no live race.
    public let rivalResult: RowRivalResult?
    /// Rides have no row controls. Keep their name through the finish,
    /// where there is no longer a live Race message.
    private let rideRivalName: String?
    public var rivalName: String? { row?.rivalName ?? rideRivalName }
    /// Keep the admitted rival through pauses and the finish, when race is nil.
    public fileprivate(set) var rivalBody: OwnBody?
    /// Only on a crowded wire message. Expand it before storage or relay.
    private var kit: Data?
    public let row: BesideRow?
    /// Only the rower's boat needs this. An older sender has no pennant to report.
    private let pennant: Bool?
    public var hasPennant: Bool { kind == .row && pennant == true }
    public let ended: Bool
    /// Whose workout it is (`mark(of:)`), for a Watch that is signed in by itself. Nil from
    /// an older app, and from an iPhone that is signed out. An older Watch leaves it unread.
    public let player: String?

    public init(workoutID: String, revision: Int = 0, kind: Kind, isIndoor: Bool = true, startedAt: Date, pausedAt: Date? = nil,
                countsFrom: Date? = nil, rest: Rest? = nil, next: String? = nil, metres: Double? = nil, records: Int = 0,
                overtakes: Int = 0, overtaken: Int? = nil, race: Race? = nil, rivalResult: RowRivalResult? = nil, ended: Bool = false, player: String? = nil,
                hasPennant: Bool = false, row: BesideRow? = nil, rideRivalName: String? = nil, rivalBody: OwnBody? = nil) {
        v = Self.version
        self.workoutID = workoutID
        self.revision = revision
        self.kind = kind
        self.isIndoor = isIndoor
        self.startedAt = startedAt.toTheMillisecond
        self.pausedAt = pausedAt?.toTheMillisecond
        self.countsFrom = (countsFrom ?? startedAt).toTheMillisecond
        self.rest = rest
        self.next = next?.cut(to: Self.longestName)
        self.metres = metres?.toTheHundredth
        self.records = records
        self.overtakes = overtakes
        self.overtaken = overtaken
        self.race = race
        self.rivalResult = rivalResult
        self.rideRivalName = kind == .ride && !ended ? rideRivalName : nil
        self.rivalBody = ended ? nil : rivalBody
        self.row = kind == .row && !ended ? row : nil
        pennant = kind == .row && hasPennant ? true : nil
        self.ended = ended
        self.player = player
    }

    private init(_ state: BesideState, revision: Int, ended: Bool, player: String?) {
        v = state.v
        workoutID = state.workoutID
        self.revision = revision
        kind = state.kind
        isIndoor = state.isIndoor
        startedAt = state.startedAt
        pausedAt = state.pausedAt
        countsFrom = state.countsFrom
        rest = state.rest
        next = state.next
        metres = state.metres
        records = state.records
        overtakes = state.overtakes
        overtaken = state.overtaken
        race = state.race
        rivalResult = state.rivalResult
        rideRivalName = ended ? nil : state.rideRivalName
        rivalBody = ended ? nil : state.rivalBody
        row = ended ? nil : state.row
        pennant = state.pennant
        self.ended = ended
        self.player = player
    }

    /// The same, as message number `revision`.
    public func numbered(_ revision: Int) -> BesideState { .init(self, revision: revision, ended: ended, player: player) }

    /// The same, with the mark of whoever's workout it is.
    public func of(_ player: String?) -> BesideState { .init(self, revision: revision, ended: ended, player: player) }

    /// The same workout, saved or discarded: the Watch may go.
    public var over: BesideState { .init(self, revision: revision, ended: true, player: player) }

    /// A player's mark, from the name their files are kept under, which both devices work out.
    /// It is short, because a message must be, and tells one player from another and no more.
    public static func mark(of scope: String) -> String { String(SHA256.hexDigest(Array(scope.utf8)).prefix(16)) }

    /// Watch to iPhone, the other way (`BesideWire`): nothing has come, say how the workout stands.
    public static let hello = Data("ironroad-beside".utf8)

    /// To a Watch that helps with a workout this iPhone does not have.
    public static func nothing(at now: Date) -> BesideState { .init(workoutID: "", kind: .lift, startedAt: now, ended: true) }

    /// The time shown. It stands still in a pause.
    public func activeSeconds(at now: Date) -> Double { max(0, (pausedAt ?? now).timeIntervalSince(countsFrom)) }

    /// What Apple's session is to be of. Nil is a lift.
    public var recording: WorkoutRecordingKind? {
        switch kind {
        case .lift: nil
        case .run: WorkoutRecordingKind(activity: .running, isIndoor: isIndoor)
        case .walk: WorkoutRecordingKind(activity: .walking, isIndoor: isIndoor)
        case .row: WorkoutRecordingKind(activity: .rowing, isIndoor: true)
        case .ride: WorkoutRecordingKind(activity: .cycling, isIndoor: isIndoor)
        }
    }

    public var data: Data? {
        let encoder = JSONEncoder.beside
        guard let message = try? encoder.encode(self) else { return nil }
        guard message.count >= Self.mostBytes, let rivalBody else { return message }
        // A long ghost name and four level marks can fill the iPad relay.
        // Compress the outfit first, preserving all the controls and marks.
        var compact = self
        compact.rivalBody = nil
        if let snapshot = rivalBody.wristSnapshot {
            compact.kit = snapshot
            if let packed = try? encoder.encode(compact), packed.count < Self.mostBytes { return packed }
            compact.kit = nil
        }
        return try? encoder.encode(compact)
    }

    /// Nil for one of another version, or one that says nothing this app knows.
    public init?(_ data: Data) {
        guard var read = try? JSONDecoder().decode(BesideState.self, from: data), read.v == Self.version else { return nil }
        if let kit = read.kit {
            read.rivalBody = read.ended ? nil : OwnBody(wristSnapshot: kit)
            read.kit = nil
        }
        self = read
    }
}

extension BesideState {
    /// A lift in hand. `next` is the exercise of the next set, as its page names it.
    public init(_ lift: LiveWorkout, next: String?) {
        let isOver = lift.finishedAt != nil
        self.init(workoutID: lift.id.uuidString.lowercased(), kind: .lift, startedAt: lift.startedAt,
                  rest: isOver ? nil : lift.rest.map { Rest(startedAt: $0.startedAt, endsAt: $0.endsAt) }, next: isOver ? nil : next,
                  records: lift.recordsSaid, rivalBody: !isOver && lift.rookRestLift != nil ? lift.rivalBody : nil)
    }

    /// A run, a walk, a row or a ride in hand. With no `overtakes` given it goes by
    /// the second of the race at which the ghost was last passed. That goes up
    /// with every pass, and is still right after the app was closed.
    public init(_ run: RunBody, overtakes: Int? = nil, race: Race? = nil, hasPennant: Bool = false, row: BesideRow? = nil) {
        let overtakes = overtakes ?? run.race?.passedAt.map { Int($0) + 1 } ?? 0
        let kind: Kind = switch run.activity {
        case .walking: .walk
        case .rowing: .row
        case .cycling: .ride
        default: .run
        }
        let result = run.finishPressedAt.flatMap { run.rivalResult(at: $0) }
        self.init(workoutID: run.runID.uuidString.lowercased(), kind: kind, isIndoor: run.isIndoor, startedAt: run.clock.startedAt,
                  pausedAt: run.clock.pausedAt, countsFrom: run.clock.countsFrom, metres: run.metres, overtakes: overtakes,
                  overtaken: run.race?.wasPassedAt.map { Int($0) + 1 }, race: race, rivalResult: result, hasPennant: hasPennant, row: row,
                  rideRivalName: race?.rival != nil || result != nil ? run.race?.rivalName : nil,
                  rivalBody: kind == .row || kind == .ride ? run.race?.rivalBody : nil)
    }
}

/// Watch to iPhone: one reading of the heart. It is shown, and kept nowhere.
public struct BesidePulse: Codable, Equatable, Sendable {
    public let v: Int
    public let workoutID: String
    public let beatsPerMinute: Int
    /// When it was taken, which is what says how long it may be shown.
    public let at: Date

    public init(workoutID: String, beatsPerMinute: Int, at: Date) {
        v = BesideState.version
        self.workoutID = workoutID
        self.beatsPerMinute = beatsPerMinute
        self.at = at.toTheMillisecond
    }

    public var data: Data? { try? JSONEncoder.beside.encode(self) }

    public init?(_ data: Data) {
        guard let read = try? JSONDecoder().decode(BesidePulse.self, from: data), read.v == BesideState.version else { return nil }
        self = read
    }
}

/// What the Watch makes of the messages, in whatever order they come.
public struct BesideReader: Sendable {
    public enum Tap: Equatable, Sendable { case record, overtake, overtaken }

    /// The newest. Nil until the first has come.
    public private(set) var state: BesideState?

    public init() {}

    /// Takes one in, and says what the wrist is to feel for it. The first never
    /// taps for what is already counted, and two of a sort in one message tap once.
    public mutating func take(_ data: Data) -> [Tap] {
        guard var next = BesideState(data) else { return [] }
        guard let before = state else {
            state = next
            return []
        }
        if next.ended, next.workoutID.isEmpty {
            state = before.over
            return []
        }
        guard next.workoutID == before.workoutID, next.revision > before.revision else { return [] }
        // A race admits one rival, before halfway. A crowded message may
        // reuse that picture only on this player's same uninterrupted race.
        if next.rivalBody == nil, !next.ended, !before.ended, next.player == before.player,
           next.kind == before.kind, next.kind == .row || next.kind == .ride {
            next.rivalBody = before.rivalBody
        }
        state = next
        return (next.records > before.records ? [.record] : []) + (next.overtakes > before.overtakes ? [.overtake] : [])
            + (next.overtaken ?? 0 > before.overtaken ?? 0 ? [.overtaken] : [])
    }
}

private extension JSONEncoder {
    static var beside: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return encoder
    }
}

private extension Date {
    /// Shorter to send, and the same on both devices.
    var toTheMillisecond: Date { Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate * 1_000).rounded() / 1_000) }
}

private extension Double {
    /// A figure that is no number would stop the whole message.
    var toTheHundredth: Double { isFinite ? (self * 100).rounded() / 100 : 0 }
    /// A pace is read to the second, and a hundredth of a metre a second is half of one.
    var toTheThousandth: Double { isFinite ? (self * 1_000).rounded() / 1_000 : 0 }
}

private extension String {
    func cut(to most: (letters: Int, bytes: Int)) -> String {
        var short = String(prefix(most.letters))
        while short.utf8.count > most.bytes { short.removeLast() }
        return short
    }
}
