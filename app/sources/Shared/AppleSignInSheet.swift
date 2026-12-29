import AuthenticationServices
import Foundation
#if os(iOS)
    import UIKit
#endif

/// What Apple hands over when a player signs in: a signed note for the server,
/// and Apple's own name for them. None of it is ever logged.
struct AppleNote: Sendable {
    let identityToken: String
    let user: String
    /// Good once and for five minutes. Only deleting an account sends it, so
    /// that the server can have Apple forget the player too.
    var authorizationCode: String? = nil
}

/// True only when Apple says that this person has removed Ironroad. Any error,
/// such as no signal, says nothing about the player.
func appleSaysTheyHaveLeft(_ user: String) async -> Bool {
    switch try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: user) {
    case .revoked, .notFound: true
    default: false
    }
}

/// Apple's sheet, asked for nothing but who this is: no name and no email.
@MainActor
final class AppleSignInSheet: NSObject, ASAuthorizationControllerDelegate {
    private var answer: CheckedContinuation<AppleNote, any Error>?
    /// Nothing else holds on to it while the sheet is up.
    private var controller: ASAuthorizationController?

    func ask(nonce: String) async throws -> AppleNote {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.nonce = nonce
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        #if os(iOS)
            controller.presentationContextProvider = self
        #endif
        self.controller = controller
        defer { self.controller = nil }
        return try await withCheckedThrowingContinuation {
            answer = $0
            controller.performRequests()
        }
    }

    private func finish(_ result: Result<AppleNote, any Error>) {
        answer?.resume(with: result)
        answer = nil
    }

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) })
        else { return finish(.failure(SignInProblem.appleFailed)) }
        finish(.success(AppleNote(identityToken: token, user: credential.user,
                                  authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: any Error) {
        let wasClosed = (error as? ASAuthorizationError)?.code == .canceled
        finish(.failure(wasClosed ? CancellationError() : SignInProblem.appleFailed))
    }
}

#if os(iOS)
extension AppleSignInSheet: ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? ASPresentationAnchor()
    }
}
#endif

/// Carries a sign-in and nothing else: kept out of every cache, and never
/// passed on to another address.
final class SignInTransport: NSObject, URLSessionTaskDelegate {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration, delegate: SignInTransport(), delegateQueue: nil)
    }()

    static func post(_ address: String, body: Data, key: String?) async throws -> (status: Int, body: Data) {
        guard let url = URL(string: address), url.scheme == "https" else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key { request.setValue(key, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (http.statusCode, data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
