import Combine
import FitnessXPCore
import Foundation
import Security
@preconcurrency import WatchConnectivity

/// The endpoint and credential used by the read-only app client.
///
/// Each device keeps one crash-consistent endpoint-and-credential profile in
/// its device-only Keychain. UserDefaults is only a compatibility/presentation
/// cache. The phone sends the latest saved read configuration to its paired
/// watch through WatchConnectivity; the write credential has no Watch shape.
@MainActor
final class ConnectionSettings: NSObject, ObservableObject {
    private enum Keys {
        static let serverURL = "fitnessxp.serverURL"
        static let keychainAccount = "fitnessxp.readKey"
        static let writeKeychainAccount = "fitnessxp.appWriteKey"
        static let phoneCredentialsKeychainAccount = "fitnessxp.phoneCredentials.v1"
        static let phoneConnectionProfileKeychainAccount =
            "fitnessxp.phoneConnectionProfile.v2"
        static let watchConnectionProfileKeychainAccount =
            "fitnessxp.watchConnectionProfile.v1"
        static let phoneConnectionProfileMigrationComplete =
            "fitnessxp.phoneConnectionProfile.v2.migrated"
        static let watchConnectionProfileMigrationComplete =
            "fitnessxp.watchConnectionProfile.v1.migrated"
        static let keychainService = "fitnessxp"
        static let contextServerURL = "serverURL"
        static let contextReadKey = "readKey"
        static let connectivityGeneration = "fitnessxp.connectivityGeneration.v1"
        static let contextConnectivityGeneration = "connectivityGeneration"
        static let recoveryEnergySnapshot = "fitnessxp.recoveryEnergySnapshot"
        static let contextRecoveryEnergySnapshot = "recoveryEnergySnapshot"
    }

    #if os(iOS)
        /// Legacy key-only bundle, read solely for one-time migration.
        private struct PhoneCredentials: Codable, Equatable {
            let readKey: String
            let writeKey: String
        }

        /// The server endpoint and both iPhone credentials are one Keychain
        /// value. A process death can therefore expose either the complete old
        /// profile or the complete new profile, never a new secret beside an
        /// old origin.
        private struct PhoneConnectionProfile: Codable, Equatable {
            static let currentSchemaVersion = 2

            let schemaVersion: Int
            let serverURL: String
            let readKey: String
            let appWriteKey: String
            let connectivityGeneration: Int64

            init(
                serverURL: String,
                readKey: String,
                appWriteKey: String,
                connectivityGeneration: Int64
            ) {
                schemaVersion = Self.currentSchemaVersion
                self.serverURL = serverURL
                self.readKey = readKey
                self.appWriteKey = appWriteKey
                self.connectivityGeneration = connectivityGeneration
            }
        }
    #else
        /// The Watch has its own atomic read-only profile. There is deliberately
        /// no field capable of storing the iPhone-only write credential.
        private struct WatchConnectionProfile: Codable, Equatable {
            static let currentSchemaVersion = 1

            let schemaVersion: Int
            let serverURL: String
            let readKey: String
            let connectivityGeneration: Int64

            init(
                serverURL: String,
                readKey: String,
                connectivityGeneration: Int64
            ) {
                schemaVersion = Self.currentSchemaVersion
                self.serverURL = serverURL
                self.readKey = readKey
                self.connectivityGeneration = connectivityGeneration
            }
        }
    #endif

    /// Binds the separately cached presentation snapshot to the same atomic
    /// connection generation. If the process dies after committing a new
    /// Keychain profile but before replacing this cache, the old generation is
    /// rejected on the next launch instead of being sent under new credentials.
    private struct ScopedRecoveryEnergySnapshot: Codable, Equatable {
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
    /// iPhone-only in normal operation. This value is never included in the
    /// WatchConnectivity application context.
    @Published var appWriteKey: String
    /// Changes only when a complete configuration is explicitly saved or is
    /// received by the watch, so views do not fetch for every typed character.
    @Published private(set) var configurationVersion = 0
    @Published private(set) var persistenceErrorMessage: String?
    @Published private(set) var recoveryEnergySnapshot: RecoveryEnergyDeviceSnapshot

    private let defaults: UserDefaults
    private var connectivitySession: WCSession?
    /// The values known to have reached durable storage. Keeping this separate
    /// from the editable published values means an unchanged credential never
    /// has to be written to Keychain again just to close Settings.
    private var persistedServerURLString: String
    private var persistedReadKey: String
    private var persistedAppWriteKey: String
    private var hasPersistedConnectionProfile: Bool
    private var persistedConnectivityGeneration: Int64

    override convenience init() {
        self.init(defaults: .standard, activatesConnectivity: true, loadsStoredValues: true)
    }

