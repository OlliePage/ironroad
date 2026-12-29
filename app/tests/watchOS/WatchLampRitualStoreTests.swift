import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
private func makeSettings() -> ConnectionSettings {
    let settings = ConnectionSettings.preview()
    settings.serverURLString = "https://lamp-watch-test.invalid"
    settings.readKey = "secret-read"
    return settings
}

private func response(for request: LampSpendRequest, duplicate: Bool = false) -> LampSpendResponse {
    .init(requestID: request.requestID, itemID: request.itemID, skill: request.skill, quantity: 1,
          xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
}

private typealias Answer = WatchActionResult<LampSpendResponse, LampSpendRefusal>
private let refusals: [LampSpendRefusal] = [.insufficientHeld, .skillAtMaximumLevel, .invalidRequest]

/// A server that rubs lamps for whoever holds its current key, once for each
/// request ID, however often that ID comes.
@MainActor
private final class LampServer {
    var key: String
    var losesTheNextReply = false
    private(set) var asked: [LampSpendRequest] = []
    private(set) var spent: [String: LampSpendResponse] = [:]
    init(key: String) { self.key = key }

    func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        func reply(_ status: Int, _ body: Data) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let spend = try JSONDecoder().decode(LampSpendRequest.self, from: request.httpBody ?? Data())
        asked.append(spend)
        guard request.value(forHTTPHeaderField: "Authorization") == key else { return reply(401, Data("{}".utf8)) }
        let isRepeat = spent[spend.requestID] != nil
        if !isRepeat { spent[spend.requestID] = response(for: spend) }
        if losesTheNextReply { losesTheNextReply = false; throw URLError(.networkConnectionLost) }
        return reply(200, try APIJSONCoding.encode(response(for: spend, duplicate: isRepeat)))
    }
}

@MainActor
@Suite("Watch lamp ritual store", .serialized)
struct WatchLampRitualStoreTests {
    private let suiteName = "lamp-ritual-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }
    private func cleanUp() { UserDefaults(suiteName: suiteName)!.removePersistentDomain(forName: suiteName) }

    /// Runs one rub to its end on a store of its own, then hands it over.
    private func rubbed(_ answer: Answer, then: (WatchLampRitualStore) async -> Void) async {
        let suite = "lamp-ritual-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: suite)!) { _ in answer }
        await store.rub(grade: .lesser, skill: .quads)
        await then(store)
    }

    @Test("A first send that changed nothing keeps nothing, says why, and gives the choice back", arguments: WatchNotSent.allCases)
    func firstSendNotSent(reason: WatchNotSent) async {
        await rubbed(.notSent(reason)) { store in
            #expect(store.status == .notSent(reason))
            #expect(store.outstanding == nil)
            store.acknowledgeFailure()
            #expect(store.status == .idle)
        }
    }

    @Test("A first send the server refuses is over: nothing was spent", arguments: refusals)
    func firstSendRefused(refusal: LampSpendRefusal) async {
        await rubbed(.refused(refusal)) { store in
            #expect(store.status == .refused)
            #expect(store.outstanding == nil)
        }
    }

    @Test("A first send without an answer may have been spent, so it is kept and never said to be safe")
    func firstSendUnanswered() async {
        await rubbed(.unanswered) { store in
            #expect(store.status == .pending)
            #expect(store.outstanding != nil)
            #expect(store.checkStopped == nil)
        }
    }

    @Test("A first send that is answered is over")
    func firstSendDone() async {
        defer { cleanUp() }
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { .done(response(for: $0)) }
        await store.rub(grade: .lesser, skill: .quads)
        guard case .confirmed(let reply) = store.status else { Issue.record("not confirmed"); return }
        #expect(reply.xp == 412)
        #expect(store.outstanding == nil)
    }

    @Test("An answer about another rub settles nothing about this one")
    func anotherRubsAnswer() async {
        await rubbed(.done(response(for: .init(requestID: "lamp-another", itemID: "lamp_lesser", skill: .quads, quantity: 1)))) { store in
            #expect(store.status == .pending)
            #expect(store.outstanding != nil)
        }
    }

