import Combine
import CoreFoundation
import IronroadCore
import Foundation
import Security
@preconcurrency import WatchConnectivity

enum WatchConnectionSource: String, Codable, Sendable, Equatable {
    case local
    case iPhone
}

/// Only the credentials a Watch is permitted to receive. Its generation belongs
/// to the companion and is independent of the Watch's active cache generation.
struct WatchCompanionConnectionConfiguration: Codable, Sendable, Equatable {
    let serverURL: String
    let readKey: String
    let notificationWriteKey: String
    let connectivityGeneration: Int64

    var isUsable: Bool {
        !readKey.isEmpty && ConnectionSettings.validatedHTTPSURL(from: serverURL) != nil
    }

    var isValid: Bool {
        connectivityGeneration >= 0
            && serverURL == serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            && readKey == readKey.trimmingCharacters(in: .whitespacesAndNewlines)
            && notificationWriteKey == notificationWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
            && ((readKey.isEmpty && notificationWriteKey.isEmpty) || isUsable)
    }

    var isEmpty: Bool { serverURL.isEmpty && readKey.isEmpty && notificationWriteKey.isEmpty }

    func matches(_ other: Self) -> Bool {
        serverURL == other.serverURL && readKey == other.readKey
            && notificationWriteKey == other.notificationWriteKey
    }
}

struct WatchConnectionTransfer: Sendable, Equatable {
    let configuration: WatchCompanionConnectionConfiguration
    let snapshot: RecoveryEnergyDeviceSnapshot

    static func parse(_ context: [String: Any]) -> Self? {
        let generation: Int64
        if let raw = context["connectivityGeneration"] {
            guard let number = raw as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let value = Int64(number.stringValue), value >= 0 else { return nil }
            generation = value
        } else {
            generation = 0 // pre-generation companion migration
        }
        guard let rawURL = context["serverURL"] as? String,
              let rawRead = context["readKey"] as? String,
              let rawNotification = context["notificationWriteKey"] as? String,
              let energyData = context["recoveryEnergySnapshot"] as? Data,
              let decoded = try? JSONDecoder().decode(RecoveryEnergyDeviceSnapshot.self, from: energyData),
              let snapshot = try? decoded.validated() else { return nil }
        let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let read = rawRead.trimmingCharacters(in: .whitespacesAndNewlines)
        let usable = ConnectionSettings.validatedHTTPSURL(from: url) != nil && !read.isEmpty
        return .init(configuration: .init(serverURL: url, readKey: usable ? read : "",
            notificationWriteKey: usable ? rawNotification.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            connectivityGeneration: generation), snapshot: snapshot)
    }
}

/// The exact profile persisted by the independent Watch app. Keeping this
/// type available to iPhone unit tests makes the least-privilege boundary
/// directly inspectable: there is no app-write or APNs-token field to encode.
struct WatchNotificationConnectionProfile: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 3

    let schemaVersion: Int
    let serverURL: String
    let readKey: String
    let notificationWriteKey: String
    let connectivityGeneration: Int64
    let connectionSource: WatchConnectionSource
    let iPhoneConfiguration: WatchCompanionConnectionConfiguration?

    init(
        serverURL: String,
        readKey: String,
        notificationWriteKey: String,
        connectivityGeneration: Int64,
        connectionSource: WatchConnectionSource = .iPhone,
        iPhoneConfiguration: WatchCompanionConnectionConfiguration? = nil
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.serverURL = serverURL
        self.readKey = readKey
        self.notificationWriteKey = notificationWriteKey
        self.connectivityGeneration = connectivityGeneration
        self.connectionSource = connectionSource
        self.iPhoneConfiguration = iPhoneConfiguration ?? (
            connectionSource == .iPhone && (!serverURL.isEmpty || !readKey.isEmpty || connectivityGeneration > 0)
                ? .init(serverURL: serverURL, readKey: readKey, notificationWriteKey: notificationWriteKey,
                        connectivityGeneration: connectivityGeneration)
                : nil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, serverURL, readKey, notificationWriteKey, connectivityGeneration
        case connectionSource, iPhoneConfiguration
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .schemaVersion)
        guard version == 2 || version == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: values,
                debugDescription: "Unsupported Watch connection profile schema")
        }
        let url = try values.decode(String.self, forKey: .serverURL)
        let read = try values.decode(String.self, forKey: .readKey)
        let generation = try values.decode(Int64.self, forKey: .connectivityGeneration)
        let source: WatchConnectionSource = version == 2 ? .iPhone : try values.decode(WatchConnectionSource.self, forKey: .connectionSource)
        let companion = version == 2 ? nil : try values.decodeIfPresent(WatchCompanionConnectionConfiguration.self, forKey: .iPhoneConfiguration)
        if version == Self.currentSchemaVersion, source == .iPhone, companion == nil,
           !url.isEmpty || !read.isEmpty || generation > 0 {
            throw DecodingError.dataCorruptedError(forKey: .iPhoneConfiguration, in: values,
                debugDescription: "Missing companion freshness for a saved iPhone connection")
        }
        self.init(serverURL: url,
            readKey: read,
            notificationWriteKey: try values.decode(String.self, forKey: .notificationWriteKey),
            connectivityGeneration: generation, connectionSource: source, iPhoneConfiguration: companion)
    }

    var activeConfiguration: WatchCompanionConnectionConfiguration {
        .init(serverURL: serverURL, readKey: readKey, notificationWriteKey: notificationWriteKey,
              connectivityGeneration: connectivityGeneration)
    }

    var isValid: Bool {
        guard schemaVersion == Self.currentSchemaVersion, activeConfiguration.isValid,
              iPhoneConfiguration?.isValid != false else { return false }
        if connectionSource == .local { return activeConfiguration.isUsable }
        return iPhoneConfiguration.map { $0.matches(activeConfiguration) } ?? true
    }
}

/// The real Watch transaction policy, exercised on iPhone with isolated storage.
/// Alternate companion metadata may advance while local; active fields, revision
/// and scoped snapshot publish only after a complete successful profile write.
@MainActor
final class WatchConnectionOwnershipModel {
    private(set) var profile: WatchNotificationConnectionProfile
    private(set) var snapshot: RecoveryEnergyDeviceSnapshot
    private(set) var configurationRevision = 0
    private(set) var hasPersistedProfile: Bool
    private(set) var persistenceErrorMessage: String?
    private var allowsAutomaticUpdates: Bool
    private var latestObserved: WatchConnectionTransfer?
    private let persist: (Data) -> OSStatus

    init(profile: WatchNotificationConnectionProfile, snapshot: RecoveryEnergyDeviceSnapshot,
         hasPersistedProfile: Bool, allowsAutomaticUpdates: Bool = true,
         persistenceErrorMessage: String? = nil, persist: @escaping (Data) -> OSStatus) {
        self.profile = profile
        self.snapshot = snapshot
        self.hasPersistedProfile = hasPersistedProfile
        self.allowsAutomaticUpdates = allowsAutomaticUpdates
        self.persistenceErrorMessage = persistenceErrorMessage
        self.persist = persist
    }

    var canUsePhoneConnection: Bool {
        (latestObserved?.configuration ?? profile.iPhoneConfiguration)?.isUsable == true
    }

