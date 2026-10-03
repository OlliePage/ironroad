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
        summary: "A copy you can break. Wipe it, wind its clock, start again."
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

/// What the Connection page offers before its developer section is opened
/// (app audit F08, F09, 3 October 2026).
///
/// A player never needs the raw address, the three keys or a world they
/// hold no keys for. A build that carries keys offers only the worlds it
/// carries keys for, by name; a build without keys -- every TestFlight
/// build, since the release scripts refuse to bundle them -- leads with the
/// setup code, which already names its own world. Everything else is
/// folded under Developer settings.
public struct ConnectionPageLayout: Equatable, Sendable {
    /// The worlds offered by name above the fold: those whose keys shipped
    /// inside this build, in catalogue order.
    public let worldChoices: [ServerWorld]

    public init(bundledWorlds: [ServerWorld]) {
        worldChoices = ServerWorld.all.filter { world in
            bundledWorlds.contains { $0.id == world.id }
        }
    }

    /// A picker is only worth showing when there is a choice to make.
    public var showsWorldPicker: Bool { worldChoices.count > 1 }

    /// Without keys in the build, the setup code is the one way in, so it
    /// comes first and is never folded away.
    public var leadsWithSetupCode: Bool { worldChoices.isEmpty }

    /// The one line saying what this phone is connected to, in the same
    /// words the first-run welcome uses. `connectedURLString` is nil when
    /// nothing complete is saved.
    public static func statusLine(connectedURLString: String?) -> String {
        guard let connectedURLString else { return "Not connected yet." }
        let world = ServerWorld.world(matching: connectedURLString)
        if world == ServerWorld.production { return "Connected to Ironroad." }
        if world == ServerWorld.dev { return "Connected to the test world." }
        return "Connected to your server."
    }
}
