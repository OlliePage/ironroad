import Foundation
import IronroadCore
import Security
import Testing
@testable import Ironroad

private let key = "irw1_fixture-watch-key"

/// Stands in for the server, and for the signal on the way there.
@MainActor
final class FakeWire {
    enum Answer { case reply(Int, Data), fails(URLError.Code), cancelled }

    var answer = Answer.reply(200, Data())
    private(set) var requests: [URLRequest] = []
    /// Runs once, while a request is out and before it is answered.
    var whileOut: (() -> Void)?

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        if let whileOut { self.whileOut = nil; whileOut() }
        switch answer {
        case .reply(let status, let body):
            return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .fails(let code): throw URLError(code)
        case .cancelled: throw CancellationError()
        }
    }
}

/// A connected Watch with a stand-in server, Keychain and iPhone.
@MainActor
final class ActionFixture {
    let suite = "watch-actions-\(UUID().uuidString)"
    let settings: ConnectionSettings
    let wire = FakeWire()
    let actions: WatchActions
    /// What the Watch asked the iPhone for.
    private(set) var asked: [WatchGrantRequest] = []
    private var generation: Int64 = 0

    init(connected: Bool = true, holdsKey: Bool = true) {
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        self.settings = settings
        actions = WatchActions(settings: settings, transport: { [wire] in try await wire.send($0) })
        restart()
        if connected { connect("a") }
        if holdsKey { take() }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    /// An action asks the iPhone without waiting, so that can outlast this.
    func restart(locked: Bool = false) {
        settings.watchGrantHolder = WatchGrantHolder(
            load: { locked ? .unavailable(errSecInteractionNotAllowed) : .missing },
            save: { _ in errSecSuccess },
            send: { [weak self] in self?.asked.append($0); return .answered(nil) },
            now: { Date(timeIntervalSince1970: 1_800_000_000) })
    }

    /// The connection as the iPhone sends it. `alerts` can change without the account changing.
    func connect(_ account: String, alerts: String = "alerts") {
        generation += 1
        let message = ConnectionSettings.watchApplicationContext(serverURL: "https://\(account).invalid/api",
            readKey: "\(account)-read", notificationWriteKey: alerts, connectivityGeneration: generation,
            recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0)))
        #expect(WatchConnectionTransfer.parse(message).map { settings.applyTransferredContext($0) } == true)
    }

    func take(account: String = "a", revision: Int64 = 100, key watchKey: String? = key,
              changes: WatchGrant.Changes = .on) {
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: URL(string: "https://\(account).invalid/api"),
                                                     readKey: "\(account)-read")
        settings.takeWatchGrant(.init(scope: scope, revision: revision, watchKey: watchKey, changes: changes, readsOutings: true))
    }

    /// Lets anything the last action left running on the main actor have its turn.
    func finishAsking() async { for _ in 0..<50 { await Task.yield() } }
}

/// What came of an action, whichever one it was.
private enum Ending: Equatable {
    case done, refused(String), notSent(WatchNotSent), unanswered, superseded

    init<Value, Refusal>(_ result: WatchActionResult<Value, Refusal>) {
        self = switch result {
        case .done: .done
        case .refused(let refusal): .refused("\(refusal)")
        case .notSent(let reason): .notSent(reason)
        case .unanswered: .unanswered
        case .superseded: .superseded
        }
    }
}

/// One of each action, so that a rule for all of them is tried on all of them.
@MainActor
private struct Attempt {
    let name: String
    let request: String
    /// The server's answer when all is well.
    let reply: Data
    let run: (WatchActions) async -> Ending

    static let lamp = LampSpendRequest(requestID: "lamp-0f8fad5b-d9cb-469f-a165-70867728950e", itemID: "lamp_lesser",
                                       skill: .quads, quantity: 1)
    static let shake = ItemDrinkRequest(requestID: "0f8fad5b-d9cb-469f-a165-70867728950e", itemID: "protein_shake")
    static let bag = BagPayload(stacks: [.init(itemID: "leather_hood", quantity: 1)],
                                worn: [.init(slot: "head", itemID: "leather_hood")], coins: 0)

    static func lampReply(id: String = lamp.requestID) -> LampSpendResponse {
        .init(requestID: id, itemID: lamp.itemID, skill: lamp.skill, quantity: 1, xpByLamp: [412],
              levelBefore: 27, levelAfter: 28, bag: bag, duplicate: false)
    }

