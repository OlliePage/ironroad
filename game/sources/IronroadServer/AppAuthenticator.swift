import Foundation

/// Constant-time authentication for the deliberately non-interchangeable app
/// credential scopes. The wire grammar remains the repository's existing
/// raw `Authorization` header value; no undocumented Bearer fallback exists.
public struct AppAuthenticator: Sendable {
    public enum Scope: Sendable, Equatable {
        case read
        case appWrite
        case notificationWrite
        case contentPublish
        case `operator`
    }

    public enum Result: Sendable, Equatable {
        case authenticated
        case missing
        case mismatch
        case unavailable
    }

    private let read: WebhookAuthenticator?
    private let appWrite: WebhookAuthenticator?
    private let notificationWrite: WebhookAuthenticator?
    private let contentPublish: WebhookAuthenticator?
    private let operatorKey: WebhookAuthenticator?
    /// The fingerprint of the app-write key configured now, or nil without one.
    /// A Watch key made with a shared key lasts as long as this stays the same.
    let appWriteFingerprint: Data?

    public init(
        readAPIKey: String?,
        appWriteAPIKey: String?,
        notificationWriteAPIKey: String?,
        contentPublishAPIKey: String? = nil,
        operatorAPIKey: String? = nil
    ) {
        self.read = readAPIKey.map(WebhookAuthenticator.init(expectedHeader:))
        self.appWrite = appWriteAPIKey.map(WebhookAuthenticator.init(expectedHeader:))
        self.notificationWrite = notificationWriteAPIKey.map(
            WebhookAuthenticator.init(expectedHeader:)
        )
        self.contentPublish = contentPublishAPIKey.map(WebhookAuthenticator.init(expectedHeader:))
        self.operatorKey = operatorAPIKey.map(WebhookAuthenticator.init(expectedHeader:))
        self.appWriteFingerprint = appWriteAPIKey.map(PersonalKey.fingerprint(of:))
    }

    public func verify(scope: Scope, header: String?) -> Result {
        let authenticator: WebhookAuthenticator?
        switch scope {
        case .read: authenticator = read
        case .appWrite: authenticator = appWrite
        case .notificationWrite: authenticator = notificationWrite
        case .contentPublish: authenticator = contentPublish
        case .operator: authenticator = operatorKey
        }
        guard let authenticator else { return .unavailable }
        switch authenticator.verify(header: header) {
        case .authenticated: return .authenticated
        case .missing: return .missing
        case .mismatch: return .mismatch
        }
    }
}