    @discardableResult
    func saveLocal(serverURLString: String, readKey: String, notificationWriteKey: String) -> Bool {
        let url = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let read = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let notification = notificationWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !read.isEmpty else { persistenceErrorMessage = "Enter the access key."; return false }
        guard ConnectionSettings.validatedHTTPSURL(from: url) != nil else {
            persistenceErrorMessage = "Enter a valid HTTPS server address."; return false
        }
        let changed = profile.connectionSource != .local || profile.serverURL != url
            || profile.readKey != read || profile.notificationWriteKey != notification
        guard let generation = nextGeneration(changed: changed) else { return false }
        let candidate = WatchNotificationConnectionProfile(serverURL: url, readKey: read,
            notificationWriteKey: notification, connectivityGeneration: generation,
            connectionSource: .local, iPhoneConfiguration: latestObserved?.configuration ?? profile.iPhoneConfiguration)
        guard commit(candidate, snapshot: changed ? .initial() : snapshot) else { return false }
        allowsAutomaticUpdates = true
        return true
    }

    @discardableResult
    func receive(_ transfer: WatchConnectionTransfer) -> Bool {
        guard observe(transfer), allowsAutomaticUpdates else { return false }
        if profile.connectionSource == .local {
            return commit(.init(serverURL: profile.serverURL, readKey: profile.readKey,
                notificationWriteKey: profile.notificationWriteKey, connectivityGeneration: profile.connectivityGeneration,
                connectionSource: .local, iPhoneConfiguration: transfer.configuration), snapshot: snapshot)
        }
        return adoptPhone(transfer.configuration, snapshot: transfer.snapshot)
    }

    @discardableResult
    func usePhoneConnection(latestContext: WatchConnectionTransfer? = nil) -> Bool {
        if let latestContext { _ = observe(latestContext) }
        guard let configuration = latestObserved?.configuration ?? profile.iPhoneConfiguration,
              configuration.isUsable else {
            persistenceErrorMessage = "No usable iPhone connection is available. Your Watch connection is unchanged."
            return false
        }
        let phoneSnapshot = latestObserved?.snapshot
            ?? (profile.connectionSource == .iPhone ? snapshot : .initial())
        guard adoptPhone(configuration, snapshot: phoneSnapshot) else { return false }
        allowsAutomaticUpdates = true
        return true
    }

    private func observe(_ transfer: WatchConnectionTransfer) -> Bool {
        let incoming = transfer.configuration
        guard incoming.isValid, (try? transfer.snapshot.validated()) != nil else { return false }
        if let current = latestObserved?.configuration ?? profile.iPhoneConfiguration {
            guard incoming.connectivityGeneration >= current.connectivityGeneration else { return false }
            if incoming.connectivityGeneration == current.connectivityGeneration {
                // One empty generation-zero context may acquire its first saved
                // legacy connection. Later contradictions are always rejected.
                guard incoming.matches(current) || (current.connectivityGeneration == 0 && current.isEmpty) else { return false }
                if incoming.matches(current) {
                    let previousSnapshot = latestObserved?.snapshot
                        ?? (profile.connectionSource == .iPhone ? snapshot : nil)
                    if let previousSnapshot, !transfer.snapshot.canReplace(previousSnapshot) {
                        let uncommitted = !hasPersistedProfile || profile.iPhoneConfiguration != incoming
                        guard uncommitted && transfer.snapshot == previousSnapshot else { return false }
                    }
                }
            }
        }
        latestObserved = transfer
        return true
    }

    private func adoptPhone(_ configuration: WatchCompanionConnectionConfiguration,
                            snapshot phoneSnapshot: RecoveryEnergyDeviceSnapshot) -> Bool {
        let changed = profile.connectionSource != .iPhone || !configuration.matches(profile.activeConfiguration)
            || configuration.connectivityGeneration != profile.iPhoneConfiguration?.connectivityGeneration
        guard let generation = nextGeneration(changed: changed) else { return false }
        return commit(.init(serverURL: configuration.serverURL, readKey: configuration.readKey,
            notificationWriteKey: configuration.notificationWriteKey, connectivityGeneration: generation,
            connectionSource: .iPhone, iPhoneConfiguration: configuration), snapshot: phoneSnapshot)
    }

    private func nextGeneration(changed: Bool) -> Int64? {
        guard !changed || profile.connectivityGeneration < Int64.max else {
            persistenceErrorMessage = "The connection generation is exhausted. Reinstall the app before saving another server."
            return nil
        }
        return profile.connectivityGeneration + (changed ? 1 : 0)
    }

    private func commit(_ candidate: WatchNotificationConnectionProfile,
                        snapshot newSnapshot: RecoveryEnergyDeviceSnapshot) -> Bool {
        guard candidate.isValid, (try? newSnapshot.validated()) != nil,
              let data = try? JSONEncoder().encode(candidate),
              (try? JSONEncoder().encode(ConnectionSettings.ScopedRecoveryEnergySnapshot(
                connectivityGeneration: candidate.connectivityGeneration, snapshot: newSnapshot))) != nil else {
            persistenceErrorMessage = "The Watch connection couldn't be encoded securely. Save Settings again."
            return false
        }
        if !hasPersistedProfile || candidate != profile {
            let status = persist(data)
            guard status == errSecSuccess else {
                persistenceErrorMessage = ConnectionSettings.keychainErrorMessage(for: status)
                return false
            }
        }
        if candidate.connectionSource != profile.connectionSource || candidate.activeConfiguration != profile.activeConfiguration {
            configurationRevision &+= 1
        }
        profile = candidate
        snapshot = newSnapshot
        hasPersistedProfile = true
        persistenceErrorMessage = nil
        return true
    }
}

/// The endpoint and scoped credentials used by the app clients.
///
/// Each device keeps one crash-consistent endpoint-and-credential profile in
/// its device-only Keychain. UserDefaults is only a compatibility/presentation
/// cache. The phone sends the latest saved read configuration to its paired
/// watch through WatchConnectivity; the broader app-write credential has no
/// Watch shape.
@MainActor
final class ConnectionSettings: NSObject, ObservableObject {
    private enum Keys {
        static let serverURL = "ironroad.serverURL"
        static let keychainAccount = "ironroad.readKey"
        static let writeKeychainAccount = "ironroad.appWriteKey"
        static let phoneCredentialsKeychainAccount = "ironroad.phoneCredentials.v1"
        static let phoneConnectionProfileKeychainAccount =
            "ironroad.phoneConnectionProfile.v3"
        static let legacyPhoneConnectionProfileKeychainAccount =
            "ironroad.phoneConnectionProfile.v2"
        static let watchConnectionProfileKeychainAccount =
            "ironroad.watchConnectionProfile.v2"
        static let legacyWatchConnectionProfileKeychainAccount =
            "ironroad.watchConnectionProfile.v1"
        /// Credentials remembered per world, so switching between the real
        /// server and the dev one is a tap rather than retyping an
        /// address and three keys. Separate from the active profile above:
        /// this is a convenience cache the connection itself never reads.
        static let serverWorldsKeychainAccount = "ironroad.serverWorlds.v1"
        static let phoneConnectionProfileMigrationComplete =
            "ironroad.phoneConnectionProfile.v3.migrated"
        static let watchConnectionProfileMigrationComplete =
            "ironroad.watchConnectionProfile.v2.migrated"
        static let keychainService = "ironroad"
        static let contextServerURL = "serverURL"
        static let contextReadKey = "readKey"
        static let contextNotificationWriteKey = "notificationWriteKey"
        static let connectivityGeneration = "ironroad.connectivityGeneration.v1"
        static let contextConnectivityGeneration = "connectivityGeneration"
        static let recoveryEnergySnapshot = "ironroad.recoveryEnergySnapshot"
        static let contextRecoveryEnergySnapshot = "recoveryEnergySnapshot"
    }