    static func all() throws -> [Attempt] {
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        let choice = EquipmentDiscoveryActionRequest(operationID: "0f8fad5b-d9cb-469f-a165-70867728950e", choice: .equip,
            expectedSlotItemID: nil, expectedEquipmentStateToken: find.equipmentStateToken)
        return [
            .init(name: "box", request: "POST /api/drops/w1/open",
                  reply: try APIJSONCoding.encode(OpenDropsResponse(workoutID: "w1", items: [.init(itemID: "lamp_lesser", quantity: 1)],
                                                                   opened: true, duplicate: false)),
                  run: { .init(await $0.openBox("w1")) }),
            .init(name: "lamp", request: "POST /api/bag/lamps/spend", reply: try APIJSONCoding.encode(lampReply()),
                  run: { .init(await $0.rubLamp(lamp)) }),
            .init(name: "wear", request: "PUT /api/bag/worn/head", reply: try APIJSONCoding.encode(bag),
                  run: { .init(await $0.wear(itemID: "leather_hood", slot: .head)) }),
            // This route writes its dates as plain numbers, unlike the others.
            .init(name: "barbell", request: "PUT /api/equipment/slots/weapon",
                  reply: try JSONEncoder().encode(EquipmentStatePayload(items: [.init(item: EquipmentCatalog.ironboundBarbell,
                      sourceWorkoutID: "w1", acquiredAt: Date(timeIntervalSince1970: 1_799_000_000), isEquipped: true)])),
                  run: { .init(await $0.wearBarbell(slot: .weapon, itemID: .ironboundBarbell, copyID: "ironbound_barbell@w1")) }),
            .init(name: "shake", request: "POST /api/bag/drink",
                  reply: try APIJSONCoding.encode(ItemDrinkResponse(bag: bag, itemID: shake.itemID, message: "Drunk.", duplicate: false)),
                  run: { .init(await $0.drink(shake)) }),
            .init(name: "find", request: "POST /api/equipment-discoveries/\(find.id)/action", reply: try APIJSONCoding.encode(find),
                  run: { .init(await $0.actOnFind(id: find.id, request: choice)) }),
            .init(name: "question", request: "POST /api/activities/questions/r1/answer",
                  reply: try APIJSONCoding.encode(ActivityAnswerReceiptPayload(recordID: "r1", answer: .same, activityIDs: ["a1"],
                                                                              duplicate: false)),
                  run: { .init(await $0.answer(recordID: "r1", answer: .same)) })
        ]
    }
}

