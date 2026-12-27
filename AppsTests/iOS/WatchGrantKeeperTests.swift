import Foundation
import IronroadCore
import Security
import SwiftUI
import Testing
import WatchConnectivity
import XCTest
@testable import Ironroad

/// Stands in for `POST` and `DELETE /watch/key`: one key for each full key, and
/// making another ends the one before it.
@MainActor
private final class FakeKeyServer {
    enum Mode { case normal, notOffered, busy, noSignal, refusesFullKey, answersWithAnotherKey }

    var mode = Mode.normal
    var living: [String: String] = [:]
    /// Each request as "POST full-1".
    var log: [String] = []
    var requests: [URLRequest] = []
    /// Runs while a request is out, before it is answered.
    var whileOut: (() async -> Void)?
    private(set) var mostOutAtOnce = 0
    private var out = 0
    private var made = 0

    var posts: Int { log.filter { $0.hasPrefix("POST") }.count }

    func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let method = request.httpMethod ?? "", full = request.value(forHTTPHeaderField: "Authorization") ?? ""
        log.append("\(method) \(full)")
        requests.append(request)
        out += 1
        defer { out -= 1 }
        mostOutAtOnce = max(mostOutAtOnce, out)
        let mode = mode
        if let whileOut { self.whileOut = nil; await whileOut() }
        func reply(_ status: Int, _ body: String = "") -> (Data, URLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        switch mode {
        case .noSignal: throw URLError(.notConnectedToInternet)
        case .notOffered: return reply(404)
        case .busy: return reply(503)
        case .refusesFullKey: return reply(401)
        case .answersWithAnotherKey: return reply(200, #"{"schemaVersion":1,"watchKey":"full-1"}"#)
        case .normal: break
        }
        if method == "DELETE" {
            living[full] = nil
            return reply(204)
        }
        made += 1
        living[full] = "irw1_fixture-\(made)"
        return reply(200, #"{"schemaVersion":1,"watchKey":"irw1_fixture-\#(made)"}"#)
    }
}

/// An iPhone with a stand-in server, session, Keychain and clock.
@MainActor
private final class PhoneFixture {
    let suite = "phone-grant-\(UUID().uuidString)"
    let settings: ConnectionSettings
    let server = FakeKeyServer()
    var presence: WatchPresence? = .init(isPaired: true, hasIronroad: true)
    var saved: Data?
    var isLocked = false
    var saveFails = false
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var savedOutingsSwitch: Bool? = true
    /// The wait before an ending is tried again is over when this yields.
    let retryIsDue = AsyncStream<Void>.makeStream()
    /// Each grant that went to the Watch, and what else happened around it.
    var sent: [WatchGrant?] = []
    var events: [String] = []
    private(set) var keeper: WatchGrantKeeper!

    init(connected: Bool = true, starts: Bool = true) {
        settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in errSecSuccess })
        if connected { connect() }
        if starts { launch() }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    func connect(host: String = "one", read: String = "read-1", full: String = "full-1") {
        #expect(settings.save(serverURLString: "https://\(host).invalid", readKey: read, appWriteKey: full,
                              notificationWriteKey: "alerts"))
    }

    /// The app launched, or launched again with what it had saved.
    func launch() {
        let server = server, retryIsDue = retryIsDue.stream
        keeper = WatchGrantKeeper(
            settings: settings,
            load: { [unowned self] in
                if isLocked { return .unavailable(errSecInteractionNotAllowed) }
                return saved.map { .found($0) } ?? .missing
            },
            save: { [unowned self] data in
                guard !isLocked, !saveFails else { return errSecInteractionNotAllowed }
                saved = data
                events.append("saved \(record.isOn ? "on" : "off")")
                return errSecSuccess
            },
            transport: { request in
                await MainActor.run { [weak self] in self?.events.append(request.httpMethod ?? "") }
                return try await server.answer(request)
            },
            presence: { [unowned self] in presence },
            savedOutingsSwitch: { [unowned self] _ in savedOutingsSwitch },
            sendToWatch: { [unowned self] in
                let grant = settings.savedWatchApplicationContext.flatMap(WatchGrant.parse)
                sent.append(grant)
                events.append("sent \(grant?.changes.rawValue ?? "nothing")")
            },
            now: { [unowned self] in now },
            retryDelay: { for await _ in retryIsDue { break } })
        let keeper = keeper!
        settings.watchGrantHandler = { [weak keeper] in await keeper?.answer($0) }
    }

    var record: WatchGrantKeeper.Record {
        saved.flatMap { try? JSONDecoder().decode(WatchGrantKeeper.Record.self, from: $0) } ?? .init()
    }

    var grant: WatchGrant? { settings.savedWatchApplicationContext.flatMap(WatchGrant.parse) }

    func refresh() async {
        keeper.refresh()
        await keeper.finishWork()
    }
}

