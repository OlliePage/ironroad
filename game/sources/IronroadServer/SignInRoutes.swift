import Foundation
import HTTPTypes
import Hummingbird
import IronroadCore
import Logging
import NIOCore

/// The routes a player signs in and out with
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, sections 1 and 3).
///
/// The first two are the only player's routes that answer without a key, so a
/// stranger can reach them. They say as little as the phone needs: which check a
/// note failed is for the log.
public struct SignInRoutes: Sendable {
    /// What checks a note from Apple.
    struct Apple: Sendable {
        let tickets: SignInTickets
        let keys: ApplePublicKeys
        let noteCheck: AppleNoteCheck
    }

    private static let maximumBodyBytes = 16 * 1024

    private let mode: SignInMode
    private let apple: Apple?
    private let store: (any SignInStore)?
    /// The rest is for `AccountDeletion` too, which uses the same notes.
    let deletions: (any AccountDeletionStore)?
    /// Nil if this server has no key to ask Apple with.
    let removal: AppleRemoval?
    let runner: any BackgroundRunner
    let now: @Sendable () -> Date
    let logger: Logger

    /// Signs nobody in or out.
    public init() {
        self.init(mode: .off, apple: nil, store: nil, now: Date.init, logger: Logger(label: "ironroad.sign-in"))
    }

    /// - Parameters:
    ///   - publicURL: This server's own address, exactly as the app has it.
    ///   - transport: The call to Apple for its public keys.
    public init(
        mode: SignInMode, publicURL: String?, transport: ApplePublicKeys.Transport?, store: (any SignInStore)?,
        deletions: (any AccountDeletionStore)? = nil, removal: AppleRemoval? = nil,
        runner: any BackgroundRunner = DetachedBackgroundRunner(),
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        var apple: Apple?
        if let publicURL, let transport, store != nil {
            let tickets = SignInTickets(now: now)
            let keys = ApplePublicKeys(transport: transport, logger: logger)
            apple = Apple(tickets: tickets, keys: keys,
                          noteCheck: AppleNoteCheck(serverAddress: publicURL, tickets: tickets, keys: keys, logger: logger))
        } else if mode.door != nil {
            logger.error("Sign-in is on, but this server has no way to check a note from Apple, so nobody can sign in")
        }
        self.init(mode: mode, apple: apple, store: store, deletions: deletions, removal: removal, runner: runner,
                  now: now, logger: logger)
    }

    init(
        mode: SignInMode, apple: Apple?, store: (any SignInStore)?, deletions: (any AccountDeletionStore)? = nil,
        removal: AppleRemoval? = nil, runner: any BackgroundRunner = DetachedBackgroundRunner(),
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        (self.mode, self.apple, self.store, self.now, self.logger) = (mode, apple, store, now, logger)
        (self.deletions, self.removal, self.runner) = (deletions, removal, runner)
    }

    func mount(on router: Router<BasicRequestContext>, players: PlayerRoutes) {
        router.post("/auth/apple/challenge") { _, _ in Self.unstored(await challenge()) }
        router.post("/auth/apple/sign-in") { request, _ in Self.unstored(await signIn(request)) }
        players.post("/auth/sign-out", .appWrite, watch: .ordinary) { request, _, caller in await signOut(request, caller) }
        players.get("/account", .read) { _, _, caller in account(caller) }
        players.post("/account/delete", .appWrite) { request, _, caller in await deleteAccount(request, caller) }
    }

    /// These answers hold keys, or the means to get some.
    private static func unstored(_ response: Response) -> Response {
        var response = response
        response.headers[.cacheControl] = "no-store"
        return response
    }

    // MARK: Signing in

    private struct Challenge: Encodable {
        let schemaVersion = 1
        let nonce: String
        let ticket: String
    }

    private func challenge() async -> Response {
        guard let apple = openDoor else { return Self.shut }
        guard await apple.keys.isReady() else { return Self.answer(.appleUnreachable) }
        let issued = apple.tickets.issue()
        return Self.json(.ok, Challenge(nonce: issued.nonce, ticket: issued.ticket))
    }

    private struct Note: Decodable {
        let schemaVersion: Int
        let ticket: String
        let identityToken: String
        /// Not sent by apps from before December 2026's second release.
        let device: SignInDevice?
    }

    private struct SignedIn: Encodable {
        let schemaVersion = 1
        let status = "signedIn"
        let accountTag: String
        let readKey: String
        /// Nil for a Watch, which gets `watchKey` in its place.
        let appWriteKey: String?
        let notificationWriteKey: String
        let watchKey: String?

        init(accountTag: String, keys: DeviceKeys) {
            self.accountTag = accountTag
            switch keys {
            case .phone(let keys):
                (readKey, appWriteKey, notificationWriteKey, watchKey)
                    = (keys.read.text, keys.appWrite.text, keys.notificationWrite.text, nil)
            case .watch(let read, let notificationWrite, let changes):
                (readKey, appWriteKey, notificationWriteKey, watchKey) = (read.text, nil, notificationWrite.text, changes.text)
            }
        }
    }

    private struct Waiting: Encodable {
        let schemaVersion = 1
        let status = "waiting"
        let words: [String]
    }

