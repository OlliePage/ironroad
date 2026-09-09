import Foundation
import IronroadCore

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

    public init(
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        topic: String,
        token: PushToken,
        revision: Int,
        enabled: Bool,
        appVersion: String,
        updatedAt: Date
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

public protocol DevicePushRegistrationStore: Sendable {
    func register(
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        token: PushToken,
        expectedRevision: Int?,
        appVersion: String,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushRegistrationResult

    func disable(
        installationID: String,
        platform: PushPlatform,
        token: PushToken,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushDisableResult
}

public enum PushDeliveryState: String, Sendable, Equatable, Codable {
    case pending
    case leased
    case retryWait = "retry_wait"
    case accepted
    case deadLetter = "dead_letter"
    case cancelled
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
    public let terminalAt: Date
    public let expiresAt: Date
    public let leaseID: UUID
    public let attempt: Int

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
        levelUpNotification: LevelUpNotificationPreview? = nil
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
        self.terminalAt = terminalAt
        self.expiresAt = expiresAt
        self.leaseID = leaseID
        self.attempt = attempt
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
        for user: UserID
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

        for (otherKey, other) in registrations[user] ?? [:]
        where otherKey != key && other.enabled && other.environment == environment
            && other.topic == platform.topic && other.token == token {
            registrations[user, default: [:]][otherKey] = DevicePushRegistration(
                installationID: other.installationID,
                platform: other.platform,
                environment: other.environment,
                topic: other.topic,
                token: other.token,
                revision: other.revision + 1,
                enabled: false,
                appVersion: other.appVersion,
                updatedAt: at
            )
        }

        let revision = (registrations[user]?[key]?.revision ?? 0) + 1
        let registration = DevicePushRegistration(
            installationID: installationID,
            platform: platform,
            environment: environment,
            topic: platform.topic,
            token: token,
            revision: revision,
            enabled: true,
            appVersion: appVersion,
            updatedAt: at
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
            updatedAt: at
        )
        return .disabled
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