@MainActor
@Suite("Watch grant on the iPhone", .serialized)
struct WatchGrantKeeperTests {
    // MARK: - Getting a key

    @Test("It asks once, keeps the key, and sends it beside the connection")
    func asksOnceAndKeepsIt() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1"])
        let request = try #require(phone.server.requests.first)
        #expect(request.url?.absoluteString == "https://one.invalid/watch/key")
        #expect(request.httpBody == nil)

        let grant = try #require(phone.grant)
        #expect(grant.watchKey == "irw1_fixture-1")
        #expect(grant.changes == .on)
        #expect(grant.readsOutings == true)
        #expect(grant.scope == ReadRequestIdentity.current(phone.settings).scope)
        #expect(phone.sent.last == grant)

        await phone.refresh()
        phone.launch()
        #expect(phone.grant == grant, "It goes with the first message of a launch.")
        await phone.keeper.finishWork()
        phone.now += 3_600
        await phone.refresh()
        #expect(phone.server.posts == 1)
        #expect(phone.grant == grant)
    }

    @Test("The connection beside it is what it was, and the full key never goes")
    func besideTheConnection() async throws {
        let phone = PhoneFixture(starts: false)
        let before = try #require(phone.settings.savedWatchApplicationContext)
        phone.launch()
        await phone.keeper.finishWork()
        let after = try #require(phone.settings.savedWatchApplicationContext)
        #expect(Set(after.keys) == Set(before.keys).union([WatchGrant.contextKey]))
        #expect(WatchConnectionTransfer.parse(after)?.configuration == WatchConnectionTransfer.parse(before)?.configuration)
        for (name, value) in after {
            let text = (value as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\(value)"
            #expect(name != "appWriteKey" && !text.contains("full-1") && !text.contains("appWriteKey"), "\(name)")
        }
    }

    @Test("A new full key or another address has no Watch key, so it asks at once")
    func asksAgainWhenTheConnectionChanges() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.connect(full: "full-2")
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "POST full-2"])
        #expect(phone.grant?.watchKey == "irw1_fixture-2")
        phone.connect(host: "two", full: "full-2")
        await phone.keeper.finishWork()
        #expect(phone.server.log.last == "POST full-2" && phone.server.posts == 3)
        #expect(phone.server.requests.last?.url?.host() == "two.invalid")
        #expect(phone.grant?.watchKey == "irw1_fixture-3")
    }

    @Test("Shared key, sign-in, another sign-in, a setup code: a new key each time, before the Watch asks")
    func throughEachWayOfConnecting() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        var last = try #require(phone.grant)
        for (read, full) in [("signed-in-read-1", "signed-in-1"), ("signed-in-read-2", "signed-in-2"), ("read-1", "full-1")] {
            phone.connect(read: read, full: full)
            #expect(phone.grant == nil, "The last account's grant does not go out under this one.")
            await phone.keeper.finishWork()
            let grant = try #require(phone.grant)
            #expect(phone.server.living[full] == grant.watchKey)
            #expect(grant.scope == ReadRequestIdentity.current(phone.settings).scope)
            #expect(grant.replaces(last, currentScope: grant.scope), "The Watch must take each one.")
            last = grant
        }
        #expect(phone.server.posts == 4)
    }

    @Test("It asks only with a Watch paired that has Ironroad on it, and does when one appears")
    func needsAWatch() async {
        let phone = PhoneFixture(starts: false)
        for presence in [nil, WatchPresence(isPaired: false, hasIronroad: false), .init(isPaired: true, hasIronroad: false)] {
            phone.presence = presence
            phone.launch()
            await phone.keeper.finishWork()
            #expect(phone.server.log.isEmpty)
        }
        phone.presence = .init(isPaired: true, hasIronroad: true)
        phone.settings.watchPresenceDidChange?()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1"])
    }

    @Test("A server without Watch keys: unavailable, said once, silent, and asked again at a later launch")
    func notOffered() async {
        let phone = PhoneFixture(starts: false)
        phone.server.mode = .notOffered
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.grant?.changes == .unavailable)
        #expect(phone.grant?.watchKey == nil)
        phone.now += 3_600
        await phone.refresh()
        _ = await phone.keeper.answer(.init(reason: .none, revision: 0))
        #expect(phone.server.posts == 1)
        #expect(phone.keeper.isOn && !phone.keeper.isTurningOff)

        let sent = phone.sent.count
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.posts == 2)
        #expect(phone.sent.count == sent, "The Watch already knows.")
        phone.server.mode = .normal
        phone.now += 3_600
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.grant?.changes == .on && phone.grant?.watchKey == "irw1_fixture-1")
    }

    @Test("Without the full key there is nothing to ask with")
    func noFullKey() async {
        let phone = PhoneFixture(connected: false, starts: false)
        phone.connect(full: "")
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log.isEmpty)
        #expect(phone.grant?.changes == .unavailable)
        #expect(phone.grant?.readsOutings == true)
    }

    @Test("Refused, busy, no signal or a key of another kind: no key, no fuss, and it asks again later")
    func failures() async {
        for mode in [FakeKeyServer.Mode.refusesFullKey, .busy, .noSignal, .answersWithAnotherKey] {
            let phone = PhoneFixture(starts: false)
            phone.server.mode = mode
            phone.launch()
            await phone.keeper.finishWork()
            #expect(phone.grant?.watchKey == nil, "\(mode)")
            #expect(phone.grant?.changes == .on, "\(mode)")
            await phone.refresh()
            #expect(phone.server.posts == 1, "\(mode): not twice in a minute")
            phone.server.mode = .normal
            phone.now += 61
            await phone.refresh()
            #expect(phone.grant?.watchKey == "irw1_fixture-1", "\(mode)")
        }
    }

    @Test("Connected elsewhere while the server was answering: that key is not this connection's")
    func connectionMovesMeanwhile() async {
        let phone = PhoneFixture(starts: false)
        phone.server.whileOut = { [unowned phone] in phone.connect(host: "two", read: "read-2", full: "full-2") }
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "POST full-2"])
        #expect(phone.grant?.watchKey == "irw1_fixture-2")
        #expect(!phone.sent.contains { $0?.watchKey == "irw1_fixture-1" })
    }

    // MARK: - The switch

    @Test("Off is saved first, then said to the Watch, then to the server")
    func turningOff() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.events = []
        phone.keeper.setOn(false)
        #expect(phone.events == ["saved off", "sent off"], "All before the server is asked.")
        #expect(phone.grant?.watchKey == nil && phone.grant?.changes == .off)
        #expect(phone.keeper.isTurningOff)
        await phone.keeper.finishWork()
        #expect(phone.events == ["saved off", "sent off", "DELETE", "saved off"])
        #expect(!phone.keeper.isOn && !phone.keeper.isTurningOff)
        #expect(phone.server.living.isEmpty)
        // And it stays that way.
        phone.now += 3_600
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "DELETE full-1"])
        #expect(!phone.keeper.isOn)
    }

    @Test("Off with no signal keeps trying at each launch until the server has answered")
    func offWithNoSignal() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.server.mode = .noSignal
        phone.keeper.setOn(false)
        await phone.keeper.finishWork()
        #expect(phone.keeper.isTurningOff)
        #expect(phone.grant?.changes == .off, "The Watch itself hears at once.")
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.keeper.isTurningOff && phone.keeper.isShown)
        #expect(phone.server.log.filter { $0 == "DELETE full-1" }.count == 2)
        phone.server.mode = .normal
        phone.launch()
        await phone.keeper.finishWork()
        #expect(!phone.keeper.isTurningOff)
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log.filter { $0 == "DELETE full-1" }.count == 3)
        #expect(phone.server.living.isEmpty)
    }

    @Test("While the app stays open it tries again by itself", .timeLimit(.minutes(1)))
    func triesAgainByItself() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.server.mode = .noSignal
        phone.keeper.setOn(false)
        await phone.keeper.finishWork()
        phone.server.mode = .normal
        phone.retryIsDue.continuation.yield()
        while phone.keeper.isTurningOff { try await Task.sleep(for: .milliseconds(5)) }
        #expect(phone.server.log == ["POST full-1", "DELETE full-1", "DELETE full-1"])
    }

    @Test("Off with no signal, signed in again, then on: the old key is ended before the new one is made")
    func endsBeforeItMakes() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.server.mode = .noSignal
        phone.keeper.setOn(false)
        phone.connect(read: "read-2", full: "full-2")
        phone.keeper.setOn(true)
        await phone.keeper.finishWork()
        // For the server both may be the one player, with the one Watch key.
        #expect(phone.server.posts == 1)
        phone.server.mode = .normal
        await phone.refresh()
        #expect(phone.server.log.suffix(2) == ["DELETE full-1", "POST full-2"])
        #expect(phone.grant?.watchKey == phone.server.living["full-2"])
    }

    @Test("Turned off while a key was on its way: the key is thrown away and ended")
    func offDuringARequest() async {
        let phone = PhoneFixture(starts: false)
        phone.server.whileOut = { [unowned phone] in
            // Everything that can want the server, while it is busy.
            phone.keeper.setOn(false)
            phone.keeper.refresh()
            let watch = Task { await phone.keeper.answer(.init(reason: .refused, revision: 0)) }
            for _ in 0..<50 { await Task.yield() }
            #expect(!watch.isCancelled)
        }
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.mostOutAtOnce == 1, "One request at a time.")
        #expect(phone.server.log == ["POST full-1", "DELETE full-1"])
        #expect(phone.server.living.isEmpty)
        #expect(phone.grant?.watchKey == nil && phone.grant?.changes == .off)
        #expect(!phone.sent.contains { $0?.watchKey != nil })
    }

    @Test("Turned off and on again while a key was on its way: that one still does not count")
    func offAndOnDuringARequest() async {
        let phone = PhoneFixture(starts: false)
        phone.server.whileOut = { [unowned phone] in phone.keeper.setOn(false); phone.keeper.setOn(true) }
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "DELETE full-1", "POST full-1"])
        #expect(phone.grant?.watchKey == "irw1_fixture-2")
        #expect(phone.server.living["full-1"] == "irw1_fixture-2")
    }

    @Test("While it is off nothing makes a key: not a refusal, a new connection or a launch")
    func offMeansOff() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.keeper.setOn(false)
        await phone.keeper.finishWork()
        phone.now += 3_600
        let held = phone.grant?.revision ?? 0
        let answer = await phone.keeper.answer(.init(reason: .refused, revision: held))
        #expect(answer?.changes == .off && answer?.watchKey == nil)
        phone.connect(read: "read-2", full: "full-2")
        await phone.keeper.finishWork()
        #expect(phone.grant?.changes == .off)
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "DELETE full-1", "DELETE full-2"])
    }

    @Test("Connected elsewhere before a signal came back: the first server still hears of it")
    func offThenConnectedElsewhere() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.server.mode = .noSignal
        phone.keeper.setOn(false)
        phone.connect(host: "two", read: "read-2", full: "full-2")
        await phone.keeper.finishWork()
        phone.server.mode = .normal
        await phone.refresh()
        #expect(phone.server.living.isEmpty)
        #expect(!phone.keeper.isTurningOff)
        let ended = phone.server.requests.suffix(2).map { "\($0.httpMethod ?? "") \($0.url?.host() ?? "")" }
        #expect(Set(ended) == ["DELETE one.invalid", "DELETE two.invalid"])
    }

    @Test("If Off cannot be saved it stays on, and nobody is told otherwise")
    func offThatCannotBeSaved() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        let sent = phone.sent.count
        phone.saveFails = true
        phone.keeper.setOn(false)
        await phone.keeper.finishWork()
        #expect(phone.keeper.isOn)
        #expect(phone.sent.count == sent)
        #expect(phone.server.log == ["POST full-1"])
        #expect(phone.grant?.watchKey == "irw1_fixture-1")
    }

    @Test("Turning it on always makes a new key, however lately the last was made")
    func turningOn() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.keeper.setOn(false)
        phone.keeper.setOn(true)
        await phone.keeper.finishWork()
        #expect(phone.grant?.watchKey == "irw1_fixture-2")
        #expect(phone.grant?.changes == .on)
        #expect(phone.server.living["full-1"] == "irw1_fixture-2")
    }

    @Test("A server without Watch keys has answered, so nothing says it is still turning off")
    func offWhereNotOffered() async {
        let phone = PhoneFixture(starts: false)
        phone.server.mode = .notOffered
        phone.launch()
        await phone.keeper.finishWork()
        phone.keeper.setOn(false)
        await phone.keeper.finishWork()
        #expect(!phone.keeper.isOn && !phone.keeper.isTurningOff)
        // Its keys may only be switched off there, so it is asked at the next launch.
        phone.server.mode = .normal
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "DELETE full-1", "DELETE full-1"])
        #expect(phone.record.endingsOwed.isEmpty)
    }

    @Test("A Watch no longer paired ends the key, and one paired later gets its own")
    func unpaired() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        #expect(phone.keeper.isShown)
        phone.presence = .init(isPaired: false, hasIronroad: false)
        phone.settings.watchPresenceDidChange?()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1", "DELETE full-1"])
        #expect(phone.grant?.watchKey == nil)
        #expect(phone.keeper.isOn && !phone.keeper.isShown)
        phone.now += 3_600
        phone.presence = .init(isPaired: true, hasIronroad: true)
        phone.settings.watchPresenceDidChange?()
        await phone.keeper.finishWork()
        #expect(phone.grant?.watchKey == "irw1_fixture-2")
    }

    @Test("Unpaired with no signal: the switch stays in sight until the key is ended")
    func unpairedWithNoSignal() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.presence = .init(isPaired: false, hasIronroad: false)
        phone.server.mode = .noSignal
        await phone.refresh()
        #expect(phone.keeper.isShown)
        phone.server.mode = .normal
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.living.isEmpty)
        #expect(!phone.keeper.isShown)
    }

    @Test("A session that has not started says nothing about the Watch, so nothing is ended")
    func presenceNotKnown() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.presence = nil
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log == ["POST full-1"])
        #expect(phone.keeper.isShown, "A key exists.")
    }

    // MARK: - The Watch asks

    @Test("The Watch's request is answered with the grant alone, through the real delegate", .timeLimit(.minutes(1)))
    func answersTheWatch() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        func ask(_ message: [String: Any]) async -> (keys: [String], grant: WatchGrant?) {
            await withCheckedContinuation { continuation in
                phone.settings.session(WCSession.default, didReceiveMessage: message) { reply in
                    continuation.resume(returning: (reply.keys.sorted(), WatchGrant.parse(reply)))
                }
            }
        }
        let request = WatchGrantRequest(reason: .none, revision: 0).message
        let answer = await ask(request)
        #expect(answer.keys == ["watchGrant"])
        #expect(answer.grant == phone.grant)
        #expect(answer.grant?.watchKey == "irw1_fixture-1")
        // Not set up yet, as an older iPhone: an empty answer.
        phone.settings.watchGrantHandler = nil
        #expect(await ask(request).keys.isEmpty)
    }

    @Test("Asked with no screen open, it says whether outings are read, or that it does not know")
    func askedWithNoScreen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let documents = CardioAwardPersistence(rootOverride: directory)
        let phone = PhoneFixture(starts: false)
        let scope = ReadRequestIdentity.current(phone.settings).scope
        // The store has not started, as when the Watch wakes the app.
        let store = CardioAwardStore(settings: phone.settings, persistence: documents, healthKit: SilentHealth())
        #expect(!store.enabled)

        var document = CardioAwardLocalDocument(activationAt: phone.now)
        document.enabled = true
        try await documents.save(document, scope: scope)
        #expect(await CardioAwardStore.savedSwitch(scope: scope, persistence: documents) == true)
        phone.savedOutingsSwitch = await CardioAwardStore.savedSwitch(scope: scope, persistence: documents)
        phone.launch()
        #expect(await phone.keeper.answer(.init(reason: .none, revision: 0))?.readsOutings == true)

        document.enabled = false
        try await documents.save(document, scope: scope)
        #expect(await CardioAwardStore.savedSwitch(scope: scope, persistence: documents) == false)
        #expect(await CardioAwardStore.savedSwitch(scope: "another", persistence: documents) == false, "Never turned on there.")
    }

    @Test("A saved switch that cannot be read is not known, and is left where it was")
    func unreadableOutingsSwitch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let documents = CardioAwardPersistence(rootOverride: directory)
        try await documents.save(CardioAwardLocalDocument(activationAt: Date()), scope: "account")
        let folder = directory.appendingPathComponent("Ironroad/CardioAwards")
        let file = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        for damaged in ["nonsense", #"{"schemaVersion":2,"enabled":false}"#, #"{"schemaVersion":1}"#] {
            try Data(damaged.utf8).write(to: file)
            #expect(await CardioAwardStore.savedSwitch(scope: "account", persistence: documents) == nil, "\(damaged)")
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [file.lastPathComponent])

        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        #expect(phone.grant?.readsOutings == true)
        phone.savedOutingsSwitch = nil
        let sent = phone.sent.count
        await phone.refresh()
        #expect(phone.sent.count == sent, "Not known is not news.")
        let fresh = PhoneFixture(starts: false)
        fresh.savedOutingsSwitch = nil
        fresh.launch()
        let answer = await fresh.keeper.answer(.init(reason: .none, revision: 0))
        #expect(answer?.watchKey != nil && answer?.readsOutings == nil)
    }

    @Test("Turning \"Recorded workouts\" on or off sends a new grant with the same key", .timeLimit(.minutes(1)))
    func outingsSwitchChanges() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let phone = PhoneFixture(starts: false)
        phone.savedOutingsSwitch = false
        phone.launch()
        await phone.keeper.finishWork()
        let before = try #require(phone.grant)
        #expect(before.readsOutings == false)
        let store = CardioAwardStore(settings: phone.settings, persistence: CardioAwardPersistence(rootOverride: directory),
                                     healthKit: SilentHealth())
        phone.keeper.follow(store)
        await store.start()
        phone.savedOutingsSwitch = true
        await store.setEnabled(true)
        await phone.keeper.finishWork()
        let after = try #require(phone.grant)
        #expect(after.readsOutings == true)
        #expect(after.watchKey == before.watchKey && after.revision > before.revision)
        #expect(phone.sent.last == after)
        #expect(phone.server.posts == 1)
    }

    @Test("A Watch that is behind gets what the iPhone has, and the server is not asked")
    func watchIsBehind() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        phone.now += 3_600
        let held = phone.grant
        let answer = await phone.keeper.answer(.init(reason: .refused, revision: (held?.revision ?? 0) - 1))
        #expect(answer == held)
        #expect(await phone.keeper.answer(.init(reason: .none, revision: 0)) == held)
        #expect(phone.server.posts == 1)
    }

    @Test("The latest key refused: a new one, but not twice in a minute")
    func latestKeyRefused() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        let held = try #require(phone.grant)
        let soon = await phone.keeper.answer(.init(reason: .refused, revision: held.revision))
        #expect(soon == held && phone.server.posts == 1)
        phone.now += 61
        let renewed = try #require(await phone.keeper.answer(.init(reason: .refused, revision: held.revision)))
        #expect(renewed.watchKey == "irw1_fixture-2")
        #expect(renewed.revision > held.revision)
        #expect(phone.server.posts == 2)
    }

    @Test("A refusal the server cannot settle keeps the key it had")
    func refusedAndNoSignal() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        let held = try #require(phone.grant)
        phone.now += 61
        phone.server.mode = .noSignal
        let answer = await phone.keeper.answer(.init(reason: .refused, revision: held.revision))
        #expect(answer?.watchKey == held.watchKey)
    }

    @Test("A new number always passes the Watch's own, so it is always taken")
    func numberPassesTheWatchs() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        let ahead = try #require(phone.grant).revision + 1_000_000
        for request in [WatchGrantRequest(reason: .none, revision: ahead), .init(reason: .refused, revision: ahead * 2)] {
            let answer = try #require(await phone.keeper.answer(request))
            #expect(answer.revision == request.revision + 1)
            #expect(answer.watchKey == "irw1_fixture-1")
            #expect(phone.grant == answer)
        }
    }

    @Test("The Watch asking is a Watch that is there, whatever the session says")
    func askingIsPresence() async {
        let phone = PhoneFixture(starts: false)
        phone.presence = nil
        phone.launch()
        await phone.keeper.finishWork()
        #expect(phone.server.log.isEmpty)
        let answer = await phone.keeper.answer(.init(reason: .none, revision: 0))
        #expect(answer?.watchKey == "irw1_fixture-1")
    }

    // MARK: - What is saved

    @Test("Not unlocked since a restart: it says nothing and asks nothing, then goes on as before")
    func locked() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        let held = phone.grant
        phone.isLocked = true
        phone.settings.watchGrantToSend = nil
        phone.launch()
        #expect(await phone.keeper.answer(.init(reason: .none, revision: 0)) == nil)
        phone.keeper.setOn(false)
        #expect(!phone.keeper.isShown && phone.server.posts == 1)
        phone.isLocked = false
        await phone.refresh()
        #expect(phone.keeper.isShown && phone.keeper.isOn)
        #expect(phone.grant == held && phone.server.posts == 1)
    }

    @Test("A record that is damaged reads as off, because the player may have turned it off")
    func damagedRecord() async {
        let phone = PhoneFixture(starts: false)
        phone.saved = Data("nonsense".utf8)
        phone.launch()
        await phone.keeper.finishWork()
        #expect(!phone.keeper.isOn)
        #expect(phone.server.posts == 0)
    }

    @Test("An app under review does nothing at all")
    func notPermitted() async {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        let keeper = WatchGrantKeeper(settings: phone.settings, load: { Issue.record("read"); return .missing },
            save: { _ in Issue.record("saved"); return errSecSuccess },
            transport: { _ in Issue.record("sent"); throw URLError(.cancelled) },
            presence: { .init(isPaired: true, hasIronroad: true) }, permitsWork: { false })
        keeper.refresh()
        keeper.setOn(false)
        #expect(await keeper.answer(.init(reason: .none, revision: 0)) == nil)
        await keeper.finishWork()
        #expect(!keeper.isShown)
    }

    @Test("No key is printed, by a connection kept for ending one or by the record around it")
    func redacted() {
        var record = WatchGrantKeeper.Record()
        record.owe(.init(url: URL(string: "https://one.invalid")!, appWriteKey: "full-1"))
        record.grant = .init(scope: "a", revision: 1, watchKey: "irw1_fixture-1", changes: .on, readsOutings: nil)
        var text = "\(record) \(String(reflecting: record))"
        dump(record, to: &text)
        #expect(!text.contains("full-1") && !text.contains("irw1_"))
        let connection = WatchKeyConnection(url: URL(string: "https://one.invalid")!, appWriteKey: "full-1")
        #expect(!connection.fingerprint.contains("full-1"))
        #expect(connection.fingerprint != WatchKeyConnection(url: connection.url, appWriteKey: "full-2").fingerprint)
    }
}

