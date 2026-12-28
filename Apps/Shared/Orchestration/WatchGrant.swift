import Foundation
import IronroadCore

/// What the iPhone tells the Watch about acting by itself: the Watch's own key
/// or none, whether changes are allowed, and whether "Recorded workouts" is on
/// (`docs/superpowers/specs/2026-12-26-watch-key-design.md`).
///
/// It travels beside the connection settings, in the same message, but is not
/// one of them. Their rules are strict: the same number with other content is
/// refused, and any change returns the player to the launcher.
public struct WatchGrant: Codable, Sendable, Equatable {
    public enum Changes: String, Codable, Sendable {
        case on, off, unavailable
    }

    /// Its entry in the message. An older Watch leaves it unread.
    public static let contextKey = "watchGrant"
    static let currentSchemaVersion = 1
    static let keyPrefix = "irw1_"

    public let schemaVersion: Int
    /// The account it is for: `ReadRequestIdentity.scope`, which both devices work out.
    public let scope: String
    /// Rises with every change, across accounts too.
    public let revision: Int64
    /// Nil unless `changes` is on. It is never anything but a Watch key.
    public let watchKey: String?
    public let changes: Changes
    /// Nil: the iPhone could not tell, so nothing changes.
    public let readsOutings: Bool?

    public init(scope: String, revision: Int64, watchKey: String?, changes: Changes, readsOutings: Bool?) {
        schemaVersion = Self.currentSchemaVersion
        self.scope = scope
        self.revision = revision
        // The one place a key gets in, so the iPhone's full key cannot: not by
        // a mistake here, and not from a server that answers with it.
        self.watchKey = changes == .on ? watchKey.flatMap { Self.isWatchKey($0) ? $0 : nil } : nil
        self.changes = changes
        self.readsOutings = readsOutings
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, scope, revision, watchKey, changes, readsOutings
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .schemaVersion)
        let scope = try values.decode(String.self, forKey: .scope)
        let revision = try values.decode(Int64.self, forKey: .revision)
        guard version == Self.currentSchemaVersion, !scope.isEmpty, scope != RecoveryEnergyScopeIdentity.unconfigured,
              revision > 0, revision < .max else {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: values,
                debugDescription: "Not a Watch grant this build can read")
        }
        // Read leniently: a word this build does not know must stop the Watch
        // making changes, not hide the whole grant and leave an old key in use.
        self.init(scope: scope, revision: revision,
                  watchKey: try? values.decode(String.self, forKey: .watchKey),
                  changes: (try? values.decode(Changes.self, forKey: .changes)) ?? .unavailable,
                  readsOutings: try? values.decode(Bool.self, forKey: .readsOutings))
    }

    public static func isWatchKey(_ text: String) -> Bool {
        text.count > keyPrefix.count && text.hasPrefix(keyPrefix) && !text.contains(where: \.isWhitespace)
    }

    /// The grant by itself, as the iPhone answers a `WatchGrantRequest`.
    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.contextKey: data]
    }

    /// Reads the grant in any message, whatever else is in it and whether or
    /// not the connection beside it could be used. Nil: nothing was said.
    public static func parse(_ message: [String: Any]) -> WatchGrant? {
        guard let data = message[contextKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchGrant.self, from: data)
    }

    /// Whether the Watch takes this one: it is for the Watch's account now, and
    /// newer than the last it took for any account.
    public func replaces(_ stored: WatchGrant?, currentScope: String) -> Bool {
        scope == currentScope && scope != RecoveryEnergyScopeIdentity.unconfigured && revision > (stored?.revision ?? 0)
    }

    /// The grant to keep in place of `stored`. "Not known" about outings leaves
    /// what was known for this account.
    public func filled(from stored: WatchGrant?) -> WatchGrant {
        guard readsOutings == nil, let stored, stored.scope == scope else { return self }
        return .init(scope: scope, revision: revision, watchKey: watchKey, changes: changes, readsOutings: stored.readsOutings)
    }

    /// Past the last number, the clock and the Watch's own, so a clock that was
    /// wrong, or a new iPhone, mends itself.
    public static func nextRevision(after last: Int64, now: Date, watchHolds: Int64 = 0) -> Int64 {
        let clock = Int64(max(0, min(now.timeIntervalSince1970 * 1_000, 9e15)))
        return max(last == .max ? last : last + 1, clock, watchHolds == .max ? watchHolds : watchHolds + 1)
    }
}

/// Whoever holds a Watch key can act for the player, so a grant does not print
/// it. The empty mirror is for `dump`, which looks inside a value.
extension WatchGrant: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "<Watch grant \(revision): changes \(changes.rawValue), \(watchKey == nil ? "no key" : "a key"), "
            + "reads outings \(readsOutings.map(String.init) ?? "not known")>"
    }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// The Watch asking the iPhone for its grant. An older iPhone answers with an
/// empty message.
public struct WatchGrantRequest: Codable, Sendable, Equatable {
    public enum Reason: String, Codable, Sendable {
        /// The Watch holds no key.
        case none
        /// The server did not know the key it holds.
        case refused
    }

    public static let messageKey = "requestWatchGrant"
    public let reason: Reason
    /// The number of the grant the Watch holds, 0 if none.
    public let revision: Int64

    public init(reason: Reason, revision: Int64) {
        self.reason = reason
        self.revision = revision
    }

    public var message: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.messageKey: data]
    }

    public static func decode(message: [String: Any]) -> WatchGrantRequest? {
        guard message.count == 1, let data = message[messageKey] as? Data,
              let request = try? JSONDecoder().decode(WatchGrantRequest.self, from: data),
              request.revision >= 0, request.revision < .max else { return nil }
        return request
    }

    /// Whether the key the server refused is the one the iPhone holds. A Watch
    /// with an older grant only needs that one, so two Watches worn in turn
    /// share a key instead of ending each other's.
    public func refusesKey(numbered revision: Int64) -> Bool { reason == .refused && self.revision >= revision }

    /// Both devices wait a minute before asking again. A time still to come
    /// was written by a wrong clock, and does not count.
    public static func mayAsk(lastAsked: Date?, now: Date) -> Bool {
        guard let lastAsked else { return true }
        let waited = now.timeIntervalSince(lastAsked)
        return waited < 0 || waited >= 60
    }
}

/// Why the Watch can have no key although the player lets it make changes.
public enum WatchChangesObstacle: Sendable, Equatable, CaseIterable {
    /// This iPhone has a read-only setup code, or is not connected.
    case needsFullCode
    /// The player signed out, or the server ended their sign-in. They have no setup code.
    case signedOut
    /// The server gives no Watch keys: an older one, or switched off for now.
    case notOffered
}

/// What iPhone Settings says about letting the Watch make changes.
public enum WatchChangesCopy {
    public static let title = "Watch can make changes"
    public static let on = "Save workouts, open loot, rub lamps and change gear without this iPhone."
    /// In the place of `on` while the Watch can have no key, so that it never promises what cannot happen.
    public static func message(for obstacle: WatchChangesObstacle) -> String {
        switch obstacle {
        case .needsFullCode: ConnectionCopy.needsFullAccess(to: "let your Watch make changes")
        case .signedOut: "To let your Watch make changes, sign in again."
        case .notOffered: "Ironroad's server doesn't offer this yet. This iPhone will ask again."
        }
    }
    public static let turningOff = "Turning off…"
    /// Said once it is off, so nobody takes a lost Watch to be shut out.
    public static let off = "This Watch can still show your progress and get notices."

    /// Registers this table under `watchChanges`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "watchChanges") {
            [title, on, turningOff, off] + WatchChangesObstacle.allCases.map(message)
        }
    }
}