private func refusal(_ code: String, _ message: String = "Said by the server.") -> Data {
    Data(#"{"error":{"code":"\#(code)","message":"\#(message)"}}"#.utf8)
}

@MainActor
@Suite("Watch actions", .serialized)
struct WatchActionsTests {
    // MARK: - Sending

    @Test("Each action goes to its own route with the Watch's own key, and brings back the answer")
    func eachArrives() async throws {
        for attempt in try Attempt.all() {
            let watch = ActionFixture()
            watch.wire.answer = .reply(200, attempt.reply)
            #expect(await attempt.run(watch.actions) == .done, "\(attempt.name)")
            #expect(watch.wire.requests.map { "\($0.httpMethod ?? "") \($0.url?.path ?? "")" } == [attempt.request])
            #expect(watch.wire.requests.first?.url?.host == "a.invalid")
            #expect(watch.wire.requests.first?.value(forHTTPHeaderField: "Authorization") == key, "\(attempt.name)")
            #expect(watch.asked.isEmpty)
        }
    }

    @Test("What is asked for reaches the server as it was asked, and its answer comes back whole")
    func bodies() async throws {
        func sent(_ wire: FakeWire) throws -> [String: String] {
            let body = try #require(wire.requests.last?.httpBody)
            let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            return object.mapValues { "\($0)" }
        }
        let watch = ActionFixture()
        watch.wire.answer = .reply(200, try APIJSONCoding.encode(Attempt.lampReply()))
        #expect(await watch.actions.rubLamp(Attempt.lamp) == .done(Attempt.lampReply()))
        #expect(try sent(watch.wire) == ["requestID": Attempt.lamp.requestID, "itemID": "lamp_lesser", "skill": "quads", "quantity": "1"])
        watch.wire.answer = .reply(200, try APIJSONCoding.encode(Attempt.bag))
        #expect(await watch.actions.wear(itemID: "leather_hood", slot: .head) == .done(Attempt.bag))
        #expect(try sent(watch.wire) == ["itemID": "leather_hood"])
        // Nothing in the slot: that is how a piece comes off.
        _ = await watch.actions.wear(itemID: nil, slot: .ring)
        #expect(try sent(watch.wire) == ["itemID": "<null>"])
        #expect(watch.wire.requests.last?.url?.path == "/api/bag/worn/ring")
        watch.wire.answer = .reply(200, try JSONEncoder().encode(EquipmentStatePayload.empty))
        _ = await watch.actions.wearBarbell(slot: .weapon, itemID: .ironboundBarbell, copyID: "ironbound_barbell@w1")
        #expect(try sent(watch.wire)["copyID"] == "ironbound_barbell@w1")
        #expect(await watch.actions.wearBarbell(slot: .weapon, itemID: nil, copyID: nil) == .done(.empty))
        #expect(try sent(watch.wire)["itemID"] == "<null>")
    }

    /// The server's half is `WatchGearJourneyTests`, which gives these to the whole server.
    @Test("Gear is asked for in exactly the requests that the server's tests are given")
    func gearAsTheServerIsGivenIt() async throws {
        struct Sent: Decodable { let method: String, path: String, body: String? }
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../game/tests/Fixtures/watch-gear/requests.json")
        let requests = try JSONDecoder().decode([String: Sent].self, from: Data(contentsOf: file.standardized))
        let actions: [(name: String, act: @MainActor (WatchActions) async -> Void)] = [
            ("openBox", { _ = await $0.openBox("first") }),
            ("wearHood", { _ = await $0.wear(itemID: "leather_hood", slot: .head) }),
            ("wearHelm", { _ = await $0.wear(itemID: "blackiron_helm", slot: .head) }),
            ("takeOff", { _ = await $0.wear(itemID: nil, slot: .head) })
        ]
        #expect(Set(actions.map { $0.name }) == Set(requests.keys))
        for (name, act) in actions {
            let watch = ActionFixture()
            await act(watch.actions)
            #expect(watch.wire.requests.count == 1, "\(name)")
            let sent = try #require(watch.wire.requests.first)
            let asked = try #require(requests[name])
            #expect(sent.httpMethod == asked.method && sent.url?.path == "/api" + asked.path, "\(name)")
            #expect(sent.httpBody.map { String(decoding: $0, as: UTF8.self) } == asked.body, "\(name)")
        }
    }

    @Test("With no key for this account nothing is sent, and the player is told why")
    func nothingToSendWith() async throws {
        let cases: [(String, WatchNotSent, () -> ActionFixture)] = [
            ("no grant yet", .noKey, { ActionFixture(holdsKey: false) }),
            ("never connected", .noKey, { ActionFixture(connected: false, holdsKey: false) }),
            ("another account's", .noKey, { let watch = ActionFixture(); watch.connect("b"); return watch }),
            ("not possible", .notPossible, { let watch = ActionFixture(); watch.take(revision: 101, key: nil, changes: .unavailable); return watch }),
            ("switched off", .changesOff, { let watch = ActionFixture(); watch.take(revision: 101, key: nil, changes: .off); return watch }),
            // Not unlocked since it restarted: "try later", never "no key".
            ("locked", .unreachable, { let watch = ActionFixture(); watch.restart(locked: true); return watch })
        ]
        for (name, reason, make) in cases {
            for attempt in try Attempt.all() {
                let watch = make()
                watch.wire.answer = .reply(200, attempt.reply)
                #expect(await attempt.run(watch.actions) == .notSent(reason), "\(name), \(attempt.name)")
                #expect(watch.wire.requests.isEmpty, "\(name), \(attempt.name)")
            }
        }
    }

    @Test("Having no key, it asks the iPhone for one; being off or locked, or told there is none to be had, it does not")
    func asksForAMissingKey() async {
        let none = ActionFixture(holdsKey: false)
        _ = await none.actions.openBox("w1")
        await none.finishAsking()
        #expect(none.asked == [.init(reason: .none, revision: 0)])
        let off = ActionFixture()
        off.take(revision: 101, key: nil, changes: .off)
        let impossible = ActionFixture()
        impossible.take(revision: 101, key: nil, changes: .unavailable)
        let locked = ActionFixture()
        locked.restart(locked: true)
        for watch in [off, impossible, locked] {
            _ = await watch.actions.openBox("w1")
            await watch.finishAsking()
            #expect(watch.asked.isEmpty)
        }
    }

    // MARK: - What a failure proves

    @Test("Only an error that proves nothing left the Watch says so", arguments: [
        (URLError.Code.notConnectedToInternet, WatchNotSent.noSignal), (.dataNotAllowed, .noSignal),
        (.internationalRoamingOff, .noSignal), (.cannotFindHost, .unreachable), (.cannotConnectToHost, .unreachable),
        (.dnsLookupFailed, .unreachable), (.secureConnectionFailed, .unreachable)
    ])
    func provedUnsent(code: URLError.Code, reason: WatchNotSent) async throws {
        for attempt in try Attempt.all() {
            let watch = ActionFixture()
            watch.wire.answer = .fails(code)
            #expect(await attempt.run(watch.actions) == .notSent(reason), "\(attempt.name)")
            await watch.finishAsking()
            #expect(watch.asked.isEmpty, "\(attempt.name)")
        }
    }

    @Test("Anything else is no answer yet: the server may have done it")
    func noAnswer() async throws {
        var answers: [FakeWire.Answer] = [URLError.Code.timedOut, .networkConnectionLost, .cancelled, .badServerResponse, .unknown]
            .map { .fails($0) }
        answers.append(.cancelled)
        answers += [413, 429, 500, 502, 503, 302].map { .reply($0, refusal("service_unavailable")) }
        // A page a Wi-Fi network puts in the way answers for the server.
        answers.append(.reply(200, Data("<html>".utf8)))
        for answer in answers {
            for attempt in try Attempt.all() {
                let watch = ActionFixture()
                watch.wire.answer = answer
                #expect(await attempt.run(watch.actions) == .unanswered, "\(answer), \(attempt.name)")
                await watch.finishAsking()
                #expect(watch.asked.isEmpty)
            }
        }
    }

    @Test("A key the server no longer knows costs this action, and the iPhone is asked for another, once")
    func keyRefused() async throws {
        for attempt in try Attempt.all() {
            let watch = ActionFixture()
            watch.wire.answer = .reply(401, refusal("unauthorized"))
            for _ in 0..<2 {
                #expect(await attempt.run(watch.actions) == .notSent(.keyRefused), "\(attempt.name)")
                await watch.finishAsking()
            }
            #expect(watch.asked == [.init(reason: .refused, revision: 100)], "\(attempt.name)")
            #expect(watch.wire.requests.count == 2, "The Watch keeps the key it has until it gets another.")
        }
    }

    @Test("A good key on a shut route costs that one action, and never asks for another key")
    func notAllowed() async throws {
        for attempt in try Attempt.all() {
            let watch = ActionFixture()
            watch.wire.answer = .reply(403, refusal("key_not_allowed"))
            #expect(await attempt.run(watch.actions) == .notSent(.notAllowed), "\(attempt.name)")
            await watch.finishAsking()
            #expect(watch.asked.isEmpty, "\(attempt.name)")
        }
    }

    @Test("A new key that came while the old one was being refused is not reported as refused")
    func replacedWhileOut() async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(401, Data())
        watch.wire.whileOut = { watch.take(revision: 101, key: "irw1_newer") }
        #expect(await watch.actions.openBox("w1") == .notSent(.keyRefused))
        await watch.finishAsking()
        #expect(watch.asked.isEmpty)
        #expect(watch.settings.watchWriteConfiguration?.key == "irw1_newer")
    }

    // MARK: - What the server said

    /// An action that hands over everything it was told, or nothing at all.
    private func refusedOpening(_ watch: ActionFixture, naming: (ServerRefusal) -> String?) async
        -> WatchActionResult<OpenDropsResponse, String> {
        await watch.actions.send { try await $0.client.openDrop(workoutID: "w1") } refused: { _, answer in
            answer.flatMap(naming)
        }
    }

    private func words(_ answer: ServerRefusal) -> String {
        [String(answer.status), answer.code ?? "-", answer.message ?? "-", answer.reason ?? "-"].joined(separator: "|")
    }

    @Test("A refusal with a name of its own reaches the action with all the server said")
    func aNamedRefusalReachesTheAction() async {
        let off = refusal("train_off", "Train is switched off.")
        let other = Data(#"{"error":{"code":"other_copy","message":"Already logged.","reason":"same_lift"},"copy":"w2"}"#.utf8)
        for (status, body, expected) in [(403, off, "403|train_off|Train is switched off.|-"),
                                         (409, other, "409|other_copy|Already logged.|same_lift")] {
            let watch = ActionFixture()
            watch.wire.answer = .reply(status, body)
            var whole: Data?
            let result = await refusedOpening(watch) { whole = $0.body; return words($0) }
            #expect(result == .refused(expected))
            #expect(whole == body, "A refusal may carry more than its words.")
        }
    }

    @Test("A route shut to the Watch's key is never the action's to explain")
    func aShutRouteIsNeverTheActions() async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(403, refusal("key_not_allowed"))
        var askedTheAction = false
        let result = await refusedOpening(watch) { askedTheAction = true; return words($0) }
        #expect(result == .notSent(.notAllowed))
        #expect(!askedTheAction)
    }

    @Test("A refusal that is not the server's JSON has no words, and ends as it did before")
    func anUnreadableRefusal() async {
        for body in [Data("<html>".utf8), Data()] {
            for (status, expected) in [(403, WatchActionResult<OpenDropsResponse, String>.notSent(.notAllowed)),
                                       (409, .unanswered)] {
                let watch = ActionFixture()
                watch.wire.answer = .reply(status, body)
                var heard: [String] = []
                let result = await refusedOpening(watch) { heard.append(words($0)); return nil }
                #expect(result == expected, "\(status)")
                #expect(heard == ["\(status)|-|-|-"])
            }
        }
    }

    @Test("A request that was answered twice is refused in the second answer's words")
    func aRefusalIsTheLastAnswer() async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(409, refusal("first", "The first."))
        let result: WatchActionResult<String, String> = await watch.actions.send { way in
            _ = try await way.transport(URLRequest(url: way.url))
            watch.wire.answer = .reply(409, refusal("second", "The second."))
            _ = try await way.transport(URLRequest(url: way.url))
            throw SkillsAPIError.conflict
        } refused: { _, answer in
            answer.map(words)
        }
        #expect(result == .refused("409|second|The second.|-"))
    }

    // MARK: - The account moving

    @Test("An answer for the player before is dropped, whatever it says, and the old key goes nowhere again")
    func accountMoves() async throws {
        for attempt in try Attempt.all() {
            for answer in [FakeWire.Answer.reply(200, attempt.reply), .reply(401, Data()), .reply(403, Data()),
                           .reply(404, refusal("gone")), .reply(409, refusal("conflict")), .fails(.notConnectedToInternet),
                           .fails(.timedOut)] {
                let watch = ActionFixture()
                watch.wire.answer = answer
                watch.wire.whileOut = { watch.connect("b") }
                #expect(await attempt.run(watch.actions) == .superseded, "\(answer), \(attempt.name)")
                await watch.finishAsking()
                #expect(watch.asked.isEmpty, "The new player's key was not the one refused.")
                #expect(await attempt.run(watch.actions) == .notSent(.noKey))
                #expect(watch.wire.requests.count == 1, "\(answer), \(attempt.name)")
            }
        }
    }

    @Test("A connection saved again for the same player, or a key replaced, does not lose the answer")
    func sameAccount() async throws {
        for attempt in try Attempt.all() {
            let watch = ActionFixture()
            watch.wire.answer = .reply(200, attempt.reply)
            watch.wire.whileOut = {
                watch.connect("a", alerts: "other-alerts")
                watch.take(revision: 101, key: "irw1_newer")
            }
            #expect(await attempt.run(watch.actions) == .done, "\(attempt.name)")
            #expect(watch.settings.watchWriteConfiguration?.key == "irw1_newer")
        }
    }

    // MARK: - What the server refuses

    @Test("A box that is not ready and one that has gone are told apart")
    func boxRefusals() async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(409, refusal("drops_pending"))
        #expect(await watch.actions.openBox("w1") == .refused(.notReady))
        watch.wire.answer = .reply(404, refusal("unknown_workout"))
        #expect(await watch.actions.openBox("w1") == .refused(.gone))
    }

    @Test("A rub is settled by its own answer or one of four refusals, and by nothing else")
    func lampRefusals() async throws {
        let watch = ActionFixture()
        for (status, code, expected) in [(409, "lamps_not_held", LampSpendRefusal.insufficientHeld),
                                         (409, "skill_at_maximum_level", .skillAtMaximumLevel),
                                         (400, "not_a_lamp", .invalidRequest), (400, "lamp_request_invalid", .invalidRequest)] {
            watch.wire.answer = .reply(status, refusal(code))
            #expect(await watch.actions.rubLamp(Attempt.lamp) == .refused(expected), "\(code)")
        }
        // The same request with other contents: this one's fate is not known.
        watch.wire.answer = .reply(409, refusal("lamp_request_conflict"))
        #expect(await watch.actions.rubLamp(Attempt.lamp) == .unanswered)
        watch.wire.answer = .reply(200, try APIJSONCoding.encode(Attempt.lampReply(id: "lamp-another")))
        #expect(await watch.actions.rubLamp(Attempt.lamp) == .unanswered)
    }

    @Test("Wearing and drinking are refused in the server's own words")
    func itemRefusals() async {
        let watch = ActionFixture()
        for (status, code) in [(409, "requirement_not_met"), (409, "item_not_owned"), (404, "item_not_found"), (400, "wrong_slot")] {
            watch.wire.answer = .reply(status, refusal(code, "Needs Endurance 25."))
            #expect(await watch.actions.wear(itemID: "leather_hood", slot: .head) == .refused("Needs Endurance 25."), "\(code)")
        }
        for (status, code) in [(409, "drink_not_held"), (409, "boost_already_waiting"), (400, "drink_has_no_effect")] {
            watch.wire.answer = .reply(status, refusal(code, "A shake is already waiting."))
            #expect(await watch.actions.drink(Attempt.shake) == .refused("A shake is already waiting."), "\(code)")
        }
        // A server without the route says nothing a player could read.
        watch.wire.answer = .reply(404, Data())
        #expect(await watch.actions.wear(itemID: nil, slot: .head) == .unanswered)
    }

    @Test("The Barbell's route sends no words, so the Watch has its own")
    func barbellRefusals() async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(404, Data())
        #expect(await watch.actions.wearBarbell(slot: .weapon, itemID: .ironboundBarbell, copyID: nil)
            == .refused(WatchActionCopy.barbellGone))
        watch.wire.answer = .reply(400, Data())
        #expect(await watch.actions.wearBarbell(slot: .weapon, itemID: .ironboundBarbell, copyID: nil)
            == .refused(WatchActionCopy.wrongSlot))
    }

    @Test("A find's refusals stay apart, because a changed slot is read again and another is not")
    func findRefusals() async throws {
        let watch = ActionFixture()
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        let request = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .keep, expectedSlotItemID: nil,
                                                      expectedEquipmentStateToken: "t")
        for (status, code, expected) in [(409, "stale_slot", EquipmentDiscoveryClientError.staleSlot),
                                         (409, "item_not_owned", .itemNotOwned), (409, "requirement_not_met", .requirementNotMet),
                                         (409, "operation_conflict", .operationConflict), (404, "find_not_found", .notFound),
                                         (400, "invalid_request", .invalidRequest)] {
            watch.wire.answer = .reply(status, refusal(code))
            #expect(await watch.actions.actOnFind(id: find.id, request: request) == .refused(expected), "\(code)")
        }
        watch.wire.answer = .reply(409, refusal("something_new"))
        #expect(await watch.actions.actOnFind(id: find.id, request: request) == .unanswered)
        // Another find's answer says nothing about this one.
        watch.wire.answer = .reply(200, try APIJSONCoding.encode(EquipmentDiscoveryProof.finds[1]))
        #expect(await watch.actions.actOnFind(id: find.id, request: request) == .unanswered)
        // A name no find can have is not sent at all.
        let sent = watch.wire.requests.count
        #expect(await watch.actions.actOnFind(id: "../bag", request: request) == .refused(.invalidRequest))
        #expect(watch.wire.requests.count == sent)
    }

    @Test("A question answered elsewhere, or gone, is settled either way")
    func questionSettled() async {
        let watch = ActionFixture()
        for (status, code) in [(409, "activity_answer_conflict"), (404, "activity_question_not_found")] {
            watch.wire.answer = .reply(status, refusal(code))
            #expect(await watch.actions.answer(recordID: "r1", answer: .separate) == .refused(.init()), "\(code)")
        }
        watch.wire.answer = .reply(400, refusal("invalid_request"))
        #expect(await watch.actions.answer(recordID: "r1", answer: .separate) == .unanswered)
    }
}

