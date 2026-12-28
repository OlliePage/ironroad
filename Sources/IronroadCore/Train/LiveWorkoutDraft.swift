import Foundation

/// A workout in progress as it is kept on the device. The envelope is read
/// first and the body only when this app knows what it is, so a run, or a
/// draft of a newer app, is left alone and never taken for a damaged file.
public struct LiveWorkoutDraft: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let lift = "lift"

    public let schemaVersion: Int
    public let kind: String
    /// An install, not a person.
    public let deviceID: String
    public let revision: Int
    public let updatedAt: Date
    public let body: LiveWorkout

    public init(deviceID: String, revision: Int, updatedAt: Date, body: LiveWorkout) {
        schemaVersion = Self.currentSchemaVersion
        kind = Self.lift
        self.deviceID = deviceID
        self.revision = revision
        self.updatedAt = updatedAt
        self.body = body
    }

    public enum Reading: Sendable, Equatable {
        case draft(LiveWorkoutDraft)
        case run(RunDraft)
        case leftAlone(kind: String, schemaVersion: Int)
        case damaged
    }

    private struct Envelope: Decodable {
        let schemaVersion: Int
        let kind: String
    }

    /// Dates are written as plain numbers, which come back exactly.
    public func data() throws -> Data { try JSONEncoder().encode(self) }

    public static func read(_ data: Data) -> Reading {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { return .damaged }
        if envelope.kind == RunDraft.run, envelope.schemaVersion == RunDraft.currentSchemaVersion {
            return (try? JSONDecoder().decode(RunDraft.self, from: data)).map(Reading.run) ?? .damaged
        }
        guard envelope.kind == lift, envelope.schemaVersion == currentSchemaVersion else {
            return .leftAlone(kind: envelope.kind, schemaVersion: envelope.schemaVersion)
        }
        guard let draft = try? JSONDecoder().decode(LiveWorkoutDraft.self, from: data) else { return .damaged }
        return .draft(draft)
    }
}
