import Combine
import CoreFoundation
import IronroadCore
import Foundation
import Security
@preconcurrency import WatchConnectivity

#if os(iOS)
/// WCSession's Objective-C reply block has no Sendable annotation. Transfer
/// ownership through this box; the lock permits exactly one invocation, and
/// the callback runs after unlocking. No application state or payload crosses
/// executors in this box: the reply dictionary is built at its call site.
private final class WatchConfigurationReply: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (([String: Any]) -> Void)?

    init(_ handler: @escaping ([String: Any]) -> Void) { self.handler = handler }

    func send(_ context: [String: Any]) {
        lock.lock()
        let callback = handler
        handler = nil
        lock.unlock()
        callback?(context)
    }
}
#endif

enum WatchConnectionSource: String, Codable, Sendable, Equatable {
    /// Its own sign-in with Apple. Also read for migration of a previously
    /// independent Watch profile.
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
    var accountTag: String? = nil

    var isUsable: Bool {
        !readKey.isEmpty && AccountTag.isComplete(readKey: readKey, tag: accountTag)
            && ConnectionSettings.validatedHTTPSURL(from: serverURL) != nil
    }

    var isValid: Bool {
        connectivityGeneration >= 0
            && serverURL == serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            && readKey == readKey.trimmingCharacters(in: .whitespacesAndNewlines)
            && notificationWriteKey == notificationWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
            && ((readKey.isEmpty && notificationWriteKey.isEmpty) || isUsable)
    }

    var isEmpty: Bool { serverURL.isEmpty && readKey.isEmpty && notificationWriteKey.isEmpty }

    /// Whose connection this is, by the name their files are kept under. New keys
    /// leave it the same. On another server it is another player.
    var player: String {
        RecoveryEnergyScopeIdentity.make(baseURL: URL(string: serverURL), readKey: readKey, accountTag: accountTag)
    }

    func matches(_ other: Self) -> Bool {
        serverURL == other.serverURL && readKey == other.readKey
            && notificationWriteKey == other.notificationWriteKey && accountTag == other.accountTag
    }
}

/// All that an iPhone sends its Watch, whole each time. The connection in it says
/// whose the rest is, in every build of the app, so nothing needs a name of its own.
struct WatchConnectionTransfer: Sendable, Equatable {
    let configuration: WatchCompanionConnectionConfiguration
    let snapshot: RecoveryEnergyDeviceSnapshot
    var inventory: InventoryArrangementTransfer? = nil
    var sound: AppSoundPreferenceTransfer? = nil
    var heart: WatchHeartReference? = nil
    var medals: WatchMedalSwitches? = nil
    /// Whose account was deleted on the iPhone, by the name of their files.
    var deletedPlayer: String? = nil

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
        let tag = AccountTag.effective(context["accountTag"] as? String, for: read)
        // An older iPhone build sends a player's own key without the tag. Ignore
        // it: blank keys here would disconnect a Watch that still works.
        guard AccountTag.isComplete(readKey: read, tag: tag) else { return nil }
        let usable = ConnectionSettings.validatedHTTPSURL(from: url) != nil && !read.isEmpty
        return .init(configuration: .init(serverURL: url, readKey: usable ? read : "",
            notificationWriteKey: usable ? rawNotification.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            connectivityGeneration: generation, accountTag: usable ? tag : nil), snapshot: snapshot,
            inventory: (context["inventoryArrangement"] as? Data).flatMap {
                try? JSONDecoder().decode(InventoryArrangementTransfer.self, from: $0)
            }.flatMap { $0.isValid ? $0 : nil },
            sound: (context["appSoundPreference"] as? Data).flatMap {
                try? JSONDecoder().decode(AppSoundPreferenceTransfer.self, from: $0)
            },
            heart: .parse(context[WatchHeartReference.contextKey]),
            medals: .parse(context[WatchMedalSwitches.contextKey]),
            deletedPlayer: context["deletedPlayer"] as? String)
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
    let accountTag: String?

    init(
        serverURL: String,
        readKey: String,
        notificationWriteKey: String,
        connectivityGeneration: Int64,
        connectionSource: WatchConnectionSource = .iPhone,
        iPhoneConfiguration: WatchCompanionConnectionConfiguration? = nil,
        accountTag: String? = nil
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.serverURL = serverURL
        self.readKey = readKey
        self.notificationWriteKey = notificationWriteKey
        self.connectivityGeneration = connectivityGeneration
        self.connectionSource = connectionSource
        self.accountTag = accountTag
        self.iPhoneConfiguration = iPhoneConfiguration ?? (
            connectionSource == .iPhone && (!serverURL.isEmpty || !readKey.isEmpty || connectivityGeneration > 0)
                ? .init(serverURL: serverURL, readKey: readKey, notificationWriteKey: notificationWriteKey,
                        connectivityGeneration: connectivityGeneration, accountTag: accountTag)
                : nil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, serverURL, readKey, notificationWriteKey, connectivityGeneration
        case connectionSource, iPhoneConfiguration, accountTag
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
            connectivityGeneration: generation, connectionSource: source, iPhoneConfiguration: companion,
            accountTag: try values.decodeIfPresent(String.self, forKey: .accountTag))
    }

    var activeConfiguration: WatchCompanionConnectionConfiguration {
        .init(serverURL: serverURL, readKey: readKey, notificationWriteKey: notificationWriteKey,
              connectivityGeneration: connectivityGeneration, accountTag: accountTag)
    }

    var isValid: Bool {
        guard schemaVersion == Self.currentSchemaVersion, activeConfiguration.isValid,
              iPhoneConfiguration?.isValid != false else { return false }
        if connectionSource == .local { return activeConfiguration.isUsable }
        return iPhoneConfiguration.map { $0.matches(activeConfiguration) } ?? true
    }
}

