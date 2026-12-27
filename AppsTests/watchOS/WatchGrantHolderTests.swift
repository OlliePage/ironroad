import Foundation
import IronroadCore
import Security
import Testing
import WatchConnectivity
@testable import Ironroad

private let key = "irw1_fixture-watch-key"

/// A Watch with a stand-in Keychain and iPhone. Everything reaches it the way
/// WatchConnectivity delivers it.
@MainActor
private final class WatchFixture {
    let suite = "watch-grant-\(UUID().uuidString)"
    let settings: ConnectionSettings
    var saved: Data?
    var isLocked = false
    var saveFails = false
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var requests: [WatchGrantRequest] = []
    var reply = WatchGrantHolder.Reply.answered(nil)
    private(set) var generation: Int64 = 0

    init(connected: Bool = true) {
        settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        restart()
        if connected { deliver(message()) }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    /// The app launched again, with what it had saved.
    func restart() {
        settings.watchGrantHolder = WatchGrantHolder(
            load: { [unowned self] in
                if isLocked { return .unavailable(errSecInteractionNotAllowed) }
                return saved.map { .found($0) } ?? .missing
            },
            save: { [unowned self] data in
                guard !isLocked, !saveFails else { return errSecInteractionNotAllowed }
                saved = data
                return errSecSuccess
            },
            send: { [unowned self] in requests.append($0); return reply },
            now: { [unowned self] in now })
    }

    var scope: String { ReadRequestIdentity.current(settings).scope }

    /// The connection as the iPhone sends it, for account `account`.
    func message(account: String = "a", sameNumber: Bool = false) -> [String: Any] {
        if !sameNumber { generation += 1 }
        return ConnectionSettings.watchApplicationContext(serverURL: "https://\(account).invalid", readKey: "\(account)-read",
            notificationWriteKey: "\(account)-alerts", connectivityGeneration: generation,
            recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0)))
    }

    func scope(of account: String) -> String {
        RecoveryEnergyScopeIdentity.make(baseURL: URL(string: "https://\(account).invalid"), readKey: "\(account)-read")
    }

    func grant(account: String = "a", revision: Int64 = 100, key watchKey: String? = key,
               changes: WatchGrant.Changes = .on, readsOutings: Bool? = true) -> WatchGrant {
        WatchGrant(scope: scope(of: account), revision: revision, watchKey: watchKey, changes: changes, readsOutings: readsOutings)
    }

    /// What `session(_:didReceiveApplicationContext:)` does, without its hop.
    func deliver(_ message: [String: Any]) {
        if let transfer = WatchConnectionTransfer.parse(message) { settings.applyTransferredContext(transfer) }
        settings.takeWatchGrant(WatchGrant.parse(message))
    }

    func settle(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(condition())
    }
}

@MainActor
@Suite("Watch grant on the Watch", .serialized)
struct WatchGrantHolderTests {
    // MARK: - Taking it

    @Test("With no grant the Watch has nothing to write with, whatever other keys it holds")
    func noGrant() {
        let watch = WatchFixture()
        #expect(watch.settings.configuration != nil && watch.settings.notificationWriteConfiguration != nil)
        #expect(watch.settings.watchGrant == nil)
        #expect(watch.settings.watchWriteConfiguration == nil)
    }

    @Test("A first grant, a newer one, an older one and one switched off")
    func inTurn() {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        #expect(watch.settings.watchWriteConfiguration?.key == key)
        #expect(watch.settings.watchWriteConfiguration?.url.absoluteString == "https://a.invalid")
        watch.deliver(watch.grant(revision: 101, key: "irw1_newer").message)
        #expect(watch.settings.watchWriteConfiguration?.key == "irw1_newer")
        watch.deliver(watch.grant(revision: 100).message)
        #expect(watch.settings.watchWriteConfiguration?.key == "irw1_newer")
        watch.deliver(watch.grant(revision: 102, key: nil, changes: .off).message)
        #expect(watch.settings.watchWriteConfiguration == nil)
        #expect(watch.settings.watchGrant?.changes == .off)
        #expect(watch.settings.watchGrant?.readsOutings == true, "Off for changes is not off for outings.")
    }

    @Test("The real delegate takes a grant beside a connection it has already had, and one by itself",
          .timeLimit(.minutes(1)))
    func besideAnUnchangedConnection() async throws {
        let watch = WatchFixture()
        let version = watch.settings.configurationVersion
        let energy = watch.settings.recoveryEnergySnapshot
        var repeated = watch.message(sameNumber: true)
        repeated.merge(watch.grant().message) { _, new in new }
        watch.settings.session(WCSession.default, didReceiveApplicationContext: repeated)
        try await watch.settle { watch.settings.watchWriteConfiguration?.key == key }

        // No Energy in it, so its connection cannot be read at all.
        watch.settings.session(WCSession.default, didReceiveMessage: watch.grant(revision: 101, key: "irw1_alone").message)
        try await watch.settle { watch.settings.watchWriteConfiguration?.key == "irw1_alone" }

        // The connection has not moved: no read starts again, and the player
        // stays on the screen they were on.
        #expect(watch.settings.configurationVersion == version)
        #expect(watch.settings.recoveryEnergySnapshot == energy)
    }