    /// Sends a rub that gets no answer, then checks it and gets `answer`.
    private func checked(_ answer: Answer, then: (WatchLampRitualStore, [LampSpendRequest]) async -> Void) async {
        defer { cleanUp() }
        var sent: [LampSpendRequest] = []
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { request in
            sent.append(request)
            return sent.count == 1 ? .unanswered : answer
        }
        await store.rub(grade: .lesser, skill: .quads)
        await store.checkResult()
        await then(store, sent)
    }

    @Test("Check result that changed nothing proves nothing about the first send: the rub is kept, with the reason",
          arguments: WatchNotSent.allCases)
    func checkNotSent(reason: WatchNotSent) async {
        await checked(.notSent(reason)) { store, sent in
            #expect(store.status == .pending)
            #expect(store.checkStopped == reason)
            #expect(store.outstanding?.serverRequestID == sent[0].requestID)
            #expect(sent.count == 2 && sent[0] == sent[1])
            // Neither leaving the page nor a new hold gets past it.
            store.acknowledgeFailure()
            store.acknowledge()
            await store.rub(grade: .lesser, skill: .chest)
            #expect(store.status == .pending)
            #expect(store.outstanding?.serverRequestID == sent[0].requestID)
        }
    }

    @Test("Check result that the server refuses is over: the first send never landed", arguments: refusals)
    func checkRefused(refusal: LampSpendRefusal) async {
        await checked(.refused(refusal)) { store, _ in
            #expect(store.status == .refused)
            #expect(store.outstanding == nil)
        }
    }

    @Test("Check result without an answer keeps the rub, and has no reason to give")
    func checkUnanswered() async {
        await checked(.unanswered) { store, _ in
            #expect(store.status == .pending)
            #expect(store.checkStopped == nil)
            #expect(store.outstanding != nil)
        }
    }