/// Decides, for everything that comes from the iPhone, whether it is for this Watch.
///
/// A Watch with no sign-in of its own follows its iPhone, whoever plays there. One
/// that is signed in with Apple belongs to that player. From an iPhone of theirs it
/// takes all there is, the connection first, and it goes on by itself when that
/// connection ends. From an iPhone that somebody else plays on it takes nothing:
/// `comesFirst` is asked about the connection, and `isForThisPlayer` about all else.
///
/// Legacy local profiles remain usable offline until known phone state can be
/// saved atomically. Phone freshness is separate from the Watch's active revision,
/// which owns held reads and scoped caches.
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
    private let ownSignIn: () -> WatchCompanionConnectionConfiguration?
    /// Until the app next starts: the iPhone's keys that the server did not know.
    private var refusedPhoneGeneration: Int64?

    /// - Parameter ownSignIn: What signing in on the Watch itself gave, if it is
    ///   signed in and the server still knows it.
    init(profile: WatchNotificationConnectionProfile, snapshot: RecoveryEnergyDeviceSnapshot,
         hasPersistedProfile: Bool, allowsAutomaticUpdates: Bool = true,
         persistenceErrorMessage: String? = nil,
         ownSignIn: @escaping () -> WatchCompanionConnectionConfiguration? = { nil },
         persist: @escaping (Data) -> OSStatus) {
        self.ownSignIn = ownSignIn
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

    /// Who plays on the iPhone, as it last said. Nil if it never has.
    var phonePlayer: String? { (latestObserved?.configuration ?? profile.iPhoneConfiguration)?.player }

    var needsStoredProfileRecovery: Bool { !allowsAutomaticUpdates }

    @discardableResult
    func receive(_ transfer: WatchConnectionTransfer) -> Bool {
        guard observe(transfer), allowsAutomaticUpdates else { return false }
        return adoptPhone(transfer.configuration, snapshot: transfer.snapshot)
    }

    /// Inventory has its own revision. An unchanged energy snapshot may carry
    /// a new bag, but only in the committed scope with no newer adoption pending.
    func canApplyInventory(from transfer: WatchConnectionTransfer) -> Bool {
        transfer.inventory?.isValid == true && isForThisPlayer(transfer)
    }

    /// The iPhone's last word, and about the player that this Watch has now. They may be on the
    /// Watch's own sign-in, because the server ended the iPhone's.
    func isForThisPlayer(_ transfer: WatchConnectionTransfer) -> Bool {
        guard allowsAutomaticUpdates, hasPersistedProfile,
              transfer.configuration.isUsable,
              transfer.configuration == profile.iPhoneConfiguration,
              transfer.configuration.player == profile.activeConfiguration.player else { return false }
        let isLatest = latestObserved.map {
            $0.configuration == transfer.configuration && $0.snapshot == transfer.snapshot
        }
        return switch profile.connectionSource {
        case .iPhone: transfer.snapshot == snapshot && isLatest != false
        // The Energy here need not be the message's: an iPhone may have none to tell of (`adoptOwn`).
        case .local: isLatest == true
        }
    }

    /// Called at launch and every activation/retry, without an ownership opt-in.
    /// A legacy alternate profile has no scoped phone snapshot, so it starts
    /// neutral until the next complete transfer arrives.
    @discardableResult
    func resumeAutomaticPhoneUpdates() -> Bool {
        guard allowsAutomaticUpdates else { return false }
        if let latestObserved {
            return adoptPhone(latestObserved.configuration, snapshot: latestObserved.snapshot)
        }
        guard profile.connectionSource == .local, let configuration = profile.iPhoneConfiguration else { return false }
        return adoptPhone(configuration, snapshot: .initial(now: Date(timeIntervalSince1970: 0)))
    }

    /// Unlock/storage recovery restores the recorded replay barrier before
    /// reconsidering any context received while the profile was unreadable.
    @discardableResult
    func restoreStoredProfile(_ recovered: WatchNotificationConnectionProfile,
                              snapshot recoveredSnapshot: RecoveryEnergyDeviceSnapshot) -> Bool {
        guard needsStoredProfileRecovery, recovered.isValid,
              (try? recoveredSnapshot.validated()) != nil else { return false }
        let pending = latestObserved
        latestObserved = nil
        if recovered.connectionSource != profile.connectionSource || recovered.activeConfiguration != profile.activeConfiguration {
            configurationRevision &+= 1
        }
        profile = recovered
        snapshot = recoveredSnapshot
        hasPersistedProfile = true
        allowsAutomaticUpdates = true
        persistenceErrorMessage = nil
        if let pending { _ = observe(pending) }
        _ = resumeAutomaticPhoneUpdates()
        return true
    }

    /// Only a fresh companion request/reply, after storage is confirmed missing
    /// or corrupt, may repair an unknown barrier. Queued contexts cannot do so.
    @discardableResult
    func repairFromCurrentPhone(_ transfer: WatchConnectionTransfer) -> Bool {
        guard needsStoredProfileRecovery, observe(transfer),
              adoptPhone(transfer.configuration, snapshot: transfer.snapshot) else { return false }
        allowsAutomaticUpdates = true
        return true
    }

    /// The player signed in or out on the Watch itself.
    func ownSignInChanged() -> Bool {
        guard allowsAutomaticUpdates else { return false }
        let phone = latestObserved?.configuration ?? profile.iPhoneConfiguration
        guard profile.connectionSource == .local || !comesFirst(phone) else { return true }
        return adoptPhone(phone ?? .init(serverURL: "", readKey: "", notificationWriteKey: "", connectivityGeneration: 0),
                          snapshot: latestObserved?.snapshot ?? .initial())
    }

    /// The server does not know the keys in use. False if there are no others.
    func keyWasRefused() -> Bool {
        guard allowsAutomaticUpdates, let phone = profile.iPhoneConfiguration ?? latestObserved?.configuration else { return false }
        if profile.connectionSource == .local {
            guard isUsable(phone) else { return false }
        } else {
            // Noted even with no sign-in here, for when the player makes one.
            refusedPhoneGeneration = phone.connectivityGeneration
            guard usableOwn != nil else { return false }
        }
        // The Energy here is for whoever this Watch had until now.
        let kept = phone.player == profile.activeConfiguration.player ? snapshot : .initial(now: Date(timeIntervalSince1970: 0))
        return adoptPhone(phone, snapshot: latestObserved?.snapshot ?? kept)
    }

    private var usableOwn: WatchCompanionConnectionConfiguration? {
        guard let own = ownSignIn(), own.isUsable else { return nil }
        return own
    }

    private func isUsable(_ phone: WatchCompanionConnectionConfiguration?) -> Bool {
        guard let phone else { return false }
        return phone.isUsable && phone.connectivityGeneration != refusedPhoneGeneration
    }

    /// Before the Watch's own sign-in: it works, and is not somebody else's.
    private func comesFirst(_ phone: WatchCompanionConnectionConfiguration?) -> Bool {
        guard let phone, isUsable(phone) else { return false }
        return usableOwn.map { $0.player == phone.player } ?? true
    }

    private func adoptOwn(_ own: WatchCompanionConnectionConfiguration, beside phone: WatchCompanionConnectionConfiguration,
                          snapshot phoneSnapshot: RecoveryEnergyDeviceSnapshot) -> Bool {
        let active = profile.activeConfiguration
        var energy = own.player == active.player ? snapshot : .initial()
        // The iPhone works Energy out from its own Health, whatever became of its keys.
        if phone.isUsable, phone.player == own.player, phoneSnapshot.isFromAStore, phoneSnapshot.canReplace(energy) {
            energy = phoneSnapshot
        }
        guard let generation = nextGeneration(changed: profile.connectionSource != .local || !own.matches(active)) else { return false }
        return commit(.init(serverURL: own.serverURL, readKey: own.readKey, notificationWriteKey: own.notificationWriteKey,
                            connectivityGeneration: generation, connectionSource: .local, iPhoneConfiguration: phone,
                            accountTag: own.accountTag),
                      snapshot: energy)
    }

    private func observe(_ transfer: WatchConnectionTransfer) -> Bool {
        let incoming = transfer.configuration
        guard incoming.isValid, (try? transfer.snapshot.validated()) != nil else { return false }
        // A placeholder may retain a high Watch cache generation. Until the
        // saved profile is readable, that is not evidence of phone freshness.
        let knownPhoneConfiguration = needsStoredProfileRecovery ? nil : profile.iPhoneConfiguration
        if let current = latestObserved?.configuration ?? knownPhoneConfiguration {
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
        if !comesFirst(configuration), let own = usableOwn {
            return adoptOwn(own, beside: configuration, snapshot: phoneSnapshot)
        }
        let changed = profile.connectionSource != .iPhone || !configuration.matches(profile.activeConfiguration)
            || configuration.connectivityGeneration != profile.iPhoneConfiguration?.connectivityGeneration
        guard let generation = nextGeneration(changed: changed) else { return false }
        return commit(.init(serverURL: configuration.serverURL, readKey: configuration.readKey,
            notificationWriteKey: configuration.notificationWriteKey, connectivityGeneration: generation,
            connectionSource: .iPhone, iPhoneConfiguration: configuration, accountTag: configuration.accountTag),
            snapshot: configuration.isUsable ? phoneSnapshot : .initial(now: phoneSnapshot.refreshedAt))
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
            persistenceErrorMessage = "The iPhone connection couldn't be saved securely. Sync will retry."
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
        /// Who last signed in with Apple on each server, by their tag. While
        /// there is one, the keys inside the build stay out of the way.
        static let signedInPlayersKeychainAccount = "ironroad.signedInPlayers.v1"
        static let owedSignOutsKeychainAccount = "ironroad.signOutsOwed.v1"
        static let playersToClear = "ironroad.playersToClear.v1"
        /// Told to the Watch, which clears the same player.
        static let deletedPlayer = "ironroad.deletedPlayer.v1"
        /// Whose account the server was asked to delete, until it has answered.
        static let deletionAsked = "ironroad.playerDeletionAsked.v1"
        static let newPlayerNeedsInstallation = "ironroad.newPlayerNeedsInstallation.v1"
        /// Whom a Watch last played as on each server. An iPhone has their tag.
        static let lastPlayers = "ironroad.watch.lastPlayers.v1"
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
        // Where older builds kept what is in `BodyFigures` now.
        static let olderEnergySnapshot = "ironroad.recoveryEnergySnapshot"
        static let olderMachines = "ironroad.train.machines"
        static let contextAccountTag = "accountTag"
        static let contextDeletedPlayer = "deletedPlayer"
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
            /// For a player signed in with Apple. An older build ignores both
            /// but refuses a new schema number, so the number stays at 3.
            let accountTag: String?
            /// Apple's own name for the player, for asking whether they are
            /// still signed in. Never logged.
            let appleUserID: String?

            init(
                serverURL: String,
                readKey: String,
                appWriteKey: String,
                notificationWriteKey: String,
                connectivityGeneration: Int64,
                accountTag: String? = nil,
                appleUserID: String? = nil
            ) {
                schemaVersion = Self.currentSchemaVersion
                self.serverURL = serverURL
                self.readKey = readKey
                self.appWriteKey = appWriteKey
                self.notificationWriteKey = notificationWriteKey
                self.connectivityGeneration = connectivityGeneration
                self.accountTag = accountTag
                self.appleUserID = appleUserID
            }

            /// Connected to nothing, because the player signed out. It is saved
            /// rather than deleted: the generation in it has to go on rising
            /// for the Watch, and a missing profile reads as a fault.
            var isSignedOut: Bool {
                serverURL.isEmpty && readKey.isEmpty && appWriteKey.isEmpty && notificationWriteKey.isEmpty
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

    enum KeychainDataLoadResult {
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
    /// The player these keys belong to, once they have signed in. It has no
    /// draft: it only ever changes together with a saved key.
    @Published private(set) var accountTag: String?
    private(set) var appleUserID: String?
    /// The server has refused this player's keys since the app was started.
    private(set) var signInHasEnded = false
    /// Changes only when a complete configuration is explicitly saved or is
    /// received by the watch, so views do not fetch for every typed character.
    @Published private(set) var configurationVersion = 0
    @Published private(set) var persistenceErrorMessage: String?
    @Published private(set) var inventoryArrangementRevision = 0
    @Published private(set) var recoveryEnergySnapshot: RecoveryEnergyDeviceSnapshot
    @Published private(set) var watchConnectionSource: WatchConnectionSource = .iPhone
    @Published private(set) var canUsePhoneConnection = false
    @Published private(set) var watchConnectionSyncMessage: String?
    @Published private(set) var isRequestingPhoneConnection = false
    @Published private(set) var isPhoneReachable: Bool?
    @Published private(set) var phoneSyncRevision = 0
    @Published private(set) var soundsEnabled: Bool
    private let soundPreferences: AppSoundPreferenceStore

    /// This timestamp belongs to the currently committed read scope. A cached
    /// application context replay is not a new successful companion exchange.
    var lastSuccessfulPhoneSync: Date? {
        guard configuration != nil else { return nil }
        return defaults.object(forKey: "watchPhoneSync." + ReadRequestIdentity.current(self).scope) as? Date
    }


    private let defaults: UserDefaults
    private(set) var connectivitySession: WCSession?
    /// Hears what comes of a workout in hand on the other device (`BesideWire`).
    var besideHeard: (@MainActor (Data) -> Void)?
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
    private var phoneSyncRequestID: UUID?
    private var phoneSyncTimeout: Task<Void, Never>?
    private var phoneSyncRetry: Task<Void, Never>?
    private var phoneSyncRetryCount = 0
    private var phoneConnectivityNeedsRetry = false
    private let phoneSyncRetryDelay: @Sendable () async throws -> Void
    private let watchProfileLoader: (Bool) -> KeychainDataLoadResult
    private let phoneProfileWriter: ((Data) -> OSStatus)?
    /// False for the preview/smoke profile, which must not read or write the
    /// device's real remembered worlds: a UI test would otherwise pre-fill
    /// from whatever an earlier run happened to leave in the Keychain.
    private let remembersWorldsDurably: Bool
    /// Where remembered worlds and sign-ins live when they are not durable. Only
    /// the preview/smoke profile uses it, and it dies with the instance.
    private var transientItems: [String: Data] = [:]
    private let keychainItems: KeychainItems?
    /// Where every player's files are.
    private let playersFolder: URL
    lazy var wardrobe = WardrobeSession(root: playersFolder)
    /// What would be a setting, were it not of the player's body: no backup has it.
    private let bodyFigures: BodyFigures
    #if os(iOS)
        /// The key each player's iPhone and iPad share for the heart rate (`NearbyHeart`).
        var nearbyKeys = NearbyKeys.keychain
        /// What the Watch was last handed, so that only a new key sends everything again.
        private var handedNearbyKey: Data?
    #endif
    /// The key a player's iPad and Watch share.
    var nearbyWatchKey = NearbyWatchKey()
    /// The keys that shipped inside this build, if any. Injected rather than
    /// read statically so a test can supply its own, and so the preview
    /// profile can be handed none: a UI test must see an unconfigured phone
    /// whether or not the machine that built it had a Secrets/worlds.json.
    private let bundledCredentials: @Sendable (ServerWorld) -> ServerWorldCredentials?

    /// The Keychain for everything but the connection itself, so that a test
    /// can relaunch the app without this device's own.
    struct KeychainItems {
        let load: (_ account: String) -> Data?
        let store: (_ data: Data, _ account: String) -> OSStatus
    }

    override convenience init() {
        self.init(defaults: .standard, activatesConnectivity: true, loadsStoredValues: true)
    }

    init(
        defaults: UserDefaults,
        activatesConnectivity: Bool,
        loadsStoredValues: Bool,
        bundledCredentials: @escaping @Sendable (ServerWorld) -> ServerWorldCredentials?
            = { BundledWorlds.credentials(for: $0) },
        watchProfileLoader: ((Bool) -> KeychainDataLoadResult)? = nil,
        watchProfileWriter: ((Data) -> OSStatus)? = nil,
        phoneProfileLoader: (() -> KeychainDataLoadResult)? = nil,
        phoneProfileWriter: ((Data) -> OSStatus)? = nil,
        keychainItems: KeychainItems? = nil,
        playersFolder: URL? = nil,
        phoneSyncRetryDelay: @escaping @Sendable () async throws -> Void = {
            try await Task.sleep(for: .seconds(3))
        }
    ) {
        #if os(watchOS)
            let loadWatchProfile = watchProfileLoader ?? { Self.loadCurrentWatchProfileResult(allowLegacy: $0) }
        #else
            let loadWatchProfile = watchProfileLoader ?? { _ in .missing }
        #endif
        self.watchProfileLoader = loadWatchProfile
        self.phoneProfileWriter = phoneProfileWriter
        self.keychainItems = keychainItems
        let playersFolder = playersFolder ?? Self.folder(beside: defaults)
        self.playersFolder = playersFolder
        let bodyFigures = BodyFigures(folder: playersFolder)
        self.bodyFigures = bodyFigures
        if loadsStoredValues {
            OutOfBackups.leaveOutOlderFolders(in: playersFolder)
            bodyFigures.takeOver(from: defaults, names: [Keys.olderEnergySnapshot: BodyFigures.energy, Keys.olderMachines: BodyFigures.machines],
                                 heartOf: Self.olderHeartKey(""))
        }
        self.phoneSyncRetryDelay = phoneSyncRetryDelay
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
        var storedAccountTag: String?
        var storedAppleUserID: String?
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
                ? phoneProfileLoader?() ?? Self.loadCurrentPhoneProfileResult(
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
                    storedAccountTag = profile.accountTag
                    storedAppleUserID = profile.appleUserID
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
                ? loadWatchProfile(
                    !defaults.bool(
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
                    storedAccountTag = profile.accountTag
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
                        "The saved connection couldn't be read securely. Open Ironroad on iPhone to sync it again."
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
                        "The saved connection is missing. Open Ironroad on iPhone to sync it again."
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
            ? bodyFigures.data(BodyFigures.energy).flatMap {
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
           bodyFigures.data(BodyFigures.energy) != nil {
            bodyFigures.remove(BodyFigures.energy)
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
                    bodyFigures.set(data, BodyFigures.energy)
                }
            }
        #endif

        self.defaults = defaults
        #if os(watchOS)
            let soundPreferences = AppSoundPreferenceStore(defaults: defaults, role: .watch)
        #else
            let soundPreferences = AppSoundPreferenceStore(defaults: defaults, role: .phone)
        #endif
        self.soundPreferences = soundPreferences
        soundsEnabled = soundPreferences.isEnabled
        self.serverURLString = storedServerURLString
        self.readKey = storedReadKey
        appWriteKey = storedAppWriteKey
        notificationWriteKey = storedNotificationWriteKey
        accountTag = storedAccountTag
        appleUserID = storedAppleUserID
        self.persistedServerURLString = storedServerURLString
        self.persistedReadKey = storedReadKey
        persistedAppWriteKey = storedAppWriteKey
        persistedNotificationWriteKey = storedNotificationWriteKey
        hasPersistedConnectionProfile = hasStoredConnectionProfile
        persistedConnectivityGeneration = storedConnectivityGeneration
        remembersWorldsDurably = loadsStoredValues
        #if os(watchOS)
            watchGrantHolder = loadsStoredValues ? WatchGrantHolder() : .inMemory()
            watchSignInHolder = loadsStoredValues ? WatchSignInHolder() : .inMemory()
        #endif
        self.bundledCredentials = bundledCredentials
        recoveryEnergySnapshot = storedEnergySnapshot ?? .initial()
        persistenceErrorMessage = initialPersistenceErrorMessage
        super.init()

        #if os(watchOS)
            let profile = storedWatchProfile ?? WatchNotificationConnectionProfile(
                serverURL: storedServerURLString, readKey: storedReadKey,
                notificationWriteKey: storedNotificationWriteKey,
                connectivityGeneration: storedConnectivityGeneration, accountTag: storedAccountTag)
            let ownership = WatchConnectionOwnershipModel(profile: profile,
                snapshot: recoveryEnergySnapshot, hasPersistedProfile: hasStoredConnectionProfile,
                allowsAutomaticUpdates: initialPersistenceErrorMessage == nil,
                persistenceErrorMessage: initialPersistenceErrorMessage,
                ownSignIn: { [watchSignInHolder] in watchSignInHolder.usable?.connection },
                persist: watchProfileWriter ?? { Self.storeData($0, account: Keys.watchConnectionProfileKeychainAccount) })
            watchConnectionOwnership = ownership
            watchConnectionSource = ownership.profile.connectionSource
            canUsePhoneConnection = ownership.canUsePhoneConnection
            _ = followPlayer()
            _ = changeWatchConnection { $0.resumeAutomaticPhoneUpdates() }
        #endif
        if loadsStoredValues { clearLeftPlayers(isLaunch: true) }

        // On no queue: naming one makes the request that was refused wait for it.
        NotificationCenter.default.addObserver(forName: .serverRefusedKey, object: nil, queue: nil) { [weak self] note in
            guard let key = note.object as? String else { return }
            Task { @MainActor in self?.serverRefused(key: key) }
        }

        guard activatesConnectivity, WCSession.isSupported() else { return }
        let session = WCSession.default
        connectivitySession = session
        session.delegate = self
        session.activate()
    }

    private var inventoryStorageKey: String {
        let key = "ironroad.inventoryArrangement." + ReadRequestIdentity.current(self).scope
        #if os(watchOS)
            // Epoch-specific storage also protects against a process death
            // between committing new credentials and applying their inventory.
            // An iPhone that somebody else plays on has no say in it.
            let companion = watchConnectionOwnership?.profile.iPhoneConfiguration
            let generation = companion.flatMap { $0.player == savedAccountScope ? $0.connectivityGeneration : nil } ?? 0
            return key + ".companion-\(generation)"
        #else
            return key
        #endif
    }

    /// The name every file, queue and record on this device is kept under. It
    /// stays the same when a signed-in player's keys change.
    var accountScope: String {
        RecoveryEnergyScopeIdentity.make(baseURL: cacheBaseURL, readKey: readKey, accountTag: accountTag)
    }

    /// Artwork follows the committed, usable connection. A draft in Settings
    /// cannot prepare artwork under the name of a different player.
    var wardrobeScope: String? {
        let scope = accountScope
        guard configuration != nil, scope == savedAccountScope,
              scope != RecoveryEnergyScopeIdentity.unconfigured else { return nil }
        return scope
    }

    /// The same for the saved connection, whatever is typed in Settings.
    private var savedAccountScope: String {
        RecoveryEnergyScopeIdentity.make(baseURL: URL(string: persistedServerURLString), readKey: persistedReadKey,
                                         accountTag: accountTag)
    }

    /// Every change of connection, for a reader that must drop another account's
    /// data at once. `@Published` sends before storage changes, so this names
    /// the account from the incoming values, never from `accountScope`.
    var readIdentityChanges: AnyPublisher<ReadRequestIdentity, Never> {
        Publishers.CombineLatest4($serverURLString, $readKey, $accountTag, $configurationVersion)
            .dropFirst()
            .map { urlString, key, tag, version in
                ReadRequestIdentity(scope: RecoveryEnergyScopeIdentity.make(
                    baseURL: Self.validatedHTTPSURL(from: urlString), readKey: key, accountTag: tag
                ), configurationVersion: version)
            }
            .eraseToAnyPublisher()
    }

    /// Between the two assignments the pair must still name one of the two
    /// accounts, never nobody. A tag without its key is ignored, but a player's
    /// own key without its tag is not, so a new tag goes first and an old last.
    private func publish(readKey: String, accountTag: String?) {
        if accountTag != nil { self.accountTag = accountTag }
        self.readKey = readKey
        if accountTag == nil { self.accountTag = nil }
    }

    var inventoryTransfer: InventoryArrangementTransfer { inventoryTransfer(forKey: inventoryStorageKey) }

    private func inventoryTransfer(forKey key: String) -> InventoryArrangementTransfer {
        guard let data = defaults.data(forKey: key),
              let transfer = try? JSONDecoder().decode(InventoryArrangementTransfer.self, from: data),
              transfer.isValid else { return .init() }
        return transfer
    }

    var inventoryArrangement: InventoryArrangement { inventoryTransfer.arrangement }

    /// Remains across local moves and relaunches until fresh reads can establish
    /// absence. A successful read must have started after this local receipt.
    var inventoryCompanionAcceptedAt: Date? {
        defaults.object(forKey: Self.inventoryAcceptedKey(ReadRequestIdentity.current(self).scope)) as? Date
    }
    private static func inventoryAcceptedKey(_ scope: String) -> String { "ironroad.inventoryCompanionAcceptedAt." + scope }

    func saveInventoryArrangement(_ arrangement: InventoryArrangement) {
        guard arrangement.isValid, arrangement != inventoryArrangement else { return }
        let previous = inventoryTransfer
        guard previous.revision < Int64.max - 1 else { return }
        #if os(watchOS)
            let writer = InventoryArrangementTransfer.Writer.watch
        #else
            let writer = InventoryArrangementTransfer.Writer.phone
        #endif
        let next = InventoryArrangementTransfer(revision: previous.revision + 1, arrangement: arrangement, writer: writer)
        storeInventoryTransfer(next)
        #if os(watchOS)
            sendInventoryToPhone()
        #else
            sendConfigurationToWatch()
        #endif
    }

    #if DEBUG
        /// Review launches only: forget the current account's saved slot order,
        /// so a review inventory opens in its default positions on every launch.
        func forgetInventoryArrangementForReview() {
            defaults.removeObject(forKey: inventoryStorageKey)
            inventoryArrangementRevision &+= 1
        }
    #endif

    private func storeInventoryTransfer(_ transfer: InventoryArrangementTransfer, forKey key: String? = nil) {
        guard transfer.isValid, let data = try? JSONEncoder().encode(transfer) else { return }
        defaults.set(data, forKey: key ?? inventoryStorageKey)
        inventoryArrangementRevision &+= 1
    }

    #if os(iOS)
        /// Apply only the mix's confirmed bag delta to the layout accepted most
        /// recently, including a Watch move received while transport awaited.
        /// Other readers' readiness/freshness gates remain responsible for
        /// establishing absence of equipment, currency and clues.
        func applyInventoryMixResult(_ response: ItemMixResponse) {
            guard let output = response.output,
                  let recipe = ItemRecipeBook.builtIn.recipes.first(where: { $0.id == response.recipeID }),
                  recipe.outputID == output.itemID,
                  let rows = try? BagInventoryProjection.rows(response.bag),
                  rows.contains(where: { $0.stack.itemID == output.itemID }) else { return }
            var latest = inventoryArrangement
            latest.replaceAfterMix(inputs: recipe.inputs.map { "bag:\($0.itemID.rawValue)" },
                output: "bag:\(output.itemID.rawValue)", availableBagIDs: rows.map(\.id))
            saveInventoryArrangement(latest)
        }

        /// Compare with committed fields, never editable Settings drafts. The
        /// reverse channel can only update the saved account's presentation.
        @discardableResult
        func applyInventoryTransferFromWatch(_ transfer: InventoryArrangementWatchTransfer) -> Bool {
            guard hasPersistedConnectionProfile,
                  transfer.matches(scope: savedAccountScope, companionGeneration: persistedConnectivityGeneration)
            else { return false }
            let key = "ironroad.inventoryArrangement." + savedAccountScope
            let current = inventoryTransfer(forKey: key)
            guard transfer.inventory.isNewer(than: current) else {
                // A concurrent phone move wins revision ties. Re-send once in
                // response to this delivery; receiving on Watch never echoes.
                if current.isNewer(than: transfer.inventory) { sendConfigurationToWatch() }
                return false
            }
            defaults.set(Date(), forKey: Self.inventoryAcceptedKey(savedAccountScope))
            storeInventoryTransfer(transfer.inventory, forKey: key)
            sendConfigurationToWatch()
            return true
        }
    #endif

    #if os(watchOS)
        var savedInventoryWatchApplicationContext: [String: Any]? {
            guard watchConnectionOwnership?.hasPersistedProfile == true,
                  let companion = watchConnectionOwnership?.profile.iPhoneConfiguration,
                  companion.isUsable, companion.player == savedAccountScope, persistenceErrorMessage == nil,
                  ReadRequestIdentity.current(self).scope == savedAccountScope,
                  inventoryTransfer.writer == .watch else { return nil }
            let transfer = InventoryArrangementWatchTransfer(scope: savedAccountScope,
                companionGeneration: companion.connectivityGeneration, inventory: inventoryTransfer)
            guard transfer.isValid, let data = try? JSONEncoder().encode(transfer) else { return nil }
            return ["watchInventoryArrangement": data]
        }

        private func sendInventoryToPhone() {
            guard let session = connectivitySession, session.activationState == .activated,
                  let context = savedInventoryWatchApplicationContext else { return }
            do { try session.updateApplicationContext(context) }
            catch { /* The persisted layout is retried on activation/reachability. */ }
            if session.isReachable { session.sendMessage(context, replyHandler: nil, errorHandler: nil) }
        }
    #endif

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
                bodyFigures.set(data, BodyFigures.energy)
            }
            sendConfigurationToWatch()
        #endif
    }

    // MARK: - The heart's own figures, for the zones on the Watch

    /// Where older builds kept them. They are in `BodyFigures` now.
    private static func olderHeartKey(_ scope: String) -> String { "ironroad.heartReference." + scope }

    /// The iPhone tells its Watch, and nobody else. With no highest rate known there is nothing to tell.
    func publishHeartReference(_ reference: WatchHeartReference?) {
        #if os(iOS)
            guard let changed = reference?.change(from: heartReference(in: savedAccountScope), at: Date()), let data = changed.data else { return }
            bodyFigures.set(data, BodyFigures.heart(of: savedAccountScope))
            sendConfigurationToWatch()
        #endif
    }

    private func heartReference(in scope: String) -> WatchHeartReference? { .parse(bodyFigures.data(BodyFigures.heart(of: scope))) }

    /// As the iPhone last sent it for this player.
    var heartReference: WatchHeartReference? { heartReference(in: savedAccountScope) }

    // MARK: - Which medals run along on the Watch

    private static func medalsKey(_ scope: String) -> String { "ironroad.medalSwitches." + scope }

    /// On the iPhone they are the switches themselves, and on its Watch what the iPhone last sent for this player.
    var medalSwitches: WatchMedalSwitches? {
        #if os(iOS)
            return RunsToRace.switches(in: defaults, scope: savedAccountScope)
        #else
            return .parse(defaults.data(forKey: Self.medalsKey(savedAccountScope)))
        #endif
    }

    static func preview(
        snapshot: RecoveryEnergyDeviceSnapshot = .initial(),
        bundledCredentials: @escaping @Sendable (ServerWorld) -> ServerWorldCredentials? = { _ in nil }
    ) -> ConnectionSettings {
        let settings = ConnectionSettings(
            defaults: .standard,
            activatesConnectivity: false,
            loadsStoredValues: false,
            // No real keys. The default remains a keyless profile; explicit
            // preview fixtures may inject their own fictional provider.
            bundledCredentials: bundledCredentials
        )
        settings.recoveryEnergySnapshot = snapshot
        return settings
    }

    /// False when an older build has saved a player's own keys without their
    /// tag. Nothing is read or sent until they sign in again, because there is
    /// no name to keep their files under.
    private var namesItsPlayer: Bool { AccountTag.isComplete(readKey: readKey, tag: accountTag) && !signInHasEnded }

    /// Holds one player's own keys, which are never shown. The server may have
    /// ended the sign-in since: then there is no `configuration`.
    var isSignedIn: Bool { AccountTag.isPersonal(persistedReadKey) }

    /// Connected to nothing on purpose, unlike a device that has never been set
    /// up. The Watch hears it from the iPhone.
    var isSignedOut: Bool {
        guard hasPersistedConnectionProfile, persistedReadKey.isEmpty else { return false }
        #if os(watchOS)
            return (watchConnectionOwnership?.profile.iPhoneConfiguration?.connectivityGeneration ?? 0) > 0
        #else
            return persistedConnectivityGeneration > 0
        #endif
    }

    /// The server no longer knows this device's own keys: they were ended
    /// there, or the player signed in on another iPhone. Nothing is deleted.
    /// Every request stops until they sign in again or the app is next
    /// started, in case the server was at fault.
    private func serverRefused(key: String) {
        guard !signInHasEnded, AccountTag.isPersonal(key),
              [persistedReadKey, persistedAppWriteKey, persistedNotificationWriteKey].contains(key) else { return }
        #if os(iOS)
            // The server deleted the account, and its answer was lost.
            if deletionIsUnanswered, forgetDeletedPlayer() { return }
        #endif
        #if os(watchOS)
            if watchConnectionSource == .local { watchSignInHolder.wasRefused = true }
            if changeWatchConnection({ $0.keyWasRefused() }) { return }
        #endif
        signInHasEnded = true
        wardrobe.leave()
        configurationVersion &+= 1
    }

    /// A complete configuration. Production reads are HTTPS-only because the
    /// access key grants access to personal training history.
    var configuration: (url: URL, key: String)? {
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, namesItsPlayer,
              let url = Self.validatedHTTPSURL(from: serverURLString)
        else { return nil }
        return (url, key)
    }

    /// The receipt and device-registration boundary shared with the Watch. It
    /// never falls back to either the read key or the broader app-write key.
    var notificationWriteConfiguration: (url: URL, key: String)? {
        let key = notificationWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, namesItsPlayer,
              let url = Self.validatedHTTPSURL(from: serverURLString)
        else { return nil }
        return (url, key)
    }

    #if os(iOS)
        /// A distinct write configuration for bounded, idempotent Energy XP
        /// attestations. It never falls back to the read credential.
        var writeConfiguration: (url: URL, key: String)? {
            let key = appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, namesItsPlayer,
                  let url = Self.validatedHTTPSURL(from: serverURLString)
            else { return nil }
            return (url, key)
        }

        /// Installed by the phone shell. The handler lives with the spend book,
        /// not with this session delegate, so a Watch rub uses the same journal.
        var lampRelayHandler: (@MainActor (LampRelayRequest) async -> LampRelayReply)?

        /// The Watch's own key (`WatchGrantKeeper`): what travels beside the
        /// connection, who answers the Watch, and who hears of a paired Watch.
        var watchGrantToSend: WatchGrant?
        var watchGrantHandler: (@MainActor (WatchGrantRequest) async -> WatchGrant?)?
        var watchPresenceDidChange: (@MainActor () -> Void)?
    #endif

    #if os(watchOS)
        /// WatchConnectivity is up, which it is not yet when the app opens.
        var phoneCanBeSentTo: (@MainActor () -> Void)?

        /// Where the grant is kept. `watchGrant` is what may be used of it.
        var watchGrantHolder: WatchGrantHolder
        /// What signing in on this Watch gave it (`WatchSignIn`).
        let watchSignInHolder: WatchSignInHolder

        /// The server did not know the Watch's own key for changes, which ends
        /// only with the whole sign-in.
        func ownSignInWasRefused() {
            guard watchConnectionSource == .local else { return }
            serverRefused(key: persistedReadKey)
        }

        /// Uses, or lets go of, what `watchSignInHolder` now has.
        func ownSignInChanged() -> Bool {
            let changed = changeWatchConnection { $0.ownSignInChanged() }
            objectWillChange.send()
            return changed
        }

        /// Not another account and not "never connected": the Watch has not
        /// been unlocked since it restarted.
        var isStoredWatchConnectionLocked: Bool { watchConnectionOwnership?.needsStoredProfileRecovery == true }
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
            notificationWriteKey: notificationWriteKey,
            // A key set since the last save did not come with this tag.
            accountTag: readKey == persistedReadKey ? accountTag : nil,
            appleUserID: appleUserID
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
            notificationWriteKey: notificationWriteKey,
            accountTag: nil,
            appleUserID: nil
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
            notificationWriteKey: notificationWriteKey,
            accountTag: nil,
            appleUserID: nil
        )
    }

    /// The write key is optional for read-only compatibility. On iPhone the
    /// endpoint, both keys and connectivity generation are one device-only item.
    /// A signed-in player's tag has no default here, so no caller can change the
    /// keys and forget whose they are.
    @discardableResult
    func save(
        serverURLString: String,
        readKey: String,
        appWriteKey: String,
        notificationWriteKey: String,
        accountTag: String?,
        appleUserID: String?
    ) -> Bool {
        #if os(watchOS)
            persistenceErrorMessage = "Change your connection in Ironroad Settings on iPhone. Your Watch updates automatically."
            return false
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
        let tag = AccountTag.effective(accountTag, for: key)
        let appleUser = tag == nil ? nil : appleUserID
        guard AccountTag.isComplete(readKey: key, tag: tag) else {
            persistenceErrorMessage = "Sign in again to use this access key."
            return false
        }

        let watchScopeChanged = self.serverURLString != urlString
            || self.readKey != key
            || self.notificationWriteKey != notificationKey
            || persistedServerURLString != urlString
            || persistedReadKey != key
            || persistedNotificationWriteKey != notificationKey
            || self.accountTag != tag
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
        // A signed-in player's new keys leave them the same player, so their
        // Energy stays. Only another account starts again.
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: URL(string: urlString), readKey: key, accountTag: tag)
        let snapshotToPersist = accountScope != scope || savedAccountScope != scope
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
                    connectivityGeneration: nextConnectivityGeneration,
                    accountTag: tag,
                    appleUserID: appleUser
                ))
                profileAccount = Keys.phoneConnectionProfileKeychainAccount
                migrationKey = Keys.phoneConnectionProfileMigrationComplete
            #else
                profileData = try JSONEncoder().encode(WatchNotificationConnectionProfile(
                    serverURL: urlString,
                    readKey: key,
                    notificationWriteKey: notificationKey,
                    connectivityGeneration: nextConnectivityGeneration,
                    accountTag: tag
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
                "The Energy details couldn't be encoded securely. Try again."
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
            || self.appleUserID != appleUser
        if profileChanged {
            #if os(iOS)
                let status = phoneProfileWriter?(profileData) ?? Self.storeData(profileData, account: profileAccount)
            #else
                let status = Self.storeData(profileData, account: profileAccount)
            #endif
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
        publish(readKey: key, accountTag: tag)
        self.appleUserID = appleUser
        self.appWriteKey = writeKey
        self.notificationWriteKey = notificationKey
        defaults.set(urlString, forKey: Keys.serverURL)
        defaults.set(
            nextConnectivityGeneration,
            forKey: Keys.connectivityGeneration
        )
        bodyFigures.set(scopedSnapshotData, BodyFigures.energy)
        persistedServerURLString = urlString
        persistedReadKey = key
        persistedAppWriteKey = writeKey
        persistedNotificationWriteKey = notificationKey
        persistenceErrorMessage = nil
        signInHasEnded = false
        wardrobe.leave(except: wardrobeScope)
        // Whoever comes back finds what they left, if it is still there.
        playersToClear.removeAll { $0 == scope }
        defaults.removeObject(forKey: Keys.deletionAsked)
        if didChange {
            configurationVersion &+= 1
        }
        sendConfigurationToWatch()
        return true
        #endif
    }

    #if os(watchOS)
        /// The same complete transfer seam is used by both WC delivery paths, and the one
        /// place where a Watch keeps what its iPhone sent.
        ///
        /// Whose it is, `WatchConnectionOwnershipModel` answers for all of it at once.
        /// Three things in a message are not asked about there. Sound is the pair's and
        /// no player's: the Watch has no switch for it, and would be left on whatever it
        /// had. A deleted player and the Watch's key each name their own player.
        @discardableResult
        func applyTransferredContext(_ transfer: WatchConnectionTransfer, freshDelivery: Bool = false) -> Bool {
            applySoundPreference(transfer.sound, confirmedCurrentPhone: false)
            let saved = changeWatchConnection { $0.receive(transfer) }
            let accepted = saved || watchConnectionOwnership?.canApplyInventory(from: transfer) == true
            if accepted {
                watchConnectionSyncMessage = nil
                phoneConnectivityNeedsRetry = false
            }
            // A message can be saved and still be about somebody else.
            if watchConnectionOwnership?.isForThisPlayer(transfer) == true {
                if let inventory = transfer.inventory, inventory.isValid, inventory.isNewer(than: inventoryTransfer) {
                    defaults.set(Date(), forKey: Self.inventoryAcceptedKey(ReadRequestIdentity.current(self).scope))
                    storeInventoryTransfer(inventory)
                }
                // These can change with nothing else, and an iPhone with no bag to send still has them.
                if let heart = transfer.heart, heart.isNewer(than: heartReference), let data = heart.data {
                    bodyFigures.set(data, BodyFigures.heart(of: savedAccountScope))
                }
                if let medals = transfer.medals, medals.isNewer(than: medalSwitches) {
                    defaults.set(medals.data, forKey: Self.medalsKey(savedAccountScope))
                }
            }
            if let gone = transfer.deletedPlayer { forgetDeletedPlayer(gone) }
            if freshDelivery { recordSuccessfulPhoneSync(transfer) }
            retryPhoneSyncIfNeeded()
            return accepted
        }

        private func recordSuccessfulPhoneSync(_ transfer: WatchConnectionTransfer) {
            guard transfer.configuration.isUsable,
                  watchConnectionOwnership?.hasPersistedProfile == true,
                  watchConnectionOwnership?.snapshot == transfer.snapshot,
                  watchConnectionOwnership?.profile.iPhoneConfiguration == transfer.configuration,
                  persistedServerURLString == transfer.configuration.serverURL,
                  persistedReadKey == transfer.configuration.readKey else { return }
            defaults.set(Date(), forKey: "watchPhoneSync." + ReadRequestIdentity.current(self).scope)
            phoneSyncRevision &+= 1
            watchConnectionSyncMessage = nil
            phoneConnectivityNeedsRetry = false
        }

        /// Uses the durable latest context immediately; a reachable companion
        /// also supplies a fresh reply. Calls coalesce while a reply is held.
        func requestPhoneConnectionSync() {
            phoneSyncRetryCount = 0
            phoneConnectivityNeedsRetry = false
            performPhoneConnectionSync()
        }

        private func performPhoneConnectionSync() {
            defer { retryPhoneSyncIfNeeded() }
            _ = recoverWatchStorage()
            _ = changeWatchConnection { $0.resumeAutomaticPhoneUpdates() }
            guard let session = connectivitySession else {
                phoneConnectivityNeedsRetry = false
                watchConnectionSyncMessage = "Open Ironroad on your iPhone to sync your settings."
                return
            }
            if let latest = WatchConnectionTransfer.parse(session.receivedApplicationContext) {
                _ = applyTransferredContext(latest)
            }
            takeWatchGrant(WatchGrant.parse(session.receivedApplicationContext))
            guard session.activationState == .activated else {
                watchConnectionSyncMessage = "Waiting for iPhone settings. Sync will retry automatically."
                if session.activationState == .notActivated { session.activate() }
                return
            }
            sendInventoryToPhone()
            guard session.isReachable else {
                watchConnectionSyncMessage = "Open Ironroad on your iPhone. Settings will sync when it is available."
                return
            }
            guard let requestID = beginPhoneSyncRequest() else { return }
            session.sendMessage(["requestConnectionConfiguration": requestID.uuidString],
                replyHandler: Self.makePhoneSyncReplyHandler(for: self, requestID: requestID),
                errorHandler: Self.makePhoneSyncErrorHandler(for: self, requestID: requestID))
        }

        /// This factory is deliberately nonisolated: WCSession invokes its
        /// callbacks on a background queue, including an immediate offline error.
        nonisolated static func makePhoneSyncReplyHandler(for settings: ConnectionSettings,
                                                          requestID: UUID) -> @Sendable ([String: Any]) -> Void {
            { [weak settings] context in
                let transfer = WatchConnectionTransfer.parse(context)
                let grant = WatchGrant.parse(context)
                Task { @MainActor in
                    settings?.finishPhoneSync(requestID, transfer: transfer)
                    settings?.takeWatchGrant(grant)
                    await settings?.requestWatchGrant(.none)
                }
            }
        }

        nonisolated static func makePhoneSyncErrorHandler(for settings: ConnectionSettings,
                                                          requestID: UUID) -> @Sendable (any Error) -> Void {
            { [weak settings] _ in
                Task { @MainActor in settings?.finishPhoneSync(requestID, transfer: nil) }
            }
        }

        func beginPhoneSyncRequest() -> UUID? {
            guard phoneSyncRequestID == nil else { return nil }
            let requestID = UUID()
            phoneSyncRequestID = requestID
            isRequestingPhoneConnection = true
            watchConnectionSyncMessage = nil
            phoneSyncTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                self?.finishPhoneSync(requestID, transfer: nil)
            }
            return requestID
        }

        func finishPhoneSync(_ requestID: UUID, transfer: WatchConnectionTransfer?) {
            guard phoneSyncRequestID == requestID else { return }
            phoneSyncRequestID = nil
            phoneSyncTimeout?.cancel()
            phoneSyncTimeout = nil
            isRequestingPhoneConnection = false
            guard let transfer else {
                phoneConnectivityNeedsRetry = true
                watchConnectionSyncMessage = "iPhone settings are not available yet. Sync will retry automatically."
                retryPhoneSyncIfNeeded()
                return
            }
            phoneConnectivityNeedsRetry = false
            // A response for this still-current request proves which paired
            // installation owns global Sound, even if its account profile
            // cannot yet replace the Watch's stored credentials.
            applySoundPreference(transfer.sound, confirmedCurrentPhone: true)
            if recoverWatchStorage(allowFreshRepair: true) {
                _ = applyTransferredContext(transfer, freshDelivery: true)
            } else if watchStorageCanBeRepaired {
                if changeWatchConnection({ $0.repairFromCurrentPhone(transfer) }) {
                    recordSuccessfulPhoneSync(transfer)
                }
            }
            retryPhoneSyncIfNeeded()
        }

        func phoneConnectivityActivationFailed() {
            phoneConnectivityNeedsRetry = true
            watchConnectionSyncMessage = "Waiting for iPhone settings. Sync will retry automatically."
            retryPhoneSyncIfNeeded()
        }

        private func retryPhoneSyncIfNeeded() {
            guard persistenceErrorMessage != nil || phoneConnectivityNeedsRetry else {
                phoneSyncRetry?.cancel()
                phoneSyncRetry = nil
                phoneSyncRetryCount = 0
                return
            }
            guard phoneSyncRetry == nil, phoneSyncRetryCount < 3 else { return }
            phoneSyncRetryCount += 1
            let delay = phoneSyncRetryDelay
            phoneSyncRetry = Task { [weak self] in
                try? await delay()
                guard !Task.isCancelled, let self else { return }
                self.phoneSyncRetry = nil
                self.performPhoneConnectionSync()
            }
        }

        private var watchStorageCanBeRepaired = false

        /// A locked Keychain is never treated as empty. A successful reread
        /// restores the persisted generation before any queued transfer applies.
        @discardableResult
        private func recoverWatchStorage(allowFreshRepair: Bool = false) -> Bool {
            watchStorageCanBeRepaired = false
            guard watchConnectionOwnership?.needsStoredProfileRecovery == true else { return true }
            switch watchProfileLoader(!defaults.bool(forKey: Keys.watchConnectionProfileMigrationComplete)) {
            case .found(let data):
                if let profile = try? JSONDecoder().decode(WatchNotificationConnectionProfile.self, from: data), profile.isValid {
                    let scoped = bodyFigures.data(BodyFigures.energy).flatMap {
                        try? JSONDecoder().decode(ScopedRecoveryEnergySnapshot.self, from: $0)
                    }
                    let snapshot = scoped.flatMap {
                        $0.schemaVersion == ScopedRecoveryEnergySnapshot.currentSchemaVersion
                            && $0.connectivityGeneration == profile.connectivityGeneration
                            ? (try? $0.snapshot.validated()) : nil
                    } ?? .initial()
                    return changeWatchConnection { $0.restoreStoredProfile(profile, snapshot: snapshot) }
                }
                watchStorageCanBeRepaired = allowFreshRepair
            case .missing:
                watchStorageCanBeRepaired = allowFreshRepair
            case .unavailable(let status):
                watchStorageCanBeRepaired = allowFreshRepair && status == errSecDecode
            }
            return false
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
            let firstCommit = (!previouslyPersisted || !hasPersistedConnectionProfile) && ownership.hasPersistedProfile
            hasPersistedConnectionProfile = ownership.hasPersistedProfile
            appWriteKey = ""
            if activeChanged || firstCommit {
                serverURLString = profile.serverURL
                publish(readKey: profile.readKey, accountTag: profile.accountTag)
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
                // The scoped snapshot follows the same committed generation.
                let scoped = ScopedRecoveryEnergySnapshot(connectivityGeneration: profile.connectivityGeneration,
                                                          snapshot: ownership.snapshot)
                if let data = try? JSONEncoder().encode(scoped) {
                    bodyFigures.set(data, BodyFigures.energy)
                }
                recoveryEnergySnapshot = ownership.snapshot
            }
            let isSomebodyElse = (activeChanged || firstCommit) && followPlayer()
            if activeChanged {
                signInHasEnded = false
                configurationVersion &+= 1
            }
            if activeChanged || firstCommit { wardrobe.leave(except: wardrobeScope) }
            if isSomebodyElse { clearLeftPlayers() }
            letGoOfEndedSignIn()
            return true
        }

        /// A sign-in that the server has ended is tried again at the next start. Once the
        /// Watch follows an iPhone that somebody else plays on it must not be, or the two
        /// players would take the Watch from each other at every start.
        private func letGoOfEndedSignIn() {
            guard watchConnectionSource == .iPhone, watchSignInHolder.wasRefused, !persistedReadKey.isEmpty,
                  let own = watchSignInHolder.current, own.connection.player != savedAccountScope else { return }
            _ = watchSignInHolder.keep(nil)
        }

        /// Whether the workout in hand on the iPhone is this player's, so that the Watch may
        /// help with it. With no sign-in of its own the Watch helps whoever plays there.
        ///
        /// Apple brings those over a road of their own, so they carry a mark
        /// (`BesideState.player`). It is missing when the Watch is only asked, from an
        /// older app, and from an iPhone that is signed out. Then the workout belongs to
        /// whoever that iPhone last said it was connected as.
        func phoneIsThisPlayers(saying mark: String? = nil) -> Bool {
            guard watchSignInHolder.usable != nil else { return true }
            guard let whose = mark ?? watchConnectionOwnership?.phonePlayer.map(BesideState.mark(of:)) else { return true }
            return whose == BesideState.mark(of: savedAccountScope)
        }

        /// Connected as somebody else, and so left alone by this Watch.
        var phoneIsSomebodyElses: Bool { canUsePhoneConnection && !phoneIsThisPlayers() }

        /// Notes who plays here now. True when a sign-in names somebody other than
        /// whoever played here last on that server, who then makes way for them. A
        /// connection with the shared keys names nobody new.
        private func followPlayer() -> Bool {
            let scope = savedAccountScope
            guard scope != RecoveryEnergyScopeIdentity.unconfigured else { return false }
            let server = RecoveryEnergyScopeIdentity.server(of: scope), last = lastPlayers[server]
            guard last != scope else { return false }
            let left = isSignedIn ? last : nil
            if let left { startClean(after: [left]) }
            playersToClear.removeAll { $0 == scope }
            lastPlayers[server] = scope
            return left != nil
        }

        private var lastPlayers: [String: String] {
            get { defaults.dictionary(forKey: Keys.lastPlayers) as? [String: String] ?? [:] }
            set { defaults.set(newValue, forKey: Keys.lastPlayers) }
        }

        /// The iPhone goes on saying it, and it is done once: a player who is no
        /// longer the last one here has been cleared already.
        private func forgetDeletedPlayer(_ scope: String) {
            let server = RecoveryEnergyScopeIdentity.server(of: scope)
            guard lastPlayers[server] == scope else { return }
            if watchSignInHolder.current?.connection.player == scope {
                guard watchSignInHolder.keep(nil) else { return }
                _ = ownSignInChanged()
            }
            guard savedAccountScope != scope else { return }
            lastPlayers[server] = nil
            defaults.set(scope, forKey: Keys.deletedPlayer)
            startClean(after: [scope])
            stopSendingTrialRecord()
            clearLeftPlayers(isDeletion: true)
        }
    #endif

    // MARK: - A different person on the same device

    /// Players who have made way for somebody else here, whose files and
    /// settings go. The list outlives the clearing: a page that was still
    /// saving can put something back, so the next launch clears once more.
    private var playersToClear: [String] {
        get { defaults.stringArray(forKey: Keys.playersToClear) ?? [] }
        set { if newValue != playersToClear { defaults.set(newValue, forKey: Keys.playersToClear) } }
    }

    /// The server is to know this device by a new name before it registers for
    /// notifications again.
    var newPlayerNeedsInstallation: Bool {
        get { defaults.bool(forKey: Keys.newPlayerNeedsInstallation) }
        set { defaults.set(newValue, forKey: Keys.newPlayerNeedsInstallation) }
    }

    /// Notes who is leaving, before anything of theirs goes. What it returns
    /// takes that back, if the connection could not be changed after all.
    @discardableResult
    private func startClean(after players: [String]) -> () -> Void {
        let (toClear, needsInstallation, welcome) = (playersToClear, newPlayerNeedsInstallation,
                                                     defaults.object(forKey: FirstRunLaunchPolicy.completedKey))
        playersToClear = Set(toClear + players).sorted()
        newPlayerNeedsInstallation = true
        #if os(iOS)
            defaults.set(FirstRunLaunchPolicy.owedToNewPlayer, forKey: FirstRunLaunchPolicy.completedKey)
        #endif
        return { [self] in
            playersToClear = toClear
            newPlayerNeedsInstallation = needsInstallation
            defaults.set(welcome, forKey: FirstRunLaunchPolicy.completedKey)
        }
    }

    /// A Watch has nowhere to ask first, so it keeps what a player has not sent,
    /// unless their account is deleted: then there is nobody to send it for.
    /// Two things go only with a deleted account, here and once more at the next
    /// launch: what names nobody, and the key that an iPhone and an iPad share.
    private func clearLeftPlayers(isLaunch: Bool = false, isDeletion: Bool = false) {
        guard !playersToClear.isEmpty else { return }
        if !isLaunch {
            // These are kept for whoever plays here, and by now that is somebody new.
            defaults.removeObject(forKey: PlayerTraces.anyPlayersWalk)
            URLCache.shared.removeAllCachedResponses()
        }
        let traces = PlayerTraces(folder: playersFolder, defaults: defaults), deleted = defaults.string(forKey: Keys.deletedPlayer)
        for scope in playersToClear where scope != savedAccountScope {
            wardrobe.retire(scope)
            let isDeleted = scope == deleted
            let isClear = traces.clear(scope, keepingUnsent: Self.isWatch && !isDeleted,
                                       withUnnamed: isDeleted && (isDeletion || isLaunch))
            #if os(iOS)
                // iCloud takes it off their other devices as well, so it stays for a player who only makes way.
                if isDeleted { nearbyKeys.delete(scope) }
                if isDeleted { nearbyWatchKey.delete(scope) }
            #elseif os(watchOS)
                // The Watch's own copy, which iCloud does not know of. The iPhone hands it over again.
                nearbyWatchKey.keys.delete(scope)
            #endif
            if isClear, isLaunch { playersToClear.removeAll { $0 == scope } }
        }
        bodyFigures.readAgain()
    }

    /// The app's own folder goes with the app's own settings. Any others are a
    /// test's or a review's and have a folder to themselves, or what one of them
    /// left there would be read by the next.
    private static func folder(beside defaults: UserDefaults) -> URL {
        guard defaults !== UserDefaults.standard else { return PlayerTraces.folder }
        let place = "playersFolder"
        let name = defaults.string(forKey: place) ?? UUID().uuidString
        defaults.set(name, forKey: place)
        return FileManager.default.temporaryDirectory.appendingPathComponent("Ironroad-" + name, isDirectory: true)
    }

    #if os(watchOS)
        nonisolated private static let isWatch = true
    #else
        nonisolated private static let isWatch = false
    #endif

    /// The paired phone owns this app-wide choice. No account configuration,
    /// notification registration or Energy revision changes for a sound toggle.
    func setSoundsEnabled(_ enabled: Bool) {
        guard soundPreferences.setEnabled(enabled) else { return }
        soundsEnabled = soundPreferences.isEnabled
        sendConfigurationToWatch()
    }

    #if os(watchOS)
        private func applySoundPreference(_ preference: AppSoundPreferenceTransfer?, confirmedCurrentPhone: Bool) {
            guard let preference,
                  soundPreferences.receive(preference, confirmedCurrentPhone: confirmedCurrentPhone) else { return }
            soundsEnabled = soundPreferences.isEnabled
        }
    #endif

    func sendConfigurationToWatch() {
        #if os(iOS)
            guard let session = connectivitySession, var context = savedWatchApplicationContext else { return }
            let nearby = nearbyWatchKey.toHand(savedAccountScope)
            context.merge(nearby) { _, new in new }
            do {
                try session.updateApplicationContext(context)
                if session.isPaired, session.isWatchAppInstalled, let key = nearby[NearbyWatchKey.contextKey] as? Data {
                    handedNearbyKey = key
                    nearbyWatchKey.wasHanded(savedAccountScope)
                }
            } catch {
                // The latest context is sent again when the session activates.
                // Phone reads remain usable even when no watch is paired.
            }
            if session.isReachable {
                // Application context is the durable latest-state channel;
                // this message makes a running watch update immediately.
                session.sendMessage(context, replyHandler: nil, errorHandler: nil)
            }
        #endif
    }

    #if os(iOS)
        /// When the app comes to the front.
        func sendNearbyKeyToWatch() {
            guard connectivitySession != nil, let key = nearbyWatchKey.toHand(savedAccountScope)[NearbyWatchKey.contextKey] as? Data,
                  key != handedNearbyKey else { return }
            sendConfigurationToWatch()
        }
    #endif

    /// Transport reads committed fields, never an in-progress Settings draft.
    /// An unreadable phone profile must not revoke a still-usable Watch profile,
    /// nor one that has lost its player's tag.
    var savedWatchApplicationContext: [String: Any]? {
        guard hasPersistedConnectionProfile || persistenceErrorMessage == nil,
              AccountTag.isComplete(readKey: persistedReadKey, tag: accountTag) else { return nil }
        var context = Self.watchApplicationContext(serverURL: persistedServerURLString,
            readKey: persistedReadKey, notificationWriteKey: persistedNotificationWriteKey,
            connectivityGeneration: persistedConnectivityGeneration,
            recoveryEnergySnapshot: recoveryEnergySnapshot, accountTag: accountTag)
        let inventory = inventoryTransfer(forKey: "ironroad.inventoryArrangement." + savedAccountScope)
        if let data = try? JSONEncoder().encode(inventory) {
            context["inventoryArrangement"] = data
        }
        if let sound = soundPreferences.transfer, let data = try? JSONEncoder().encode(sound) {
            context["appSoundPreference"] = data
        }
        if let gone = defaults.string(forKey: Keys.deletedPlayer) { context[Keys.contextDeletedPlayer] = gone }
        if let heart = heartReference?.data { context[WatchHeartReference.contextKey] = heart }
        if let medals = medalSwitches?.data { context[WatchMedalSwitches.contextKey] = medals }
        #if os(iOS)
            if let grant = watchGrantToSend, grant.scope == savedAccountScope {
                context.merge(grant.message) { _, new in new }
            }
        #endif
        return context
    }

    /// A pure test seam for the connection's part of the latest-state transfer.
    /// The argument list intentionally makes app-write keys and APNs tokens
    /// unrepresentable. The Watch's own key is neither: it travels beside this,
    /// as `WatchGrant`, which holds no other kind of key.
    nonisolated static func watchApplicationContext(
        serverURL: String,
        readKey: String,
        notificationWriteKey: String,
        connectivityGeneration: Int64,
        recoveryEnergySnapshot: RecoveryEnergyDeviceSnapshot,
        accountTag: String? = nil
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
        if let accountTag { context[Keys.contextAccountTag] = accountTag }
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
            if profile.isSignedOut {
                return profile.schemaVersion == PhoneConnectionProfile.currentSchemaVersion && profile.connectivityGeneration >= 0
            }
            return profile.schemaVersion == PhoneConnectionProfile.currentSchemaVersion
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

    static func loadDataResult(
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

    static func storeData(_ data: Data, account: String) -> OSStatus {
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

extension ConnectionSettings: BesideWire {
    func listen(_ heard: @escaping @MainActor (Data) -> Void) { besideHeard = heard }

    func tell(_ data: Data) async throws {
        guard let session = connectivitySession, session.activationState == .activated, session.isReachable else { throw WCError(.notReachable) }
        try await withCheckedThrowingContinuation { (went: CheckedContinuation<Void, any Error>) in
            Self.send(data, by: session, went)
        }
    }

    /// Apple answers on a queue of its own.
    nonisolated private static func send(_ data: Data, by session: WCSession, _ went: CheckedContinuation<Void, any Error>) {
        session.sendMessageData(data, replyHandler: { _ in went.resume() }, errorHandler: { went.resume(throwing: $0) })
    }
}

extension ConnectionSettings: WCSessionDelegate {
    /// Only a workout in hand is told as bare data.
    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void) {
        replyHandler(Data())
        Task { @MainActor [weak self] in self?.besideHeard?(messageData) }
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard error == nil, activationState == .activated else {
            #if os(watchOS)
                Task { @MainActor [weak self] in self?.phoneConnectivityActivationFailed() }
            #endif
            return
        }

        #if os(iOS)
            Task { @MainActor [weak self] in
                self?.sendConfigurationToWatch()
                self?.watchPresenceDidChange?()
            }
        #else
            let reachable = session.isReachable
            Task { @MainActor [weak self] in
                self?.isPhoneReachable = reachable
                self?.requestPhoneConnectionSync()
                self?.phoneCanBeSentTo?()
            }
        #endif
    }

    /// What a file says it is, on its way from the Watch.
    nonisolated static let trialRecordKey = "trialRecord"

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        receive(applicationContext: applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(applicationContext: message)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        #if os(iOS)
            let reply = WatchConfigurationReply(replyHandler)
            if let lampRequest = LampRelayRequest.decode(message: message) {
                Task { @MainActor [weak self] in
                    guard let handler = self?.lampRelayHandler else {
                        reply.send(LampRelayReply.notAccepted(.phoneNotReady).message)
                        return
                    }
                    reply.send(await handler(lampRequest).message)
                }
                return
            }
            if let grantRequest = WatchGrantRequest.decode(message: message) {
                Task { @MainActor [weak self] in
                    reply.send(await self?.watchGrantHandler?(grantRequest)?.message ?? [:])
                }
                return
            }
            if message.count == 1, let data = message["equipmentDiscoveryAction"] as? Data {
                Task { @MainActor [weak self] in
                    guard let self,
                          let envelope = try? JSONDecoder().decode(EquipmentDiscoveryRelayRequest.self, from: data),
                          envelope.isValid(expectedScope: ReadRequestIdentity.current(self).scope),
                          let read = self.configuration,
                          let write = self.writeConfiguration,
                          read.url == write.url else {
                        reply.send(["error": "connectionChanged"])
                        return
                    }
                    let configurationVersion = self.configurationVersion
                    do {
                        let find = try await EquipmentDiscoveryClient(baseURL: read.url, readKey: read.key,
                            appWriteKey: write.key).action(id: envelope.findID, request: envelope.action)
                        guard envelope.readScope == ReadRequestIdentity.current(self).scope,
                              configurationVersion == self.configurationVersion,
                              read.url == self.configuration?.url,
                              write.url == self.writeConfiguration?.url,
                              write.key == self.writeConfiguration?.key,
                              let result = try? APIJSONCoding.encode(find) else {
                            reply.send(["error": "connectionChanged"])
                            return
                        }
                        EquipmentDiscoveryChangeSignal.shared.publish(.init(findID: find.id,
                            scope: envelope.readScope, configurationVersion: configurationVersion))
                        reply.send(["equipmentDiscoveryResult": result])
                    } catch {
                        let result = error as? EquipmentDiscoveryClientError
                        reply.send(["error": result?.relayCode ?? "transport"])
                    }
                }
                return
            }
            guard message.count == 1,
                  let requestID = message["requestConnectionConfiguration"] as? String,
                  UUID(uuidString: requestID) != nil else { reply.send([:]); return }
            Task { @MainActor [weak self] in
                guard let self, let context = self.savedWatchApplicationContext else { reply.send([:]); return }
                self.sendConfigurationToWatch()
                reply.send(context)
            }
        #else
            replyHandler([:])
        #endif
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isPhoneReachable = reachable
            guard reachable else { return }
            #if os(iOS)
                self?.sendConfigurationToWatch()
            #else
                self?.requestPhoneConnectionSync()
            #endif
        }
    }

    private nonisolated func receive(applicationContext: [String: Any]) {
        #if os(iOS)
            guard applicationContext.count == 1,
                  let data = applicationContext["watchInventoryArrangement"] as? Data,
                  let transfer = try? JSONDecoder().decode(InventoryArrangementWatchTransfer.self, from: data),
                  transfer.isValid else { return }
            Task { @MainActor [weak self] in self?.applyInventoryTransferFromWatch(transfer) }
        #elseif os(watchOS)
            let transfer = WatchConnectionTransfer.parse(applicationContext)
            // Read by itself: a message without a usable connection may carry it.
            let grant = WatchGrant.parse(applicationContext)
            let nearby = NearbyWatchKey.Handed(applicationContext)
            guard transfer != nil || grant != nil || nearby != nil else { return }

            Task { @MainActor [weak self] in
                if let transfer { self?.applyTransferredContext(transfer, freshDelivery: true) }
                self?.takeWatchGrant(grant)
                // Somebody else's iPhone has nothing to give this Watch's player.
                if let self, let nearby, nearby.player == BesideState.mark(of: savedAccountScope) { NearbyKeys.keep(nearby.key, savedAccountScope) }
            }
        #endif
    }

    #if os(watchOS)
        nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?) {
            guard error != nil, fileTransfer.file.metadata?[Self.trialRecordKey] != nil else { return }
            WatchTrialRecordSending.forget(fileTransfer.file.fileURL)
        }
    #endif

    #if os(iOS)
        /// The file is gone as soon as this returns.
        nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
            guard Self.takesTrialRecord(file.metadata, deletedPlayer: UserDefaults.standard.string(forKey: Keys.deletedPlayer)) else { return }
            TrialRecordFile.keep(fromTheWatch: file.fileURL)
        }

        /// One that the Watch sent before its player's account was deleted may
        /// arrive after. A Watch with an older app does not say whose it is.
        nonisolated static func takesTrialRecord(_ metadata: [String: Any]?, deletedPlayer: String?) -> Bool {
            guard let sender = metadata?[trialRecordKey] else { return false }
            guard let mark = sender as? String, let deletedPlayer else { return true }
            return mark != BesideState.mark(of: deletedPlayer)
        }

        nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

        nonisolated func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }

        /// Paired, unpaired, or Ironroad put on the Watch or taken off it.
        nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
            Task { @MainActor [weak self] in self?.watchPresenceDidChange?() }
        }
    #endif
}

