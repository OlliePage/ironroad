import Foundation

/// What a chest is in the middle of showing, and since when. It is kept with
/// the opening and not with the view that draws it, so a chest drawn afresh,
/// because an iPad was turned or its window resized, carries on from where the
/// last one had got to and can never play its opening twice.
public struct ChestOpeningShow: Sendable, Equatable {
    /// When the lid was set moving: at the tap for a clue casket, which is
    /// already known for what it is, and at the answer for ordinary loot.
    public private(set) var liftedAt: Date?
    /// When a fresh answer started its items rising. Nil once they are at rest,
    /// and for a chest that was never opened in front of the player.
    public private(set) var answeredAt: Date?
    public private(set) var failedAt: Date?

    public init() {}

    /// Ages in milliseconds, for `ChestOpeningTimeline`.
    public struct Clock: Sendable, Equatable {
        public var lidAge: Double
        public var itemsAge: Double?
        public var failAge: Double?
    }

    public var isPlaying: Bool { answeredAt != nil }

    mutating func began(_ casket: SealedRewardReveal.Casket, at now: Date) {
        self = Self()
        if casket == .clue { liftedAt = now }
    }

    /// A clue casket keeps the lid it has already lifted.
    mutating func answered(_ casket: SealedRewardReveal.Casket, at now: Date) {
        if casket != .clue || liftedAt == nil { liftedAt = now }
        answeredAt = now
        failedAt = nil
    }

    mutating func failed(at now: Date) {
        self = Self()
        failedAt = now
    }

    mutating func finish() { self = Self() }

    public func clock(for state: SealedRewardReveal.State, at now: Date) -> Clock {
        func age(_ date: Date) -> Double { now.timeIntervalSince(date) * 1000 }
        guard case .opened = state else {
            return Clock(lidAge: liftedAt.map { max(0, age($0)) } ?? 0, failAge: failedAt.map(age))
        }
        guard let liftedAt, let answeredAt else { return Self.atRest }
        let lidAge = max(0, age(liftedAt))
        let start = ChestOpeningTimeline.itemsStart(answeredAtMS: answeredAt.timeIntervalSince(liftedAt) * 1000)
        return Clock(lidAge: lidAge, itemsAge: lidAge - start)
    }

    /// Whether the chest has to be drawn again on the next frame.
    public func isMoving(_ reveal: SealedRewardReveal, at now: Date) -> Bool {
        switch reveal.state {
        case .sealed: false
        case .opening: reveal.casket == .clue
        case .opened: isPlaying
        case .failed: failedAt.map { now.timeIntervalSince($0) * 1000 < ChestOpeningTimeline.shakeMS } ?? false
        }
    }

    /// Long enough ago for every part of an opening to be over.
    private static let atRest = Clock(lidAge: 100_000, itemsAge: 100_000)
}