/// Health with nothing in it.
@MainActor
private final class SilentHealth: CardioHealthReading {
    var isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    func requestReadAuthorization() async throws {}
    func startObserving() async {}
    func stopObserving() async {}
    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitWorkoutChanges {
        .init(addedWorkouts: [], deletedWorkoutIDs: [], anchorData: Data([1]))
    }
    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout] { [] }
    func maximumHeartRate(inYearEnding end: Date) async throws -> Double? { nil }
    func ageInYears(at date: Date) throws -> Double? { nil }
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double? { nil }
}

@MainActor
final class WatchChangesSettingsPresentationTests: XCTestCase {
    /// The switch must never say off before a server has, and every word of it
    /// must be there on the narrowest phones.
    func testTheSwitchSaysWhatIsTrue() async throws {
        let phone = PhoneFixture()
        await phone.keeper.finishWork()
        try await expect(phone, "on", "watch can make changes", "without this iphone")
        phone.server.mode = .noSignal
        phone.keeper.setOn(false)
        await phone.keeper.finishWork()
        try await expect(phone, "turning-off", "watch can make changes", "turning off")
        phone.server.mode = .normal
        await phone.refresh()
        try await expect(phone, "off", "watch can make changes", "get notices")
        phone.presence = nil
        phone.launch()
        await phone.keeper.finishWork()
        XCTAssertFalse(phone.keeper.isShown, "No Watch and no key: nothing to switch.")
        let text = try await expect(phone, "no-watch", "sound")
        XCTAssertFalse(text.contains("watch can make changes"), text)
    }

    /// Text is read off the screen, in small letters.
    @discardableResult
    private func expect(_ phone: PhoneFixture, _ name: String, _ words: String...) async throws -> String {
        var text = ""
        for width: CGFloat in [390, 320] {
            let host = try WorkoutViewHost(VStack(spacing: 0) {
                CelebrationSoundsRow(settings: phone.settings)
                SettingsWatchChangesRow(keeper: phone.keeper)
            }.background(IronroadStyle.inset).frame(width: width).preferredColorScheme(.dark))
            defer { host.close() }
            text = try await host.renderedText(test: self, name: "watch-changes-\(name)-\(Int(width))") { text in
                words.allSatisfy(text.contains)
            }
            for word in words { XCTAssertTrue(text.contains(word), "\(name) \(Int(width)): \(text)") }
        }
        return text
    }
}
