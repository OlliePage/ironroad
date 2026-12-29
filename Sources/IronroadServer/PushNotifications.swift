import Foundation
import IronroadCore
import Logging

public enum PushPlatform: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case ios
    case watchos

    public var topic: String {
        switch self {
        case .ios: "uk.co.ollie.ironroad"
        case .watchos: "uk.co.ollie.ironroad.watch"
        }
    }
}

public enum PushEnvironment: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case sandbox
    case production
}

public enum PushContractError: Error, Sendable, Equatable {
    case invalidInstallationID
    case invalidToken
    case invalidRevision
    case invalidAppVersion
    case invalidDate
    case invalidTimeZone
    case notFound
    case unavailable
    case permanentProviderFailure
}

/// Secret-bearing provider address. Its textual representations are always
/// redacted; route response types must use `DevicePushRegistration.redacted`.
public struct PushToken: Sendable, Equatable, Hashable, CustomStringConvertible,
    CustomDebugStringConvertible {
    public let bytes: Data

    public init(bytes: Data) throws {
        guard (1...256).contains(bytes.count) else { throw PushContractError.invalidToken }
        self.bytes = bytes
    }

    public init(hexadecimal: String) throws {
        guard (2...512).contains(hexadecimal.utf8.count),
              hexadecimal.utf8.count.isMultiple(of: 2),
              hexadecimal.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              }) else {
            throw PushContractError.invalidToken
        }
        var bytes = Data()
        bytes.reserveCapacity(hexadecimal.count / 2)
        var index = hexadecimal.startIndex
        while index < hexadecimal.endIndex {
            let next = hexadecimal.index(index, offsetBy: 2)
            guard let byte = UInt8(hexadecimal[index..<next], radix: 16) else {
                throw PushContractError.invalidToken
            }
            bytes.append(byte)
            index = next
        }
        try self.init(bytes: bytes)
    }

    public var hexadecimal: String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    public var description: String { "<redacted push token>" }
    public var debugDescription: String { description }
}

public struct RedactedDevicePushRegistration: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let installationID: String
    public let platform: PushPlatform
    public let environment: PushEnvironment
    public let topic: String
    public let revision: Int
    public let enabled: Bool
    public let appVersion: String

    public init(
        schemaVersion: Int = 1,
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        topic: String,
        revision: Int,
        enabled: Bool,
        appVersion: String
    ) {
        self.schemaVersion = schemaVersion
        self.installationID = installationID
        self.platform = platform
        self.environment = environment
        self.topic = topic
        self.revision = revision
        self.enabled = enabled
        self.appVersion = appVersion
    }
}

public struct DevicePushRegistration: Sendable, Equatable, CustomStringConvertible {
    public let installationID: String
    public let platform: PushPlatform
    public let environment: PushEnvironment
    public let topic: String
    public let token: PushToken
    public let revision: Int
    public let enabled: Bool
    public let appVersion: String
    public let updatedAt: Date
    /// An IANA identifier, e.g. "Europe/London". Never bumps `revision`: see
    /// `DevicePushRegistrationStore.updateTimeZone`.
    public let timeZoneIdentifier: String
    /// Nil while enabled, or when no reason was recorded.
    public let disabledReason: PushDisabledReason?

    public init(
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        topic: String,
        token: PushToken,
        revision: Int,
        enabled: Bool,
        appVersion: String,
        updatedAt: Date,
        timeZoneIdentifier: String = "Europe/London",
        disabledReason: PushDisabledReason? = nil
    ) {
        self.installationID = installationID
        self.platform = platform
        self.environment = environment
        self.topic = topic
        self.token = token
        self.revision = revision
        self.enabled = enabled
        self.appVersion = appVersion
        self.updatedAt = updatedAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.disabledReason = disabledReason
    }

    public var redacted: RedactedDevicePushRegistration {
        RedactedDevicePushRegistration(
            installationID: installationID,
            platform: platform,
            environment: environment,
            topic: topic,
            revision: revision,
            enabled: enabled,
            appVersion: appVersion
        )
    }