// MARK: - Remembered worlds

/// Picking a server by name instead of typing an address, with each world's
/// credentials remembered so the second visit costs a tap.
///
/// Deliberately a layer *over* the active profile rather than a replacement
/// for it: `save(serverURLString:readKey:appWriteKey:notificationWriteKey:accountTag:appleUserID:)`
/// remains the only thing that changes what the app is connected to, and the
/// watch still receives only that. This store is a convenience cache, and if
/// it is empty, unreadable or wrong, the app connects exactly as before.
extension ConnectionSettings {
    /// Everything remembered, keyed by world id. Empty until something is
    /// saved, and empty rather than throwing if the Keychain refuses.
    public func rememberedWorlds() -> [String: ServerWorldCredentials] {
        load([String: ServerWorldCredentials].self, account: Keys.serverWorldsKeychainAccount) ?? [:]
    }

    private func load<Value: Decodable>(_ type: Value.Type, account: String) -> Value? {
        let data = if let keychainItems { keychainItems.load(account) }
            else if remembersWorldsDurably { Self.loadData(account: account) }
            else { transientItems[account] }
        return data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func store(_ value: some Encodable, account: String) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        if let keychainItems { return keychainItems.store(data, account) == errSecSuccess }
        guard remembersWorldsDurably else {
            transientItems[account] = data
            return true
        }
        return Self.storeData(data, account: account) == errSecSuccess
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

    /// Forget one world, under the ids it used to have too. Used when a world's
    /// credentials are known to be stale, and by the tests.
    @discardableResult
    public func forget(world: ServerWorld) -> Bool {
        let all = rememberedWorlds()
        let kept = all.filter { !([world.id] + world.legacyStorageIDs).contains($0.key) }
        return kept.count == all.count || write(kept)
    }

    private func write(_ all: [String: ServerWorldCredentials]) -> Bool {
        store(all, account: Keys.serverWorldsKeychainAccount)
    }

    /// The keys inside this build, until somebody signs in to that world. From
    /// then on they would open it to whoever holds the phone.
    private func usableBundledCredentials(_ world: ServerWorld) -> ServerWorldCredentials? {
        guard let bundled = bundledCredentials(world), lastSignedInTag(world) == nil else { return nil }
        return bundled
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
        if let bundled = usableBundledCredentials(world) { return bundled }
        return ServerWorldCredentials(
            urlString: world.defaultURLString,
            readKey: "",
            appWriteKey: "",
            notificationWriteKey: ""
        )
    }

    /// Matches the same credential provider that fills a selected world's
    /// fields, including isolated preview profiles that carry no real keys.
    var availableBundledWorlds: [ServerWorld] {
        ServerWorld.all.filter { usableBundledCredentials($0) != nil }
    }

    /// Connects a phone that has never been configured to the real server,
    /// using the keys inside this build. Answers whether it did.
    ///
    /// Deliberately narrow. It refuses if anything at all is already
    /// configured, so it can never replace credentials someone chose, or if the
    /// player signed out, and it is a no-op on a build that carries no stored keys.
    @discardableResult
    public func connectToDefaultWorldIfUnconfigured() -> Bool {
        guard configuration == nil, !isSignedOut,
              serverURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              readKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let bundled = usableBundledCredentials(.production)
        else { return false }

        return save(
            serverURLString: bundled.urlString,
            readKey: bundled.readKey,
            appWriteKey: bundled.appWriteKey,
            notificationWriteKey: bundled.notificationWriteKey,
            accountTag: bundled.accountTag,
            appleUserID: bundled.appleUserID
        )
    }

    /// The same keys with the tag and Apple identifier they first came with,
    /// from the connection in use or a remembered one. A setup code carries no
    /// Apple identifier and a text field carries neither. A key typed over
    /// another matches nothing, so it can never take that player's tag.
    func completing(_ credentials: ServerWorldCredentials) -> ServerWorldCredentials {
        let current = ServerWorldCredentials(urlString: serverURLString, readKey: readKey, appWriteKey: appWriteKey,
            notificationWriteKey: notificationWriteKey, accountTag: accountTag, appleUserID: appleUserID)
        guard let known = ([current] + rememberedWorlds().values).first(where: {
            $0.accountTag != nil && $0.urlString == credentials.urlString && $0.readKey == credentials.readKey
        }) else { return credentials }
        var completed = credentials
        completed.accountTag = known.accountTag
        completed.appleUserID = known.appleUserID
        return completed
    }
}

// MARK: Signing in with Apple

#if os(iOS)
extension ConnectionSettings {
    /// The tag of the last player to sign in to a world, kept after they sign
    /// out so that the same person is known when they come back.
    func lastSignedInTag(_ world: ServerWorld) -> String? {
        load([String: String].self, account: Keys.signedInPlayersKeychainAccount)?[world.id]
    }

