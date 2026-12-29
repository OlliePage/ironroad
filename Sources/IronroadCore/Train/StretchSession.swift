import Foundation

/// The stretches of the guided list, in the order they are done: up, down on the floor once, and up again.
/// Each has a picture in the app already, which is why there are five.
public enum Stretch: String, Codable, CaseIterable, Sendable {
    case shoulder, catCow, hamstring, downwardDog, chest

    public var name: String {
        switch self {
        case .shoulder: "Shoulder stretch"
        case .catCow: "Cat-cow"
        case .hamstring: "Seated hamstring"
        case .downwardDog: "Downward dog"
        case .chest: "Chest stretch"
        }
    }

    /// The exercise that is drawn doing this.
    public var pictureTemplateID: String {
        switch self {
        case .shoulder: "a9e2f19f-312e-4c2e-b0eb-455bba1e5602"
        case .catCow: "4e659e86-0a64-4959-8156-650937c71d15"
        case .hamstring: "527DA061"
        case .downwardDog: "7DA843A3"
        case .chest: "94cbe081-234b-440a-afc9-5af53d895538"
        }
    }

    /// Done once with each.
    public var hasSides: Bool { self == .shoulder || self == .hamstring || self == .chest }

    /// Drawn with the right arm, so the left is that picture turned about. The seated one has both legs out.
    public var isDrawnOneSided: Bool { self == .shoulder || self == .chest }
}

/// A guided list of stretches, and how far the player has got with it. The next one follows by itself.
///
/// Its instants are seconds of the workout's own clock (`ActiveClock.activeSeconds`), which goes by dates and
/// stands still in a pause. So the right hold is in hand after a lock, a call or a closed app. Only the seconds
/// held are paid: getting into place is not.
public struct StretchSession: Codable, Equatable, Sendable {
    public enum Side: String, Codable, Sendable { case left, right }

    public struct Hold: Codable, Equatable, Sendable {
        public let stretch: Stretch
        /// Nil for one that has none.
        public let side: Side?
        /// How long it is to be.
        public fileprivate(set) var seconds: Double
        /// How long it was. Nil until it is over, and less than `seconds` for one that was skipped.
        public fileprivate(set) var held: Double?

        /// The picture is turned about for the left side.
        public var isTurnedAbout: Bool { side == .left && stretch.isDrawnOneSided }
    }

    public static let usualSeconds = 45.0
    private static let secondsToGetReady = Double(HoldClock.secondsToGetReady)
    /// As for START and Stop (`LiveWorkout.startHold`): a second press must not reach the one after.
    private static let secondsDeaf = 1.0

    public private(set) var holds: [Hold]
    /// The one in hand, or as many as there are once all are over.
    public private(set) var index = 0
    /// When the one in hand begins to count.
    public private(set) var countsFrom = StretchSession.secondsToGetReady
    /// When the one before it ended.
    public private(set) var turnedAt = 0.0
    /// What the one in hand had before the last pause.
    private var banked = 0.0

    public init(_ stretches: [Stretch] = Stretch.allCases, seconds: Double = StretchSession.usualSeconds) {
        holds = stretches.flatMap { stretch in
            (stretch.hasSides ? [Side.left, .right] : [nil]).map { Hold(stretch: stretch, side: $0, seconds: seconds) }
        }
    }

    /// From START to the end of the last, with nothing skipped.
    public var plannedSeconds: Double { holds.reduce(0) { $0 + $1.seconds + Self.secondsToGetReady } }

    public var isOver: Bool { index >= holds.count }
    /// Nil until it is over.
    public var endedAt: Double? { isOver ? turnedAt : nil }
    /// When the one in hand will have been held for all of its time.
    public var endsAt: Double { countsFrom + (current?.seconds ?? 0) - banked }
    public var current: Hold? { isOver ? nil : holds[index] }
    public var next: Hold? { holds.indices.contains(index + 1) ? holds[index + 1] : nil }

    // MARK: - At an instant

    /// How long the one in hand has been held.
    public func held(at seconds: Double) -> Double {
        current.map { min($0.seconds, banked + max(0, seconds - countsFrom)) } ?? 0
    }

    /// How full its ring is, from 0 to 1.
    public func fill(at seconds: Double) -> Double { current.map { held(at: seconds) / $0.seconds } ?? 1 }

    public func phase(at seconds: Double) -> HoldClock.Phase {
        guard let current else { return .done }
        guard seconds >= countsFrom else {
            return .gettingReady(min(HoldClock.secondsToGetReady, Int((countsFrom - seconds).rounded(.up))))
        }
        let held = held(at: seconds)
        guard held < current.seconds else { return .done }
        return .holding(elapsed: Int(held), left: Int(current.seconds) - Int(held), fill: held / current.seconds)
    }

    /// Every second held so far, and so every one that is paid.
    public func heldSeconds(at seconds: Double) -> Double {
        let now = settled(at: seconds)
        return now.holds.compactMap(\.held).reduce(now.held(at: seconds), +)
    }

    /// As it stands at that instant, whenever it was last looked at.
    public func settled(at seconds: Double) -> StretchSession {
        var now = self
        now.settle(at: seconds)
        return now
    }

    // MARK: - What happens

    /// Ends every hold whose time is up as of the moment it was, and goes on to the one after it.
    public mutating func settle(at seconds: Double) {
        while let hold = current {
            let end = endsAt
            guard seconds >= end else { return }
            turn(held: hold.seconds, at: end)
        }
    }

    /// On to the next. What was held is kept.
    public mutating func skip(at seconds: Double) {
        settle(at: seconds)
        guard !isOver, index == 0 || seconds - turnedAt >= Self.secondsDeaf else { return }
        turn(held: held(at: seconds), at: seconds)
    }

    /// Once it counts, and as often as the player likes up to an hour.
    public mutating func holdLonger(at seconds: Double) {
        settle(at: seconds)
        guard !isOver, seconds >= countsFrom else { return }
        holds[index].seconds = min(holds[index].seconds + Double(HoldClock.longerBy), Double(HoldClock.longestSeconds))
    }

    /// After a pause: into place again, and then on from where it was.
    public mutating func getReady(at seconds: Double) {
        guard !isOver else { return }
        banked = held(at: seconds)
        countsFrom = seconds + Self.secondsToGetReady
    }

    private mutating func turn(held: Double, at seconds: Double) {
        holds[index].held = held
        index += 1
        (banked, turnedAt, countsFrom) = (0, seconds, seconds + Self.secondsToGetReady)
    }
}

extension WorkoutRecordingKind {
    /// Indoors, so that nobody is asked where they are.
    public static let stretching = WorkoutRecordingKind(activity: .stretching, isIndoor: true)
}

extension RunBody {
    /// The seconds it is paid by: all that its clock counted, or of a guided stretch only those held.
    public func paidSeconds(at end: Date) -> Double {
        let active = clock.activeSeconds(at: end)
        return stretches.map { $0.heldSeconds(at: active) } ?? active
    }

    /// Brings a stretch up to an instant. True when another hold is in hand than before.
    public mutating func followStretches(to now: Date) -> Bool {
        guard var stretches, !clock.isPaused else { return false }
        stretches.settle(at: clock.activeSeconds(at: now))
        defer { self.stretches = stretches }
        return stretches.index != self.stretches?.index
    }

    /// When the last hold of a stretch ended. Nil while there is one to do, and for all else.
    public var stretchesEndedAt: Date? { stretches?.endedAt.map { clock.countsFrom.addingTimeInterval($0) } }
}
