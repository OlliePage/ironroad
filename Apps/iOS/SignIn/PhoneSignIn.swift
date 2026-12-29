import Combine
import Foundation
import IronroadCore

/// Signs a player in to one of Ironroad's servers with Apple, and out again.
///
/// `ConnectionSettings` keeps the connection and any sign-out the server has not
/// heard about. The words of somebody still waiting are kept here, in
/// `UserDefaults`. The rest is what the open page shows (`SettingsForm`).
@MainActor
final class PhoneSignIn: ObservableObject {
    enum Outcome: Equatable {
        case signedIn
        case waiting([String])
        /// The player closed Apple's sheet; nothing is said.
        case cancelled
        /// Somebody else is on this phone, or left something unsent on it.
        /// `replace` goes ahead.
        case replacesSomebody
        /// The server is letting nobody new in, and trying again will not help.
        case shut(String)
        case failed(String)
    }

    /// Everything this does outside the app, so that tests and the review
    /// reach neither Apple nor a server.
    struct Services {
        /// Shows Apple's sheet. Throws `CancellationError` when it is closed.
        var askApple: @MainActor (_ nonce: String) async throws -> AppleNote
        /// True only when Apple says that this person has removed Ironroad.
        var hasLeftApple: @MainActor (_ user: String) async -> Bool
        var post: @Sendable (_ address: String) -> SignInExchange.Post
        /// Throws when no answer came.
        var canBeDeleted: @Sendable (_ server: URL, _ readKey: String) async throws -> Bool = { _, _ in false }
    }

    private struct Arrival {
        let keys: SignInKeys
        let appleUser: String
        let world: ServerWorld
        let configurationVersion: Int
        /// Something the last player did here was never sent, and would be lost.
        let losesUnsent: Bool
    }

    private static let waitingWordsKey = "ironroad.signIn.waitingWords.v1"

    @Published private(set) var isAsking = false
    /// Why the last tap came to nothing.
    @Published private(set) var problem: String?
    /// Sign out was tapped, and not confirmed yet.
    @Published var asksToSignOut = false
    /// Whose account the server deletes if they ask here. The owner's goes only
    /// by a command, so their phone never offers it.
    @Published private var deletablePlayer: String?
    var canDelete: Bool { deletablePlayer == settings.accountScope }
    @Published var asksToDelete = false
    /// Said once the account is gone, until the page is left.
    @Published private(set) var farewell: [String] = []
    /// Let in, but somebody else's connection is in the way.
    @Published private var arrival: Arrival?
    var isWaitingToReplace: Bool { arrival != nil }
    /// What is asked before somebody else's place is taken.
    var question: ConnectionCopy.Question? {
        arrival.map { .init(on: DeviceWords.kind, isConnected: !settings.isUnconnected, losesUnsent: $0.losesUnsent) }
    }
    var losesUnsent: Bool { arrival?.losesUnsent == true }

    private let settings: ConnectionSettings
    private let services: Services
    private let defaults: UserDefaults

    init(settings: ConnectionSettings, services: Services, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.services = services
        self.defaults = defaults
    }

    /// The words this phone was given for a world where it is still waiting.
    func waitingWords(for world: ServerWorld) -> [String]? {
        (defaults.dictionary(forKey: Self.waitingWordsKey) as? [String: [String]])?[world.id]
    }

    private func remember(waitingWords: [String]?, for world: ServerWorld) {
        var all = defaults.dictionary(forKey: Self.waitingWordsKey) as? [String: [String]] ?? [:]
        all[world.id] = waitingWords
        defaults.set(all, forKey: Self.waitingWordsKey)
    }

    /// What was said and asked is of its own moment only.
    func putAway() {
        problem = nil
        asksToSignOut = false
        asksToDelete = false
        farewell = []
    }

    /// Repeats what the welcome was told when it sent the player here.
    func say(_ problem: String?) { self.problem = problem }

    @discardableResult
    func signIn(to world: ServerWorld) async -> Outcome {
        guard !isAsking else { return .cancelled }
        isAsking = true
        defer { isAsking = false }
        arrival = nil
        problem = nil
        return tell(await ask(world))
    }

    private func tell(_ outcome: Outcome) -> Outcome {
        switch outcome {
        case .failed(let message), .shut(let message): problem = message
        case .signedIn, .waiting, .cancelled, .replacesSomebody: break
        }
        return outcome
    }

    private func ask(_ world: ServerWorld) async -> Outcome {
        let exchange = exchange(world.defaultURLString)
        do {
            let challenge = try await exchange.challenge()
            let note = try await services.askApple(exchange.appleNonce(for: challenge))
            switch try await exchange.signIn(challenge, identityToken: note.identityToken) {
            case .waiting(let words):
                remember(waitingWords: words, for: world)
                return .waiting(words)
            case .signedIn(let keys):
                remember(waitingWords: nil, for: world)
                let arrival = Arrival(keys: keys, appleUser: note.user, world: world,
                                      configurationVersion: settings.configurationVersion,
                                      losesUnsent: settings.losesUnsent(signingIn: keys, to: world))
                // Their own new keys change nothing they can see. The server has
                // ended the old ones already, so there is nothing to go back to.
                if settings.isSamePlayer(keys, in: world) || settings.isUnconnected && !arrival.losesUnsent { return connect(arrival) }
                self.arrival = arrival
                return .replacesSomebody
            }
        } catch is CancellationError {
            return .cancelled
        } catch {
            let problem = error as? SignInProblem ?? .appleFailed
            return problem.isShut ? .shut(problem.message) : .failed(problem.message)
        }
    }

