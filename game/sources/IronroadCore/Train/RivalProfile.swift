import Foundation

/// Practice only. Never an account, XP award, personal record or wager.
public enum RivalDifficulty: String, Codable, Sendable {
    case easy, normal, hardcore

    private var step: Int {
        switch self {
        case .easy: -1
        case .normal: 0
        case .hardcore: 1
        }
    }

    public func liftTarget(lastReps: Int, lastKilograms: Double, todayKilograms: Double) -> RookLift? {
        guard (1...50).contains(lastReps), lastKilograms > 0, lastKilograms <= LoggedWorkoutLimits.kilograms,
              todayKilograms == lastKilograms else { return nil }
        return RookLift(kilograms: lastKilograms, reps: min(50, max(1, lastReps + step)))
    }

    /// Supply the same comparable effort and active first half as RowRival.
    public func raceSpeed(previous: Double, firstHalf: Double) -> Double? {
        guard previous.isFinite, firstHalf.isFinite, min(previous, firstHalf) > 0 else { return nil }
        let speed = min(previous, firstHalf) * (1 + 0.05 * Double(step))
        return speed.isFinite && speed > 0 ? speed : nil
    }

    /// Project from the player's current /skills. No comparison until trained.
    public func comparisonLevel(for skill: SkillPayload) -> Int? {
        guard skill.earnedXP > 0, (1...99).contains(skill.level) else { return nil }
        return min(99, max(1, skill.level + step))
    }
}

public struct RivalSettings: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case unintroduced, deferred, active, paused }
    public let revision: Int
    public let state: State
    public let name: String
    public let difficulty: RivalDifficulty
    /// Zero follows the last four completed training weeks.
    public let weeklyLimit: Int

    public init(revision: Int = 0, state: State = .unintroduced, name: String = "Rook",
                difficulty: RivalDifficulty = .normal, weeklyLimit: Int = 0) {
        self.revision = revision
        self.state = state
        self.name = name
        self.difficulty = difficulty
        self.weeklyLimit = weeklyLimit
    }

    public static func keptName(_ typed: String) -> String? {
        guard let name = FriendName.kept(typed), name.unicodeScalars.count <= 20,
              !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .format }) else { return nil }
        return name
    }
}

public struct RivalProfile: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case computerRival }
    public let kind: Kind
    public let settings: RivalSettings
    public let weekStart: Date
    /// Distinct dates of actual training in each completed London week, oldest first.
    public let trainingDays: [Int]
    public let meetingsThisWeek: Int
    public let effectiveLimit: Int

    public init(settings: RivalSettings, weekStart: Date, trainingDays: [Int], meetingsThisWeek: Int) {
        kind = .computerRival
        self.settings = settings
        self.weekStart = weekStart
        self.trainingDays = trainingDays
        self.meetingsThisWeek = meetingsThisWeek
        effectiveLimit = settings.weeklyLimit == 0 ? max(1, trainingDays.reduce(0, +) / 4) : settings.weeklyLimit
    }
}

/// POST /rival/meet accepts the client's assertion that this live session is eligible.
/// It only reserves practice space. It cannot authorise a wager, a result or an award.
/// The current week and revision come from GET /rival. Reuse the workout ID on retry.
public struct RivalMeetingRequest: Codable, Sendable {
    public let workoutID: UUID
    public let revision: Int
    public let weekStart: Date

    public init(workoutID: UUID, revision: Int, weekStart: Date) {
        self.workoutID = workoutID
        self.revision = revision
        self.weekStart = weekStart
    }
}