    init(
        defaults: UserDefaults,
        activatesConnectivity: Bool,
        loadsStoredValues: Bool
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
        var storedConnectivityGeneration = legacyConnectivityGeneration
        var hasStoredConnectionProfile = false
        var acceptsLegacySnapshot = !loadsStoredValues
        var initialPersistenceErrorMessage: String?
        #if os(iOS)
            var migratedLegacyPhoneProfile = false
        #endif

        #if os(iOS)
            let profileResult: KeychainDataLoadResult = loadsStoredValues
                ? Self.loadDataResult(
                    account: Keys.phoneConnectionProfileKeychainAccount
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
                    storedConnectivityGeneration = profile.connectivityGeneration
                    hasStoredConnectionProfile = true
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
                        acceptsLegacySnapshot = false
                        initialPersistenceErrorMessage =
                            Self.keychainErrorMessage(for: status)
                    }
                } catch {
                    storedServerURLString = ""
                    storedReadKey = ""
                    storedAppWriteKey = ""
                    acceptsLegacySnapshot = false
                    initialPersistenceErrorMessage =
                        "The legacy connection profile couldn't be migrated securely. Save Settings again to repair it."
                }
            }
        #else
            let profileResult: KeychainDataLoadResult = loadsStoredValues
                ? Self.loadDataResult(
                    account: Keys.watchConnectionProfileKeychainAccount
                )
                : .missing
            switch profileResult {
            case .found(let data):
                if let profile = try? JSONDecoder().decode(
                    WatchConnectionProfile.self,
                    from: data
                ), Self.isValid(profile) {
                    storedServerURLString = profile.serverURL
                    storedReadKey = profile.readKey
                    storedConnectivityGeneration = profile.connectivityGeneration
                    hasStoredConnectionProfile = true
                } else {
                    storedServerURLString = ""
                    initialPersistenceErrorMessage =
                        "The saved Watch connection profile couldn't be read securely. Sync Settings from iPhone again."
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
                        "The saved Watch connection profile is missing. Sync Settings from iPhone again."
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
        self.persistedServerURLString = storedServerURLString
        self.persistedReadKey = storedReadKey
        persistedAppWriteKey = storedAppWriteKey
        hasPersistedConnectionProfile = hasStoredConnectionProfile
        persistedConnectivityGeneration = storedConnectivityGeneration
        recoveryEnergySnapshot = storedEnergySnapshot ?? .initial()
        persistenceErrorMessage = initialPersistenceErrorMessage
        super.init()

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
            loadsStoredValues: false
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
            appWriteKey: appWriteKey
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
            appWriteKey: appWriteKey
        )
    }

