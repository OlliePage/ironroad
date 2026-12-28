import Foundation

/// What only this device knows about the workout just saved, taken before the
/// draft is removed.
public struct WorkoutFinishSummary: Codable, Equatable, Sendable {
    public let workoutID: String
    public let title: String
    public let minutes: Int
    public let sets: Int
    /// What the same routine paid last time. Nil when there was none.
    public let lastXP: Double?
    public let setsBeaten: Int
    /// The rows of the finish, from the top down.
    public let skills: [Skill]
    /// A run, row or ride inside it, which is paid as an award of its own.
    public let hasDistance: Bool

    public init(workoutID: String, title: String, minutes: Int, sets: Int, lastXP: Double?, setsBeaten: Int,
                skills: [Skill], hasDistance: Bool) {
        self.workoutID = workoutID
        self.title = title
        self.minutes = minutes
        self.sets = sets
        self.lastXP = lastXP
        self.setsBeaten = setsBeaten
        self.skills = skills
        self.hasDistance = hasDistance
    }
}

/// The small prizes under the skills. One that was not won is left out.
public enum FinishTile: Equatable, Sendable {
    case best(name: String, kilograms: Double)
    case bests(count: Int)
    case kinetics(Int64)
    case setsBeaten(Int)

    public static func tiles(_ outcome: WorkoutOutcomePayload, detail: WorkoutDetailPayload?,
                             summary: WorkoutFinishSummary?) -> [FinishTile] {
        var tiles: [FinishTile] = []
        let bests = detail?.presentableNewBests ?? []
        if bests.count == 1 {
            tiles.append(.best(name: bests[0].exercise.title, kilograms: bests[0].best.estimatedOneRepMaxKilograms))
        } else if bests.count > 1 {
            tiles.append(.bests(count: bests.count))
        }
        if let forged = outcome.kinetics?.forged, forged > 0 { tiles.append(.kinetics(forged)) }
        if let beaten = summary?.setsBeaten, beaten > 0 { tiles.append(.setsBeaten(beaten)) }
        return tiles
    }
}

/// A run, ride or row inside the workout. It is paid by itself, so its XP is in
/// neither the result's total nor the rows.
public struct FinishExtraLine: Equatable, Sendable {
    public let title: String
    public let xp: Double

    public init(title: String, xp: Double) {
        self.title = title
        self.xp = xp
    }

    public static func lines(_ detail: WorkoutDetailPayload?) -> [FinishExtraLine] {
        (detail?.activities ?? []).compactMap { activity in
            let xp = activity.credited.reduce(0) { $0 + $1.xp }
            return xp >= 1 ? FinishExtraLine(title: activity.title, xp: xp) : nil
        }
    }
}
