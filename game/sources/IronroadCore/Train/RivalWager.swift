import Foundation

/// Only catalogue IDs are public. Ownership, the held copies and settlement
/// are determined on the server, inside the same transaction as the profile.
public struct RivalWagerRequest: Codable, Equatable, Sendable {
    public let revision, season: Int
    public let yourItem, rivalItem: String

    public let workoutID: UUID?

    public init(revision: Int, season: Int, yourItem: String, rivalItem: String, workoutID: UUID? = nil) {
        self.workoutID = workoutID
        self.revision = revision
        self.season = season
        self.yourItem = yourItem
        self.rivalItem = rivalItem
    }
}

public struct RivalStake: Codable, Equatable, Sendable {
    public let season: Int
    public let yourItem, rivalItem: String
    /// From the player's perspective. Locked, won, lost or draw, in lower case.
    public let status: String

    public let workoutID: UUID?
    public let playerXP, rivalXP: Int?

    public init(season: Int, yourItem: String, rivalItem: String, status: String, workoutID: UUID? = nil,
                playerXP: Int? = nil, rivalXP: Int? = nil) {
        self.workoutID = workoutID
        self.playerXP = playerXP
        self.rivalXP = rivalXP
        self.season = season
        self.yourItem = yourItem
        self.rivalItem = rivalItem
        self.status = status
    }
}

public struct RivalWager: Codable, Equatable, Sendable {
    public let available: [String]
    public let locked, last: RivalStake?

    public init(available: [String], locked: RivalStake?, last: RivalStake?) {
        self.available = available
        self.locked = locked
        self.last = last
    }
}
