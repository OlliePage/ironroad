import Foundation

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
    public let season: RivalSeason?
    public let wager: RivalWager?
    public var match: RivalMatch?

    public init(settings: RivalSettings, weekStart: Date, trainingDays: [Int], meetingsThisWeek: Int, season: RivalSeason? = nil, wager: RivalWager? = nil) {
        self.wager = wager
        self.season = season
        kind = .computerRival
        self.settings = settings
        self.weekStart = weekStart
        self.trainingDays = trainingDays
        self.meetingsThisWeek = meetingsThisWeek
        effectiveLimit = settings.weeklyLimit == 0 ? max(1, trainingDays.reduce(0, +) / 4) : settings.weeklyLimit
    }
}

/// Reserve a visit. A routine ID asks the server for a practice draw.
/// Staking equipment requires a separate decision and a new draw.
/// The current week and revision come from GET /rival. Reuse the workout ID on retry.
public struct RivalMeetingRequest: Codable, Sendable {
    public let workoutID: UUID
    public let revision: Int
    public let weekStart: Date

    public let routineID: String?

    public init(workoutID: UUID, revision: Int, weekStart: Date, routineID: String? = nil) {
        self.routineID = routineID
        self.workoutID = workoutID
        self.revision = revision
        self.weekStart = weekStart
    }
}
