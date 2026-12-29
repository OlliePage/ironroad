import AuthenticationServices
import Foundation
import IronroadCore
import Security
import SwiftUI
import WatchKit

/// What signing in on the Watch itself gave it. It says whose Watch this is, and is
/// used while the iPhone has no connection of theirs to pass on
/// (`WatchConnectionOwnershipModel`).
struct WatchOwnSignIn: Codable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let serverURL: String
    let accountTag: String
    let readKey: String
    let notificationWriteKey: String
    /// Ends only with the sign-in, which the iPhone's switch for Watch changes does too.
    let watchKey: String
    let appleUser: String

    var connection: WatchCompanionConnectionConfiguration {
        .init(serverURL: serverURL, readKey: readKey, notificationWriteKey: notificationWriteKey,
              connectivityGeneration: 0, accountTag: accountTag)
    }

    var description: String { "<redacted sign-in>" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Keeps it in a Keychain item of its own, on this Watch only.
@MainActor
final class WatchSignInHolder {
    static let keychainAccount = "ironroad.watchSignIn.v1"

    private let load: () -> ConnectionSettings.KeychainDataLoadResult
    private let save: (Data) -> OSStatus
    private var stored: WatchOwnSignIn?
    private var hasRead = false
    /// The server did not know it. It is kept, and tried again when the app next
    /// starts, in case the server was at fault.
    var wasRefused = false

    init(
        load: @escaping () -> ConnectionSettings.KeychainDataLoadResult = {
            ConnectionSettings.loadDataResult(account: WatchSignInHolder.keychainAccount)
        },
        save: @escaping (Data) -> OSStatus = {
            ConnectionSettings.storeData($0, account: WatchSignInHolder.keychainAccount)
        }
    ) {
        (self.load, self.save) = (load, save)
    }

    static func inMemory() -> WatchSignInHolder { .init(load: { .missing }, save: { _ in errSecSuccess }) }

    /// Nil also until the Watch has been unlocked once since it restarted. It is
    /// read again then.
    var current: WatchOwnSignIn? {
        if !hasRead {
            switch load() {
            case .found(let data): stored = try? JSONDecoder().decode(WatchOwnSignIn?.self, from: data)
            case .missing: stored = nil
            case .unavailable: return nil
            }
            hasRead = true
        }
        return stored
    }

    var usable: WatchOwnSignIn? { wasRefused ? nil : current }

    func keep(_ signIn: WatchOwnSignIn?) -> Bool {
        guard let data = try? JSONEncoder().encode(signIn), save(data) == errSecSuccess else { return false }
        (stored, hasRead, wasRefused) = (signIn, true, false)
        return true
    }
}

/// Signs a player in with Apple on the Watch, and out again. The iPhone's part is
/// `PhoneSignIn`.
@MainActor
final class WatchSignIn: ObservableObject {
    struct Services {
        var askApple: @MainActor (_ nonce: String) async throws -> AppleNote
        var hasLeftApple: @MainActor (_ user: String) async -> Bool
        var post: @Sendable (_ address: String) -> SignInExchange.Post

        static let live = Services(
            askApple: { try await AppleSignInSheet().ask(nonce: $0) },
            hasLeftApple: { await appleSaysTheyHaveLeft($0) },
            post: { address in { path, body, key in try await SignInTransport.post(address + path, body: body, key: key) } })
    }

    @Published private(set) var isAsking = false
    @Published private(set) var problem: String?
    /// Not let in yet: the words that say which request is theirs.
    @Published private(set) var waitingWords: [String]?

    private let settings: ConnectionSettings
    private let services: Services

    init(settings: ConnectionSettings, services: Services = .live) {
        self.settings = settings
        self.services = services
    }

    /// Signed in here, whichever connection is in use.
    var isSignedIn: Bool { settings.watchSignInHolder.usable != nil }

    func signIn() async {
        await ask {
            // The world the Watch already shows, which may be the test one.
            let world = ServerWorld.world(matching: settings.serverURLString) ?? .production
            let exchange = exchange(world.defaultURLString)
            let challenge = try await exchange.challenge()
            let note = try await services.askApple(exchange.appleNonce(for: challenge))
            switch try await exchange.signIn(challenge, identityToken: note.identityToken) {
            case .waiting(let words):
                waitingWords = words
            case .signedIn(let keys):
                waitingWords = nil
                let own = WatchOwnSignIn(serverURL: world.defaultURLString, accountTag: keys.accountTag, readKey: keys.readKey,
                                         notificationWriteKey: keys.notificationWriteKey, watchKey: keys.appWriteKey, appleUser: note.user)
                guard settings.watchSignInHolder.keep(own), settings.ownSignInChanged() else { throw SignInProblem.unexpected }
            }
        }
    }

    /// Asks the server first. A Watch that cannot reach it stays signed in, and
    /// says so, because nothing would tell the server later.
    func signOut(because reason: OwedSignOut.Reason = .player) async {
        await ask {
            guard let own = settings.watchSignInHolder.current else { return }
            let owed = OwedSignOut(address: own.serverURL, appWriteKey: own.watchKey, reason: reason)
            guard await exchange(own.serverURL).signOut(owed) else { throw SignInProblem.offline }
            guard settings.watchSignInHolder.keep(nil) else { throw SignInProblem.unexpected }
            _ = settings.ownSignInChanged()
        }
    }

    /// Each time the app comes to the front (`WatchSignInUpkeep`).
    func keepUp() async {
        guard let own = settings.watchSignInHolder.current, await services.hasLeftApple(own.appleUser),
              settings.watchSignInHolder.current == own else { return }
        await signOut(because: .apple)
    }

    private func ask(_ work: () async throws -> Void) async {
        guard !isAsking else { return }
        isAsking = true
        problem = nil
        defer { isAsking = false }
        do {
            try await work()
        } catch is CancellationError {
        } catch {
            problem = (error as? SignInProblem ?? .appleFailed).message
        }
    }

    private func exchange(_ address: String) -> SignInExchange {
        SignInExchange(address: address, device: .watch, post: services.post(address))
    }
}

/// Leaves when Apple says that the player has.
struct WatchSignInUpkeep: ViewModifier {
    let settings: ConnectionSettings
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await WatchSignIn(settings: settings).keepUp()
            }
            .onReceive(NotificationCenter.default
                .publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)
                .receive(on: DispatchQueue.main)) { _ in Task { await WatchSignIn(settings: settings).keepUp() } }
    }
}

