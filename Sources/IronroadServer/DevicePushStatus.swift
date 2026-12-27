import Foundation

/// Why the server switched a device's push registration off. The raw values
/// are what `device_push_registration.disabled_reason` stores and what the
/// status route returns, so they never change once written.
///
/// This type is the limit on what that column may hold: an added column
/// cannot carry a CHECK portably (`MigrationPortabilityTests`).
public enum PushDisabledReason: String, Codable, Sendable, Equatable, CaseIterable {
    /// Apple answered a delivery by saying the token no longer works.
    case apnsInvalidToken = "apns_invalid_token"
    /// The same token was registered under another installation, by this
    /// account or another one.
    case tokenReassigned = "token_reassigned"
    /// The app asked for this device to stop receiving notifications.
    case appRequest = "app_request"
    /// A sign-in of the player's began or ended.
    case signedOut = "signed_out"
}

/// What the server holds for one device, as `GET /devices/:installationID/push`
/// returns it. Stores hand this over instead of a `DevicePushRegistration`, so
/// the route never holds a token it could leak.
public struct DevicePushStatusPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let enabled: Bool
    public let revision: Int
    public let environment: PushEnvironment
    /// Nil while enabled, and for a device switched off before reasons were
    /// recorded.
    public let disabledReason: PushDisabledReason?

    public init(
        schemaVersion: Int = 1,
        enabled: Bool,
        revision: Int,
        environment: PushEnvironment,
        disabledReason: PushDisabledReason?
    ) {
        self.schemaVersion = schemaVersion
        self.enabled = enabled
        self.revision = revision
        self.environment = environment
        self.disabledReason = disabledReason
    }
}

extension DevicePushRegistration {
    public var status: DevicePushStatusPayload {
        DevicePushStatusPayload(
            enabled: enabled,
            revision: revision,
            environment: environment,
            disabledReason: disabledReason
        )
    }
}
