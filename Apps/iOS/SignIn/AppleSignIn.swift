import AuthenticationServices
import SwiftUI
import UIKit

extension PhoneSignIn.Services {
    static let live = PhoneSignIn.Services(
        askApple: { try await AppleSignInSheet().ask(nonce: $0) },
        hasLeftApple: { await appleSaysTheyHaveLeft($0) },
        post: { address in { path, body, key in try await SignInTransport.post(address + path, body: body, key: key) } },
        canBeDeleted: { server, readKey in
            var request = URLRequest(url: server.appendingPathComponent("account"), cachePolicy: .reloadIgnoringLocalCacheData)
            request.setValue(readKey, forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.serverData(for: request)
            return SignInExchange.canBeDeleted(((response as? HTTPURLResponse)?.statusCode ?? 0, data))
        })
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
