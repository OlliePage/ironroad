import Foundation

/// A medal a workout has just won: enough to play the climb at the finish.
public struct MedalWin: Codable, Sendable, Equatable {
    /// How far the player has come since they last did this distance.
    public enum Story: Codable, Sendable, Equatable {
        /// Nobody held a medal at this distance before.
        case first
        /// `medal` is nil when that place had none, as third of three has not.
        case upFrom(place: Int, medal: Medal?)
        /// Last time was as good or better, or too far back to name.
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
        return .fastest(place: medal.place, of: workouts)
    }
}

extension Medals {
    /// What this workout won, or nil. The best of them when it won several.
    public func win(ofWorkout id: String) -> MedalWin? {
        guard let won = medals(ofWorkout: id).first else { return nil }
        let now = ranked(at: won.distance)
        let others = now.filter { $0.workoutID != id }
        let last = others.filter { $0.startedAt < won.effort.startedAt }.max { $0.startedAt < $1.startedAt }
        return MedalWin(medal: won.medal, distance: won.distance, workouts: now.count,
                        before: Self.holders(among: others, at: won.distance), after: holders(at: won.distance),
                        lastPlace: last.flatMap(others.firstIndex(of:)).map { $0 + 1 })
    }
}
