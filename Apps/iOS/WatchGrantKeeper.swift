import Combine
import Foundation
import IronroadCore
import Security
import UIKit

/// The iPhone's half of the Watch's own key
/// (`docs/superpowers/specs/2026-12-26-watch-key-design.md`, "On the iPhone").
///
/// It asks the server for the key, keeps what it last told the Watch in one
/// Keychain item, and ends the key when the player turns Watch changes off or
/// unpairs the Watch. Everything that waits for the server goes through one
/// queue, so a key is never made while an older request to end it is still out.
///
/// Made at launch, not by a screen: the Watch can wake the iPhone app with no
/// screen at all.
@MainActor
final class WatchGrantKeeper: ObservableObject {
    /// What is saved. `grant` always stays, because its number must only rise.
    struct Record: Codable, Equatable {
        /// The switch in Settings, whether or not a key can be had.
        var isOn = true
        var grant: WatchGrant?
        /// The connection that last asked for a key, or was told to end one. A
        /// key made with any other is no longer the Watch's.
        var askedWith: String?
        var askedAt: Date?
        /// False after a 404, so the Watch is not told "on" at each launch
        /// before the server says no again.
        var isOffered = true
        /// Connections whose key must still be ended. Each keeps what it needs
        /// to ask, because the player may connect elsewhere before a signal
        /// returns, and "off" would then be untrue for the first server.
        var endingsOwed: [WatchKeyConnection] = []
        /// What made the key that may be alive. Kept whole, because this iPhone
        /// may hold no full key by the time it has to be ended, and saved
        /// before the key is asked for, because the answer can be lost. Nil once
        /// it has been ended.
        var madeWith: WatchKeyConnection?

        mutating func owe(_ connection: WatchKeyConnection) {
            if !endingsOwed.contains(connection) { endingsOwed.append(connection) }
        }
    }

    /// The switch shows when a Watch is paired, or a key exists or may.
    @Published private(set) var isShown = false
    @Published private(set) var isOn = true
    /// Off here, but no server has said so yet.
    @Published private(set) var isTurningOff = false
    /// Why the switch does nothing though it is on. Nil when it does, or when
    /// no server has been asked yet.
    @Published private(set) var obstacle: WatchChangesObstacle?

    private let settings: ConnectionSettings
    private let load: () -> ConnectionSettings.KeychainDataLoadResult
    private let save: (Data) -> OSStatus
    private let transport: SkillsAPIClient.Transport
    private let presence: () -> WatchPresence?
    private let savedOutingsSwitch: (_ scope: String) async -> Bool?
    private let sendToWatch: () -> Void
    private let now: () -> Date
    private let retryDelay: @Sendable () async throws -> Void
    private let permitsWork: () -> Bool

    /// Nil until the Keychain item could be read.
    private var record: Record?
    private var switchMoves = 0
    /// Connections that answered 404 since launch. None is asked for a key
    /// again until the next.
    private var notOfferedSinceLaunch: Set<String> = []
    /// Those that answered it when told to end one, since the app last became
    /// active. Their keys may only be switched off for now, so each is told
    /// again the next time.
    private var endingNotOfferedSinceActive: Set<String> = []
    /// Those that answered since launch but would not end theirs yet.
    private var endingPutOffSinceLaunch: Set<String> = []
    private var lastWork: Task<WatchGrant?, Never>?
    private var isWorkWaiting = false
    private var retry: Task<Void, Never>?
    private var observations: Set<AnyCancellable> = []