    @Test("The grant that comes with a new connection counts for it at once", .timeLimit(.minutes(1)))
    func withANewConnection() async throws {
        let watch = WatchFixture(connected: false)
        var first = watch.message()
        first.merge(watch.grant().message) { _, new in new }
        watch.settings.session(WCSession.default, didReceiveApplicationContext: first)
        try await watch.settle { watch.settings.watchWriteConfiguration?.key == key }
    }

    @Test("The reply to a sync brings the grant, even one with nothing else in it", .timeLimit(.minutes(1)))
    func syncReply() async throws {
        let watch = WatchFixture()
        let request = try #require(watch.settings.beginPhoneSyncRequest())
        let handler = ConnectionSettings.makePhoneSyncReplyHandler(for: watch.settings, requestID: request)
        let message = watch.grant().message
        nonisolated(unsafe) let sent = message
        await Task.detached { handler(sent) }.value
        try await watch.settle { watch.settings.watchWriteConfiguration?.key == key }
        #expect(watch.requests.isEmpty, "It holds a key now, so it asks for none.")
    }

    @Test("A message that says nothing about it takes nothing away")
    func nothingSaid() {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        watch.deliver(watch.message(sameNumber: true))
        #expect(watch.settings.watchWriteConfiguration?.key == key)
    }

    @Test("Another account's grant is not taken")
    func anotherAccounts() {
        let watch = WatchFixture()
        watch.deliver(watch.grant(account: "b").message)
        #expect(watch.settings.watchGrant == nil)
        #expect(watch.saved == nil)
    }

    @Test("Moving to another player with no new grant leaves nothing to write with")
    func connectionMoves() {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        watch.deliver(watch.message(account: "b"))
        #expect(watch.settings.configuration?.url.absoluteString == "https://b.invalid")
        #expect(watch.settings.watchWriteConfiguration == nil)
        #expect(watch.settings.watchGrant == nil, "Nor may the other player's outings be read.")
        // Back again, the key is still that player's.
        watch.deliver(watch.message(account: "a"))
        #expect(watch.settings.watchWriteConfiguration?.key == key)
    }

    @Test("Not knowing about outings leaves alone what the Watch knew")
    func outingsNotKnown() {
        let watch = WatchFixture()
        watch.deliver(watch.grant(readsOutings: true).message)
        watch.deliver(watch.grant(revision: 101, key: "irw1_newer", readsOutings: nil).message)
        #expect(watch.settings.watchGrant?.readsOutings == true)
        #expect(watch.settings.watchWriteConfiguration?.key == "irw1_newer")
        watch.deliver(watch.grant(revision: 102, readsOutings: false).message)
        #expect(watch.settings.watchGrant?.readsOutings == false)
    }

    // MARK: - Keeping it

    @Test("It is kept across launches, and one that could not be saved is not taken")
    func kept() {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        watch.restart()
        #expect(watch.settings.watchWriteConfiguration?.key == key)
        watch.saveFails = true
        watch.deliver(watch.grant(revision: 101, key: "irw1_newer").message)
        #expect(watch.settings.watchWriteConfiguration?.key == key)
        watch.saveFails = false
        watch.deliver(watch.grant(revision: 101, key: "irw1_newer").message)
        #expect(watch.settings.watchWriteConfiguration?.key == "irw1_newer")
    }

    @Test("Before the first unlock the Watch waits: it asks for nothing and forgets nothing")
    func lockedSinceRestart() async {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        watch.isLocked = true
        watch.restart()
        #expect(!watch.settings.watchGrantCanBeRead)
        #expect(watch.settings.watchWriteConfiguration == nil)
        await watch.settings.requestWatchGrant(.none)
        #expect(watch.requests.isEmpty)
        watch.deliver(watch.grant(revision: 50, key: "irw1_older").message)
        watch.isLocked = false
        #expect(watch.settings.watchGrantCanBeRead)
        #expect(watch.settings.watchWriteConfiguration?.key == key)
    }