/// Apple's own button, which its rules ask apps to use as it comes.
struct WatchAppleButton: WKInterfaceObjectRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeWKInterfaceObject(context: Context) -> WKInterfaceAuthorizationAppleIDButton {
        WKInterfaceAuthorizationAppleIDButton(target: context.coordinator, action: #selector(Coordinator.tapped))
    }

    func updateWKInterfaceObject(_ button: WKInterfaceAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
    }

    @MainActor final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}

/// Signing in, on the Watch's Connection page.
struct WatchSignInPanel: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var signIn: WatchSignIn
    @State private var asksToSignOut = false

    var body: some View {
        WatchWorkoutPanel(title: "THIS WATCH", seed: 3_713) {
            if signIn.isSignedIn {
                Text(ConnectionCopy.signedIn).accessibilityIdentifier("watch.connection.signed-in")
                if asksToSignOut {
                    Text(ConnectionCopy.signOutHintOnWatch).foregroundStyle(WatchWorkoutStyle.muted)
                    Button(ConnectionCopy.signOut) {
                        asksToSignOut = false
                        Task { await signIn.signOut() }
                    }
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier("watch.connection.sign-out.confirm")
                } else {
                    Button(ConnectionCopy.signOut) { asksToSignOut = true }
                        .buttonStyle(WatchWorkoutButtonStyle())
                        .accessibilityIdentifier("watch.connection.sign-out")
                }
            } else {
                if let words = signIn.waitingWords {
                    Text(ConnectionCopy.signInWaiting)
                    Text(words.joined(separator: " ").uppercased())
                        .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(WatchWorkoutStyle.gold)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("watch.connection.sign-in.words")
                } else {
                    Text(ConnectionCopy.signInHintOnWatch).foregroundStyle(WatchWorkoutStyle.muted)
                }
                WatchAppleButton { Task { await signIn.signIn() } }
                    .frame(height: 44)
                    .opacity(signIn.isAsking ? 0.5 : 1)
                    .disabled(signIn.isAsking)
                    .accessibilityIdentifier("watch.connection.sign-in")
            }
            if let problem = signIn.problem {
                Text(problem).foregroundStyle(IronroadStyle.lagging).accessibilityIdentifier("watch.connection.sign-in.problem")
            }
        }
    }
}
