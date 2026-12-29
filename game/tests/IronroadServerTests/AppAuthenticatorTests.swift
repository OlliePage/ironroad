import Testing

@testable import IronroadServer

/// `verify(scope:header:)` gates every authenticated app route and had no
/// direct test of its own — every route test exercised it only incidentally,
/// through one scope at a time. This suite proves the five scopes are kept
/// apart: a key for one never authenticates another, a missing key is
/// reported distinctly from a wrong one, and a scope with no configured
/// key answers `.unavailable` regardless of what header arrives.
@Suite("App authenticator")
struct AppAuthenticatorTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let appWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let contentPublishKey = "publish-key-6a3e82c4f19e46b308d7c2a91e64f8b3"
    private static let operatorKey = "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42"
    private static let wrongKey = "wrong-key-9999999999999999999999999999999"

    private static func fullyConfigured() -> AppAuthenticator {
        AppAuthenticator(
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.appWriteKey,
            notificationWriteAPIKey: Self.notificationKey,
            contentPublishAPIKey: Self.contentPublishKey,
            operatorAPIKey: Self.operatorKey
        )
    }

    @Test("Each scope authenticates its own key, and reports a missing or mismatched header",
          arguments: [
            (AppAuthenticator.Scope.read, Self.readKey as String?, AppAuthenticator.Result.authenticated),
            (.read, nil, .missing),
            (.read, Self.wrongKey, .mismatch),
            (.appWrite, Self.appWriteKey, .authenticated),
            (.appWrite, nil, .missing),
            (.appWrite, Self.wrongKey, .mismatch),
            (.notificationWrite, Self.notificationKey, .authenticated),
            (.notificationWrite, nil, .missing),
            (.notificationWrite, Self.wrongKey, .mismatch),
            (.contentPublish, Self.contentPublishKey, .authenticated),
            (.contentPublish, nil, .missing),
            (.contentPublish, Self.wrongKey, .mismatch),
            (.operator, Self.operatorKey, .authenticated),
            (.operator, nil, .missing),
            (.operator, Self.wrongKey, .mismatch)
          ])
    func verifyMatrix(
        scope: AppAuthenticator.Scope, header: String?, expected: AppAuthenticator.Result
    ) {
        #expect(Self.fullyConfigured().verify(scope: scope, header: header) == expected)
    }

    @Test("A scope with no configured key is unavailable regardless of the header",
          arguments: [AppAuthenticator.Scope.appWrite, .notificationWrite, .contentPublish, .operator])
    func unavailableScope(scope: AppAuthenticator.Scope) {
        let authenticator = AppAuthenticator(
            readAPIKey: Self.readKey,
            appWriteAPIKey: nil,
            notificationWriteAPIKey: nil,
            contentPublishAPIKey: nil,
            operatorAPIKey: nil
        )
        #expect(authenticator.verify(scope: scope, header: nil) == .unavailable)
        #expect(authenticator.verify(scope: scope, header: "anything") == .unavailable)
        #expect(authenticator.verify(scope: scope, header: Self.readKey) == .unavailable)
    }

    @Test("A key issued for one scope never authenticates another",
          arguments: [
            (AppAuthenticator.Scope.read, AppAuthenticator.Scope.appWrite),
            (.read, .notificationWrite),
            (.read, .contentPublish),
            (.read, .operator),
            (.appWrite, .read),
            (.appWrite, .notificationWrite),
            (.appWrite, .contentPublish),
            (.appWrite, .operator),
            (.notificationWrite, .read),
            (.notificationWrite, .appWrite),
            (.notificationWrite, .contentPublish),
            (.notificationWrite, .operator),
            (.contentPublish, .read),
            (.contentPublish, .appWrite),
            (.contentPublish, .notificationWrite),
            (.contentPublish, .operator),
            (.operator, .read),
            (.operator, .appWrite),
            (.operator, .notificationWrite),
            (.operator, .contentPublish)
          ])
    func crossScopeKeysNeverAuthenticate(
        issuedFor: AppAuthenticator.Scope, checkedAgainst: AppAuthenticator.Scope
    ) {
        let key: String
        switch issuedFor {
        case .read: key = Self.readKey
        case .appWrite: key = Self.appWriteKey
        case .notificationWrite: key = Self.notificationKey
        case .contentPublish: key = Self.contentPublishKey
        case .operator: key = Self.operatorKey
        }
        let result = Self.fullyConfigured().verify(scope: checkedAgainst, header: key)
        #expect(result != .authenticated)
    }

    @Test("A shared key is the owner's and has no sign-in to end, and a key never set is not the caller's fault")
    func sharedKeysAreTheOwners() async {
        let callers = SharedKeyCallers(authenticator: Self.fullyConfigured())
        #expect(await callers.identify(scope: .appWrite, cost: .ordinary, header: Self.appWriteKey)
            == .caller(Caller(user: .owner, signInID: nil)))
        #expect(await callers.identify(scope: .appWrite, cost: .ordinary, header: Self.readKey) == .mismatch)
        #expect(await callers.identify(scope: .appWrite, cost: .ordinary, header: nil) == .missing)

        let unset = SharedKeyCallers(authenticator: AppAuthenticator(
            readAPIKey: Self.readKey, appWriteAPIKey: nil, notificationWriteAPIKey: nil))
        #expect(await unset.identify(scope: .appWrite, cost: .ordinary, header: Self.appWriteKey) == .unavailable)
    }
}