    /// Nobody's connection would be lost by signing in.
    var isUnconnected: Bool { persistedReadKey.isEmpty }

    /// A connection was saved here and cannot be read, before the first unlock
    /// after a restart for one. That is not a new install.
    var isConnectionUnreadable: Bool { isUnconnected && persistenceErrorMessage != nil }

    /// Whether these keys belong to whoever this phone is connected as now, so
    /// that a sign-in only replaces their keys and never their game.
    func isSamePlayer(_ keys: SignInKeys, in world: ServerWorld) -> Bool {
        savedAccountScope == RecoveryEnergyScopeIdentity.make(
            baseURL: URL(string: world.defaultURLString), readKey: keys.readKey, accountTag: keys.accountTag)
    }

    /// Whoever played here on that server before these keys' player: connected
    /// now, or the last to have signed in. Their things make way for a sign-in,
    /// and for nothing else: a setup code or another server leaves them be.
    private func players(leavingFor keys: SignInKeys, in world: ServerWorld) -> [String] {
        let url = URL(string: world.defaultURLString)
        // Any personal key does. The tag is what names a player.
        let last = lastSignedInTag(world).map { RecoveryEnergyScopeIdentity.make(baseURL: url, readKey: keys.readKey, accountTag: $0) }
        let current = ServerWorld.world(matching: persistedServerURLString) == world ? savedAccountScope : nil
        let next = RecoveryEnergyScopeIdentity.make(baseURL: url, readKey: keys.readKey, accountTag: keys.accountTag)
        return Set([last, current].compactMap { $0 }).subtracting([next, RecoveryEnergyScopeIdentity.unconfigured]).sorted()
    }

