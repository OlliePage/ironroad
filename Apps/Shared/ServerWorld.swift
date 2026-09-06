import Foundation

/// A server the app can point at, chosen by name rather than typed as an
/// address.
///
/// Two exist: the real one, and the practice one that is safe to break. The
/// addresses are not secrets and are carried here so nobody has to remember or
/// retype them — the mistake that cost an evening was an address field whose
/// placeholder looked exactly like a filled-in value. Credentials are *not*
/// here: they live in the Keychain, one set per world, so switching worlds is
/// a tap once each has been entered a first time.
public struct ServerWorld: Identifiable, Equatable, Sendable, Codable {
    public let id: String
    public let name: String
    /// What the address field is pre-filled with when this world is chosen.
    /// Empty for a world that does not exist yet: the field stays blank and
    /// whatever is typed is remembered against the world from then on.
    public let defaultURLString: String
    /// Shown under the picker, so which world is which is obvious before
    /// anything is saved.
    public let summary: String

    public init(id: String, name: String, defaultURLString: String, summary: String) {
        self.id = id
        self.name = name
        self.defaultURLString = defaultURLString
        self.summary = summary
    }

    public static let production = ServerWorld(
        id: "production",
        name: "Real",
        defaultURLString: "https://ironroad.fly.dev",
        summary: "Your training. Written once and never rewritten."
    )

    /// Deployed 2026-09-06 as a second Fly app in the same region, with its
    /// own volume and its own credentials. It holds no Hevy key: production
    /// forwards a workout it has already fetched.
    public static let practice = ServerWorld(
        id: "practice",
        name: "Practice",
        defaultURLString: "https://ironroad-practice.fly.dev",
        summary: "A copy you can break. Wipe it, wind its clock, start again."
    )

    public static let all: [ServerWorld] = [.production, .practice]

    public static func world(withID id: String) -> ServerWorld? {
        all.first { $0.id == id }
    }

    /// Which world an address belongs to, so an existing profile shows the
    /// right selection instead of defaulting to the first one.
    public static func world(matching urlString: String) -> ServerWorld? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return all.first { !$0.defaultURLString.isEmpty && $0.defaultURLString == trimmed }
    }
}

/// What the app remembers for one world. Stored in the Keychain beside the
/// active profile, never in UserDefaults, and never sent to the watch: the
/// watch receives only the active profile, exactly as it always has.
public struct ServerWorldCredentials: Equatable, Sendable, Codable {
    public var urlString: String
    public var readKey: String
    public var appWriteKey: String
    public var notificationWriteKey: String

    public init(
        urlString: String,
        readKey: String,
        appWriteKey: String,
        notificationWriteKey: String
    ) {
        self.urlString = urlString
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.notificationWriteKey = notificationWriteKey
    }

    public var isEmpty: Bool {
        urlString.isEmpty && readKey.isEmpty
            && appWriteKey.isEmpty && notificationWriteKey.isEmpty
    }
}