    @Test("A connection that cannot be read yet is the same: wait, and ask for nothing")
    func lockedConnection() async {
        let suite = "watch-grant-locked-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!, activatesConnectivity: false,
            loadsStoredValues: true, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .unavailable(errSecInteractionNotAllowed) },
            watchProfileWriter: { _ in errSecInteractionNotAllowed })
        settings.watchGrantHolder = .inMemory()
        #expect(!settings.watchGrantCanBeRead)
        #expect(settings.watchGrant == nil)
    }

    @Test("The real item is the Watch app's alone, and never leaves this Watch")
    func keychainItem() throws {
        let account = "test.watchGrant.\(UUID().uuidString)"
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        defer { SecItemDelete(query as CFDictionary) }
        #expect(WatchGrantHolder.keychainAccount != "ironroad.watchConnectionProfile.v2")
        #expect(ConnectionSettings.storeData(Data("x".utf8), account: account) == errSecSuccess)
        var item: CFTypeRef?
        let read = query.merging([kSecReturnAttributes as String: true]) { _, new in new }
        #expect(SecItemCopyMatching(read as CFDictionary, &item) == errSecSuccess)
        let attributes = try #require(item as? [String: Any])
        #expect(attributes[kSecAttrAccessible as String] as? String
            == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        let group = try #require(attributes[kSecAttrAccessGroup as String] as? String)
        #expect(group.hasSuffix("uk.co.ollie.ironroad.watch"), "\(group)")
    }

    // MARK: - Asking for it

    @Test("With no key it asks, says which grant it holds, and takes the answer")
    func asks() async {
        let watch = WatchFixture()
        watch.reply = .answered(watch.grant())
        await watch.settings.requestWatchGrant(.none)
        #expect(watch.requests == [.init(reason: .none, revision: 0)])
        #expect(watch.settings.watchWriteConfiguration?.key == key)
    }

    @Test("A sync with an iPhone that sends no key asks once", .timeLimit(.minutes(1)))
    func asksAfterASync() async throws {
        let watch = WatchFixture()
        for _ in 0..<2 {
            let request = try #require(watch.settings.beginPhoneSyncRequest())
            ConnectionSettings.makePhoneSyncReplyHandler(for: watch.settings, requestID: request)([:])
            try await watch.settle { !watch.settings.isRequestingPhoneConnection && !watch.requests.isEmpty }
        }
        #expect(watch.requests == [.init(reason: .none, revision: 0)])
    }

    @Test("A refused key is asked about once, never twice in a minute or twice in one opening")
    func pace() async {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        await watch.settings.requestWatchGrant(.refused)
        #expect(watch.requests == [.init(reason: .refused, revision: 100)])
        await watch.settings.requestWatchGrant(.refused)
        watch.now += 61
        await watch.settings.requestWatchGrant(.refused)
        #expect(watch.requests.count == 1, "Once for each time the app is opened.")
        watch.settings.watchGrantHolder.appBecameActive()
        await watch.settings.requestWatchGrant(.refused)
        #expect(watch.requests.count == 2)
        watch.settings.watchGrantHolder.appBecameActive()
        watch.now += 59
        await watch.settings.requestWatchGrant(.refused)
        #expect(watch.requests.count == 2, "And never twice in a minute.")
    }

    @Test("An iPhone out of reach was not asked, so the next chance is not used up")
    func outOfReach() async {
        let watch = WatchFixture()
        watch.reply = .notSent
        await watch.settings.requestWatchGrant(.none)
        watch.reply = .answered(watch.grant())
        await watch.settings.requestWatchGrant(.none)
        #expect(watch.requests.count == 2)
        #expect(watch.settings.watchWriteConfiguration?.key == key)
    }

    @Test("It asks only for no key or a refused one, and only when connected")
    func onlyWhenThereIsAReason() async {
        let watch = WatchFixture()
        watch.deliver(watch.grant().message)
        await watch.settings.requestWatchGrant(.none)
        watch.deliver(watch.grant(revision: 101, key: nil, changes: .off).message)
        await watch.settings.requestWatchGrant(.none)
        await watch.settings.requestWatchGrant(.refused)
        watch.deliver(watch.grant(revision: 102, key: nil, changes: .unavailable).message)
        await watch.settings.requestWatchGrant(.none)
        #expect(watch.requests.isEmpty)
        let unconnected = WatchFixture(connected: false)
        await unconnected.settings.requestWatchGrant(.none)
        #expect(unconnected.requests.isEmpty)
    }

    @Test("An answer for the player before is not taken once the connection has moved")
    func answerAfterAMove() async {
        let watch = WatchFixture()
        let old = watch.grant()
        watch.settings.watchGrantHolder = WatchGrantHolder(load: { .missing }, save: { _ in errSecSuccess },
            send: { [unowned watch] _ in
                watch.deliver(watch.message(account: "b"))
                return .answered(old)
            })
        await watch.settings.requestWatchGrant(.none)
        #expect(watch.settings.watchWriteConfiguration == nil)
        #expect(watch.settings.watchGrantHolder.last == nil)
    }
}