    /// Whether signing in would lose something the last player has not sent.
    func losesUnsent(signingIn keys: SignInKeys, to world: ServerWorld) -> Bool {
        let traces = PlayerTraces(folder: playersFolder, defaults: defaults)
        return players(leavingFor: keys, in: world).contains { traces.holdsUnsent($0) }
    }

    /// Connects this phone as a player the server has let in, and forgets every
    /// shared key it held for that server. A different person starts clean.
    func signIn(_ keys: SignInKeys, appleUserID: String, to world: ServerWorld) -> Bool {
        // The server ends a player's old sign-in itself, but not somebody else's.
        let replaced = isSignedIn && ServerWorld.world(matching: persistedServerURLString) == world && !isSamePlayer(keys, in: world)
            ? OwedSignOut(address: world.defaultURLString, appWriteKey: persistedAppWriteKey, reason: .player) : nil
        // Trying another server must leave the way back to this one.
        if let left = ServerWorld.world(matching: persistedServerURLString), left != world, !isUnconnected, remembered(world: left) == nil {
            remember(ServerWorldCredentials(urlString: persistedServerURLString, readKey: persistedReadKey,
                appWriteKey: persistedAppWriteKey, notificationWriteKey: persistedNotificationWriteKey,
                accountTag: accountTag, appleUserID: self.appleUserID), for: left)
        }
        // Noted before the connection changes, so that a crash between the two
        // leaves the clearing to the next launch.
        let leaving = players(leavingFor: keys, in: world)
        let undo: () -> Void = leaving.isEmpty ? {} : startClean(after: leaving)
        guard save(serverURLString: world.defaultURLString, readKey: keys.readKey, appWriteKey: keys.appWriteKey,
                   notificationWriteKey: keys.notificationWriteKey, accountTag: keys.accountTag, appleUserID: appleUserID)
        else {
            undo()
            return false
        }
        clearLeftPlayers()
        if let replaced { owe(replaced) }
        var players = load([String: String].self, account: Keys.signedInPlayersKeychainAccount) ?? [:]
        players[world.id] = keys.accountTag
        _ = store(players, account: Keys.signedInPlayersKeychainAccount)
        var worlds = rememberedWorlds()
        for old in world.legacyStorageIDs { worlds[old] = nil }
        worlds[world.id] = ServerWorldCredentials(urlString: world.defaultURLString, readKey: keys.readKey,
            appWriteKey: keys.appWriteKey, notificationWriteKey: keys.notificationWriteKey,
            accountTag: keys.accountTag, appleUserID: appleUserID)
        _ = write(worlds)
        return true
    }

