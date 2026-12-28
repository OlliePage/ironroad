import Combine
import Foundation
import Security
import WatchConnectivity
import WatchKit

/// What the Watch keeps of its grant, in a Keychain item of its own: never the
/// one the clock face reads, which must not be able to act.
@MainActor
final class WatchGrantHolder {
    enum Reply: Sendable {
        /// The iPhone was out of reach, so nothing was asked.
        case notSent
        /// Nil: no answer, or an older iPhone's empty one.
        case answered(WatchGrant?)
    }

    static let keychainAccount = "ironroad.watchGrant.v1"

    private let load: () -> ConnectionSettings.KeychainDataLoadResult
    private let save: (Data) -> OSStatus
    private let send: (WatchGrantRequest) async -> Reply
    private let now: () -> Date

    private var stored: WatchGrant?
    private var hasRead = false
    private var askedAt: Date?
    private var hasAskedSinceActive = false
    private var isAsking = false
    private var activation: AnyCancellable?

    init(
        load: @escaping () -> ConnectionSettings.KeychainDataLoadResult = {
            ConnectionSettings.loadDataResult(account: WatchGrantHolder.keychainAccount)
        },
        save: @escaping (Data) -> OSStatus = {
            ConnectionSettings.storeData($0, account: WatchGrantHolder.keychainAccount)
        },
        send: @escaping (WatchGrantRequest) async -> Reply = { await WatchGrantHolder.askPhone($0) },
        now: @escaping () -> Date = Date.init
    ) {
        self.load = load
        self.save = save
        self.send = send
        self.now = now
        activation = NotificationCenter.default.publisher(for: WKApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.appBecameActive() }
    }

    /// For previews and tests, which must not touch the device's Keychain.
    static func inMemory() -> WatchGrantHolder {
        WatchGrantHolder(load: { .missing }, save: { _ in errSecSuccess }, send: { _ in .notSent })
    }

    /// False until the Watch has been unlocked once since it restarted. That
    /// is "try later": not "no key", and not another account.
    var canBeRead: Bool {
        guard !hasRead else { return true }
        switch load() {
        case .found(let data): stored = try? JSONDecoder().decode(WatchGrant.self, from: data)
        case .missing: stored = nil
        case .unavailable: return false
        }
        hasRead = true
        return true
    }

    /// The last grant taken, whichever account it was for.
    var last: WatchGrant? { canBeRead ? stored : nil }

    /// Keeps a grant that replaces the last one, and says whether it did.
    func take(_ grant: WatchGrant, currentScope: String) -> Bool {
        guard canBeRead, grant.replaces(stored, currentScope: currentScope) else { return false }
        let kept = grant.filled(from: stored)
        // Not saved is not taken: the same message is read again at the next sync.
        guard let data = try? JSONEncoder().encode(kept), save(data) == errSecSuccess else { return false }
        stored = kept
        return true
    }

    func appBecameActive() { hasAskedSinceActive = false }

    /// The iPhone's answer. Nil if there was none, or if it is too soon to ask:
    /// once each time the app is opened, and never twice in a minute.
    func ask(_ reason: WatchGrantRequest.Reason) async -> WatchGrant? {
        guard canBeRead, !isAsking, !hasAskedSinceActive,
              WatchGrantRequest.mayAsk(lastAsked: askedAt, now: now()) else { return nil }
        isAsking = true
        defer { isAsking = false }
        guard case .answered(let grant) = await send(.init(reason: reason, revision: stored?.revision ?? 0)) else { return nil }
        hasAskedSinceActive = true
        askedAt = now()
        return grant
    }

    /// Not on the main actor: WatchConnectivity answers on a queue of its own.
    private nonisolated static func askPhone(_ request: WatchGrantRequest) async -> Reply {
        let session = WCSession.default
        let message = request.message
        guard session.activationState == .activated, session.isReachable, !message.isEmpty else { return .notSent }
        return await withCheckedContinuation { continuation in
            session.sendMessage(message, replyHandler: { reply in
                continuation.resume(returning: .answered(WatchGrant.parse(reply)))
            }, errorHandler: { _ in
                continuation.resume(returning: .answered(nil))
            })
        }
    }
}

extension ConnectionSettings {
    /// What the iPhone last said about acting by itself, if that was about the
    /// account the Watch is connected to now. Read it afresh each time, and
    /// again when an answer arrives: the connection may have moved meanwhile.
    ///
    /// On its own sign-in the Watch has a key of its own, and the iPhone's word
    /// counts only for the switches.
    var watchGrant: WatchGrant? {
        let scope = ReadRequestIdentity.current(self).scope
        let grant = watchGrantHolder.last.flatMap { $0.scope == scope ? $0 : nil }
        guard watchConnectionSource == .local, let key = watchSignInHolder.current?.watchKey else { return grant }
        return .init(scope: scope, revision: grant?.revision ?? 1, watchKey: key, changes: .on, readsOutings: grant?.readsOutings ?? true)
    }

    /// False: the Watch has not been unlocked since it restarted, so a nil
    /// `watchGrant` says nothing. Keep what is kept, and ask for nothing.
    var watchGrantCanBeRead: Bool { !isStoredWatchConnectionLocked && watchGrantHolder.canBeRead }

    /// The Watch's own key and where it works. It never falls back to another key.
    var watchWriteConfiguration: (url: URL, key: String)? {
        guard let key = watchGrant?.watchKey, let url = configuration?.url else { return nil }
        return (url, key)
    }

    /// Takes a grant that came with any message. Nothing else moves: not the
    /// connection, not Energy, and no read starts again.
    func takeWatchGrant(_ grant: WatchGrant?) {
        guard let grant, watchGrantHolder.take(grant, currentScope: ReadRequestIdentity.current(self).scope) else { return }
        objectWillChange.send()
    }

    /// Asks the iPhone for the grant: `.none` without a key, `.refused` when
    /// the server did not know the one `watchWriteConfiguration` holds now.
    /// At most once a minute, and once each time the app is opened.
    func requestWatchGrant(_ reason: WatchGrantRequest.Reason) async {
        guard configuration != nil, watchGrantCanBeRead else { return }
        let grant = watchGrant
        switch reason {
        case .none:
            // Off is the player's answer, and "unavailable" the server's.
            guard grant?.watchKey == nil, grant?.changes ?? .on == .on else { return }
        case .refused:
            guard grant?.watchKey != nil else { return }
            if watchConnectionSource == .local, var own = watchSignInHolder.current, own.watchKey != nil {
                own.watchKey = nil
                _ = watchSignInHolder.keep(own)
                objectWillChange.send()
            }
        }
        takeWatchGrant(await watchGrantHolder.ask(reason))
    }
}
