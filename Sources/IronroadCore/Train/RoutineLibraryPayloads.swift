import Foundation

/// What reading Hevy again brought. `added` holds Hevy's IDs, so that the app
/// can mark those rows.
public struct RoutineUpdate: Codable, Sendable, Equatable {
    public let added: [String]
    public let updated: Int
    /// Changed in Hevy and here: the player's own stays, and Hevy's is offered.
    public let newer: Int

    public init(added: [String], updated: Int, newer: Int) {
        self.added = added
        self.updated = updated
        self.newer = newer
    }
}

/// A folder with something in it.
public struct RoutineFolder: Codable, Sendable, Equatable, Identifiable {
    /// Hevy's own, or below nought for one made in Ironroad.
    public let folderID: Int
    public let title: String
    public let count: Int

    public var id: Int { folderID }

    public init(folderID: Int, title: String, count: Int) {
        self.folderID = folderID
        self.title = title
        self.count = count
    }
}

/// Where a routine is to go. On the wire `place` is "folder" with a `folderID`,
/// "new" with a `title`, or "none".
public struct RoutineMoveRequest: Codable, Sendable, Equatable {
    public enum Place: Sendable, Equatable { case folder(Int), new(String), none }

    public static let keys: Set<String> = ["schemaVersion", "place"]
    public static let optionalKeys: Set<String> = ["folderID", "title"]
    public static let maximumBodyBytes = 1_024

    public let schemaVersion: Int
    public let place: Place

    public init(schemaVersion: Int = 1, place: Place) {
        self.schemaVersion = schemaVersion
        self.place = place
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, place, folderID, title }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        switch try container.decode(String.self, forKey: .place) {
        case "folder": place = .folder(try container.decode(Int.self, forKey: .folderID))
        case "new": place = .new(try container.decode(String.self, forKey: .title))
        case "none": place = .none
        default: throw DecodingError.dataCorruptedError(forKey: .place, in: container, debugDescription: "No such place.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        switch place {
        case .folder(let id):
            try container.encode("folder", forKey: .place)
            try container.encode(id, forKey: .folderID)
        case .new(let title):
            try container.encode("new", forKey: .place)
            try container.encode(title, forKey: .title)
        case .none: try container.encode("none", forKey: .place)
        }
    }
}

/// Where a routine is now. Nil is in no folder.
public struct RoutineMovedPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let folder: RoutineFolder?

    public init(schemaVersion: Int = 1, folder: RoutineFolder?) {
        self.schemaVersion = schemaVersion
        self.folder = folder
    }
}

/// `GET /train/routines/:routineID/hevy`: Hevy's newer version of a routine the
/// player has changed too.
public struct HevyVersionPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    /// Hevy's time of change, sent back with the answer. "" if it gave none.
    public let revision: String
    public let start: TrainStartPayload

    public init(schemaVersion: Int = 1, revision: String, start: TrainStartPayload) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.start = start
    }
}

/// The body of `PUT /train/routines/:routineID/hevy`.
public struct HevyVersionAnswer: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["schemaVersion", "takes", "revision"]
    public static let maximumBodyBytes = 1_024

    public let schemaVersion: Int
    /// Hevy's in place of the player's own. False keeps theirs.
    public let takes: Bool
    public let revision: String

    public init(schemaVersion: Int = 1, takes: Bool, revision: String) {
        self.schemaVersion = schemaVersion
        self.takes = takes
        self.revision = revision
    }
}