    /// Leaves this phone connected to nothing, and notes what the server still
    /// has to be told. The player's files stay, under their own name, for when
    /// they come back. The Watch and the widget follow the empty connection.
    func signOut(because reason: OwedSignOut.Reason) -> Bool {
        guard isSignedIn, persistedConnectivityGeneration < Int64.max else { return false }
        let world = ServerWorld.world(matching: persistedServerURLString)
        // First, because after this the phone no longer has the key.
        let owed = OwedSignOut(address: world?.defaultURLString ?? persistedServerURLString,
                               appWriteKey: persistedAppWriteKey, reason: reason)
        guard owe(owed) else {
            persistenceErrorMessage = "Your sign-out couldn't be saved. Try again."
            return false
        }
        guard disconnect() else {
            settle(owed)
            return false
        }
        return true
    }

    /// The server was asked to delete this player's account, and has not said
    /// whether it did.
    var deletionIsUnanswered: Bool {
        get { defaults.string(forKey: Keys.deletionAsked) == savedAccountScope }
        set {
            if newValue { defaults.set(savedAccountScope, forKey: Keys.deletionAsked) } else { defaults.removeObject(forKey: Keys.deletionAsked) }
        }
    }

    /// The player's account is no more, so nothing of them stays on this phone or
    /// its Watch, and the server has no sign-out left to hear about.
    func forgetDeletedPlayer() -> Bool {
        guard isSignedIn, persistedConnectivityGeneration < Int64.max else { return false }
        let player = savedAccountScope, world = ServerWorld.world(matching: persistedServerURLString)
        let told = defaults.string(forKey: Keys.deletedPlayer)
        let undo = startClean(after: [player])
        defaults.set(player, forKey: Keys.deletedPlayer)
        guard disconnect() else {
            undo()
            defaults.set(told, forKey: Keys.deletedPlayer)
            return false
        }
        if let world {
            // Nobody's. With no entry at all, the keys inside a developer's build
            // would open the server to whoever holds the phone.
            var players = load([String: String].self, account: Keys.signedInPlayersKeychainAccount) ?? [:]
            players[world.id] = ""
            _ = store(players, account: Keys.signedInPlayersKeychainAccount)
        }
        clearLeftPlayers(isDeletion: true)
        return true
    }