    public var description: String {
        "DevicePushRegistration(installationID: \(installationID), platform: \(platform.rawValue), environment: \(environment.rawValue), topic: \(topic), token: <redacted>, revision: \(revision), enabled: \(enabled), appVersion: \(appVersion))"
    }
}

public enum DevicePushRegistrationResult: Sendable, Equatable {
    case updated(DevicePushRegistration)
    case conflict(current: DevicePushRegistration)
}

public enum DevicePushDisableResult: Sendable, Equatable {
    case disabled
    case notFound
    case conflict(current: DevicePushRegistration)
}

public enum DevicePushTimeZoneUpdateResult: Sendable, Equatable {
    case updated
    case notFound
}

public protocol DevicePushRegistrationStore: Sendable {
    /// - Parameter signInID: The sign-in whose key asked, which this ends with.
    ///   Nil for a shared key.
    func register(
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        token: PushToken,
        expectedRevision: Int?,
        appVersion: String,
        at: Date,
        for user: UserID,
        signInID: String?
    ) async throws -> DevicePushRegistrationResult

    func disable(
        installationID: String,
        platform: PushPlatform,
        token: PushToken,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushDisableResult

    /// Reports the device's current IANA time zone (D4, quiet hours). This
    /// deliberately does not go through `register`/its `expectedRevision`
    /// CAS: `register` bumps `revision` on every call, and
    /// `SQLiteNotificationOutbox.cancelExpiredAndStaleDeliveries` cancels
    /// (`registration_superseded`) any queued delivery bound to a
    /// superseded revision. A phone reporting a time-zone change — which can
    /// happen far more often than a token rotation — must never cancel its
    /// own in-flight notifications as a side effect. Requires an existing
    /// enabled registration for `installationID`/`platform`; `.notFound`
    /// otherwise, so the caller registers first.
    func updateTimeZone(
        installationID: String,
        platform: PushPlatform,
        timeZoneIdentifier: String,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushTimeZoneUpdateResult

    /// What is held for one device, without its token. Nil when `user` has no
    /// registration for it, including when the row belongs to someone else.
    func status(
        installationID: String,
        platform: PushPlatform,
        for user: UserID
    ) async throws -> DevicePushStatusPayload?
}

public enum PushDeliveryState: String, Sendable, Equatable, Codable {
    case pending
    case leased
    case retryWait = "retry_wait"
    case accepted
    case deadLetter = "dead_letter"
    case cancelled
}

/// D4 follow-up (Ollie, 25 Sep): "things inside the app ignore quiet hours."
/// `.alert` is the ordinary visible push, held until 06:00 exactly as
/// before. `.silentBackground` is the immediate, content-available wake-up
/// sent the instant an item is held, so an open or backgrounded app can
/// fetch and react through the same code path a foreground alert uses
/// today; it never carries `alert`/`sound`/`badge`, so it is invisible.
public enum PushDeliveryIntent: String, Sendable, Equatable, Codable {
    case alert
    case silentBackground
}

public struct ClaimedPushDelivery: Sendable, Equatable {
    public let deliveryID: String
    public let eventID: String
    public let installationID: String
    public let platform: PushPlatform
    public let environment: PushEnvironment
    public let topic: String
    public let token: PushToken
    public let registrationRevision: Int
    public let apnsID: UUID
    public let collapseID: String
    public let presentation: WorkoutOutcomePresentationPayload
    /// A distinct frozen skill notice; its parent event remains the canonical
    /// fetch/seen identity. Nil preserves an existing aggregate delivery.
    public let levelUpNotification: LevelUpNotificationPreview?
    /// Every notice of the same event, this one included, in the order sent.
    /// Any single push that reaches an iPhone can then supply the others.
    public let levelUpNotices: [LevelUpNotificationPreview]
    /// The `"ironroad"` custom payload for a diary tier or whole-diary
    /// completion push (`nt-diary-notices`). Nil for every other kind.
    public let diaryTierNotification: DiaryTierPushPayload?
    /// The `"plan_nudge"` custom payload for a planner nudge
    /// (`pr-xp-forecast-nudges`). Nil for every other kind.
    public let planNudge: XPForecastNudgePushPayload?
    public let terminalAt: Date
    public let expiresAt: Date
    public let leaseID: UUID
    public let attempt: Int
    public let intent: PushDeliveryIntent
    /// Whose notice it is, for wording it when it is sent.
    public let owner: UserID?

    public init(
        deliveryID: String,
        eventID: String,
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        topic: String,
        token: PushToken,
        registrationRevision: Int,
        apnsID: UUID,
        collapseID: String,
        presentation: WorkoutOutcomePresentationPayload,
        terminalAt: Date,
        expiresAt: Date,
        leaseID: UUID,
        attempt: Int,
        levelUpNotification: LevelUpNotificationPreview? = nil,
        levelUpNotices: [LevelUpNotificationPreview] = [],
        diaryTierNotification: DiaryTierPushPayload? = nil,
        planNudge: XPForecastNudgePushPayload? = nil,
        intent: PushDeliveryIntent = .alert,
        owner: UserID? = nil
    ) {
        self.deliveryID = deliveryID
        self.eventID = eventID
        self.installationID = installationID
        self.platform = platform
        self.environment = environment
        self.topic = topic
        self.token = token
        self.registrationRevision = registrationRevision
        self.apnsID = apnsID
        self.collapseID = collapseID
        self.presentation = presentation
        self.levelUpNotification = levelUpNotification
        self.levelUpNotices = levelUpNotices
        self.diaryTierNotification = diaryTierNotification
        self.planNudge = planNudge
        self.terminalAt = terminalAt
        self.expiresAt = expiresAt
        self.leaseID = leaseID
        self.attempt = attempt
        self.intent = intent
        self.owner = owner
    }
}

public enum PushDeliveryResult: Sendable, Equatable {
    case accepted
    case retryable(reason: String, retryAfter: Date?)
    case invalidToken(reason: String)
    case permanentFailure(reason: String)
}

public enum PushDeliveryCompletionResult: Sendable, Equatable {
    case applied
    case staleLease
}

/// Deliberately not user-scoped, like `WorkoutEnergyXPTimeoutStore`. This is a
/// background sweep that must drain every account's due deliveries; scoping
/// `claimDue` to one user would leave every other account's notifications
/// unsent. A lease is per row (`delivery_id`), so two workers draining the
/// same outbox never double-claim regardless of whose delivery it is. What
/// each delivery may reach is still scoped: `SQLiteWorkoutOutcomeFinalizer`
/// creates a `push_delivery` row only for its own user's registered devices.
public protocol NotificationOutbox: Sendable {
    func claimDue(
        at: Date,
        limit: Int,
        leaseTTL: TimeInterval
    ) async throws -> [ClaimedPushDelivery]

    func complete(
        _ claim: ClaimedPushDelivery,
        result: PushDeliveryResult,
        at: Date,
        retryAt: Date?
    ) async throws -> PushDeliveryCompletionResult
}

public protocol PushProvider: Sendable {
    func send(_ delivery: ClaimedPushDelivery) async -> PushDeliveryResult
}

extension DevicePushRegistrationStore {
    /// As a shared key does it.
    public func register(
        installationID: String, platform: PushPlatform, environment: PushEnvironment, token: PushToken,
        expectedRevision: Int?, appVersion: String, at: Date, for user: UserID
    ) async throws -> DevicePushRegistrationResult {
        try await register(installationID: installationID, platform: platform, environment: environment, token: token,
                           expectedRevision: expectedRevision, appVersion: appVersion, at: at, for: user, signInID: nil)
    }
}

public actor InMemoryDevicePushRegistrationStore: DevicePushRegistrationStore {
    private struct Key: Hashable, Sendable {
        let installationID: String
        let platform: PushPlatform
    }

    // Keyed by user rather than flattened, so a caller that leaks across
    // users fails here rather than passing by accident.
    private var registrations: [UserID: [Key: DevicePushRegistration]] = [:]

    public init() {}

    public func register(
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        token: PushToken,
        expectedRevision: Int?,
        appVersion: String,
        at: Date,
        for user: UserID,
        signInID: String?
    ) throws -> DevicePushRegistrationResult {
        try validatePushRegistrationInput(
            installationID: installationID,
            expectedRevision: expectedRevision,
            appVersion: appVersion,
            at: at
        )
        let key = Key(installationID: installationID, platform: platform)
        if let current = registrations[user]?[key] {
            guard expectedRevision == current.revision else {
                return .conflict(current: current)
            }
        } else if expectedRevision != nil {
            throw PushContractError.invalidRevision
        }

        for (owner, held) in registrations {
            for (otherKey, other) in held
            where otherKey != key && other.enabled && other.environment == environment
                && other.topic == platform.topic && other.token == token {
                registrations[owner, default: [:]][otherKey] = DevicePushRegistration(
                    installationID: other.installationID,
                    platform: other.platform,
                    environment: other.environment,
                    topic: other.topic,
                    token: other.token,
                    revision: other.revision + 1,
                    enabled: false,
                    appVersion: other.appVersion,
                    updatedAt: at,
                    timeZoneIdentifier: other.timeZoneIdentifier,
                    disabledReason: .tokenReassigned
                )
            }
        }

        // Registering (even a token rotation) never touches the time zone,
        // matching the SQLite store's `ON CONFLICT DO UPDATE`, which omits
        // `time_zone` from its SET list: only `updateTimeZone` changes it.
        // An installation is one device, which passes to whoever registers it.
        let existing = registrations.values.compactMap { $0[key] }.first
        for owner in registrations.keys where owner != user { registrations[owner]?[key] = nil }
        let revision = (existing?.revision ?? 0) + 1
        let registration = DevicePushRegistration(
            installationID: installationID,
            platform: platform,
            environment: environment,
            topic: platform.topic,
            token: token,
            revision: revision,
            enabled: true,
            appVersion: appVersion,
            updatedAt: at,
            timeZoneIdentifier: existing?.timeZoneIdentifier ?? "Europe/London"
        )
        registrations[user, default: [:]][key] = registration
        return .updated(registration)
    }

    public func disable(
        installationID: String,
        platform: PushPlatform,
        token: PushToken,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) throws -> DevicePushDisableResult {
        try validatePushRegistrationInput(
            installationID: installationID,
            expectedRevision: expectedRevision,
            appVersion: "valid",
            at: at
        )
        let key = Key(installationID: installationID, platform: platform)
        guard let current = registrations[user]?[key] else { return .notFound }
        guard current.revision == expectedRevision, current.token == token else {
            return .conflict(current: current)
        }
        registrations[user, default: [:]][key] = DevicePushRegistration(
            installationID: current.installationID,
            platform: current.platform,
            environment: current.environment,
            topic: current.topic,
            token: current.token,
            revision: current.revision + 1,
            enabled: false,
            appVersion: current.appVersion,
            updatedAt: at,
            timeZoneIdentifier: current.timeZoneIdentifier,
            disabledReason: .appRequest
        )
        return .disabled
    }

    public func updateTimeZone(
        installationID: String,
        platform: PushPlatform,
        timeZoneIdentifier: String,
        at: Date,
        for user: UserID
    ) throws -> DevicePushTimeZoneUpdateResult {
        try validateTimeZoneIdentifier(timeZoneIdentifier)
        guard at.timeIntervalSince1970.isFinite else { throw PushContractError.invalidDate }
        let key = Key(installationID: installationID, platform: platform)
        guard let current = registrations[user]?[key], current.enabled else { return .notFound }
        registrations[user, default: [:]][key] = DevicePushRegistration(
            installationID: current.installationID,
            platform: current.platform,
            environment: current.environment,
            topic: current.topic,
            token: current.token,
            revision: current.revision,
            enabled: current.enabled,
            appVersion: current.appVersion,
            updatedAt: at,
            timeZoneIdentifier: timeZoneIdentifier
        )
        return .updated
    }

    public func status(
        installationID: String,
        platform: PushPlatform,
        for user: UserID
    ) -> DevicePushStatusPayload? {
        registrations[user]?[Key(installationID: installationID, platform: platform)]?.status
    }
}

public func validatePushRegistrationInput(
    installationID: String,
    expectedRevision: Int?,
    appVersion: String,
    at: Date
) throws {
    guard let uuid = UUID(uuidString: installationID),
          uuid.uuidString.lowercased() == installationID else {
        throw PushContractError.invalidInstallationID
    }
    guard expectedRevision.map({ $0 >= 1 }) ?? true else {
        throw PushContractError.invalidRevision
    }
    guard (1...64).contains(appVersion.utf8.count),
          appVersion.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }) else {
        throw PushContractError.invalidAppVersion
    }
    guard at.timeIntervalSince1970.isFinite else { throw PushContractError.invalidDate }
}

