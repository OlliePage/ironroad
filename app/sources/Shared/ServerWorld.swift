import Foundation

/// A server the app can point at, chosen by name rather than typed as an
/// address.
///
/// Two exist: the real one, and the dev one that is safe to break. The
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
        id: "prod",
        name: "Prod",
        defaultURLString: "https://ironroad.fly.dev",
        summary: "Your training. Written once and never rewritten."
    )

    /// Deployed 2026-09-06 as a second Fly app in the same region, with its
    /// own volume and its own credentials. It holds no Hevy key: production
    /// forwards a workout it has already fetched.
    public static let dev = ServerWorld(
        id: "dev",
        name: "Dev",
        defaultURLString: "https://ironroad-dev.fly.dev",
        summary: "A test copy that can be reset at any time."
    )

    public static let all: [ServerWorld] = [.production, .dev]

    public static func world(withID id: String) -> ServerWorld? {
        all.first { $0.id == id } ?? all.first { $0.id == legacyIDs[id] }
    }

    /// The ids these worlds shipped under for one day before they were
    /// renamed to the words everyone already uses, Prod and Dev (Ollie,
    /// 2026-09-07). Kept so a phone that saved credentials under an old id
    /// still finds them instead of silently offering empty fields.
    private static let legacyIDs = ["production": "prod", "practice": "dev"]

    /// The ids this world's remembered credentials may already be stored
    /// under. Read when the current id finds nothing, so the rename costs
    /// nobody a re-paste.
    public var legacyStorageIDs: [String] {
        Self.legacyIDs.compactMap { $0.value == id ? $0.key : nil }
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
    /// Whose keys these are, for a player signed in with Apple, and Apple's own
    /// name for them. Kept beside the keys so that leaving a server and coming
    /// back finds the same player.
    public var accountTag: String?
    public var appleUserID: String?

    public init(
        urlString: String,
        readKey: String,
        appWriteKey: String,
        notificationWriteKey: String,
        accountTag: String? = nil,
        appleUserID: String? = nil
    ) {
        self.urlString = urlString
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.notificationWriteKey = notificationWriteKey
        self.accountTag = accountTag
        self.appleUserID = appleUserID
    }

    public var isEmpty: Bool {
        urlString.isEmpty && readKey.isEmpty
            && appWriteKey.isEmpty && notificationWriteKey.isEmpty
    }
}

/// Developer settings are for whoever builds Ironroad. A friend signs in with
/// Apple and never meets them, so they stand in Settings › Connection only on a
/// device that has a use for them, or where five taps on the build number at the
/// foot of Settings asked for them. Five more put them away.
struct DeveloperSettingsDoor: Equatable {
    static let tapsToTurn = 5
    static let choiceKey = "ironroad.settings.developer.shown"

    /// What the taps last asked for. Nil until somebody has tapped.
    var choice: Bool?
    /// Made by Xcode on a Mac, or with its owner's keys inside.
    var isDeveloperBuild = false
    /// On a setup code, or on another server than Ironroad's own.
    var isConnectedAnotherWay = false
    var knowsTestWorld = false

    var isOpen: Bool { choice ?? (isDeveloperBuild || isConnectedAnotherWay || knowsTestWorld) }
}

/// The player's choices above the closed Developer settings section. A
/// keyless build leads with its setup code, which already names the world.
public struct ConnectionPageLayout: Equatable, Sendable {
    public let worldChoices: [ServerWorld]

    public init(bundledWorlds: [ServerWorld]) {
        worldChoices = ServerWorld.all.filter { world in bundledWorlds.contains { $0.id == world.id } }
    }

    public var showsWorldPicker: Bool { worldChoices.count > 1 }

    public static func statusLine(connectedURLString: String?) -> String {
        guard let connectedURLString else { return ConnectionCopy.notConnectedYet }
        let world = ServerWorld.world(matching: connectedURLString)
        if world == .production { return ConnectionCopy.connectedProduction }
        if world == .dev { return ConnectionCopy.connectedTest }
        return ConnectionCopy.connectedOther
    }
}