    #if os(iOS)
        /// Legacy key-only bundle, read solely for one-time migration.
        private struct PhoneCredentials: Codable, Equatable {
            let readKey: String
            let writeKey: String
        }

        private struct LegacyPhoneConnectionProfile: Codable, Equatable {
            let schemaVersion: Int
            let serverURL: String
            let readKey: String
            let appWriteKey: String
            let connectivityGeneration: Int64
        }

        /// The server endpoint and all iPhone credentials are one Keychain
        /// value. A process death can therefore expose either the complete old
        /// profile or the complete new profile, never a new secret beside an
        /// old origin.
        private struct PhoneConnectionProfile: Codable, Equatable {
            static let currentSchemaVersion = 3

            let schemaVersion: Int
            let serverURL: String
            let readKey: String
            let appWriteKey: String
            let notificationWriteKey: String
            let connectivityGeneration: Int64

            init(
                serverURL: String,
                readKey: String,
                appWriteKey: String,
                notificationWriteKey: String,
                connectivityGeneration: Int64
            ) {
                schemaVersion = Self.currentSchemaVersion
                self.serverURL = serverURL
                self.readKey = readKey
                self.appWriteKey = appWriteKey
                self.notificationWriteKey = notificationWriteKey
                self.connectivityGeneration = connectivityGeneration
            }
        }
    #else
        private struct LegacyWatchConnectionProfile: Codable, Equatable {
            let schemaVersion: Int
            let serverURL: String
            let readKey: String
            let connectivityGeneration: Int64
        }
    #endif

    /// Binds the separately cached presentation snapshot to the same atomic
    /// connection generation. If the process dies after committing a new
    /// Keychain profile but before replacing this cache, the old generation is
    /// rejected on the next launch instead of being sent under new credentials.
    fileprivate struct ScopedRecoveryEnergySnapshot: Codable, Equatable {
        static let currentSchemaVersion = 1

        let schemaVersion: Int
        let connectivityGeneration: Int64
        let snapshot: RecoveryEnergyDeviceSnapshot

        init(
            connectivityGeneration: Int64,
            snapshot: RecoveryEnergyDeviceSnapshot
        ) {
            schemaVersion = Self.currentSchemaVersion
            self.connectivityGeneration = connectivityGeneration
            self.snapshot = snapshot
        }
    }

    private enum KeychainDataLoadResult {
        case found(Data)
        case missing
        case unavailable(OSStatus)
    }

    @Published var serverURLString: String
    @Published var readKey: String
    /// Least-privilege receipt/registration key available to both devices.
    @Published var notificationWriteKey: String
    /// iPhone-only in normal operation. This value is never included in the
    /// WatchConnectivity application context.
    @Published var appWriteKey: String
    /// Changes only when a complete configuration is explicitly saved or is
    /// received by the watch, so views do not fetch for every typed character.
    @Published private(set) var configurationVersion = 0
    @Published private(set) var persistenceErrorMessage: String?
    @Published private(set) var recoveryEnergySnapshot: RecoveryEnergyDeviceSnapshot
    @Published private(set) var watchConnectionSource: WatchConnectionSource = .iPhone
    @Published private(set) var canUsePhoneConnection = false

    private let defaults: UserDefaults
    private var connectivitySession: WCSession?
    /// The values known to have reached durable storage. Keeping this separate
    /// from the editable published values means an unchanged credential never
    /// has to be written to Keychain again just to close Settings.
    private var persistedServerURLString: String
    private var persistedReadKey: String
    private var persistedAppWriteKey: String
    private var persistedNotificationWriteKey: String
    private var hasPersistedConnectionProfile: Bool
    private var persistedConnectivityGeneration: Int64
    private var watchConnectionOwnership: WatchConnectionOwnershipModel?
    /// False for the preview/smoke profile, which must not read or write the
    /// device's real remembered worlds: a UI test would otherwise pre-fill
    /// from whatever an earlier run happened to leave in the Keychain.
    private let remembersWorldsDurably: Bool
    /// Where remembered worlds live when they are not durable. Only the
    /// preview/smoke profile uses it, and it dies with the instance.
    private var transientRememberedWorlds: [String: ServerWorldCredentials] = [:]
    /// The keys that shipped inside this build, if any. Injected rather than
    /// read statically so a test can supply its own, and so the preview
    /// profile can be handed none: a UI test must see an unconfigured phone
    /// whether or not the machine that built it had a Secrets/worlds.json.
    private let bundledCredentials: @Sendable (ServerWorld) -> ServerWorldCredentials?

    override convenience init() {
        self.init(defaults: .standard, activatesConnectivity: true, loadsStoredValues: true)
    }

