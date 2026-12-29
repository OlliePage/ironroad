import Foundation
import Security

enum NotificationInstallationError: Error, LocalizedError, Equatable {
    case keychainUnavailable(status: OSStatus)
    case corruptState
    case invalidToken
    case invalidRevision

    var errorDescription: String? {
        switch self {
        case .keychainUnavailable(let status) where status == errSecInteractionNotAllowed:
            "Notification registration is protected until this device is unlocked."
        case .keychainUnavailable(let status) where status == errSecMissingEntitlement:
            "This app build does not have access to its notification Keychain item."
        case .keychainUnavailable(let status):
            "Notification registration couldn't use the Keychain (error \(status))."
        case .corruptState:
            "The saved notification registration couldn't be read securely."
        case .invalidToken:
            "Apple returned an invalid notification token."
        case .invalidRevision:
            "The saved notification registration revision is invalid."
        }
    }
}

protocol NotificationInstallationStorage: Sendable {
    func load(account: String) async throws -> Data?
    func store(_ data: Data, account: String) async throws
}

struct KeychainNotificationInstallationStorage: NotificationInstallationStorage {
    private static let service = "ironroad"

    func load(account: String) async throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw NotificationInstallationError.keychainUnavailable(status: errSecDecode)
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw NotificationInstallationError.keychainUnavailable(status: status)
        }
    }

    func store(_ data: Data, account: String) async throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw NotificationInstallationError.keychainUnavailable(status: updateStatus)
        }

        var insert = base
        insert.merge(attributes) { _, new in new }
        let insertStatus = SecItemAdd(insert as CFDictionary, nil)
        if insertStatus == errSecSuccess { return }
        guard insertStatus == errSecDuplicateItem else {
            throw NotificationInstallationError.keychainUnavailable(status: insertStatus)
        }
        let retryStatus = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        guard retryStatus == errSecSuccess else {
            throw NotificationInstallationError.keychainUnavailable(status: retryStatus)
        }
    }
}

enum NotificationInstallationPendingAction: Sendable, Equatable,
    CustomStringConvertible, CustomDebugStringConvertible {
    case none
    case register(token: Data, expectedRevision: Int?)
    case disable(token: Data, expectedRevision: Int)

    var description: String { redactedName }
    var debugDescription: String { description }
}

struct NotificationInstallationSnapshot: Sendable, Equatable,
    CustomStringConvertible, CustomDebugStringConvertible {
    let installationID: String
    let platform: NotificationPushPlatform
    let currentToken: Data?
    let registeredRevision: Int?
    let notificationsDesired: Bool
    let pendingAction: NotificationInstallationPendingAction
    /// The IANA identifier last successfully reported to the server via
    /// `recordReportedTimeZone`, independent of `pendingAction`: a device
    /// can be fully registered (no pending action) and still need its zone
    /// reported, e.g. after travel. Persisted with the rest of the
    /// installation (see `NotificationInstallationStorage`), so it survives
    /// across launches, not just within one. `nil` means never successfully
    /// reported — a fresh install, or every attempt so far has failed — and
    /// the caller should report on the next opportunity regardless of what
    /// `TimeZone.current` turns out to be.
    let lastReportedTimeZoneIdentifier: String?

    var description: String {
        "NotificationInstallationSnapshot(installationID: \(installationID), platform: \(platform.rawValue), token: <redacted>, revision: \(registeredRevision.map(String.init) ?? "none"), desired: \(notificationsDesired), pending: \(pendingAction.redactedName), lastReportedTimeZone: \(lastReportedTimeZoneIdentifier ?? "none"))"
    }

    var debugDescription: String { description }
}

private extension NotificationInstallationPendingAction {
    var redactedName: String {
        switch self {
        case .none: "none"
        case .register: "register(<redacted>)"
        case .disable: "disable(<redacted>)"
        }
    }
}

