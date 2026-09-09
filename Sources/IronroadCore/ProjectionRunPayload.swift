import Foundation

/// A server-produced audit receipt, shared by administrative and QA clients.
/// It reports actual level changes from the writer's before/after snapshots.
public struct ProjectionRunPayload: Codable, Sendable, Equatable {
    public struct LevelChange: Codable, Sendable, Equatable {
        public let before: Int
        public let after: Int

        public init(before: Int, after: Int) {
            self.before = before
            self.after = after
        }
    }

    public let schemaVersion: Int
    public let runID: Int64
    public let workoutsReplayed: Int
    public let levelsChanged: [String: LevelChange]

    public init(runID: Int64, workoutsReplayed: Int, levelsChanged: [String: LevelChange]) throws {
        self.schemaVersion = 1
        self.runID = runID
        self.workoutsReplayed = workoutsReplayed
        self.levelsChanged = levelsChanged
        try validate()
    }

    private func validate() throws {
        guard schemaVersion == 1, runID > 0, workoutsReplayed >= 0,
              levelsChanged.allSatisfy({ key, change in
                  Skill(rawValue: key) != nil && (1...99).contains(change.before)
                    && (1...99).contains(change.after) && change.before != change.after
              }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid projection audit receipt"))
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, runID, workoutsReplayed, levelsChanged
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        runID = try container.decode(Int64.self, forKey: .runID)
        workoutsReplayed = try container.decode(Int.self, forKey: .workoutsReplayed)
        levelsChanged = try container.decode([String: LevelChange].self, forKey: .levelsChanged)
        try validate()
    }
}