    /// The player has said to go ahead over somebody else's connection.
    func replace() -> Outcome {
        guard let arrival else { return .cancelled }
        self.arrival = nil
        // Whatever was agreed to replace has been replaced already.
        guard arrival.configurationVersion == settings.configurationVersion else {
            return tell(.failed(SignInProblem.tookTooLong.message))
        }
        return tell(connect(arrival))
    }

    /// Changed their mind. The server made keys nobody will use, so they are
    /// handed back.
    func keepCurrentConnection() async {
        guard let arrival else { return }
        self.arrival = nil
        settings.owe(OwedSignOut(address: arrival.world.defaultURLString, appWriteKey: arrival.keys.appWriteKey, reason: .player))
        await settleOwedSignOuts()
    }

    private func connect(_ arrival: Arrival) -> Outcome {
        settings.signIn(arrival.keys, appleUserID: arrival.appleUser, to: arrival.world)
            ? .signedIn
            : .failed(settings.persistenceErrorMessage ?? SignInProblem.unexpected.message)
    }

    /// True once the phone is signed out, whether or not the server could be
    /// told: that is tried again whenever the app opens.
    @discardableResult
    func signOut(because reason: OwedSignOut.Reason = .player) async -> Bool {
        putAway()
        guard settings.signOut(because: reason) else {
            problem = settings.persistenceErrorMessage ?? SignInProblem.unexpected.message
            return false
        }
        await settleOwedSignOuts()
        return true
    }

    // MARK: - Deleting the account

    /// Asked each time the page opens, and with no answer nothing is offered.
    func findOutWhetherDeletable() async {
        guard settings.isSignedIn, let connection = settings.configuration else { return }
        let player = settings.accountScope
        let canBeDeleted = (try? await services.canBeDeleted(connection.url, connection.key)) == true
        guard settings.accountScope == player else { return }
        deletablePlayer = canBeDeleted ? player : nil
        // Their key still opens the account, so it was not deleted.
        if canBeDeleted { settings.deletionIsUnanswered = false }
    }

    /// Asks Apple who this is once more, has the server delete the account, and
    /// clears the phone.
    func deleteAccount() async {
        guard !isAsking, settings.isSignedIn, let connection = settings.writeConfiguration,
              let world = ServerWorld.world(matching: settings.serverURLString) else { return }
        isAsking = true
        defer { isAsking = false }
        problem = nil
        let player = settings.accountScope
        let exchange = exchange(world.defaultURLString)
        var isAsked = false
        do {
            let challenge = try await exchange.challenge()
            let note = try await services.askApple(exchange.appleNonce(for: challenge))
            guard settings.accountScope == player else { return }
            (settings.deletionIsUnanswered, isAsked) = (true, true)
            let appleHasForgotten = try await exchange.deleteAccount(challenge, identityToken: note.identityToken,
                                                                     authorizationCode: note.authorizationCode, appWriteKey: connection.key)
            // Its keys may have been refused already, which clears the phone too.
            if settings.accountScope == player, !settings.forgetDeletedPlayer() {
                problem = settings.persistenceErrorMessage ?? SignInProblem.unexpected.message
                return
            }
            putAway()
            farewell = [ConnectionCopy.deleted] + (appleHasForgotten ? [] : [ConnectionCopy.deletedAtApple])
        } catch is CancellationError {
        } catch {
            let problem = error as? SignInProblem ?? .appleFailed
            // With no clear answer it may have been done all the same. The next
            // time the server refuses these keys, the phone takes it that it was.
            if isAsked, problem != .offline, problem != .unexpected { settings.deletionIsUnanswered = false }
            self.problem = problem.message
        }
    }

    /// At launch and on coming to the front.
    func keepUp() async {
        if settings.isSignedIn, let user = settings.appleUserID, await services.hasLeftApple(user),
           // Nobody else signed in while Apple was being asked.
           settings.appleUserID == user {
            await signOut(because: .apple)
        } else {
            // Its answer, or the server's refusal of the key, settles that one too.
            if settings.deletionIsUnanswered { await findOutWhetherDeletable() }
            await settleOwedSignOuts()
        }
    }

    private func settleOwedSignOuts() async {
        for owed in settings.owedSignOuts where await exchange(owed.address).signOut(owed) { settings.settle(owed) }
    }

    private func exchange(_ address: String) -> SignInExchange {
        SignInExchange(address: address, device: DeviceWords.kind == "iPad" ? .iPad : .iPhone, post: services.post(address))
    }
}
