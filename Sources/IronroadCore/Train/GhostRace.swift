import Foundation

/// The ghosts of one run, in turn. One runs from START, and it can be changed
/// while you are paused. A changed one stands just in front of you until
/// RESUME; the one you had, or began with, goes back to wherever its own run
/// has got to, for the race never stopped.
public struct GhostRace: Codable, Sendable, Equatable {
    private struct Leg: Codable, Sendable, Equatable {
        let fromRaceSeconds: Double
        let ghost: Ghost?
    }

    private enum Change: Codable, Sendable, Equatable {
        /// Put down in front of you, and off at RESUME.
        case joins(Ghost)
        /// The one the run began with, in its own place.
        case returns(Ghost)
    }

    private var legs: [Leg]
    private var change: Change?

    public init(ghost: Ghost?) { legs = [Leg(fromRaceSeconds: 0, ghost: ghost)] }

    /// Nil with nobody.
    public var ghost: Ghost? {
        switch change {
        case .joins(let ghost), .returns(let ghost): ghost
        case nil: legs[legs.count - 1].ghost
        }
    }

    /// Whoever you ran with until you paused, whatever has been chosen since.
    public var used: Ghost? { legs[legs.count - 1].ghost }

    /// Whoever you set off with. Nil with nobody.
    public var first: Ghost? { legs[0].ghost }

    /// Just put down, and stretching until you go on.
    public var isWaiting: Bool {
        if case .joins = change { true } else { false }
    }

    /// Nil with nobody. An earlier moment is by the ghost there was then.
    public func metres(atRaceSeconds seconds: Double, you: Double) -> Double? {
        guard seconds >= legs[legs.count - 1].fromRaceSeconds else {
            return legs.last { $0.fromRaceSeconds <= seconds }?.ghost?.metres(atRaceSeconds: seconds, you: you)
        }
        if case .joins(let ghost) = change { return you + ghost.headStartMetres }
        return ghost?.metres(atRaceSeconds: seconds, you: you)
    }

    public func isStanding(atRaceSeconds seconds: Double) -> Bool {
        isWaiting || ghost?.isStanding(atRaceSeconds: seconds) == true
    }

    public mutating func choose(_ ghost: Ghost) {
        if let used = legs[legs.count - 1].ghost, used.isSame(as: ghost) {
            change = nil
        } else if let first = legs[0].ghost, first.isSame(as: ghost) {
            change = .returns(first)
        } else {
            change = .joins(ghost)
        }
    }

    /// Makes a set pace out of any ghost, one step from its own. "Just ahead"
    /// and nobody have none, so it starts from yours.
    public mutating func step(isFaster: Bool, present: Double?, kit: JourneyKit) {
        let from = ghost.flatMap { $0.kind == .justAhead ? nil : $0.secondsPerKilometre } ?? present ?? 1_000 / kit.usualSpeed
        choose(.pace(kit.pace.stepped(from, isFaster: isFaster), kit: kit))
    }

    public mutating func resume(atRaceSeconds seconds: Double, you: Double) {
        switch change {
        case .joins(var ghost):
            ghost.joined = .init(atRaceSeconds: seconds, atMetres: you + ghost.headStartMetres)
            legs.append(.init(fromRaceSeconds: seconds, ghost: ghost))
        case .returns(let ghost): legs.append(.init(fromRaceSeconds: seconds, ghost: ghost))
        case nil: break
        }
        change = nil
    }
}

extension Ghost {
    /// The same one to choose, wherever it was put down.
    func isSame(as other: Ghost) -> Bool {
        // One press at 60 km/h is half a second a kilometre.
        kind == other.kind && (kind != .setPace || abs(secondsPerKilometre - other.secondsPerKilometre) < 0.25)
    }

    public static func pace(_ seconds: Double, kit: JourneyKit) -> Ghost {
        Ghost(kind: .setPace, name: kit.pace.words(seconds), raceSeconds: seconds, distanceMetres: 1_000, headStartMetres: kit.headStartMetres)
    }

    public static func justAhead(kit: JourneyKit) -> Ghost {
        // Its pace is yours, so these two are never read.
        Ghost(kind: .justAhead, name: RaceWords.justAhead, raceSeconds: 1, distanceMetres: 1, headStartMetres: kit.headStartMetres)
    }
}