    init(
        defaults: UserDefaults,
        activatesConnectivity: Bool,
        loadsStoredValues: Bool,
        bundledCredentials: @escaping @Sendable (ServerWorld) -> ServerWorldCredentials?
            = { BundledWorlds.credentials(for: $0) }
    ) {
        let legacyServerURLString = loadsStoredValues
            ? defaults.string(forKey: Keys.serverURL) ?? ""
            : ""
        let legacyConnectivityGeneration = max(
            0,
            loadsStoredValues
                ? (defaults.object(forKey: Keys.connectivityGeneration) as? NSNumber)?
                    .int64Value ?? 0
                : 0
        )
        var storedServerURLString = legacyServerURLString
        var storedReadKey = ""
        var storedAppWriteKey = ""
        var storedNotificationWriteKey = ""
        var storedConnectivityGeneration = legacyConnectivityGeneration
        var hasStoredConnectionProfile = false
        var acceptsLegacySnapshot = !loadsStoredValues
        var initialPersistenceErrorMessage: String?
        var storedWatchProfile: WatchNotificationConnectionProfile?
        #if os(iOS)
            var migratedLegacyPhoneProfile = false
        #endif

        #if os(iOS)
            let profileResult: KeychainDataLoadResult = loadsStoredValues
                ? Self.loadCurrentPhoneProfileResult(
                    allowLegacy: !defaults.bool(
                        forKey: Keys.phoneConnectionProfileMigrationComplete
                    )
                )
                : .missing
            switch profileResult {
            case .found(let data):
                if let profile = try? JSONDecoder().decode(
                    PhoneConnectionProfile.self,
                    from: data
                ), Self.isValid(profile) {
                    storedServerURLString = profile.serverURL
                    storedReadKey = profile.readKey
                    storedAppWriteKey = profile.appWriteKey
                    storedNotificationWriteKey = profile.notificationWriteKey
                    storedConnectivityGeneration = profile.connectivityGeneration
                    hasStoredConnectionProfile = true
                    defaults.set(
                        true,
                        forKey: Keys.phoneConnectionProfileMigrationComplete
                    )
                } else {
                    // Never combine legacy defaults with secrets from an
                    // unreadable new profile. The user can safely save again.
                    storedServerURLString = ""
                    initialPersistenceErrorMessage =
                        "The saved connection profile couldn't be read securely. Save Settings again to repair it."
                }
                acceptsLegacySnapshot = false
            case .missing:
                let migrationWasCompleted = loadsStoredValues
                    && defaults.bool(
                        forKey: Keys.phoneConnectionProfileMigrationComplete
                    )
                if migrationWasCompleted {
                    storedServerURLString = ""
                    initialPersistenceErrorMessage =
                        "The saved connection profile is missing. Save Settings again to repair it."
                    acceptsLegacySnapshot = false
                } else {
                    let legacyBundleResult: KeychainDataLoadResult = loadsStoredValues
                        ? Self.loadDataResult(
                            account: Keys.phoneCredentialsKeychainAccount
                        )
                        : .missing
                    switch legacyBundleResult {
                    case .found(let data):
                        if let credentials = try? JSONDecoder().decode(
                            PhoneCredentials.self,
                            from: data
                        ), Self.isValid(credentials) {
                            storedReadKey = credentials.readKey
                            storedAppWriteKey = credentials.writeKey
                            acceptsLegacySnapshot = true
                        } else {
                            // A present bundle is authoritative. Falling through
                            // to older individual items could combine a stale
                            // key or origin with a newer credential generation.
                            storedServerURLString = ""
                            initialPersistenceErrorMessage =
                                "The legacy connection credentials couldn't be read securely. Save Settings again to repair them."
                            acceptsLegacySnapshot = false
                        }
                    case .missing:
                        // Only a genuinely absent bundle may use the oldest
                        // release's individual key items for migration. Keep
                        // unavailable distinct from missing: silently treating
                        // a protected credential as empty could later overwrite
                        // it with an incomplete profile.
                        let legacyReadResult: KeychainDataLoadResult =
                            loadsStoredValues
                                ? Self.loadDataResult(
                                    account: Keys.keychainAccount
                                )
                                : .missing
                        let legacyWriteResult: KeychainDataLoadResult =
                            loadsStoredValues
                                ? Self.loadDataResult(
                                    account: Keys.writeKeychainAccount
                                )
                                : .missing

                        switch legacyReadResult {
                        case .found(let data):
                            if let value = String(data: data, encoding: .utf8),
                               !value.isEmpty,
                               value == value.trimmingCharacters(
                                   in: .whitespacesAndNewlines
                               ) {
                                storedReadKey = value
                            } else {
                                storedServerURLString = ""
                                initialPersistenceErrorMessage =
                                    "The legacy connection credentials couldn't be read securely. Save Settings again to repair them."
                            }
                        case .missing:
                            storedReadKey = ""
                        case .unavailable(let status):
                            storedServerURLString = ""
                            initialPersistenceErrorMessage =
                                Self.keychainLoadErrorMessage(for: status)
                        }

                        if initialPersistenceErrorMessage == nil {
                            switch legacyWriteResult {
                            case .found(let data):
                                if let value = String(
                                    data: data,
                                    encoding: .utf8
                                ), value == value.trimmingCharacters(
                                    in: .whitespacesAndNewlines
                                ) {
                                    storedAppWriteKey = value
                                } else {
                                    storedServerURLString = ""
                                    storedReadKey = ""
                                    initialPersistenceErrorMessage =
                                        "The legacy connection credentials couldn't be read securely. Save Settings again to repair them."
                                }
                            case .missing:
                                storedAppWriteKey = ""
                            case .unavailable(let status):
                                storedServerURLString = ""
                                storedReadKey = ""
                                initialPersistenceErrorMessage =
                                    Self.keychainLoadErrorMessage(for: status)
                            }
                        }
                        acceptsLegacySnapshot = initialPersistenceErrorMessage == nil
                    case .unavailable(let status):
                        storedServerURLString = ""
                        initialPersistenceErrorMessage =
                            Self.keychainLoadErrorMessage(for: status)
                        acceptsLegacySnapshot = false
                    }
                }
            case .unavailable(let status):
                storedServerURLString = ""
                initialPersistenceErrorMessage = Self.keychainLoadErrorMessage(
                    for: status
                )
                acceptsLegacySnapshot = false
            }

            // A valid legacy endpoint and credential set crosses immediately
            // into the crash-consistent profile. Requiring the user to reopen
            // and save Settings would leave upgraded installations on the split
            // UserDefaults/Keychain representation indefinitely.
            let normalizedLegacyServerURL = storedServerURLString
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !hasStoredConnectionProfile,
               initialPersistenceErrorMessage == nil,
               !storedReadKey.isEmpty,
               Self.validatedHTTPSURL(from: normalizedLegacyServerURL) != nil {
                do {
                    let profileData = try JSONEncoder().encode(
                        PhoneConnectionProfile(
                            serverURL: normalizedLegacyServerURL,
                            readKey: storedReadKey,
                            appWriteKey: storedAppWriteKey,
                            notificationWriteKey: storedNotificationWriteKey,
                            connectivityGeneration: storedConnectivityGeneration
                        )
                    )
                    let status = Self.storeData(
                        profileData,
                        account: Keys.phoneConnectionProfileKeychainAccount
                    )
                    if status == errSecSuccess {
                        storedServerURLString = normalizedLegacyServerURL
                        hasStoredConnectionProfile = true
                        migratedLegacyPhoneProfile = true
                        defaults.set(
                            true,
                            forKey: Keys.phoneConnectionProfileMigrationComplete
                        )
                    } else {
                        storedServerURLString = ""
                        storedReadKey = ""
                        storedAppWriteKey = ""
                        storedNotificationWriteKey = ""
                        acceptsLegacySnapshot = false
                        initialPersistenceErrorMessage =
                            Self.keychainErrorMessage(for: status)
                    }
                } catch {
                    storedServerURLString = ""
                    storedReadKey = ""
                    storedAppWriteKey = ""
                    storedNotificationWriteKey = ""
                    acceptsLegacySnapshot = false
                    initialPersistenceErrorMessage =
                        "The legacy connection profile couldn't be migrated securely. Save Settings again to repair it."
                }
            }
        #else
            let profileResult: KeychainDataLoadResult = loadsStoredValues
                ? Self.loadCurrentWatchProfileResult(
                    allowLegacy: !defaults.bool(
                        forKey: Keys.watchConnectionProfileMigrationComplete
                    )
                )
                : .missing
            switch profileResult {
            case .found(let data):
                if let profile = try? JSONDecoder().decode(
                    WatchNotificationConnectionProfile.self,
                    from: data
                ), Self.isValid(profile) {
                    storedServerURLString = profile.serverURL
                    storedReadKey = profile.readKey
                    storedNotificationWriteKey = profile.notificationWriteKey
                    storedConnectivityGeneration = profile.connectivityGeneration
                    storedWatchProfile = profile
                    hasStoredConnectionProfile = true
                    defaults.set(
                        true,
                        forKey: Keys.watchConnectionProfileMigrationComplete
                    )
                } else {
                    storedServerURLString = ""
                    initialPersistenceErrorMessage =
                        "The saved Watch connection profile couldn't be read securely. Save Watch Settings again to repair it."
                }
                acceptsLegacySnapshot = false
            case .missing:
                let migrationWasCompleted = loadsStoredValues
                    && defaults.bool(
                        forKey: Keys.watchConnectionProfileMigrationComplete
                    )
                if migrationWasCompleted {
                    storedServerURLString = ""
                    initialPersistenceErrorMessage =
                        "The saved Watch connection profile is missing. Save Watch Settings again to repair it."
                    acceptsLegacySnapshot = false
                } else {
                    // The write credential is deliberately unavailable to
                    // watchOS. This is the one-time pre-profile migration path.
                    storedReadKey = loadsStoredValues
                        ? Self.loadKey(account: Keys.keychainAccount) ?? ""
                        : ""
                    acceptsLegacySnapshot = true
                }
            case .unavailable(let status):
                storedServerURLString = ""
                initialPersistenceErrorMessage = Self.keychainLoadErrorMessage(
                    for: status
                )
                acceptsLegacySnapshot = false
            }
        #endif

        let storedEnergySnapshot: RecoveryEnergyDeviceSnapshot? = loadsStoredValues
            ? defaults.data(forKey: Keys.recoveryEnergySnapshot).flatMap {
                data -> RecoveryEnergyDeviceSnapshot? in
                if hasStoredConnectionProfile || acceptsLegacySnapshot,
                   let scoped = try? JSONDecoder().decode(
                    ScopedRecoveryEnergySnapshot.self,
                    from: data
                ), scoped.schemaVersion
                    == ScopedRecoveryEnergySnapshot.currentSchemaVersion,
                   scoped.connectivityGeneration
                    == storedConnectivityGeneration {
                    return try? scoped.snapshot.validated()
                }
                guard acceptsLegacySnapshot,
                      let decoded = try? JSONDecoder().decode(
                          RecoveryEnergyDeviceSnapshot.self,
                          from: data
                      ) else { return nil }
                return try? decoded.validated()
            }
            : nil
        if loadsStoredValues,
           storedEnergySnapshot == nil,
           defaults.object(forKey: Keys.recoveryEnergySnapshot) != nil {
            defaults.removeObject(forKey: Keys.recoveryEnergySnapshot)
        }
        #if os(iOS)
            if migratedLegacyPhoneProfile {
                // Preserve a valid legacy offline snapshot by binding it to the
                // generation that was just committed. If this cache write is
                // interrupted, the atomic profile still wins and the next launch
                // safely falls back to the neutral snapshot.
                let migratedSnapshot = ScopedRecoveryEnergySnapshot(
                    connectivityGeneration: storedConnectivityGeneration,
                    snapshot: storedEnergySnapshot ?? .initial()
                )
                if let data = try? JSONEncoder().encode(migratedSnapshot) {
                    defaults.set(data, forKey: Keys.recoveryEnergySnapshot)
                }
            }
        #endif

        self.defaults = defaults
        self.serverURLString = storedServerURLString
        self.readKey = storedReadKey
        appWriteKey = storedAppWriteKey
        notificationWriteKey = storedNotificationWriteKey
        self.persistedServerURLString = storedServerURLString
        self.persistedReadKey = storedReadKey
        persistedAppWriteKey = storedAppWriteKey
        persistedNotificationWriteKey = storedNotificationWriteKey
        hasPersistedConnectionProfile = hasStoredConnectionProfile
        persistedConnectivityGeneration = storedConnectivityGeneration
        remembersWorldsDurably = loadsStoredValues
        self.bundledCredentials = bundledCredentials
        recoveryEnergySnapshot = storedEnergySnapshot ?? .initial()
        persistenceErrorMessage = initialPersistenceErrorMessage
        super.init()

        #if os(watchOS)
            let profile = storedWatchProfile ?? WatchNotificationConnectionProfile(
                serverURL: storedServerURLString, readKey: storedReadKey,
                notificationWriteKey: storedNotificationWriteKey,
                connectivityGeneration: storedConnectivityGeneration)
            let ownership = WatchConnectionOwnershipModel(profile: profile,
                snapshot: recoveryEnergySnapshot, hasPersistedProfile: hasStoredConnectionProfile,
                allowsAutomaticUpdates: initialPersistenceErrorMessage == nil,
                persistenceErrorMessage: initialPersistenceErrorMessage,
                persist: { Self.storeData($0, account: Keys.watchConnectionProfileKeychainAccount) })
            watchConnectionOwnership = ownership
            watchConnectionSource = ownership.profile.connectionSource
            canUsePhoneConnection = ownership.canUsePhoneConnection
        #endif

        guard activatesConnectivity, WCSession.isSupported() else { return }
        let session = WCSession.default
        connectivitySession = session
        session.delegate = self
        session.activate()
    }

