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
    public var rowReturnsEnabled: Bool?
    public var rowMeeting: RivalRowMeeting?
    public var keepsakes: RookCollection?
    /// Distinct unworn item IDs. Held stakes are not in either collection.
    public var reserveGear: [String]?
    /// Private session links only. No player workout or equipment source IDs.
    public var gearSources: [String: String]?
    /// A completed shared lift waiting for the London day to close.
    public var confirmedTrainingDay: Date?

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

/// A saved routine as adjusted for one occurrence. The server reopens the
/// caller's plan at Start. Neither the device nor a generic routine is a source
/// of weights for the opponent.
public struct RivalLiftPlan: Codable, Equatable, Sendable {
    public let id: String
    public let version: String
    public let targets: String

    public init(id: String, version: String, exercises: [TrainStartPayload.Exercise]) throws {
        self.id = id
        self.version = version
        targets = SHA256.hexDigest(Array(try APIJSONCoding.encode(exercises)))
    }

    public func matches(_ start: TrainStartPayload) -> Bool {
        id == start.planID && !start.routineID.isEmpty &&
            (try? RivalLiftPlan(id: id, version: version, exercises: start.exercises)) == self
    }
}

/// Stored with this player's draw in rival_meeting. Only a consenting draft
/// echoes the receipt on save. Two accounts with identical plans cannot share it.
public struct RivalPlanVisit: Codable, Equatable, Sendable {
    public let plan: RivalLiftPlan
    public let workoutID: UUID
    public let revision: Int
    public let receipt: UUID

    public init(plan: RivalLiftPlan, workoutID: UUID, revision: Int) {
        self.plan = plan
        self.workoutID = workoutID
        self.revision = revision
        receipt = UUID()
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
    public let rowGhostID: String?
    public let rowMetres: Double?
    public let scheduled: Bool?
    public let liftPlan: RivalLiftPlan?

    public init(workoutID: UUID, revision: Int, weekStart: Date, routineID: String? = nil,
                rowGhostID: String? = nil, rowMetres: Double? = nil, scheduled: Bool? = nil, liftPlan: RivalLiftPlan? = nil) {
        self.liftPlan = liftPlan
        self.scheduled = scheduled
        self.rowGhostID = rowGhostID
        self.rowMetres = rowMetres
        self.routineID = routineID
        self.workoutID = workoutID
        self.revision = revision
        self.weekStart = weekStart
    }
}

/// The server fixes both the opponent and the reference pace before halfway.
public struct RivalRowMeeting: Codable, Equatable, Sendable {
    public let runID: UUID
    public let ghostID: String
    public let line: Double
    public let factor: Double
    public let ghostSpeed: Double
    public let meetingID: UUID

    public init(runID: UUID, ghostID: String, line: Double, factor: Double, ghostSpeed: Double, meetingID: UUID) {
        self.runID = runID
        self.ghostID = ghostID
        self.line = line
        self.factor = factor
        self.ghostSpeed = ghostSpeed
        self.meetingID = meetingID
    }
}

/// Read-only result of a committed track transaction. An item is optional even on a win.
public struct RivalRowReceipt: Codable, Equatable, Sendable {
    public let runID: UUID
    public let settled: Bool
    public let itemID: String?

    public init(runID: UUID, settled: Bool, itemID: String? = nil) {
        self.runID = runID
        self.settled = settled
        self.itemID = itemID
    }
}