    /// Leaves this phone, its Watch and the widget connected to nothing.
    private func disconnect() -> Bool {
        let world = ServerWorld.world(matching: persistedServerURLString)
        let generation = persistedConnectivityGeneration + 1
        let energy = RecoveryEnergyDeviceSnapshot.initial()
        guard let profile = try? JSONEncoder().encode(PhoneConnectionProfile(serverURL: "", readKey: "", appWriteKey: "",
                  notificationWriteKey: "", connectivityGeneration: generation)),
              let scopedEnergy = try? JSONEncoder().encode(ScopedRecoveryEnergySnapshot(
                  connectivityGeneration: generation, snapshot: energy)) else { return false }
        let status = phoneProfileWriter?(profile)
            ?? Self.storeData(profile, account: Keys.phoneConnectionProfileKeychainAccount)
        guard status == errSecSuccess else {
            persistenceErrorMessage = Self.keychainErrorMessage(for: status)
            return false
        }
        wardrobe.leave()
        if let world { forget(world: world) }
        defaults.removeObject(forKey: Keys.deletionAsked)

        hasPersistedConnectionProfile = true
        persistedConnectivityGeneration = generation
        persistedServerURLString = ""
        persistedReadKey = ""
        persistedAppWriteKey = ""
        persistedNotificationWriteKey = ""
        recoveryEnergySnapshot = energy
        serverURLString = ""
        publish(readKey: "", accountTag: nil)
        appleUserID = nil
        appWriteKey = ""
        notificationWriteKey = ""
        signInHasEnded = false
        defaults.set("", forKey: Keys.serverURL)
        defaults.set(generation, forKey: Keys.connectivityGeneration)
        bodyFigures.set(scopedEnergy, BodyFigures.energy)
        persistenceErrorMessage = nil
        configurationVersion &+= 1
        sendConfigurationToWatch()
        return true
    }

    /// Sign-outs the server has not answered yet, oldest first.
    var owedSignOuts: [OwedSignOut] {
        load([OwedSignOut].self, account: Keys.owedSignOutsKeychainAccount) ?? []
    }

    @discardableResult
    func owe(_ signOut: OwedSignOut) -> Bool {
        store(owedSignOuts + [signOut], account: Keys.owedSignOutsKeychainAccount)
    }

    func settle(_ signOut: OwedSignOut) {
        _ = store(owedSignOuts.filter { $0 != signOut }, account: Keys.owedSignOutsKeychainAccount)
    }
}
#else
extension ConnectionSettings {
    /// A Watch's own sign-in is kept apart (`WatchSignInHolder`).
    private func lastSignedInTag(_ world: ServerWorld) -> String? { nil }
}
#endif