    @Test("A rub the old build left waiting is finished under the ID it was sent with")
    func oldBuildsRub() async throws {
        defer { cleanUp() }
        let settings = makeSettings()
        // As the relaying build saved it, byte for byte: one entry for each account.
        let scope = ReadRequestIdentity.current(settings).scope
        let entry = #"{"operationID":"8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2","readScope":"\#(scope)","itemID":"lamp_greater","skill":"back","quantity":1}"#
        let stored = #"{"\#(scope)":"\#(Data(entry.utf8).base64EncodedString())"}"#
        defaults.set(Data(stored.utf8), forKey: "ironroad.lampRelay.outstandingByScope.v1")
        var sent: [LampSpendRequest] = []
        var answers: [Answer] = [.notSent(.keyRefused), .notSent(.unreachable)]
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            sent.append(request)
            return answers.isEmpty ? .done(response(for: request, duplicate: true)) : answers.removeFirst()
        }
        #expect(store.status == .pending)
        #expect(store.rubOnShow == .init(grade: .greater, skill: .back))
        // It was sent once already, so nothing that stops this one makes it unspent.
        for reason in [WatchNotSent.keyRefused, .unreachable] {
            await store.checkResult()
            #expect(store.status == .pending)
            #expect(store.checkStopped == reason)
        }
        await store.checkResult()
        guard case .confirmed(let reply) = store.status else { Issue.record("not confirmed"); return }
        #expect(reply.duplicate)
        #expect(store.outstanding == nil)
        #expect(sent == Array(repeating: LampSpendRequest(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            itemID: "lamp_greater", skill: .back, quantity: 1), count: 3))
    }

    @Test("An unknown result survives a restart and Check result resends the same operation")
    func pendingSurvivesRestart() async {
        defer { cleanUp() }
        let settings = makeSettings()
        var sent: [LampSpendRequest] = []
        let first = WatchLampRitualStore(settings: settings, defaults: defaults) { sent.append($0); return .unanswered }
        await first.rub(grade: .lesser, skill: .quads)
        #expect(first.status == .pending)
        let reloaded = WatchLampRitualStore(settings: settings, defaults: defaults) { sent.append($0); return .done(response(for: $0)) }
        #expect(reloaded.status == .pending)
        #expect(reloaded.outstanding?.serverRequestID == sent.first?.requestID)
        await reloaded.checkResult()
        #expect(sent.count == 2)
        #expect(sent[0] == sent[1])
        guard case .confirmed = reloaded.status else { Issue.record("not confirmed"); return }
        #expect(reloaded.outstanding == nil)
    }

    @Test("A key replaced between the first send and Check result: one lamp gone, never two")
    func keyReplacedMeanwhile() async {
        defer { cleanUp() }
        let settings = makeSettings()
        let scope = ReadRequestIdentity.current(settings).scope
        settings.watchGrantHolder = .inMemory()
        func hold(_ key: String, revision: Int64) {
            settings.takeWatchGrant(.init(scope: scope, revision: revision, watchKey: key, changes: .on, readsOutings: true))
        }
        let server = LampServer(key: "irw1_fixture-first")
        let actions = WatchActions(settings: settings) { try await server.answer($0) }
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { await actions.rubLamp($0) }
        hold("irw1_fixture-first", revision: 1)
        server.losesTheNextReply = true
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .pending)

        // The iPhone gave this Watch another key, and the server has ended the first.
        server.key = "irw1_fixture-second"
        await store.checkResult()
        #expect(store.status == .pending)
        #expect(store.checkStopped == .keyRefused)
        // Nor does a new hold spend another in the meantime.
        await store.rub(grade: .lesser, skill: .quads)
        #expect(server.asked.count == 2)

        hold("irw1_fixture-second", revision: 2)
        await store.checkResult()
        guard case .confirmed(let reply) = store.status else { Issue.record("not confirmed"); return }
        #expect(reply.duplicate)
        #expect(server.spent.count == 1)
        #expect(Set(server.asked.map(\.requestID)).count == 1)
        #expect(store.outstanding == nil)
    }

    @Test("A new rub cannot start while an earlier one is unresolved")
    func blocksNewRub() async {
        defer { cleanUp() }
        var sends = 0
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in sends += 1; return .unanswered }
        await store.rub(grade: .lesser, skill: .quads)
        await store.rub(grade: .lesser, skill: .chest)
        #expect(sends == 1)
        #expect(store.status == .pending)
    }

    @Test("Check result says it is checking, and forgets why the last one stopped")
    func checking() async {
        defer { cleanUp() }
        var calls = 0
        var checkingDuringSend: [Bool] = []
        var holder: WatchLampRitualStore?
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { request in
            calls += 1
            checkingDuringSend.append(holder?.isChecking ?? false)
            switch calls {
            case 1: return .unanswered
            case 2: return .notSent(.noSignal)
            default: return .done(response(for: request))
            }
        }
        holder = store
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.checkStopped == nil)
        await store.checkResult()
        #expect(store.status == .pending)
        #expect(store.checkStopped == .noSignal)
        #expect(!store.isChecking)
        await store.checkResult()
        guard case .confirmed = store.status else { Issue.record("not confirmed"); return }
        #expect(store.checkStopped == nil)
        #expect(checkingDuringSend == [false, true, true])
    }

    @Test("A reply that arrives after an account change is ignored, and the rub stays with its own account",
          arguments: [nil, .superseded, .refused(.insufficientHeld), .notSent(.keyRefused)] as [Answer?])
    fileprivate func lateReplyAfterAccountChange(late: Answer?) async {
        defer { cleanUp() }
        let settings = makeSettings()
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            settings.readKey = "another-account"
            return late ?? .done(response(for: request))
        }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .idle)
        settings.readKey = "secret-read"
        store.refresh()
        #expect(store.status == .pending)
        #expect(store.outstanding != nil)
    }

    @Test("Each account keeps its own waiting rub")
    func accountsAreIndependent() async {
        defer { cleanUp() }
        let settings = makeSettings()
        var calls = 0
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            calls += 1
            return calls == 1 ? .unanswered : .done(response(for: request))
        }
        await store.rub(grade: .lesser, skill: .quads)
        let operationA = store.outstanding?.operationID
        #expect(operationA != nil)

        settings.readKey = "account-b"
        store.refresh()
        #expect(store.status == .idle)
        #expect(store.outstanding == nil)
        await store.rub(grade: .lesser, skill: .chest)
        guard case .confirmed = store.status else { Issue.record("B not confirmed"); return }

        settings.readKey = "secret-read"
        store.refresh()
        #expect(store.status == .pending)
        #expect(store.outstanding?.operationID == operationA)
        let restarted = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .unanswered }
        #expect(restarted.outstanding?.operationID == operationA)
    }

    @Test("A second rub during a send leaves the sending state alone")
    func rubDuringSend() async {
        defer { cleanUp() }
        final class Box { var store: WatchLampRitualStore?; var statusInside: WatchLampRitualStore.Status? }
        let box = Box()
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { request in
            await box.store?.rub(grade: .lesser, skill: .chest)
            box.statusInside = box.store?.status
            return .done(response(for: request))
        }
        box.store = store
        await store.rub(grade: .lesser, skill: .quads)
        #expect(box.statusInside == .sending)
    }

    @MainActor
    private final class Gate {
        var continuation: CheckedContinuation<Answer, Never>?
        func wait() async -> Answer { await withCheckedContinuation { continuation = $0 } }
    }

    @Test("A rub under way says which lamp and skill it is for, until its reward has been seen")
    func rubOnShow() async {
        defer { cleanUp() }
        let gate = Gate()
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in await gate.wait() }
        #expect(store.rubOnShow == nil)
        let rub = Task { await store.rub(grade: .radiant, skill: .chest) }
        while gate.continuation == nil { await Task.yield() }
        #expect(store.rubOnShow == .init(grade: .radiant, skill: .chest))
        guard let request = store.outstanding else { Issue.record("The rub was not saved"); return }
        gate.continuation?.resume(returning: .done(response(for: request.spend)))
        await rub.value
        #expect(store.outstanding == nil)
        #expect(store.rubOnShow == .init(grade: .radiant, skill: .chest))
        store.acknowledge()
        #expect(store.rubOnShow == nil)
    }

    @Test("A rub waiting for Check result says which lamp it was, and so does one that came to nothing until that is read")
    func rubOnShowAfterAFailure() async {
        defer { cleanUp() }
        let pending = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in .unanswered }
        await pending.rub(grade: .greater, skill: .back)
        #expect(pending.rubOnShow == .init(grade: .greater, skill: .back))
        for failure in [Answer.notSent(.noSignal), .refused(.insufficientHeld), .notSent(.noKey)] {
            let suite = "lamp-ritual-\(UUID().uuidString)"
            defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
            let store = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: suite)!) { _ in failure }
            await store.rub(grade: .greater, skill: .back)
            #expect(store.outstanding == nil)
            #expect(store.rubOnShow == .init(grade: .greater, skill: .back), "\(store.status)")
            store.acknowledgeFailure()
            #expect(store.status == .idle)
            #expect(store.rubOnShow == nil)
        }
    }

    @Test("What came of a rub after its page was left waits for the next visit, and is over after that one")
    func outcomeNobodyHasSeen() async {
        let rub = WatchLampRitualStore.Rub(grade: .lesser, skill: .quads)
        for answer in [nil, .notSent(.noSignal), .refused(.insufficientHeld)] as [Answer?] {
            let suite = "lamp-ritual-\(UUID().uuidString)"
            defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
            let store = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: suite)!) {
                answer ?? .done(response(for: $0))
            }
            store.pageOpened()
            await store.rub(grade: .lesser, skill: .quads)
            let outcome = store.status
            #expect(store.unread == rub, "\(outcome)")

            // The next page shows it, and goes on doing so once it has been read.
            store.pageOpened()
            #expect(store.status == outcome && outcome != .idle)
            store.outcomeWasRead()
            #expect(store.status == outcome)
            #expect(store.unread == nil, "\(outcome)")

            store.pageOpened()
            #expect(store.status == .idle)
            #expect(store.unread == nil)

            // Having read that one says nothing about the next.
            await store.rub(grade: .lesser, skill: .quads)
            #expect(store.unread == rub, "\(outcome)")
        }
    }

    @Test("A reward nobody has read outlives the app: Check result brings it back, and no second lamp goes")
    func unreadRewardAfterARestart() async throws {
        defer { cleanUp() }
        var asked: [LampSpendRequest] = []
        func launch() -> WatchLampRitualStore {
            WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { request in
                asked.append(request)
                return .done(response(for: request, duplicate: asked.count > 1))
            }
        }
        let rub = WatchLampRitualStore.Rub(grade: .lesser, skill: .quads)
        let first = launch()
        await first.rub(grade: .lesser, skill: .quads)
        #expect(first.unread == rub && first.outstanding == nil, "It has its answer, and waits for nothing.")

        let second = launch()
        #expect(second.status == .pending && second.unread == rub)
        await second.checkResult()
        guard case .confirmed(let reward) = second.status else { Issue.record("\(second.status)"); return }
        #expect(reward.xp == 412 && reward.skill == .quads)
        #expect(asked.count == 2 && asked[0] == asked[1])

        // Read, by looking at it or by leaving it for the next lamp, it is over for good.
        second.outcomeWasRead()
        #expect(launch().status == .idle)
        await second.rub(grade: .lesser, skill: .back)
        #expect(asked.count == 3 && asked[2].requestID != asked[0].requestID)
        #expect(launch().unread == .init(grade: .lesser, skill: .back))
        second.acknowledge()
        #expect(second.status == .idle && launch().status == .idle)
    }

    @Test("A rub on its way or waiting for Check result is never over because its page was looked at")
    func nothingToReadYet() async {
        defer { cleanUp() }
        let gate = Gate(), rub = WatchLampRitualStore.Rub(grade: .greater, skill: .back)
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in await gate.wait() }
        let sending = Task { await store.rub(grade: .greater, skill: .back) }
        while gate.continuation == nil { await Task.yield() }
        store.outcomeWasRead()
        store.pageOpened()
        #expect(store.status == .sending && store.unread == rub)
        gate.continuation?.resume(returning: .unanswered)
        await sending.value
        store.outcomeWasRead()
        store.pageOpened()
        #expect(store.status == .pending && store.unread == rub)
    }

    @Test("A clock put back does not make the page wait until the old time comes round again")
    func clockPutBack() async {
        defer { cleanUp() }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var now = start
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults, send: { _ in .refused(.insufficientHeld) }, now: { now })
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.settledAt == start)
        now = start.addingTimeInterval(600)
        store.refresh()
        #expect(store.settledAt == start, "Time that goes on changes nothing.")
        now = start.addingTimeInterval(-600)
        store.refresh()
        #expect(store.settledAt == now)
    }

    @Test("A rub settles when its answer comes, whichever it is, and another account has settled none")
    func settledAt() async {
        defer { cleanUp() }
        let settings = makeSettings()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var now = start
        var answers: [(LampSpendRequest) -> Answer] = [
            { _ in .notSent(.noSignal) }, { _ in .refused(.insufficientHeld) }, { _ in .notSent(.noKey) },
            { _ in .unanswered }, { .done(response(for: $0)) }]
        var holder: WatchLampRitualStore?
        var whileSending: [Date?] = []
        let store = WatchLampRitualStore(settings: settings, defaults: defaults, send: { request in
            whileSending.append(holder?.settledAt)
            now += 1
            return answers.removeFirst()(request)
        }, now: { now })
        holder = store
        #expect(store.settledAt == nil)
        for second in 1...5 {
            if store.status == .pending {
                await store.checkResult()
            } else {
                store.acknowledgeFailure()
                await store.rub(grade: .lesser, skill: .quads)
            }
            #expect(store.settledAt == start.addingTimeInterval(Double(second)))
        }
        #expect(whileSending == [nil] + (1...4).map { start.addingTimeInterval(Double($0)) })
        settings.readKey = "another-account"
        store.refresh()
        #expect(store.settledAt == nil)
    }

    @Test("An earlier account's reply does not change the screen of the account now sending")
    func replyForAnotherAccountLeavesSendingAlone() async {
        defer { cleanUp() }
        let settings = makeSettings()
        let gateA = Gate()
        let gateB = Gate()
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            request.skill == .quads ? await gateA.wait() : await gateB.wait()
        }
        let a = Task { await store.rub(grade: .lesser, skill: .quads) }
        while gateA.continuation == nil { await Task.yield() }

        settings.readKey = "account-b"
        store.refresh()
        #expect(store.status == .idle)
        let b = Task { await store.rub(grade: .lesser, skill: .chest) }
        while gateB.continuation == nil { await Task.yield() }
        #expect(store.status == .sending)

        gateA.continuation?.resume(returning: .unanswered)
        await a.value
        #expect(store.status == .sending)

        guard let requestB = store.outstanding else { Issue.record("B rub not saved"); return }
        gateB.continuation?.resume(returning: .done(response(for: requestB.spend)))
        await b.value
        guard case .confirmed = store.status else { Issue.record("B not confirmed"); return }
    }

    @Test("One unreadable saved entry does not wipe another account's rub")
    func corruptEntryIsIsolated() async {
        defer { cleanUp() }
        let settings = makeSettings()
        let first = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .unanswered }
        await first.rub(grade: .lesser, skill: .quads)
        let operationA = first.outstanding?.operationID
        let key = "ironroad.lampRelay.outstandingByScope.v1"
        let store = defaults
        var raw = (try? JSONDecoder().decode([String: Data].self, from: store.data(forKey: key) ?? Data())) ?? [:]
        raw["corrupt-scope"] = Data("not json".utf8)
        store.set(try? JSONEncoder().encode(raw), forKey: key)

        settings.readKey = "account-b"
        let second = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .unanswered }
        await second.rub(grade: .lesser, skill: .chest)

        settings.readKey = "secret-read"
        let third = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .unanswered }
        #expect(third.outstanding?.operationID == operationA)
        let kept = (try? JSONDecoder().decode([String: Data].self, from: store.data(forKey: key) ?? Data())) ?? [:]
        #expect(kept["corrupt-scope"] != nil)
    }

    @Test("A player who was cleared off this Watch is not written back by the next one's rub")
    func clearedPlayerStaysGone() async throws {
        defer { cleanUp() }
        let settings = makeSettings(), nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName, isDirectory: true)
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .unanswered }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .pending)
        #expect(PlayerTraces(folder: nowhere, defaults: defaults).clear(ReadRequestIdentity.current(settings).scope))

        settings.readKey = "account-b"
        await store.rub(grade: .lesser, skill: .chest)
        let saved = try #require(defaults.data(forKey: PlayerTraces.waitingRubs))
        let kept = try JSONDecoder().decode([String: Data].self, from: saved)
        #expect(Array(kept.keys) == [ReadRequestIdentity.current(settings).scope])
    }

    @Test("Returning to a finished rub clears the reward but never a known failure's pending rub")
    func acknowledgeClearsConfirmed() async {
        defer { cleanUp() }
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { .done(response(for: $0)) }
        await store.rub(grade: .lesser, skill: .quads)
        guard case .confirmed = store.status else { Issue.record("not confirmed"); return }
        store.acknowledgeFailure()
        guard case .confirmed = store.status else { Issue.record("acknowledgeFailure hid a reward"); return }
        store.acknowledge()
        #expect(store.status == .idle)
    }

    #if DEBUG
    @Test("The review fake pays exactly what the card previews, for every skill")
    func reviewReplyMatchesPreview() throws {
        let total = Double(LevelCurve.xp(forLevel: 27)) + Double(LevelCurve.xp(forLevel: 28) - LevelCurve.xp(forLevel: 27)) * 0.985
        let request = LampSpendRequest(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
                                       itemID: "lamp_lesser", skill: .quads, quantity: 1)
        let preview = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: total, rules: .default).get()
        guard case .done(let reply) = WatchWorkoutHub.lampRitualReviewReply(request, totalXP: total) else {
            Issue.record("not confirmed"); return
        }
        #expect(reply.xp == preview.xp)
        #expect(reply.levelBefore == 27)
        #expect(reply.levelAfter == 28)
        #expect(reply.requestID == request.requestID)
        let maxed = LampSpendRequest(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a3",
                                     itemID: "lamp_lesser", skill: .chest, quantity: 1)
        #expect(WatchWorkoutHub.lampRitualReviewReply(maxed, totalXP: Double(LevelCurve.xp(forLevel: 99))) == .refused(.skillAtMaximumLevel))
        #expect(WatchWorkoutHub.lampRitualReviewReply(maxed, totalXP: nil) == .refused(.skillAtMaximumLevel))
    }
    #endif
}