// MARK: - Reading again

/// Counts the hub's reads, and can hold its first bag back.
@MainActor
private final class HubReads {
    private(set) var counts: [WatchWorkoutHub.Reread: Int] = [:]
    var holdsFirstBag = false
    private var held: CheckedContinuation<Void, Never>?

    func note(_ what: WatchWorkoutHub.Reread) { counts[what, default: 0] += 1 }

    func bag() async -> BagPayload {
        note(.bag)
        guard holdsFirstBag, counts[.bag] == 1 else { return Attempt.bag }
        await withCheckedContinuation { held = $0 }
        return .init(stacks: [], worn: [], coins: 0)
    }

    var isHolding: Bool { held != nil }
    func release() { held?.resume(); held = nil }
}

@MainActor
@Suite("Watch reading again after a change", .serialized)
struct WatchRereadTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func makeHub(_ settings: ConnectionSettings, reads: HubReads) throws -> WatchWorkoutHub {
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        let api = WatchOutcomeAPIFake()
        coordinator.configure(settings: settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        let skills = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        return WatchWorkoutHub(settings: settings, notifications: coordinator,
            skills: .init(settings: settings, cache: .skills(rootURL: root),
                          request: { _, _ in await reads.note(.skills); return skills }),
            history: .init(settings: settings, cache: .history(rootURL: root),
                           request: { _, _ in await reads.note(.history); return .init(workouts: []) }),
            source: .init(settings: settings, cache: .syncStatus(rootURL: root),
                          validate: ReadPayloadValidation.syncStatus, request: { _, _ in .init(configured: false) }),
            results: .init(settings: settings, rootURL: root, request: { _, _ in await reads.note(.results); return page }),
            equipment: .init(settings: settings, rootURL: root, request: { _, _ in await reads.note(.equipment); return .empty }),
            bag: .init(settings: settings, rootURL: root, request: { _, _ in await reads.bag() }),
            quests: .init(settings: settings, cache: .init(kind: "watch-quests", rootURL: root, validate: WatchResourceValidation.quests),
                          validate: WatchResourceValidation.quests,
                          request: { _, _ in await reads.note(.quests); return .init(active: [], completed: []) }),
            sleep: { _ in try await Task.sleep(for: .seconds(60)) })
    }

