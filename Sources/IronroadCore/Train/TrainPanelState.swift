import Foundation

/// All that the Lock Screen's panel draws. While the app is asleep nothing on
/// it moves but its own clock, so each state has to stay true if it is never
/// updated again.
public struct TrainPanelState: Codable, Hashable, Sendable {
    public enum Body: Codable, Hashable, Sendable { case lift(Lift) }

    /// The draft's own, so that one sent late never takes the place of a newer one.
    public let revision: Int
    public let body: Body

    public init(revision: Int, body: Body) {
        self.revision = revision
        self.body = body
    }

    public struct Lift: Codable, Hashable, Sendable {
        /// Nil once every set is logged.
        public let next: NextSet?
        public let rest: Rest?
        /// Of the last set logged, for as long as it is the last.
        public let answer: Answer?

        public init(next: NextSet?, rest: Rest?, answer: Answer?) {
            self.next = next
            self.rest = rest
            self.answer = answer
        }
    }

    public struct NextSet: Codable, Hashable, Sendable {
        /// `open` where a figure has still to be typed, or the set is not counted in repetitions.
        public enum Action: String, Codable, Sendable { case log, open }

        public let rowID: UUID
        public let name: String
        /// "Set 4 of 4".
        public let setLabel: String
        /// "80 kg".
        public let load: String?
        public let repetitions: Int?
        public let mostRepetitions: Int
        /// The picture's asset. Nil has the plain icon.
        public let picture: String?
        public let action: Action

        public init(rowID: UUID, name: String, setLabel: String, load: String?, repetitions: Int?, mostRepetitions: Int,
                    picture: String?, action: Action) {
            self.rowID = rowID
            self.name = name
            self.setLabel = setLabel
            self.load = load
            self.repetitions = repetitions
            self.mostRepetitions = mostRepetitions
            self.picture = picture
            self.action = action
        }
    }

    public struct Rest: Codable, Hashable, Sendable {
        /// Still to come while a hold is going on: this is the rest after it.
        public let startedAt: Date
        public let endsAt: Date
        /// When this was written.
        public let isOver: Bool

        public init(startedAt: Date, endsAt: Date, isOver: Bool) {
            self.startedAt = startedAt
            self.endsAt = endsAt
            self.isOver = isOver
        }
    }

    public struct Answer: Codable, Hashable, Sendable {
        /// Nil is "XP waiting", never nought.
        public let xp: Int?

        public init(xp: Int?) { self.xp = xp }
    }

    // MARK: - The clock

    /// `over` is drawn as "0:00".
    public enum Clock: Equatable, Sendable { case none, counting(ClosedRange<Date>), over }

    /// `isStale` is the system's word that `staleAt` has passed: it redraws the
    /// panel then, with the app asleep.
    public static func clock(_ rest: Rest?, isStale: Bool) -> Clock {
        guard let rest else { return .none }
        guard !rest.isOver, !isStale else { return .over }
        // The phone's clock may have been put back, and a range that runs backwards stops the extension.
        return .counting(min(rest.startedAt, rest.endsAt)...rest.endsAt)
    }

    /// When a lift's rest ends. Nil when no clock is running.
    public var staleAt: Date? {
        guard case .lift(let lift) = body, let rest = lift.rest, !rest.isOver else { return nil }
        return rest.endsAt
    }

    /// The same, at the moment its rest ends. Nil where there is none to end.
    public var restOver: TrainPanelState? {
        guard case .lift(let lift) = body, let rest = lift.rest else { return nil }
        return .init(revision: revision, body: .lift(.init(
            next: lift.next, rest: .init(startedAt: rest.startedAt, endsAt: rest.endsAt, isOver: true), answer: lift.answer)))
    }
}

/// What lights the screen as the panel is updated.
public struct TrainPanelAlert: Equatable, Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}
