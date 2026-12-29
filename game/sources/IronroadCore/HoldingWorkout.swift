import Foundation

/// A workout the player already has, and the skills it keeps from fading.
/// Its skills come from what its exercises pay, never from its name.
public struct HoldingWorkout: Codable, Equatable, Sendable, Identifiable {
    /// `routine:<id>`, or a past session's `workout:<id>` or `activity:<id>`.
    public let id: String
    public let title: String
    /// Every skill it pays, in the skills' own order.
    public let skills: [Skill]
    public let lastDoneAt: Date?
    /// Its first exercise, for its picture. Nil for an activity Health recorded.
    public let templateID: String?
    /// The levels it would bring if it were done on the day that was asked
    /// about, beside what is planned. Nil when no day was, or the server is older.
    public let levelUps: [XPForecastLevelUpPayload]?

    public init(id: String, title: String, skills: [Skill], lastDoneAt: Date?, templateID: String? = nil,
                levelUps: [XPForecastLevelUpPayload]? = nil) {
        self.id = id
        self.title = title
        self.skills = skills
        self.lastDoneAt = lastDoneAt
        self.templateID = templateID
        self.levelUps = levelUps
    }

    private enum CodingKeys: CodingKey { case id, title, skills, lastDoneAt, templateID, levelUps }

    /// A skill this build does not know is left out; the workout still holds the rest.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        skills = try values.decode([String].self, forKey: .skills).compactMap(Skill.init(rawValue:))
        lastDoneAt = try values.decodeIfPresent(Date.self, forKey: .lastDoneAt)
        templateID = try values.decodeIfPresent(String.self, forKey: .templateID)
        levelUps = try values.decodeIfPresent([XPForecastLevelUpPayload].self, forKey: .levelUps)
    }

    /// The fading skills it would hold, the soonest to drop first.
    public func holds(_ fading: [Skill: SkillFading]) -> [Skill] {
        skills.filter { fading[$0] != nil }.sorted { Self.drop($0, fading) < Self.drop($1, fading) }
    }

    /// Those that hold anything that is fading, best first: the most skills,
    /// then the soonest drop, then the one done most recently.
    public static func ranked(_ workouts: [HoldingWorkout], fading: [Skill: SkillFading]) -> [HoldingWorkout] {
        workouts.enumerated().map { (offset: $0, workout: $1, held: $1.holds(fading)) }.filter { !$0.held.isEmpty }
            .sorted { first, second in
                if first.held.count != second.held.count { return first.held.count > second.held.count }
                let drops = (drop(first.held[0], fading), drop(second.held[0], fading))
                if drops.0 != drops.1 { return drops.0 < drops.1 }
                let done = (first.workout.lastDoneAt ?? .distantPast, second.workout.lastDoneAt ?? .distantPast)
                return done.0 == done.1 ? first.offset < second.offset : done.0 > done.1
            }.map(\.workout)
    }

    /// A skill at its floor has no next drop, so it comes last.
    private static func drop(_ skill: Skill, _ fading: [Skill: SkillFading]) -> Date { fading[skill]?.dropsAt ?? .distantFuture }
}

/// A workout already in the plan, and the skills it will save when it is done.
public struct HoldingPlan: Codable, Equatable, Sendable, Identifiable {
    /// The plan's own ID.
    public let id: String
    public let plannedAt: Date
    /// Its `id` is a `HoldingWorkout`'s, so a workout is known again in the plan.
    public let workout: HoldingWorkout
    public let topSkill: String?

    public init(id: String, plannedAt: Date, workout: HoldingWorkout, topSkill: String?) {
        self.id = id
        self.plannedAt = plannedAt
        self.workout = workout
        self.topSkill = topSkill
    }
}

public struct HoldingWorkoutsPayload: Codable, Equatable, Sendable {
    public let workouts: [HoldingWorkout]
    /// What is planned from today on, the soonest first. Nil from an older server.
    public let planned: [HoldingPlan]?

    public init(workouts: [HoldingWorkout], planned: [HoldingPlan]? = nil) {
        self.workouts = workouts
        self.planned = planned
    }
}