    @Test("Only what a change touched is read again, without the hub's own pass")
    func onlyWhatIsAsked() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let watch = ActionFixture()
        for what in WatchWorkoutHub.Reread.allCases {
            let reads = HubReads()
            let hub = try makeHub(watch.settings, reads: reads)
            await hub.reread([what])
            #expect(reads.counts == [what: 1], "\(what)")
        }
        let reads = HubReads()
        let hub = try makeHub(watch.settings, reads: reads)
        await hub.reread(Set(WatchWorkoutHub.Reread.allCases))
        #expect(reads.counts == Dictionary(uniqueKeysWithValues: WatchWorkoutHub.Reread.allCases.map { ($0, 1) }))
        await hub.reread([])
        #expect(reads.counts.values.allSatisfy { $0 == 1 })
        #expect(!hub.isRefreshing)
    }

    @Test("A pass that began before the change neither delays the new bag nor puts the old one back",
          .timeLimit(.minutes(1)))
    func besideAnOlderPass() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let watch = ActionFixture()
        let reads = HubReads()
        reads.holdsFirstBag = true
        let hub = try makeHub(watch.settings, reads: reads)
        hub.setActive(true)
        defer { hub.setActive(false) }
        await hub.refresh()
        let older = Task { await hub.refreshEquipment() }
        while !reads.isHolding { try await Task.sleep(for: .milliseconds(5)) }
        await hub.reread([.bag])
        #expect(hub.isRefreshing, "The older pass is still waiting for its bag.")
        #expect(hub.bag.worn == [.head: "leather_hood"])
        reads.release()
        await older.value
        #expect(reads.counts[.bag] == 2)
        #expect(hub.bag.worn == [.head: "leather_hood"])
    }

    @Test("The hub holds the one way to act")
    func hubHoldsActions() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let watch = ActionFixture()
        let hub = try makeHub(watch.settings, reads: HubReads())
        watch.take(revision: 101, key: nil, changes: .off)
        #expect(await hub.actions.openBox("w1") == .notSent(.changesOff))
    }
}