actor NotificationInstallation {
    private struct PersistedState: Codable, Sendable, Equatable {
        static let currentSchemaVersion = 1

        let schemaVersion: Int
        let installationID: String
        let currentToken: Data?
        let registeredToken: Data?
        let registeredRevision: Int?
        let registeredEnabled: Bool
        let requiresRegistration: Bool
        let notificationsDesired: Bool
        /// Absent from installs saved before this field existed; decodes to
        /// `nil` there (it is optional), which correctly means "report on
        /// the next opportunity" rather than assuming any particular zone.
        let lastReportedTimeZoneIdentifier: String?

        init(
            installationID: String,
            currentToken: Data? = nil,
            registeredToken: Data? = nil,
            registeredRevision: Int? = nil,
            registeredEnabled: Bool = false,
            requiresRegistration: Bool = false,
            notificationsDesired: Bool = false,
            lastReportedTimeZoneIdentifier: String? = nil
        ) {
            schemaVersion = Self.currentSchemaVersion
            self.installationID = installationID
            self.currentToken = currentToken
            self.registeredToken = registeredToken
            self.registeredRevision = registeredRevision
            self.registeredEnabled = registeredEnabled
            self.requiresRegistration = requiresRegistration
            self.notificationsDesired = notificationsDesired
            self.lastReportedTimeZoneIdentifier = lastReportedTimeZoneIdentifier
        }

        func validated() throws -> Self {
            guard schemaVersion == Self.currentSchemaVersion,
                  DevicePushRegistrationPayload.isCanonicalInstallationID(installationID),
                  currentToken.map({ (1...256).contains($0.count) }) ?? true,
                  registeredToken.map({ (1...256).contains($0.count) }) ?? true,
                  registeredRevision.map({ $0 >= 1 }) ?? true,
                  (registeredEnabled == false || registeredRevision != nil),
                  (requiresRegistration == false || registeredRevision != nil),
                  lastReportedTimeZoneIdentifier.map(WorkoutOutcomeClient.isValidTimeZoneIdentifier) ?? true
            else {
                throw NotificationInstallationError.corruptState
            }
            return self
        }
    }

    private let platform: NotificationPushPlatform
    private let storage: any NotificationInstallationStorage
    private let makeUUID: @Sendable () -> UUID
    private var state: PersistedState?

    init(
        platform: NotificationPushPlatform,
        storage: any NotificationInstallationStorage = KeychainNotificationInstallationStorage(),
        makeUUID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.platform = platform
        self.storage = storage
        self.makeUUID = makeUUID
    }

    func snapshot() async throws -> NotificationInstallationSnapshot {
        try await snapshot(for: loadOrCreate())
    }

    @discardableResult
    func setNotificationsDesired(_ desired: Bool) async throws
        -> NotificationInstallationSnapshot {
        let current = try await loadOrCreate()
        guard current.notificationsDesired != desired else {
            return snapshot(for: current)
        }
        let next = PersistedState(
            installationID: current.installationID,
            currentToken: current.currentToken,
            registeredToken: current.registeredToken,
            registeredRevision: current.registeredRevision,
            registeredEnabled: current.registeredEnabled,
            requiresRegistration: current.requiresRegistration,
            notificationsDesired: desired,
            lastReportedTimeZoneIdentifier: current.lastReportedTimeZoneIdentifier
        )
        try await commit(next)
        return snapshot(for: next)
    }

    /// Persists Apple's opaque bytes before any upload is attempted. A failed
    /// request therefore remains a pending registration after process restart.
    @discardableResult
    func recordAPNSToken(_ token: Data) async throws -> NotificationInstallationSnapshot {
        guard (1...256).contains(token.count) else {
            throw NotificationInstallationError.invalidToken
        }
        let current = try await loadOrCreate()
        guard current.currentToken != token else { return snapshot(for: current) }
        let next = PersistedState(
            installationID: current.installationID,
            currentToken: token,
            registeredToken: current.registeredToken,
            registeredRevision: current.registeredRevision,
            registeredEnabled: current.registeredEnabled,
            requiresRegistration: current.requiresRegistration,
            notificationsDesired: current.notificationsDesired,
            lastReportedTimeZoneIdentifier: current.lastReportedTimeZoneIdentifier
        )
        try await commit(next)
        return snapshot(for: next)
    }

    /// Resets `lastReportedTimeZoneIdentifier` to `nil` instead of carrying
    /// the previous value forward: a `register` call can create a brand-new
    /// server row (pointing at a different environment, a restore, a 409
    /// that adopted a fresh revision) that starts on the server's
    /// `Europe/London` default regardless of what this client last reported
    /// against a previous row. Resetting unconditionally — rather than
    /// trying to detect whether the row is actually new — guarantees the
    /// very next `reportTimeZoneIfNeeded` always sends one report against
    /// whatever row now exists, even when `TimeZone.current` hasn't changed.
    @discardableResult
    func markRegistered(token: Data, revision: Int) async throws
        -> NotificationInstallationSnapshot {
        guard revision >= 1 else { throw NotificationInstallationError.invalidRevision }
        let current = try await loadOrCreate()
        guard current.currentToken == token else {
            // A newer callback won the race. Preserve it as pending.
            return snapshot(for: current)
        }
        let next = PersistedState(
            installationID: current.installationID,
            currentToken: current.currentToken,
            registeredToken: token,
            registeredRevision: revision,
            registeredEnabled: true,
            requiresRegistration: false,
            notificationsDesired: current.notificationsDesired,
            lastReportedTimeZoneIdentifier: nil
        )
        try await commit(next)
        return snapshot(for: next)
    }

    /// A 409 reveals the authoritative revision but never the token. Clearing
    /// the locally-known registered token makes the next pass retry explicitly
    /// against that revision instead of assuming the redacted row is current.
    @discardableResult
    func adoptServerRevision(
        _ revision: Int,
        enabled: Bool,
        tokenForRetry: Data? = nil
    ) async throws
        -> NotificationInstallationSnapshot {
        guard revision >= 1 else { throw NotificationInstallationError.invalidRevision }
        guard tokenForRetry.map({ (1...256).contains($0.count) }) ?? true else {
            throw NotificationInstallationError.invalidToken
        }
        let current = try await loadOrCreate()
        let next = PersistedState(
            installationID: current.installationID,
            currentToken: current.currentToken,
            registeredToken: tokenForRetry,
            registeredRevision: revision,
            registeredEnabled: enabled,
            requiresRegistration: current.notificationsDesired,
            notificationsDesired: current.notificationsDesired,
            lastReportedTimeZoneIdentifier: current.lastReportedTimeZoneIdentifier
        )
        try await commit(next)
        return snapshot(for: next)
    }

    /// Also resets `lastReportedTimeZoneIdentifier` to `nil`, for the same
    /// reason as `markRegistered`: this device's registration row is gone
    /// server-side, so whatever this client last reported no longer
    /// describes anything, and a future re-registration should always send
    /// one fresh report rather than trusting a stale comparison.
    @discardableResult
    func markDisabled(token: Data, expectedRevision: Int) async throws
        -> NotificationInstallationSnapshot {
        guard expectedRevision >= 1 else {
            throw NotificationInstallationError.invalidRevision
        }
        let current = try await loadOrCreate()
        guard current.registeredToken == token else { return snapshot(for: current) }
        return try await forgetRevision(expectedRevision)
    }

    /// The server holds no registration at this revision, so the current token
    /// is pending as a new one. Which token was registered does not matter: the
    /// upload that found this out may have carried a newer one.
    @discardableResult
    func forgetRevision(_ revision: Int?) async throws
        -> NotificationInstallationSnapshot {
        let current = try await loadOrCreate()
        guard let revision, current.registeredRevision == revision else {
            return snapshot(for: current)
        }
        let next = PersistedState(
            installationID: current.installationID,
            currentToken: current.currentToken,
            registeredToken: nil,
            registeredRevision: nil,
            registeredEnabled: false,
            requiresRegistration: false,
            notificationsDesired: current.notificationsDesired,
            lastReportedTimeZoneIdentifier: nil
        )
        try await commit(next)
        return snapshot(for: next)
    }

    /// A different person plays here now. The server is to know this device by a
    /// new name, and nothing of the last player's registration is carried over.
    @discardableResult
    func renew() async throws -> NotificationInstallationSnapshot {
        let current = try await loadOrCreate()
        let next = PersistedState(installationID: makeUUID().uuidString.lowercased(), currentToken: current.currentToken,
                                  notificationsDesired: current.notificationsDesired)
        try await commit(next)
        return snapshot(for: next)
    }

    /// Makes the current token pending again when the server holds something
    /// else for this device, and returns whether it did. Judged against the
    /// record as it is now, not as it was when the server was asked: a token
    /// or permission change that arrived meanwhile is already pending, and wins.
    func reconcile(
        with server: PushServerRegistration<NotificationPushEnvironment>,
        environment: NotificationPushEnvironment
    ) async throws -> Bool {
        let current = try await snapshot()
        guard current.pendingAction == .none,
              let token = current.currentToken,
              let revision = current.registeredRevision,
              case .register(let serverRevision) = PushRegistrationRecovery.decide(
                  device: PushDeviceRegistration(
                      revision: revision,
                      environment: environment,
                      wantsNotifications: current.notificationsDesired,
                      hasToken: true
                  ),
                  server: server
              ) else { return false }
        if let serverRevision {
            var enabled = false
            if case .enabled = server { enabled = true }
            try await adoptServerRevision(serverRevision, enabled: enabled, tokenForRetry: token)
        } else {
            // Nothing to adopt: forget the old revision and create afresh.
            try await markDisabled(token: token, expectedRevision: revision)
        }
        return true
    }

    /// Records that `identifier` was just reported to the server, so the
    /// next `snapshot()` no longer asks for it to be reported again unless
    /// the device's zone changes. Independent of registration on purpose
    /// (see `NotificationInstallationSnapshot.lastReportedTimeZoneIdentifier`):
    /// call this after a successful `WorkoutOutcomeClient.updateTimeZone`,
    /// never before, so a failed request is retried on the next comparison
    /// instead of being remembered as reported.
    @discardableResult
    func recordReportedTimeZone(_ identifier: String) async throws
        -> NotificationInstallationSnapshot {
        let current = try await loadOrCreate()
        guard current.lastReportedTimeZoneIdentifier != identifier else {
            return snapshot(for: current)
        }
        let next = PersistedState(
            installationID: current.installationID,
            currentToken: current.currentToken,
            registeredToken: current.registeredToken,
            registeredRevision: current.registeredRevision,
            registeredEnabled: current.registeredEnabled,
            requiresRegistration: current.requiresRegistration,
            notificationsDesired: current.notificationsDesired,
            lastReportedTimeZoneIdentifier: identifier
        )
        try await commit(next)
        return snapshot(for: next)
    }

    private var account: String {
        "ironroad.notificationInstallation.\(platform.rawValue).v1"
    }

    private func loadOrCreate() async throws -> PersistedState {
        if let state { return state }
        if let data = try await storage.load(account: account) {
            let decoded: PersistedState
            do {
                decoded = try JSONDecoder().decode(PersistedState.self, from: data)
                _ = try decoded.validated()
            } catch let error as NotificationInstallationError {
                throw error
            } catch {
                throw NotificationInstallationError.corruptState
            }
            state = decoded
            return decoded
        }

        let created = PersistedState(
            installationID: makeUUID().uuidString.lowercased()
        )
        try await commit(created)
        return created
    }

    private func commit(_ next: PersistedState) async throws {
        _ = try next.validated()
        let data: Data
        do {
            data = try JSONEncoder().encode(next)
        } catch {
            throw NotificationInstallationError.corruptState
        }
        try await storage.store(data, account: account)
        state = next
    }

    private func snapshot(for state: PersistedState) -> NotificationInstallationSnapshot {
        let action: NotificationInstallationPendingAction
        if state.notificationsDesired,
           let token = state.currentToken,
           state.requiresRegistration || state.registeredEnabled == false
            || state.registeredToken != token {
            action = .register(token: token, expectedRevision: state.registeredRevision)
        } else if !state.notificationsDesired,
                  state.registeredEnabled,
                  let token = state.registeredToken ?? state.currentToken,
                  let revision = state.registeredRevision {
            action = .disable(token: token, expectedRevision: revision)
        } else {
            action = .none
        }
        return NotificationInstallationSnapshot(
            installationID: state.installationID,
            platform: platform,
            currentToken: state.currentToken,
            registeredRevision: state.registeredRevision,
            notificationsDesired: state.notificationsDesired,
            pendingAction: action,
            lastReportedTimeZoneIdentifier: state.lastReportedTimeZoneIdentifier
        )
    }
}