    /// The write key is optional for read-only compatibility. On iPhone the
    /// endpoint, both keys and connectivity generation are one device-only item.
    @discardableResult
    func save(
        serverURLString: String,
        readKey: String,
        appWriteKey: String
    ) -> Bool {
        let urlString = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        #if os(iOS)
            let writeKey = appWriteKey.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        #else
            let writeKey = ""
        #endif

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
            || persistedServerURLString != urlString
            || persistedReadKey != key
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
                    connectivityGeneration: nextConnectivityGeneration
                ))
                profileAccount = Keys.phoneConnectionProfileKeychainAccount
                migrationKey = Keys.phoneConnectionProfileMigrationComplete
            #else
                profileData = try JSONEncoder().encode(WatchConnectionProfile(
                    serverURL: urlString,
                    readKey: key,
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
        defaults.set(urlString, forKey: Keys.serverURL)
        defaults.set(
            nextConnectivityGeneration,
            forKey: Keys.connectivityGeneration
        )
        defaults.set(scopedSnapshotData, forKey: Keys.recoveryEnergySnapshot)
        persistedServerURLString = urlString
        persistedReadKey = key
        persistedAppWriteKey = writeKey
        persistenceErrorMessage = nil
        if didChange {
            configurationVersion &+= 1
            if watchScopeChanged {
                sendConfigurationToWatch()
            }
        }
        return true
    }

    #if os(watchOS)
        /// Applies a complete Watch generation. The URL, read credential and
        /// generation cross the Keychain boundary together. The separately
        /// cached snapshot carries that generation, so an interruption can at
        /// worst show the neutral bridge state, never the old account's Energy
        /// beside a newly committed credential.
        private func applyTransferredContext(
            serverURL: String,
            readKey: String,
            connectivityGeneration: Int64,
            energySnapshot: RecoveryEnergyDeviceSnapshot
        ) {
            guard connectivityGeneration >= persistedConnectivityGeneration else {
                return
            }
            let urlString = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
            // A saved invalid or empty phone configuration deliberately clears
            // the Watch credential instead of leaving an old key active.
            let storedKey = Self.validatedHTTPSURL(from: urlString) == nil
                ? ""
                : key
            let configurationChanged = serverURLString != urlString
                || self.readKey != storedKey
                || persistedServerURLString != urlString
                || persistedReadKey != storedKey
            let generationChanged = connectivityGeneration
                > persistedConnectivityGeneration
            // Generation zero is the one-time migration path for an already-
            // saved pre-generation phone. Later same-generation configuration
            // changes are contradictory and are ignored.
            if configurationChanged && !generationChanged
                && (persistedConnectivityGeneration > 0
                    || !persistedServerURLString.isEmpty
                    || !persistedReadKey.isEmpty) {
                return
            }
            guard configurationChanged || generationChanged
                    || energySnapshot.canReplace(recoveryEnergySnapshot)
            else { return }

            let profile = WatchConnectionProfile(
                serverURL: urlString,
                readKey: storedKey,
                connectivityGeneration: connectivityGeneration
            )
            let scopedSnapshot = ScopedRecoveryEnergySnapshot(
                connectivityGeneration: connectivityGeneration,
                snapshot: energySnapshot
            )
            guard let profileData = try? JSONEncoder().encode(profile),
                  let snapshotData = try? JSONEncoder().encode(scopedSnapshot)
            else {
                persistenceErrorMessage =
                    "The Watch connection couldn't be encoded securely. Sync again."
                return
            }

            let profileChanged = !hasPersistedConnectionProfile
                || configurationChanged || generationChanged
            if profileChanged {
                let status = Self.storeData(
                    profileData,
                    account: Keys.watchConnectionProfileKeychainAccount
                )
                guard status == errSecSuccess else {
                    persistenceErrorMessage = Self.keychainErrorMessage(for: status)
                    configurationVersion &+= 1
                    return
                }
            }

            hasPersistedConnectionProfile = true
            defaults.set(
                true,
                forKey: Keys.watchConnectionProfileMigrationComplete
            )
            defaults.set(urlString, forKey: Keys.serverURL)
            defaults.set(
                connectivityGeneration,
                forKey: Keys.connectivityGeneration
            )
            defaults.set(snapshotData, forKey: Keys.recoveryEnergySnapshot)
            serverURLString = urlString
            self.readKey = storedKey
            persistedServerURLString = urlString
            persistedReadKey = storedKey
            if generationChanged || configurationChanged {
                configurationVersion &+= 1
            }
            persistedConnectivityGeneration = connectivityGeneration
            recoveryEnergySnapshot = energySnapshot
            persistenceErrorMessage = nil
        }
    #endif

    private func sendConfigurationToWatch() {
        #if os(iOS)
            guard let session = connectivitySession else { return }
            var context: [String: Any] = [
                Keys.contextServerURL:
                    serverURLString.trimmingCharacters(in: .whitespacesAndNewlines),
                Keys.contextReadKey:
                    readKey.trimmingCharacters(in: .whitespacesAndNewlines),
                Keys.contextConnectivityGeneration:
                    persistedConnectivityGeneration
            ]
            if let energyData = try? JSONEncoder().encode(recoveryEnergySnapshot) {
                context[Keys.contextRecoveryEnergySnapshot] = energyData
            }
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

    private static func validatedHTTPSURL(from value: String) -> URL? {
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
                && !profile.readKey.isEmpty
                && validatedHTTPSURL(from: profile.serverURL) != nil
        }
    #else
        private static func isValid(_ profile: WatchConnectionProfile) -> Bool {
            guard profile.schemaVersion
                    == WatchConnectionProfile.currentSchemaVersion,
                  profile.connectivityGeneration >= 0,
                  profile.serverURL
                    == profile.serverURL.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ),
                  profile.readKey
                    == profile.readKey.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ) else {
                return false
            }
            // An invalid/cleared phone configuration is represented without a
            // credential. A nonempty read key is usable only beside HTTPS.
            return profile.readKey.isEmpty
                || validatedHTTPSURL(from: profile.serverURL) != nil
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

    private static func keychainErrorMessage(for status: OSStatus) -> String {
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
            let generation = (
                applicationContext[Keys.contextConnectivityGeneration] as? NSNumber
            )?.int64Value ?? 0
            guard let serverURL = applicationContext[Keys.contextServerURL]
                    as? String,
                  let readKey = applicationContext[Keys.contextReadKey] as? String,
                  generation >= 0,
                  let energyData = applicationContext[
                    Keys.contextRecoveryEnergySnapshot
                  ] as? Data,
                  let decoded = try? JSONDecoder().decode(
                    RecoveryEnergyDeviceSnapshot.self,
                    from: energyData
                  ),
                  let incoming = try? decoded.validated()
            else { return }

            Task { @MainActor [weak self] in
                guard let self else { return }
                applyTransferredContext(
                    serverURL: serverURL,
                    readKey: readKey,
                    connectivityGeneration: generation,
                    energySnapshot: incoming
                )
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