    init(
        settings: ConnectionSettings,
        load: @escaping () -> ConnectionSettings.KeychainDataLoadResult = {
            ConnectionSettings.loadDataResult(account: WatchGrantKeeper.keychainAccount)
        },
        save: @escaping (Data) -> OSStatus = {
            ConnectionSettings.storeData($0, account: WatchGrantKeeper.keychainAccount)
        },
        transport: @escaping SkillsAPIClient.Transport = { try await URLSession.shared.serverData(for: $0) },
        presence: (() -> WatchPresence?)? = nil,
        savedOutingsSwitch: @escaping (_ scope: String) async -> Bool? = { await CardioAwardStore.savedSwitch(scope: $0) },
        sendToWatch: (() -> Void)? = nil,
        now: @escaping () -> Date = Date.init,
        retryDelay: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(30)) },
        permitsWork: @escaping () -> Bool = { true }
    ) {
        self.settings = settings
        self.load = load
        self.save = save
        self.transport = transport
        self.presence = presence ?? { [weak settings] in settings?.watchPresence }
        self.savedOutingsSwitch = savedOutingsSwitch
        self.sendToWatch = sendToWatch ?? { [weak settings] in settings?.sendConfigurationToWatch() }
        self.now = now
        self.retryDelay = retryDelay
        self.permitsWork = permitsWork

        settings.watchPresenceDidChange = { [weak self] in self?.refresh() }
        settings.$configurationVersion.dropFirst().sink { [weak self] _ in self?.refresh() }.store(in: &observations)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.appBecameActive() }.store(in: &observations)
        // The last grant goes with the first message of this launch.
        if permitsWork(), readRecord() { publish() }
        refresh()
    }

    static let keychainAccount = "ironroad.watchGrant.phone.v1"

    // MARK: - What the app asks of it

    /// Puts right whatever has changed: the connection, the paired Watch, the
    /// "Recorded workouts" switch, an ending still owed.
    func refresh() {
        guard permitsWork(), !isWorkWaiting else { return }
        isWorkWaiting = true
        enqueue(nil)
    }

    func appBecameActive() {
        endingNotOfferedSinceActive = []
        refresh()
    }

    /// Tells the Watch when "Recorded workouts" is turned on or off. The store's
    /// own word is only a sign to look: it says off until a screen starts it.
    func follow(_ cardio: CardioAwardStore) {
        cardio.$enabled.dropFirst().removeDuplicates().sink { [weak self] _ in self?.refresh() }.store(in: &observations)
    }

    /// The Watch's request. Nil when the iPhone has nothing to say yet: it is
    /// not connected, or has not been unlocked since a restart.
    func answer(_ request: WatchGrantRequest) async -> WatchGrant? {
        await enqueue(request).value
    }

    /// The player's switch. Off is saved before anything is sent, and the
    /// Watch hears of it before the server does.
    func setOn(_ on: Bool) {
        guard permitsWork(), readRecord(), var next = record, next.isOn != on else { return }
        next.isOn = on
        notOfferedSinceLaunch = []
        endingNotOfferedSinceActive = []
        if on {
            // A new key at once, whenever the last one was asked for.
            next.askedAt = nil
        } else {
            // What made the key may be gone from here, or be another server's.
            if let made = next.madeWith { next.owe(made) }
            if let connection {
                next.owe(connection)
                next.askedWith = connection.fingerprint
            }
        }
        let last = next.grant.flatMap { $0.scope == scope ? $0.readsOutings : nil }
        guard tell(next, readsOutings: last) else {
            // Not saved, so not so. The switch on the screen goes back.
            objectWillChange.send()
            return
        }
        switchMoves += 1
        refresh()
    }

    /// Returns once nothing is waiting for the server any more.
    func finishWork() async {
        while let work = lastWork {
            _ = await work.value
            if lastWork == work { lastWork = nil }
        }
    }

    // MARK: - The queue

    @discardableResult
    private func enqueue(_ request: WatchGrantRequest?) -> Task<WatchGrant?, Never> {
        let earlier = lastWork
        let work = Task { [weak self] () -> WatchGrant? in
            _ = await earlier?.value
            if request == nil { self?.isWorkWaiting = false }
            return await self?.work(for: request)
        }
        lastWork = work
        return work
    }

    private func work(for request: WatchGrantRequest?) async -> WatchGrant? {
        guard permitsWork(), readRecord(), let opened = record else { return nil }
        let scope = scope, connection = connection
        let isPaired = request != nil || presence()?.isPaired != false
        var next = opened
        if let connection {
            if !next.isOn, next.askedWith != connection.fingerprint {
                // Connected here since it was turned off, so this server has not heard.
                next.owe(connection)
                next.askedWith = connection.fingerprint
            }
            // A record from before `madeWith` was saved.
            if next.madeWith == nil, holdsKey(next) { next.madeWith = connection }
        }
        if !isPaired, let made = next.madeWith { next.owe(made) }
        // Somebody else is connected at the same address. Their key would leave
        // the last player's alive, with nothing here to end it.
        if let connection, let made = next.madeWith, made.url == connection.url, !made.isSamePlayer(as: connection) {
            next.owe(made)
        }
        let readsOutings = await savedOutingsSwitch(scope)
        guard record == opened, self.scope == scope, self.connection == connection else {
            // The player moved the switch or connected elsewhere meanwhile.
            return await work(for: request)
        }
        tell(next, readsOutings: readsOutings, dropsKey: !isPaired)
        await endKeysOwed(readsOutings: readsOutings)
        if needsKey(request, heldRevision: opened.grant?.revision ?? 0) {
            await askForKey(readsOutings: readsOutings)
        }
        if let request, let record, let grant = record.grant, passes(request, grant) {
            tell(record, readsOutings: grant.readsOutings, watchHolds: request.revision)
        }
        publish()
        guard let grant = record?.grant, grant.scope == self.scope else { return nil }
        return grant
    }

    /// Whether the Watch would not take this grant though it needs it: its own
    /// number is higher, after a clock was put right or the iPhone was replaced.
    private func passes(_ request: WatchGrantRequest, _ grant: WatchGrant) -> Bool {
        request.revision > grant.revision
            || (request.revision == grant.revision && request.reason == .none && grant.watchKey != nil)
    }

    // MARK: - Asking the server

    private func needsKey(_ request: WatchGrantRequest?, heldRevision: Int64) -> Bool {
        guard let record, record.isOn, let connection,
              !notOfferedSinceLaunch.contains(connection.fingerprint),
              // Another player's key at this address ends first. It may be this
              // player after all, whose name here changed with the key, and then
              // ending it after making this one would end this one. A server that
              // has answered and will not end it yet may never do so, and is not
              // waited for.
              !record.endingsOwed.contains(where: {
                  $0.url == connection.url && !$0.isSamePlayer(as: connection)
                      && !endingPutOffSinceLaunch.contains($0.fingerprint)
                      && !endingNotOfferedSinceActive.contains($0.fingerprint)
              }),
              // A Watch that asks is there, whatever this session says.
              request != nil || presence().map({ $0.isPaired && $0.hasIronroad }) == true
        else { return false }
        let mayAsk = WatchGrantRequest.mayAsk(lastAsked: record.askedAt, now: now())
        if holdsKey(record) { return mayAsk && request?.refusesKey(numbered: heldRevision) == true }
        return mayAsk || record.askedWith != connection.fingerprint
    }

    private func askForKey(readsOutings: Bool?) async {
        guard let connection, var next = record else { return }
        next.askedWith = connection.fingerprint
        next.askedAt = now()
        // The server ends this player's key before by making this one, and told
        // to end it separately it could end the new one. Another server does not
        // hear of this, so that one has to be told.
        let before = next.madeWith.flatMap { $0.isSamePlayer(as: connection) ? $0 : nil }
        let left = before == nil ? next.madeWith : nil
        if let left { next.owe(left) }
        next.madeWith = connection
        guard store(next) else { return }
        // Told afterwards: the Watch need not wait for the server it has left.
        if left != nil { refresh() }
        let moves = switchMoves
        let answer = await WatchKeyClient(connection: connection, transport: transport).make()
        // The key belongs to the switch and the connection that asked for it.
        // If the switch moved, ending it is already owed.
        guard var next = record, next.isOn, switchMoves == moves, self.connection == connection else { return }
        switch answer {
        case .key(let key):
            next.isOffered = true
            // Making a key ends the one before it.
            next.endingsOwed.removeAll { $0.isSamePlayer(as: connection) }
            tell(next, readsOutings: readsOutings, newKey: key)
        case .notOffered:
            notOfferedSinceLaunch.insert(connection.fingerprint)
            next.isOffered = false
            // It made none, so only the one before can be alive.
            next.madeWith = before
            tell(next, readsOutings: readsOutings)
        case .refused:
            next.madeWith = before
            store(next)
        case .noKey:
            break
        }
    }

    private func endKeysOwed(readsOutings: Bool?) async {
        for owed in record?.endingsOwed ?? [] where !endingNotOfferedSinceActive.contains(owed.fingerprint) {
            let answer = await WatchKeyClient(connection: owed, transport: transport).end()
            switch answer {
            case .ended:
                settle(owed, endedNow: true, readsOutings: readsOutings)
            case .refused where owed != connection:
                // A full key the server no longer knows took its Watch key with it.
                settle(owed, endedNow: false, readsOutings: readsOutings)
            case .notOffered:
                notOfferedSinceLaunch.insert(owed.fingerprint)
                endingNotOfferedSinceActive.insert(owed.fingerprint)
                // It gives no keys either, and now it will not be asked for one.
                guard owed == connection, var next = record, next.isOffered else { break }
                next.isOffered = false
                tell(next, readsOutings: readsOutings)
            case .refused:
                break
            case .putOff:
                endingPutOffSinceLaunch.insert(owed.fingerprint)
                // Once another has taken its place, it may be put off for good,
                // and is asked again only when the app has a reason to look.
                if !isReplaced(owed) { tryAgainLater() }
            case .noAnswer:
                tryAgainLater()
            }
        }
    }

    private func settle(_ owed: WatchKeyConnection, endedNow: Bool, readsOutings: Bool?) {
        guard var next = record else { return }
        next.endingsOwed.removeAll { $0 == owed }
        if next.madeWith == owed { next.madeWith = nil }
        // Turned on again while this waited for a signal: the key it asked for
        // then never came, or has just been ended, so it asks now.
        if next.isOn, owed.url == connection?.url { next.askedAt = nil }
        guard endedNow, next.isOn, next.grant?.watchKey != nil, next.madeWith?.url == owed.url else {
            store(next)
            return
        }
        // Ended late, at the address the present key is from. If that was this
        // player all along, the present key has ended with it. So it is dropped,
        // and stays dropped until another has come.
        next.askedWith = nil
        tell(next, readsOutings: readsOutings)
    }

    /// "Turning off…" keeps trying while the app is open, and at each launch.
    private func tryAgainLater() {
        guard retry == nil else { return }
        retry = Task { [weak self, retryDelay] in
            try? await retryDelay()
            guard !Task.isCancelled, let self else { return }
            self.retry = nil
            self.refresh()
        }
    }

    // MARK: - Telling the Watch

    private var scope: String { ReadRequestIdentity.current(settings).scope }

    private var connection: WatchKeyConnection? {
        settings.writeConfiguration.map { .init(url: $0.url, appWriteKey: $0.key, player: scope) }
    }

    /// Whether this iPhone has had another full key since. With none now, the
    /// record tells which one it asked with last.
    private func isReplaced(_ owed: WatchKeyConnection) -> Bool {
        let latest = connection?.fingerprint ?? record?.askedWith
        return latest.map { $0 != owed.fingerprint } ?? false
    }

    private func holdsKey(_ record: Record) -> Bool {
        record.grant?.watchKey != nil && record.askedWith != nil && record.askedWith == connection?.fingerprint
    }

    /// Why no key can be had for the present connection. What the Watch is told
    /// and what Settings says both come from here, so they never disagree.
    private func obstacle(to record: Record) -> WatchChangesObstacle? {
        guard let connection else { return settings.isSignedOut || settings.signInHasEnded ? .signedOut : .needsFullCode }
        return record.isOffered || record.askedWith != connection.fingerprint ? nil : .notOffered
    }

    /// Saves `next` and, if the Watch has something new to hear, a new grant
    /// with it, then sends that. False if it could not be saved: nothing is
    /// sent then, and nothing here has changed.
    @discardableResult
    private func tell(_ next: Record, readsOutings: Bool?, newKey: String? = nil, dropsKey: Bool = false,
                      watchHolds: Int64? = nil) -> Bool {
        guard scope != RecoveryEnergyScopeIdentity.unconfigured else { return store(next) }
        let last = next.grant
        let changes: WatchGrant.Changes = if !next.isOn { .off } else { obstacle(to: next) == nil ? .on : .unavailable }
        let key = newKey ?? (holdsKey(next) && !dropsKey ? last?.watchKey : nil)
        let grant = WatchGrant(scope: scope,
            revision: WatchGrant.nextRevision(after: last?.revision ?? 0, now: now(), watchHolds: watchHolds ?? 0),
            watchKey: key, changes: changes, readsOutings: readsOutings)
        if watchHolds == nil, let last, last.scope == grant.scope, last.watchKey == grant.watchKey, last.changes == changes,
           readsOutings == nil || last.readsOutings == readsOutings {
            return store(next)
        }
        var next = next
        next.grant = grant
        guard store(next) else { return false }
        sendToWatch()
        return true
    }

    // MARK: - The saved record

    /// False while the Keychain cannot be read, which is not the same as
    /// holding nothing: nothing is asked, said or saved until it can.
    private func readRecord() -> Bool {
        guard record == nil else { return true }
        switch load() {
        case .missing:
            record = Record()
        case .found(let data):
            // Damaged: no telling whether the player had turned it off, so it is
            // off until they say otherwise.
            record = (try? JSONDecoder().decode(Record.self, from: data)) ?? Record(isOn: false)
        case .unavailable:
            return false
        }
        settings.watchGrantToSend = record?.grant
        return true
    }

    @discardableResult
    private func store(_ next: Record) -> Bool {
        guard next != record else { return true }
        guard let data = try? JSONEncoder().encode(next), save(data) == errSecSuccess else { return false }
        record = next
        settings.watchGrantToSend = next.grant
        publish()
        return true
    }

    private func publish() {
        guard let record else { return }
        // Not one that another connection has replaced and the server puts off:
        // the player can do nothing about it, and it may never be settled.
        let owed = record.endingsOwed.filter { !isReplaced($0) || !endingPutOffSinceLaunch.contains($0.fingerprint) }
        let shown = presence()?.isPaired == true || record.madeWith != nil || !owed.isEmpty
        let turningOff = !record.isOn && owed.contains { !notOfferedSinceLaunch.contains($0.fingerprint) }
        if isShown != shown { isShown = shown }
        if isOn != record.isOn { isOn = record.isOn }
        if isTurningOff != turningOff { isTurningOff = turningOff }
        let obstacle = record.isOn ? obstacle(to: record) : nil
        if self.obstacle != obstacle { self.obstacle = obstacle }
    }
}
