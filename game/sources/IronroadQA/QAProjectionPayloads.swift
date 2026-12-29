import Foundation
import IronroadCore

public enum QAProgressionValidation {
    public static func isStableID(_ value: String) -> Bool {
        (1...128).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                || $0 == 45 || $0 == 46 || $0 == 95
        }
    }

    public static func isWorkoutID(_ value: String) -> Bool {
        !QAText.isBlank(value) && value.utf8.count <= 256 && !value.contains("/")
            && !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }
}

public struct QAProjectionReplayRequest: Codable, Sendable, Equatable {
    public let fromWorkoutID: String?
    public let reason: String
    public init(fromWorkoutID: String? = nil, reason: String = "dev_replay") {
        self.fromWorkoutID = fromWorkoutID
        self.reason = reason
    }
}

public struct QAProjectionRevisionRequest: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case updated, deleted }
    public let workoutID: String
    public let revisionID: String
    public let kind: Kind
    public init(workoutID: String, revisionID: String, kind: Kind) {
        self.workoutID = workoutID
        self.revisionID = revisionID
        self.kind = kind
    }
}

public struct QAProjectionRevisionPayload: Codable, Sendable, Equatable {
    public let applied: Bool
    public let run: ProjectionRunPayload?
    public init(run: ProjectionRunPayload?) {
        self.applied = run != nil
        self.run = run
    }

    private enum CodingKeys: String, CodingKey { case applied, run }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(applied, forKey: .applied)
        try container.encode(run, forKey: .run)
    }
}
