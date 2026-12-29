import Foundation

/// All that the Lock Screen's panel draws. While the app is asleep nothing on
/// it moves but its own clock, so each state has to stay true if it is never
/// updated again.
public struct TrainPanelState: Codable, Hashable, Sendable {
    public enum Body: Codable, Hashable, Sendable { case lift(Lift), run(Run) }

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
        /// The asset of the exercise's picture: the next set's, or the last one
        /// done once there is none. Nil has the plain icon.
        public let picture: String?

        public init(next: NextSet?, rest: Rest?, answer: Answer?, picture: String?) {
            self.next = next
            self.rest = rest
            self.answer = answer
            self.picture = picture
        }
    }

    public struct NextSet: Codable, Hashable, Sendable {
        /// `open` where a figure has still to be typed, or the set is not counted in repetitions.
        public enum Action: String, Codable, Sendable { case log, open }

        public let rowID: UUID
        public let name: String
        /// "Set 4 of 4".
        public let setLabel: String
        /// The same for the Dynamic Island: "4/4". Nil for a warm-up.
        public let count: String?
        /// "80 kg".
        public let load: String?
        public let repetitions: Int?
        public let mostRepetitions: Int
        public let action: Action

        public init(rowID: UUID, name: String, setLabel: String, count: String?, load: String?, repetitions: Int?, mostRepetitions: Int,
                    action: Action) {
            self.rowID = rowID
            self.name = name
            self.setLabel = setLabel
            self.count = count
            self.load = load
            self.repetitions = repetitions
            self.mostRepetitions = mostRepetitions
            self.action = action
        }
    }

    public struct Rest: Codable, Hashable, Sendable {
        /// As it was when this was written.
        public enum Phase: String, Codable, Sendable { case running, over }

        /// Still to come while a hold goes on.
        public let startedAt: Date
        public let endsAt: Date
        public let phase: Phase

        public init(startedAt: Date, endsAt: Date, phase: Phase) {
            self.startedAt = startedAt
            self.endsAt = endsAt
            self.phase = phase
        }
    }

    public struct Answer: Codable, Hashable, Sendable {
        /// Nil is "XP waiting", never nought.
        public let xp: Int?
        /// The one it beat. Nil in a panel drawn by an older build.
        public let record: Record?

        public init(xp: Int?, record: Record? = nil) {
            self.xp = xp
            self.record = record
        }
    }

    /// What the pop-up says in the app. There a rosette stands before it, and
    /// here the lift's name, because the panel may have gone on to the next.
    public struct Record: Codable, Hashable, Sendable {
        public let name: String
        /// "Best one-rep max, 104 kg".
        public let text: String

        public init(name: String, text: String) {
            self.name = name
            self.text = text
        }
    }

    // MARK: - The clock

    /// The system draws a range that has not begun at its whole length, and sets it going
    /// and stops it at 0:00 by itself. `over` is drawn as "0:00".
    public enum Clock: Equatable, Sendable { case none, counting(ClosedRange<Date>), over }

    /// `isStale` is the system's word that `staleAt` has passed. It comes up to two minutes
    /// after the panel was last updated, however soon `staleAt` is, so nothing may wait for it.
    public static func clock(_ rest: Rest?, isStale: Bool) -> Clock {
        guard let rest else { return .none }
        if rest.phase == .over || isStale { return .over }
        // The phone's clock may have been put back, and a range that runs backwards stops the extension.
        return .counting(min(rest.startedAt, rest.endsAt)...rest.endsAt)
    }

    /// When a lift's rest ends, and when a run's figures are too old to be shown.
    /// Nil when what is there stays true.
    public var staleAt: Date? {
        switch body {
        case .lift(let lift): lift.rest.flatMap { $0.phase == .running ? $0.endsAt : nil }
        case .run(let run): run.hasPassingFigures ? run.writtenAt.addingTimeInterval(RunPanelPacing.secondsUntilStale) : nil
        }
    }

    /// The same, at the moment its rest ends. Nil where there is none to end.
    public var restOver: TrainPanelState? {
        guard case .lift(let lift) = body, let rest = lift.rest else { return nil }
        return .init(revision: revision, body: .lift(.init(
            next: lift.next, rest: .init(startedAt: rest.startedAt, endsAt: rest.endsAt, phase: .over), answer: lift.answer,
            picture: lift.picture)))
    }
}

/// What lights the screen as the panel is updated.
public struct TrainPanelAlert: Equatable, Sendable {
    public let title: String
    public let body: String
    /// Silent, and only felt, while the player has Ironroad's own Sound switch off.
    public let obeysSoundSwitch: Bool

    public init(title: String, body: String, obeysSoundSwitch: Bool = false) {
        self.title = title
        self.body = body
        self.obeysSoundSwitch = obeysSoundSwitch
    }
}
