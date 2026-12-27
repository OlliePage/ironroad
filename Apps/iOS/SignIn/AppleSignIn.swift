import AuthenticationServices
import SwiftUI
import UIKit

extension PhoneSignIn.Services {
    static let live = PhoneSignIn.Services(
        askApple: { try await AppleSignInSheet().ask(nonce: $0) },
        hasLeftApple: { user in
            // Any error, such as no signal, says nothing about the player.
            switch try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: user) {
            case .revoked, .notFound: true
            default: false
            }
        },
        post: { address in { path, body, key in try await SignInTransport.post(address + path, body: body, key: key) } })
}

/// Apple's sheet, asked for nothing but who this is: no name and no email.
@MainActor
private final class AppleSignInSheet: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding
{
    private var answer: CheckedContinuation<AppleNote, any Error>?
    /// Nothing else holds on to it while the sheet is up.
    private var controller: ASAuthorizationController?

    func ask(nonce: String) async throws -> AppleNote {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.nonce = nonce
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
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
        finish(.success(AppleNote(identityToken: token, user: credential.user)))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: any Error) {
        let wasClosed = (error as? ASAuthorizationError)?.code == .canceled
        finish(.failure(wasClosed ? CancellationError() : SignInProblem.appleFailed))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? ASPresentationAnchor()
    }
}

/// Carries a sign-in and nothing else: kept out of every cache, and never
/// passed on to another address.
private final class SignInTransport: NSObject, URLSessionTaskDelegate {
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

/// Apple's own button, which its rules ask apps to use as it comes.
struct AppleSignInButton: UIViewRepresentable {
    let identifier: String
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: .white)
        button.cornerRadius = 8
        button.accessibilityIdentifier = identifier
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
    }

    @MainActor final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}

/// Keeps the sign-in honest while the app is open: tells the server about a
/// sign-out it missed, and leaves when Apple says the player has.
struct PhoneSignInUpkeep: ViewModifier {
    let settings: ConnectionSettings
    let isOn: Bool
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await keepUp()
            }
            .onReceive(NotificationCenter.default
                .publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)
                .receive(on: DispatchQueue.main)) { _ in Task { await keepUp() } }
    }

    private func keepUp() async {
        guard isOn else { return }
        await PhoneSignIn(settings: settings, services: .live).keepUp()
    }
}