    /// Publishes the iPhone-owned, privacy-bounded Energy projection through
    /// the same complete WatchConnectivity context as connection settings.
    func publishRecoveryEnergySnapshot(_ snapshot: RecoveryEnergyDeviceSnapshot) {
        #if os(iOS)
            guard snapshot != recoveryEnergySnapshot else { return }
            recoveryEnergySnapshot = snapshot
            let scoped = ScopedRecoveryEnergySnapshot(
                connectivityGeneration: persistedConnectivityGeneration,
                snapshot: snapshot
            )
            if let data = try? JSONEncoder().encode(scoped) {
                defaults.set(data, forKey: Keys.recoveryEnergySnapshot)
            }
            sendConfigurationToWatch()
        #endif
    }

    static func preview(
        snapshot: RecoveryEnergyDeviceSnapshot = .initial()
    ) -> ConnectionSettings {
        let settings = ConnectionSettings(
            defaults: .standard,
            activatesConnectivity: false,
            loadsStoredValues: false,
            // No stored keys, deliberately. A UI test must meet a phone that
            // has never been configured, and it must meet the same one on a
            // machine that happens to hold this owner's real keys.
            bundledCredentials: { _ in nil }
        )
        settings.recoveryEnergySnapshot = snapshot
        return settings
    }

    /// A complete configuration. Production reads are HTTPS-only because the
    /// access key grants access to personal training history.
    var configuration: (url: URL, key: String)? {
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty,
              let url = Self.validatedHTTPSURL(from: serverURLString)
        else { return nil }
        return (url, key)
    }

    /// The receipt and device-registration boundary shared with the Watch. It
    /// never falls back to either the read key or the broader app-write key.
    var notificationWriteConfiguration: (url: URL, key: String)? {
        let key = notificationWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty,
              let url = Self.validatedHTTPSURL(from: serverURLString)
        else { return nil }
        return (url, key)
    }

    #if os(iOS)
        /// A distinct write configuration for bounded, idempotent Energy XP
        /// attestations. It never falls back to the read credential.
        var writeConfiguration: (url: URL, key: String)? {
            let key = appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty,
                  let url = Self.validatedHTTPSURL(from: serverURLString)
            else { return nil }
            return (url, key)
        }
    #endif

    /// A valid cache scope can exist even when the key has been removed, so a
    /// credential problem does not erase the last known grid.
    var cacheBaseURL: URL? {
        Self.validatedHTTPSURL(from: serverURLString)
    }

    @discardableResult
    func save() -> Bool {
        save(
            serverURLString: serverURLString,
            readKey: readKey,
            appWriteKey: appWriteKey,
            notificationWriteKey: notificationWriteKey
        )
    }