    private func signIn(_ request: Request) async -> Response {
        guard let apple = openDoor, let door = mode.door, let store else { return Self.shut }
        let note: Note
        switch await Self.body(Note.self, of: request, keys: ["schemaVersion", "ticket", "identityToken"],
                               optionalKeys: ["device"], version: \.schemaVersion) {
        case .success(let body): note = body
        case .failure(let refusal): return refusal.response
        }

        let device = note.device ?? .iPhone
        let accepted: AcceptedAppleNote
        do {
            accepted = try await apple.noteCheck.check(note: note.identityToken, ticket: note.ticket, from: device)
        } catch {
            return Self.answer(error.answer)
        }

        let response: Response
        do {
            switch try await store.signIn(with: accepted.subject, on: device, through: door, at: now()) {
            case .signedIn(let user, let accountTag, let keys):
                log("Signed in", user)
                response = Self.json(.ok, SignedIn(accountTag: accountTag, keys: keys))
            case .joined(let user, let accountTag, let keys):
                log("Joined: signing in made the account", user)
                response = Self.json(.ok, SignedIn(accountTag: accountTag, keys: keys))
            case .waiting(let words):
                log("Asked to be let in")
                response = Self.json(.accepted, Waiting(words: words))
            case .notOpenYet(let user):
                log("Could not sign in: only the owner can yet", user)
                response = apiError(.serviceUnavailable, code: "not_open_yet",
                    message: "Ironroad is not open to other players yet.")
            case .waitingListFull:
                log("Could not ask to be let in: the waiting list is full")
                response = apiError(.serviceUnavailable, code: "waiting_list_full",
                    message: "Too many people are waiting to be let in. Try again later.")
            case .tooManyNew:
                log("Could not make an account: today's are used up")
                response = apiError(.serviceUnavailable, code: "too_many_new_players",
                    message: "Too many new players joined today. Try again tomorrow.")
            }
        } catch {
            logger.error("Could not sign a player in", metadata: ["error": .string(String(describing: error))])
            response = Self.broken
        }
        // The note was good and the server let the player down, so the same
        // ticket has to work when they try again.
        if response.status == .serviceUnavailable { await apple.tickets.takeBack(accepted.mark) }
        return response
    }

    // MARK: Signing out

    private struct SignOut: Decodable {
        enum Reason: String, Decodable {
            case player, apple
        }
        let schemaVersion: Int
        let reason: Reason
    }

    private func signOut(_ request: Request, _ caller: Caller) async -> Response {
        guard mode != .off, let store else { return Self.shut }
        guard let signInID = caller.signInID else {
            return apiError(.conflict, code: "no_sign_in", message: "This key does not belong to a sign-in.")
        }
        let body: SignOut
        switch await Self.body(SignOut.self, of: request, keys: ["schemaVersion", "reason"], version: \.schemaVersion) {
        case .success(let read): body = read
        case .failure(let refusal): return refusal.response
        }
        do {
            // Naming the sign-in leaves alone one that has taken its place since
            // the key was looked up. Either way this key is finished with.
            let reason: SignInEnd = switch body.reason { case .player: .signedOut; case .apple: .apple }
            let hasEnded = caller.isWatch
                ? try await store.endWatch(signInID, for: caller.user, because: reason, at: now())
                : try await store.end(signInID, for: caller.user, because: reason, at: now())
            if hasEnded { log("Signed out", caller.user) }
            return Response(status: .noContent)
        } catch {
            logger.error("Could not sign a player out", metadata: ["error": .string(String(describing: error))])
            return Self.broken
        }
    }

    // MARK: Answers

    /// Nil while nobody can sign in: when it is switched off or closed, or this
    /// server lacks a part.
    var openDoor: Apple? { mode.door == nil ? nil : apple }

    /// False if players can sign in here and none of them could delete their account.
    var hasItsStores: Bool { openDoor == nil || deletions != nil }

    static var shut: Response {
        apiError(.serviceUnavailable, code: "sign_in_unavailable", message: "Signing in is not available.")
    }

    static var broken: Response {
        apiError(.serviceUnavailable, code: "service_unavailable", message: "The service is temporarily unavailable.")
    }

    static func answer(_ answer: SignInFailure.Answer) -> Response {
        switch answer {
        case .refused:
            apiError(.unauthorized, code: "sign_in_refused", message: "That sign-in was not accepted.")
        case .ticketExpired:
            apiError(.conflict, code: "ticket_expired", message: "That took too long. Start signing in again.")
        case .appleUnreachable:
            apiError(.serviceUnavailable, code: "apple_unreachable", message: "Apple can't be reached. Try again soon.")
        }
    }

    static func json(_ status: HTTPResponse.Status, _ value: some Encodable) -> Response {
        (try? apiJSONResponse(status, value)) ?? broken
    }

    struct Refusal: Error { let response: Response }

    /// Strict JSON of at most 16 KB, with these fields and no others.
    static func body<Value: Decodable>(
        _ type: Value.Type, of request: Request, keys: Set<String>, optionalKeys: Set<String> = [],
        version: KeyPath<Value, Int>
    ) async -> Result<Value, Refusal> {
        do {
            let buffer = try await request.body.collect(upTo: maximumBodyBytes)
            let value = try decodeExactJSON(type, from: Data(buffer.readableBytesView), keys: keys, optionalKeys: optionalKeys)
            guard value[keyPath: version] == 1 else { throw StrictJSONError.invalid }
            return .success(value)
        } catch is NIOTooManyBytesError {
            return .failure(Refusal(response: apiError(.contentTooLarge, code: "payload_too_large",
                message: "The request is too large.")))
        } catch {
            return .failure(Refusal(response: badRequest))
        }
    }

    static var badRequest: Response {
        apiError(.badRequest, code: "invalid_request", message: "The request does not match the schema-v1 contract.")
    }

    /// One line for each good note. Never the note, its ticket or nonce, a key,
    /// the words, or who Apple says it is.
    func log(_ result: Logger.Message, _ user: UserID? = nil) {
        logger.info(result, metadata: user.map { ["account": .string($0.rawValue)] })
    }
}