/// An added column cannot carry a CHECK portably, so the IANA identifier a
/// phone reports is validated here instead: bounded, printable-ASCII (an
/// identifier is always ASCII; this also keeps it out of log lines safely),
/// and one `TimeZone` actually resolves — never a fixed offset computed once,
/// since D4 must track DST and travel automatically.
public func validateTimeZoneIdentifier(_ timeZoneIdentifier: String) throws {
    guard (1...64).contains(timeZoneIdentifier.utf8.count),
          timeZoneIdentifier.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }),
          TimeZone(identifier: timeZoneIdentifier) != nil else {
        throw PushContractError.invalidTimeZone
    }
}

/// D4: no Ironroad push notification is delivered between 22:00 and 06:00 in
/// the receiving device's own local time. This lives in one place —
/// `SQLiteNotificationOutbox.claimDue`, the single claim point every
/// notification kind (workout results, level-ups, corrections, decay
/// digests, visitor arrivals, equipment finds) shares — rather than per
/// kind, so the rule cannot drift between them. Items held overnight are
/// claimed kind by kind (see `SQLiteProgressionNotificationOutbox`), so
/// several released together at 06:00 arrive in due order only within the
/// same kind, not across kinds.
public enum QuietHours {
    /// 22:00, inclusive: the first held hour.
    public static let startHour = 22
    /// 06:00, exclusive: the first claimable hour, and where held items land.
    public static let endHour = 6

    /// Uses `TimeZone(identifier:)`, never a fixed UTC offset, so a DST
    /// transition or the phone crossing zones is picked up automatically the
    /// next time this is evaluated — it is never computed once and cached
    /// against the delivery. An identifier `TimeZone` cannot resolve (it
    /// should already have been rejected by `validateTimeZoneIdentifier` at
    /// the point the phone reported it) fails open rather than held: a hold
    /// defect must only ever deliver a push a phone didn't want yet, never
    /// swallow one it did. That case is unexpected, not routine, so it is
    /// logged — the fail-open silently doing the wrong thing would
    /// otherwise go unnoticed indefinitely.
    public static func isHeld(
        at instant: Date,
        timeZoneIdentifier: String,
        logger: Logger = Logger(label: "ironroad.quiet-hours")
    ) -> Bool {
        guard let zone = TimeZone(identifier: timeZoneIdentifier) else {
            logger.warning("Quiet hours: stored time zone identifier does not resolve; failing open (not held).",
                metadata: ["timeZoneIdentifier": "\(timeZoneIdentifier)"])
            return false
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let hour = calendar.component(.hour, from: instant)
        return hour >= startHour || hour < endHour
    }
}