    /// Validates and atomically applies a Settings draft. Published values do
    /// not change until the credential is safely in Keychain, so cancelling a
    /// sheet or a failed save cannot break the active connection in memory.
    @discardableResult
    func save(serverURLString: String, readKey: String) -> Bool {
        save(
            serverURLString: serverURLString,
            readKey: readKey,
            appWriteKey: appWriteKey,
            notificationWriteKey: notificationWriteKey
        )
    }

    @discardableResult
    func save(
        serverURLString: String,
        readKey: String,
        appWriteKey: String
    ) -> Bool {
        save(
            serverURLString: serverURLString,
            readKey: readKey,
            appWriteKey: appWriteKey,
            notificationWriteKey: notificationWriteKey
        )
    }

    /// The write key is optional for read-only compatibility. On iPhone the
    /// endpoint, both keys and connectivity generation are one device-only item.
    @discardableResult
    func save(
        serverURLString: String,
        readKey: String,
        appWriteKey: String,
        notificationWriteKey: String
    ) -> Bool {
        #if os(watchOS)
            return saveWatchConnection(serverURLString: serverURLString, readKey: readKey,
                                       notificationWriteKey: notificationWriteKey)
        #else
        let urlString = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        #if os(iOS)
            let writeKey = appWriteKey.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        #else
            let writeKey = ""
        #endif
        let notificationKey = notificationWriteKey.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !key.isEmpty else {
            persistenceErrorMessage = "Enter the access key."
            return false
        }
        guard Self.validatedHTTPSURL(from: urlString) != nil else {
            persistenceErrorMessage = "Enter a valid HTTPS server address."
            return false
        }

        let watchScopeChanged = self.serverURLString != urlString
            || self.readKey != key
            || self.notificationWriteKey != notificationKey
            || persistedServerURLString != urlString
            || persistedReadKey != key
            || persistedNotificationWriteKey != notificationKey
        let didChange = watchScopeChanged
            || self.appWriteKey != writeKey
            || persistedAppWriteKey != writeKey

        let nextConnectivityGeneration: Int64
        if watchScopeChanged {
            guard persistedConnectivityGeneration < Int64.max else {
                persistenceErrorMessage =
                    "The connection generation is exhausted. Reinstall the app before saving another server."
                return false
            }
            nextConnectivityGeneration = persistedConnectivityGeneration + 1
        } else {
            nextConnectivityGeneration = persistedConnectivityGeneration
        }
        let snapshotToPersist = watchScopeChanged
            ? RecoveryEnergyDeviceSnapshot.initial()
            : recoveryEnergySnapshot
        let scopedSnapshot = ScopedRecoveryEnergySnapshot(
            connectivityGeneration: nextConnectivityGeneration,
            snapshot: snapshotToPersist
        )

        let profileData: Data
        let profileAccount: String
        let migrationKey: String
        do {
            #if os(iOS)
                profileData = try JSONEncoder().encode(PhoneConnectionProfile(
                    serverURL: urlString,
                    readKey: key,
                    appWriteKey: writeKey,
                    notificationWriteKey: notificationKey,
                    connectivityGeneration: nextConnectivityGeneration
                ))
                profileAccount = Keys.phoneConnectionProfileKeychainAccount
                migrationKey = Keys.phoneConnectionProfileMigrationComplete
            #else
                profileData = try JSONEncoder().encode(WatchNotificationConnectionProfile(
                    serverURL: urlString,
                    readKey: key,
                    notificationWriteKey: notificationKey,
                    connectivityGeneration: nextConnectivityGeneration
                ))
                profileAccount = Keys.watchConnectionProfileKeychainAccount
                migrationKey = Keys.watchConnectionProfileMigrationComplete
            #endif
        } catch {
            persistenceErrorMessage =
                "The connection profile couldn't be encoded securely. Try again."
            return false
        }
        guard let scopedSnapshotData = try? JSONEncoder().encode(scopedSnapshot)
        else {
            persistenceErrorMessage =
                "The Energy snapshot couldn't be encoded securely. Try again."
            return false
        }

        // Endpoint, generation and every credential available on this device
        // cross the durable boundary in one Security-framework update. Defaults
        // below are compatibility/cache mirrors; the Keychain profile is the
        // authoritative value on the next launch.
        let profileChanged = !hasPersistedConnectionProfile
            || persistedServerURLString != urlString
            || persistedReadKey != key
            || persistedAppWriteKey != writeKey
            || persistedNotificationWriteKey != notificationKey
            || persistedConnectivityGeneration != nextConnectivityGeneration
        if profileChanged {
            let status = Self.storeData(profileData, account: profileAccount)
            guard status == errSecSuccess else {
                persistenceErrorMessage = Self.keychainErrorMessage(for: status)
                return false
            }
        }

        hasPersistedConnectionProfile = true
        defaults.set(true, forKey: migrationKey)
        persistedConnectivityGeneration = nextConnectivityGeneration
        recoveryEnergySnapshot = snapshotToPersist
        self.serverURLString = urlString
        self.readKey = key
        self.appWriteKey = writeKey
        self.notificationWriteKey = notificationKey
        defaults.set(urlString, forKey: Keys.serverURL)
        defaults.set(
            nextConnectivityGeneration,
            forKey: Keys.connectivityGeneration
        )
        defaults.set(scopedSnapshotData, forKey: Keys.recoveryEnergySnapshot)
        persistedServerURLString = urlString
        persistedReadKey = key
        persistedAppWriteKey = writeKey
        persistedNotificationWriteKey = notificationKey
        persistenceErrorMessage = nil
        if didChange {
            configurationVersion &+= 1
            if watchScopeChanged {
                sendConfigurationToWatch()
            }
        }
        return true
        #endif
    }

    #if os(watchOS)
        @discardableResult
        func saveWatchConnection(serverURLString: String, readKey: String,
                                 notificationWriteKey: String) -> Bool {
            changeWatchConnection {
                $0.saveLocal(serverURLString: serverURLString, readKey: readKey,
                             notificationWriteKey: notificationWriteKey)
            }
        }

        @discardableResult
        func usePhoneConnection() -> Bool {
            let latest = connectivitySession.flatMap {
                WatchConnectionTransfer.parse($0.receivedApplicationContext)
            }
            return changeWatchConnection { $0.usePhoneConnection(latestContext: latest) }
        }

        private func applyTransferredContext(_ transfer: WatchConnectionTransfer) {
            _ = changeWatchConnection { $0.receive(transfer) }
        }

