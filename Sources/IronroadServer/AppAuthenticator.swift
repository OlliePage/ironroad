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
    }

    public enum Result: Sendable, Equatable {
        case authenticated
        case missing
        case mismatch
        case unavailable
    }

    private let read: WebhookAuthenticator
    private let appWrite: WebhookAuthenticator?
    private let notificationWrite: WebhookAuthenticator?
    private let contentPublish: WebhookAuthenticator?

    public init(
        readAPIKey: String,
        appWriteAPIKey: String?,
        notificationWriteAPIKey: String?,
        contentPublishAPIKey: String? = nil
    ) {
        self.read = WebhookAuthenticator(expectedHeader: readAPIKey)
        self.appWrite = appWriteAPIKey.map(WebhookAuthenticator.init(expectedHeader:))
        self.notificationWrite = notificationWriteAPIKey.map(
            WebhookAuthenticator.init(expectedHeader:)
        )
        self.contentPublish = contentPublishAPIKey.map(WebhookAuthenticator.init(expectedHeader:))
    }

    public func verify(scope: Scope, header: String?) -> Result {
        let authenticator: WebhookAuthenticator?
        switch scope {
        case .read: authenticator = read
        case .appWrite: authenticator = appWrite
        case .notificationWrite: authenticator = notificationWrite
        case .contentPublish: authenticator = contentPublish
        }
        guard let authenticator else { return .unavailable }
        switch authenticator.verify(header: header) {
        case .authenticated: return .authenticated
        case .missing: return .missing
        case .mismatch: return .mismatch
        }
    }
}
