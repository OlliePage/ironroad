import Foundation

/// What `GET`, `PUT` and `DELETE /hevy/connection` answer with: how a player's
/// own Hevy stands. No part of their key is in it.
public struct HevyConnectionPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public enum State: String, Sendable, CaseIterable {
        /// No key has been given.
        case notConnected = "none"
        case connected
        /// Hevy no longer takes the key, or the server can no longer read it.
        /// A new one puts either right.
        case refused
        /// The server's own Hevy, which is the owner's and not kept as a key.
        case server
    }

    /// The last workout of the account a key opens, so the player can see that
    /// it is theirs. Sent only in answer to a key.
    public struct Newest: Codable, Sendable, Equatable {
        public let title: String
        public let endedAt: Date

        public init(title: String, endedAt: Date) {
            self.title = title
            self.endedAt = endedAt
        }
    }

    public let schemaVersion: Int
    /// Raw, so that a state added later is never an error to an app that is
    /// already installed.
    public let state: String
    public let connectedAt: Date?
    public let newest: Newest?

    /// Nil for a state this app does not know, which it says nothing about.
    public var known: State? { State(rawValue: state) }

    public init(state: State, connectedAt: Date? = nil, newest: Newest? = nil) {
        self.schemaVersion = Self.currentSchemaVersion
        self.state = state.rawValue
        self.connectedAt = connectedAt
        self.newest = newest
    }
}

/// The body of `PUT /hevy/connection`. It does not print itself, because the key
/// opens the player's whole Hevy account.
public struct HevyConnectionRequest: Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public static let maximumBodyBytes = 8 * 1_024
    public static let keys: Set<String> = ["schemaVersion", "key"]

    public let schemaVersion: Int
    public let key: String

    public init(key: String) {
        self.schemaVersion = 1
        self.key = key
    }

    public var description: String { "<redacted Hevy key>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Why a key was not taken, as the `code` of the error body. The app has words
/// for each, and never shows the server's own.
public enum HevyConnectionRefusal: String, Sendable, CaseIterable {
    /// This server takes nobody's key.
    case notTaken = "hevy_keys_unavailable"
    /// What was sent does not look like a key at all.
    case notAKey = "hevy_key_invalid"
    case refusedByHevy = "hevy_key_refused"
    case hevyNotAnswering = "hevy_not_answering"
    /// The key, or the Hevy account it opens, is another player's. It does not
    /// say whose.
    case inUse = "hevy_key_in_use"
    /// The owner's key is one of the server's settings.
    case ownersIsASetting = "hevy_key_is_a_setting"
    case tooMany = "hevy_too_many_tries"
}