        private func changeWatchConnection(_ action: (WatchConnectionOwnershipModel) -> Bool) -> Bool {
            guard let ownership = watchConnectionOwnership else { return false }
            let previousRevision = ownership.configurationRevision
            let previousSnapshot = ownership.snapshot
            let previouslyPersisted = ownership.hasPersistedProfile
            let saved = action(ownership)
            canUsePhoneConnection = ownership.canUsePhoneConnection
            watchConnectionSource = ownership.profile.connectionSource
            persistenceErrorMessage = ownership.persistenceErrorMessage
            guard saved else { return false }

            let profile = ownership.profile
            let activeChanged = previousRevision != ownership.configurationRevision
            let firstCommit = !previouslyPersisted && ownership.hasPersistedProfile
            hasPersistedConnectionProfile = ownership.hasPersistedProfile
            appWriteKey = ""
            if activeChanged || firstCommit {
                serverURLString = profile.serverURL
                readKey = profile.readKey
                notificationWriteKey = profile.notificationWriteKey
                persistedServerURLString = profile.serverURL
                persistedReadKey = profile.readKey
                persistedNotificationWriteKey = profile.notificationWriteKey
                persistedAppWriteKey = ""
                persistedConnectivityGeneration = profile.connectivityGeneration
                defaults.set(true, forKey: Keys.watchConnectionProfileMigrationComplete)
                defaults.set(profile.serverURL, forKey: Keys.serverURL)
                defaults.set(profile.connectivityGeneration, forKey: Keys.connectivityGeneration)
            }
            if activeChanged || firstCommit || previousSnapshot != ownership.snapshot {
                // A companion-only metadata update while local never writes
                // this cache or publishes another active configuration version.
                let scoped = ScopedRecoveryEnergySnapshot(connectivityGeneration: profile.connectivityGeneration,
                                                          snapshot: ownership.snapshot)
                if let data = try? JSONEncoder().encode(scoped) {
                    defaults.set(data, forKey: Keys.recoveryEnergySnapshot)
                }
                recoveryEnergySnapshot = ownership.snapshot
            }
            if activeChanged { configurationVersion &+= 1 }
            return true
        }
    #endif

    private func sendConfigurationToWatch() {
        #if os(iOS)
            guard let session = connectivitySession else { return }
            let context = Self.watchApplicationContext(
                serverURL: serverURLString,
                readKey: readKey,
                notificationWriteKey: notificationWriteKey,
                connectivityGeneration: persistedConnectivityGeneration,
                recoveryEnergySnapshot: recoveryEnergySnapshot
            )
            do {
                try session.updateApplicationContext(context)
            } catch {
                // The latest context is sent again when the session activates.
                // Phone reads remain usable even when no watch is paired.
            }
            if session.isReachable {
                // Application context is the durable latest-state channel;
                // this message makes a running watch update immediately.
                session.sendMessage(context, replyHandler: nil) { _ in }
            }
        #endif
    }

    /// A pure test seam for the complete latest-state transfer. The argument
    /// list intentionally makes app-write keys and APNs tokens unrepresentable.
    nonisolated static func watchApplicationContext(
        serverURL: String,
        readKey: String,
        notificationWriteKey: String,
        connectivityGeneration: Int64,
        recoveryEnergySnapshot: RecoveryEnergyDeviceSnapshot
    ) -> [String: Any] {
        var context: [String: Any] = [
            Keys.contextServerURL:
                serverURL.trimmingCharacters(in: .whitespacesAndNewlines),
            Keys.contextReadKey:
                readKey.trimmingCharacters(in: .whitespacesAndNewlines),
            Keys.contextNotificationWriteKey:
                notificationWriteKey.trimmingCharacters(in: .whitespacesAndNewlines),
            Keys.contextConnectivityGeneration: connectivityGeneration
        ]
        if let data = try? JSONEncoder().encode(recoveryEnergySnapshot) {
            context[Keys.contextRecoveryEnergySnapshot] = data
        }
        return context
    }

    nonisolated static func validatedHTTPSURL(from value: String) -> URL? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false,
              url.user == nil,
              url.password == nil,
              url.query == nil,
              url.fragment == nil
        else { return nil }
        return url
    }

    #if os(iOS)
        private static func isValid(_ credentials: PhoneCredentials) -> Bool {
            !credentials.readKey.isEmpty
                && credentials.readKey
                    == credentials.readKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                && credentials.writeKey
                    == credentials.writeKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
        }

        private static func isValid(_ profile: PhoneConnectionProfile) -> Bool {
            profile.schemaVersion == PhoneConnectionProfile.currentSchemaVersion
                && profile.connectivityGeneration >= 0
                && profile.serverURL
                    == profile.serverURL.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                && profile.readKey
                    == profile.readKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                && profile.appWriteKey
                    == profile.appWriteKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                && profile.notificationWriteKey
                    == profile.notificationWriteKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                && !profile.readKey.isEmpty
                && validatedHTTPSURL(from: profile.serverURL) != nil
        }
    #else
        private static func isValid(
            _ profile: WatchNotificationConnectionProfile
        ) -> Bool {
            profile.isValid
        }
    #endif

    #if os(iOS)
        /// Migrates the immediately previous atomic profile without combining
        /// it with any older defaults or Keychain generation.
        private static func loadCurrentPhoneProfileResult(allowLegacy: Bool)
            -> KeychainDataLoadResult {
            let current = loadDataResult(
                account: Keys.phoneConnectionProfileKeychainAccount
            )
            guard case .missing = current else { return current }
            guard allowLegacy else { return .missing }
            switch loadDataResult(
                account: Keys.legacyPhoneConnectionProfileKeychainAccount
            ) {
            case .found(let data):
                guard let legacy = try? JSONDecoder().decode(
                    LegacyPhoneConnectionProfile.self,
                    from: data
                ), legacy.schemaVersion == 2,
                   legacy.connectivityGeneration >= 0,
                   legacy.serverURL == legacy.serverURL.trimmingCharacters(
                    in: .whitespacesAndNewlines
                   ), legacy.readKey == legacy.readKey.trimmingCharacters(
                    in: .whitespacesAndNewlines
                   ), legacy.appWriteKey == legacy.appWriteKey.trimmingCharacters(
                    in: .whitespacesAndNewlines
                   ), !legacy.readKey.isEmpty,
                   validatedHTTPSURL(from: legacy.serverURL) != nil,
                   let migrated = try? JSONEncoder().encode(
                    PhoneConnectionProfile(
                        serverURL: legacy.serverURL,
                        readKey: legacy.readKey,
                        appWriteKey: legacy.appWriteKey,
                        notificationWriteKey: "",
                        connectivityGeneration: legacy.connectivityGeneration
                    )
                   ) else {
                    return .unavailable(errSecDecode)
                }
                let status = storeData(
                    migrated,
                    account: Keys.phoneConnectionProfileKeychainAccount
                )
                return status == errSecSuccess ? .found(migrated) : .unavailable(status)
            case .missing:
                return .missing
            case .unavailable(let status):
                return .unavailable(status)
            }
        }
    #else
        private static func loadCurrentWatchProfileResult(allowLegacy: Bool)
            -> KeychainDataLoadResult {
            let current = loadDataResult(
                account: Keys.watchConnectionProfileKeychainAccount
            )
            guard case .missing = current else { return current }
            guard allowLegacy else { return .missing }
            switch loadDataResult(
                account: Keys.legacyWatchConnectionProfileKeychainAccount
            ) {
            case .found(let data):
                guard let legacy = try? JSONDecoder().decode(
                    LegacyWatchConnectionProfile.self,
                    from: data
                ), legacy.schemaVersion == 1,
                   legacy.connectivityGeneration >= 0,
                   legacy.serverURL == legacy.serverURL.trimmingCharacters(
                    in: .whitespacesAndNewlines
                   ), legacy.readKey == legacy.readKey.trimmingCharacters(
                    in: .whitespacesAndNewlines
                   ), legacy.readKey.isEmpty
                    || validatedHTTPSURL(from: legacy.serverURL) != nil,
                   let migrated = try? JSONEncoder().encode(
                    WatchNotificationConnectionProfile(
                        serverURL: legacy.serverURL,
                        readKey: legacy.readKey,
                        notificationWriteKey: "",
                        connectivityGeneration: legacy.connectivityGeneration
                    )
                   ) else {
                    return .unavailable(errSecDecode)
                }
                let status = storeData(
                    migrated,
                    account: Keys.watchConnectionProfileKeychainAccount
                )
                return status == errSecSuccess ? .found(migrated) : .unavailable(status)
            case .missing:
                return .missing
            case .unavailable(let status):
                return .unavailable(status)
            }
        }
    #endif

    private static func loadDataResult(
        account: String
    ) -> KeychainDataLoadResult {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                return .unavailable(errSecDecode)
            }
            return .found(data)
        case errSecItemNotFound:
            return .missing
        default:
            return .unavailable(status)
        }
    }

    private static func loadData(account: String) -> Data? {
        guard case .found(let data) = loadDataResult(account: account) else {
            return nil
        }
        return data
    }

    private static func loadKey(account: String) -> String? {
        guard let data = loadData(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func storeData(_ data: Data, account: String) -> OSStatus {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return errSecSuccess }
        guard updateStatus == errSecItemNotFound else { return updateStatus }

        var insert = base
        insert.merge(attributes) { _, new in new }
        let insertStatus = SecItemAdd(insert as CFDictionary, nil)
        guard insertStatus == errSecDuplicateItem else { return insertStatus }

        // Another process may have inserted the item between the update and
        // add. Retrying the update makes the upsert race-safe.
        return SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
    }

    fileprivate static func keychainErrorMessage(for status: OSStatus) -> String {
        if status == errSecMissingEntitlement {
            return "The access key couldn't be saved securely because this app build doesn't have Keychain access. Run a normally signed Simulator build from Xcode, then try again."
        }

        let detail = SecCopyErrorMessageString(status, nil) as String?
        if let detail {
            return "The access key couldn't be saved to the Keychain (\(detail)). Try again."
        }
        return "The access key couldn't be saved to the Keychain (error \(status)). Try again."
    }

    private static func keychainLoadErrorMessage(for status: OSStatus) -> String {
        if status == errSecInteractionNotAllowed {
            return "The saved connection is protected until this device is unlocked."
        }
        let detail = SecCopyErrorMessageString(status, nil) as String?
        if let detail {
            return "The saved connection couldn't be read from the Keychain (\(detail))."
        }
        return "The saved connection couldn't be read from the Keychain (error \(status))."
    }
}

