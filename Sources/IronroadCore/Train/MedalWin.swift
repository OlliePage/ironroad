import Foundation

/// A medal a workout has just won: enough to play the climb at the finish.
public struct MedalWin: Codable, Sendable, Equatable {
    /// How far the player has come since they last did this distance.
    public enum Story: Codable, Sendable, Equatable {
        /// Nobody held a medal at this distance before.
        case first
        /// `medal` is nil when that place had none, as third of three has not.
        case upFrom(place: Int, medal: Medal?)
        /// Last time was better, which is said as plainly.
        case downFrom(Medal)
        /// Last time was as good, or too far back to name.
        case fastest(place: Int, of: Int)
    }

    public let medal: Medal
    public let distance: Double
    /// Workouts at this distance, this one among them.
    public let workouts: Int
    /// Who stood on the steps, and who does now.
    public let before: [MedalHolder]
    public let after: [MedalHolder]
    /// Where the workout before this one stood; 1 is the quickest.
    public let lastPlace: Int?

    /// The furthest back that is worth saying.
    private static let lastPlaceNamed = 10

    public var story: Story {
        if before.isEmpty { return .first }
        if let lastPlace, lastPlace > medal.place, lastPlace <= Self.lastPlaceNamed {
            return .upFrom(place: lastPlace, medal: before.first { $0.medal.place == lastPlace }?.medal)
        }
        if let lastPlace, lastPlace < medal.place, let was = before.first(where: { $0.medal.place == lastPlace }) { return .downFrom(was.medal) }
        return .fastest(place: medal.place, of: workouts)
    }
}

/// Where a workout stands that has won no medal. "5th of 10 at 6 km", and what it has come down from.
public struct MedalStanding: Sendable, Equatable {
    /// 1 is the quickest.
    public let place: Int
    public let workouts: Int
    public let distance: Double
    /// Where the workout before this one stood, when that was better, and the medal it had there.
    public let lastPlace: Int?
    public let lastMedal: Medal?
}

extension Medals {
    /// Nil for one that has a medal, and for one too short or too quick to be ranked.
    public func standing(ofWorkout id: String) -> MedalStanding? {
        guard medals(ofWorkout: id).isEmpty else { return nil }
        let own = places.keys.compactMap { distance in ranked(at: distance).firstIndex { $0.workoutID == id }.map { (distance, $0) } }
        // A workout of several stretches is told by the longest.
        guard let (distance, index) = own.max(by: { $0.0 < $1.0 }) else { return nil }
        let now = ranked(at: distance), effort = now[index], others = now.filter { $0.workoutID != id }
        let last = others.filter { $0.startedAt < effort.startedAt }.max { $0.startedAt < $1.startedAt }
        let lastPlace = last.flatMap(others.firstIndex(of:)).map { $0 + 1 }.flatMap { $0 < index + 1 ? $0 : nil }
        return MedalStanding(place: index + 1, workouts: now.count, distance: distance, lastPlace: lastPlace,
                             lastMedal: lastPlace.flatMap { place in holders(among: others, at: distance).first { $0.medal.place == place }?.medal })
    }

    /// What this workout won, or nil. The best of them when it won several.
    public func win(ofWorkout id: String) -> MedalWin? {
        guard let won = medals(ofWorkout: id).first else { return nil }
        let now = ranked(at: won.distance)
        let others = now.filter { $0.workoutID != id }
        let last = others.filter { $0.startedAt < won.effort.startedAt }.max { $0.startedAt < $1.startedAt }
        return MedalWin(medal: won.medal, distance: won.distance, workouts: now.count,
                        before: holders(among: others, at: won.distance), after: holders(at: won.distance),
                        lastPlace: last.flatMap(others.firstIndex(of:)).map { $0 + 1 })
    }
}
