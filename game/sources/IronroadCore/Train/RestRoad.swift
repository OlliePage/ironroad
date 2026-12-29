import Foundation

/// What the player left showing during a rest.
public enum RestFace: String, Codable, Sendable { case road, table }

/// What shows during a rest, and how light the road is. All of it is worked out
/// from when the rest began and when it ends, so it is right after the app has
/// been away.
public enum RestRoad {
    /// The set's XP lands before the road opens over it.
    public static let secondsBeforeOpening = 2.0, secondsReady = 2.0
    public static let lineAfter = 8.0, lineGoneBefore = 22.0, shortestRestWithLine = 45.0

    public enum Phase: Equatable, Sendable { case starting, resting(secondsLeft: Int), ready, over }

    public static func phase(startedAt: Date, endsAt: Date, now: Date) -> Phase {
        guard now < endsAt else { return now.timeIntervalSince(endsAt) < secondsReady ? .ready : .over }
        guard now.timeIntervalSince(startedAt) >= secondsBeforeOpening else { return .starting }
        return .resting(secondsLeft: Int(endsAt.timeIntervalSince(now).rounded(.up)))
    }

    /// 0 is night and 1 is day. Fifteen seconds more make it a little darker again.
    public static func light(startedAt: Date, endsAt: Date, now: Date) -> Double {
        let whole = endsAt.timeIntervalSince(startedAt)
        return whole > 0 ? min(1, max(0, now.timeIntervalSince(startedAt) / whole)) : 1
    }

    public static func showsLine(startedAt: Date, endsAt: Date, now: Date) -> Bool {
        endsAt.timeIntervalSince(startedAt) >= shortestRestWithLine
            && now >= startedAt.addingTimeInterval(lineAfter) && now < endsAt.addingTimeInterval(-lineGoneBefore)
    }

    public static func phase(_ rest: LiveWorkout.Rest, now: Date) -> Phase {
        phase(startedAt: rest.startedAt, endsAt: rest.endsAt, now: now)
    }

    public static func light(_ rest: LiveWorkout.Rest, now: Date) -> Double {
        light(startedAt: rest.startedAt, endsAt: rest.endsAt, now: now)
    }

    public static func showsLine(_ rest: LiveWorkout.Rest, now: Date) -> Bool {
        showsLine(startedAt: rest.startedAt, endsAt: rest.endsAt, now: now)
    }

    /// Which two of the nine paintings (0 to 8) the light lies between, and how
    /// much of the upper one shows.
    public static func blend(_ light: Double) -> (lower: Int, upper: Int, mix: Double) {
        let place = min(1, max(0, light)) * 8, lower = Int(place)
        return (lower, min(8, lower + 1), place - Double(lower))
    }

    public struct Moment: Equatable, Sendable {
        public var phase: Phase
        public var face: RestFace
        public var isShown: Bool
        /// During this rest.
        public var hasOpened: Bool
        /// A panel is open, or a record is being shown.
        public var isBlocked: Bool
        /// The road's own page has the next set on it: one column yes, two no.
        public var carriesTheSet: Bool

        public init(phase: Phase, face: RestFace, isShown: Bool, hasOpened: Bool, isBlocked: Bool, carriesTheSet: Bool) {
            self.phase = phase
            self.face = face
            self.isShown = isShown
            self.hasOpened = hasOpened
            self.isBlocked = isBlocked
            self.carriesTheSet = carriesTheSet
        }
    }

    /// Asked only while there is a rest. With none there is no road.
    public static func showsRoad(_ moment: Moment) -> Bool {
        // Where the road covers the sets it makes way for them once Ready has been read.
        if moment.isShown { return moment.phase != .over || moment.carriesTheSet }
        guard case .resting = moment.phase else { return false }
        return moment.face == .road && !moment.hasOpened && !moment.isBlocked
    }

    /// Left while the clock runs, the table is what the player wants to see. At
    /// Ready the road was going anyway, and the next rest opens it as usual.
    public static func faceAfterLeaving(_ moment: Moment) -> RestFace {
        switch moment.phase {
        case .starting, .resting: .table
        case .ready, .over: moment.face
        }
    }
}