extension ConnectionSettings: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard error == nil, activationState == .activated else { return }

        #if os(iOS)
            Task { @MainActor [weak self] in
                self?.sendConfigurationToWatch()
            }
        #else
            receive(applicationContext: session.receivedApplicationContext)
        #endif
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        receive(applicationContext: applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(applicationContext: message)
    }

    private nonisolated func receive(applicationContext: [String: Any]) {
        #if os(watchOS)
            guard let transfer = WatchConnectionTransfer.parse(applicationContext) else { return }

            Task { @MainActor [weak self] in
                self?.applyTransferredContext(transfer)
            }
        #endif
    }

    #if os(iOS)
        nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

        nonisolated func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }
    #endif
}

// MARK: - Remembered worlds

/// Picking a server by name instead of typing an address, with each world's
/// credentials remembered so the second visit costs a tap.
///
/// Deliberately a layer *over* the active profile rather than a replacement
/// for it: `save(serverURLString:readKey:appWriteKey:notificationWriteKey:)`
/// remains the only thing that changes what the app is connected to, and the
/// watch still receives only that. This store is a convenience cache, and if
/// it is empty, unreadable or wrong, the app connects exactly as before.
extension ConnectionSettings {
    /// Everything remembered, keyed by world id. Empty until something is
    /// saved, and empty rather than throwing if the Keychain refuses.
    public func rememberedWorlds() -> [String: ServerWorldCredentials] {
        guard remembersWorldsDurably else { return transientRememberedWorlds }
        guard let data = Self.loadData(account: Keys.serverWorldsKeychainAccount),
              let decoded = try? JSONDecoder().decode(
                  [String: ServerWorldCredentials].self, from: data
              )
        else { return [:] }
        return decoded
    }

    /// What was last saved for one world, if anything. Falls back to the ids
    /// this world used to have, so the Prod/Dev rename does not silently
    /// empty a phone's saved credentials.
    public func remembered(world: ServerWorld) -> ServerWorldCredentials? {
        let all = rememberedWorlds()
        if let current = all[world.id] { return current }
        for legacy in world.legacyStorageIDs {
            if let found = all[legacy] { return found }
        }
        return nil
    }

    /// Remember a world's credentials. Returns false if the Keychain refused,
    /// which the caller may ignore: failing to remember is an inconvenience,
    /// not a failure to connect.
    @discardableResult
    public func remember(
        _ credentials: ServerWorldCredentials,
        for world: ServerWorld
    ) -> Bool {
        var all = rememberedWorlds()
        all[world.id] = credentials
        return write(all)
    }

    /// Forget one world. Used when a world's credentials are known to be
    /// stale, and by the tests.
    @discardableResult
    public func forget(world: ServerWorld) -> Bool {
        var all = rememberedWorlds()
        guard all.removeValue(forKey: world.id) != nil else { return true }
        return write(all)
    }

    private func write(_ all: [String: ServerWorldCredentials]) -> Bool {
        guard remembersWorldsDurably else {
            transientRememberedWorlds = all
            return true
        }
        guard let data = try? JSONEncoder().encode(all) else { return false }
        return Self.storeData(data, account: Keys.serverWorldsKeychainAccount) == errSecSuccess
    }

    /// What the fields should show when a world is chosen, in order of how
    /// much the app knows: what was saved for this world last time, then the
    /// keys that shipped inside this build, then the address alone.
    ///
    /// The middle step is why choosing a world is the whole of setup on
    /// Ollie's own builds, and why a build made without `Secrets/worlds.json`
    /// still behaves exactly as it used to.
    public func fields(for world: ServerWorld) -> ServerWorldCredentials {
        if let remembered = remembered(world: world) { return remembered }
        if let bundled = bundledCredentials(world) { return bundled }
        return ServerWorldCredentials(
            urlString: world.defaultURLString,
            readKey: "",
            appWriteKey: "",
            notificationWriteKey: ""
        )
    }

    /// Connects a phone that has never been configured to the real server,
    /// using the keys inside this build. Answers whether it did.
    ///
    /// Deliberately narrow. It refuses if anything at all is already
    /// configured, so it can never replace credentials someone chose, and it
    /// is a no-op on a build that carries no stored keys.
    @discardableResult
    public func connectToDefaultWorldIfUnconfigured() -> Bool {
        guard configuration == nil,
              serverURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              readKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let bundled = bundledCredentials(.production)
        else { return false }

        return save(
            serverURLString: bundled.urlString,
            readKey: bundled.readKey,
            appWriteKey: bundled.appWriteKey,
            notificationWriteKey: bundled.notificationWriteKey
        )
    }
}
