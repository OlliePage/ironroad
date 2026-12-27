import Foundation

/// Why the server says it stopped sending to this device. The raw values are
/// the server's own, from `GET /devices/:installationID/push`.
public enum PushDisabledReason: String, Sendable, Equatable, CaseIterable {
    case apnsInvalidToken = "apns_invalid_token"
    case tokenReassigned = "token_reassigned"
    case appRequest = "app_request"
    case signedOut = "signed_out"
}

/// What the server says it holds for this device.
///
/// The app's own environment type lives outside this dependency-free target,
/// so it is a parameter here and in `PushDeviceRegistration`.
public enum PushServerRegistration<Environment: Equatable & Sendable>: Sendable, Equatable {
    case missing
    /// `reason` is nil when the server never recorded one, or sent one this
    /// build does not know.
    case disabled(revision: Int, reason: PushDisabledReason?)
    case enabled(revision: Int, environment: Environment)
}

/// What this device believes about its own registration.
public struct PushDeviceRegistration<Environment: Equatable & Sendable>: Sendable, Equatable {
    public let revision: Int?
    /// This build's environment. Nil in an unsigned or preview build, which
    /// cannot register at all.
    public let environment: Environment?
    public let wantsNotifications: Bool
    public let hasToken: Bool

    public init(revision: Int?, environment: Environment?, wantsNotifications: Bool, hasToken: Bool) {
        self.revision = revision
        self.environment = environment
        self.wantsNotifications = wantsNotifications
        self.hasToken = hasToken
    }
}

/// What to do once the server has said what it holds for this device
/// (`nt-push-registration-recovery`, October 2026: an iPhone stopped getting
/// workout notifications because the server had switched it off, and the app
/// went on believing its own record).
public enum PushRegistrationRecovery: Sendable, Equatable {
    case none
    /// Register the current token again. `expectedRevision` is the revision
    /// the server holds, or nil when it holds nothing.
    case register(expectedRevision: Int?)

    public static func decide<Environment>(
        device: PushDeviceRegistration<Environment>,
        server: PushServerRegistration<Environment>
    ) -> Self {
        // Without permission, a token or a build that may register, there is
        // nothing to put right.
        guard device.wantsNotifications, device.hasToken, let environment = device.environment else {
            return .none
        }
        switch server {
        case .missing:
            return .register(expectedRevision: nil)
        case .disabled(let revision, _):
            // Every reason heals alike. `appRequest` is this app's own earlier
            // wish, and by now the player wants notifications here again.
            return .register(expectedRevision: revision)
        case .enabled(let revision, let serverEnvironment):
            return revision == device.revision && serverEnvironment == environment
                ? .none : .register(expectedRevision: revision)
        }
    }
}

/// Keeps the app to one answered question per foreground. A recovery only ever
/// follows an answer, so this is also what stops a server that keeps saying
/// "off" from being registered with in a loop.
public struct PushRegistrationCheck: Sendable, Equatable {
    private var isDue = true

    public init() {}

    /// Claims this foreground's question; false when it has been asked.
    public mutating func claim() -> Bool {
        defer { isDue = false }
        return isDue
    }

    /// The server has just accepted a registration, which answers the
    /// question: asking as well would only repeat it.
    public mutating func settle() { isDue = false }

    /// Allows another question: the app has left the foreground, the player
    /// pressed Retry, or the last question's reply was lost.
    public mutating func renew() { isDue = true }
}
