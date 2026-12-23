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

private func response(for request: LampRelayRequest, duplicate: Bool = false) -> LampSpendResponse {
    .init(requestID: request.serverRequestID, itemID: request.itemID, skill: request.skill, quantity: 1,
          xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
}

@MainActor
@Suite("Watch lamp ritual store", .serialized)
struct WatchLampRitualStoreTests {
    private let suiteName = "lamp-ritual-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }
    private func cleanUp() { UserDefaults(suiteName: suiteName)!.removePersistentDomain(forName: suiteName) }

    @Test("An unreachable iPhone before sending is phoneAway and keeps nothing")
    func phoneAway() async {
        defer { cleanUp() }
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in throw LampRelayTransportError.phoneUnavailable }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .phoneAway)
        #expect(store.outstanding == nil)
    }

    @Test("An unknown result survives a restart and Check result resends the same operation")
    func pendingSurvivesRestart() async {
        defer { cleanUp() }
        let settings = makeSettings()
        var sent: [LampRelayRequest] = []
        let first = WatchLampRitualStore(settings: settings, defaults: defaults) { sent.append($0); return .pending }
        await first.rub(grade: .lesser, skill: .quads)
        #expect(first.status == .pending)
        let reloaded = WatchLampRitualStore(settings: settings, defaults: defaults) { sent.append($0); return .confirmed(response(for: $0)) }
        #expect(reloaded.status == .pending)
        #expect(reloaded.outstanding == sent.first)
        await reloaded.checkResult()
        #expect(sent.count == 2)
        #expect(sent[0].operationID == sent[1].operationID)
        guard case .confirmed = reloaded.status else { Issue.record("not confirmed"); return }
        #expect(reloaded.outstanding == nil)
    }

    @Test("A new rub cannot start while an earlier one is unresolved")
    func blocksNewRub() async {
        defer { cleanUp() }
        var sends = 0
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in sends += 1; return .pending }
        await store.rub(grade: .lesser, skill: .quads)
        await store.rub(grade: .lesser, skill: .chest)
        #expect(sends == 1)
        #expect(store.status == .pending)
    }

    @Test("A busy iPhone clears the unsent operation")
    func busyClears() async {
        defer { cleanUp() }
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in .notAccepted("busy") }
        await store.rub(grade: .lesser, skill: .quads)
        #expect(store.status == .notAccepted(.busy))
        #expect(store.outstanding == nil)
    }

    @Test("Each reason the iPhone sent nothing reaches the screen, and an unknown one reads as an account change")
    func notAcceptedReasons() async {
        defer { cleanUp() }
        let cases = LampRelayNotAccepted.allCases.map { ($0.rawValue, $0) } + [("somethingNew", .connectionChanged)]
        for (reason, expected) in cases {
            let suite = "lamp-ritual-\(UUID().uuidString)"
            defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
            let store = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: suite)!) { _ in
                .notAccepted(reason)
            }
            await store.rub(grade: .lesser, skill: .quads)
            #expect(store.status == .notAccepted(expected), "\(reason)")
            #expect(store.outstanding == nil)
            store.acknowledgeAway()
            #expect(store.status == .idle)
        }
    }

    @Test("Check result says it is checking, and says when the iPhone was out of reach")
    func checkingAndOutOfReach() async {
        defer { cleanUp() }
        var calls = 0
        var checkingDuringSend: [Bool] = []
        var holder: WatchLampRitualStore?
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { request in
            calls += 1
            checkingDuringSend.append(holder?.isChecking ?? false)
            switch calls {
            case 1: return .pending
            case 2: throw LampRelayTransportError.phoneUnavailable
            default: return .confirmed(response(for: request))
            }
        }
        holder = store
        await store.rub(grade: .lesser, skill: .quads)
        #expect(!store.checkNeedsPhone)
        await store.checkResult()
        #expect(store.status == .pending)
        #expect(store.checkNeedsPhone)
        #expect(!store.isChecking)
        await store.checkResult()
        guard case .confirmed = store.status else { Issue.record("not confirmed"); return }
        #expect(!store.checkNeedsPhone)
        #expect(checkingDuringSend == [false, true, true])
    }

    @Test("A sent rub that then cannot reach the iPhone stays pending on Check result")
    func checkWhileAway() async {
        defer { cleanUp() }
        var calls = 0
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in
            calls += 1
            if calls == 1 { return .pending }
            throw LampRelayTransportError.phoneUnavailable
        }
        await store.rub(grade: .lesser, skill: .quads)
        await store.checkResult()
        #expect(store.status == .pending)
        #expect(store.outstanding != nil)
    }

    @Test("A reply that arrives after an account change is ignored")
    func lateReplyAfterAccountChange() async {
        defer { cleanUp() }
        let settings = makeSettings()
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            settings.readKey = "another-account"
            return .confirmed(response(for: request))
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
            return calls == 1 ? .pending : .confirmed(response(for: request))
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
        let restarted = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .pending }
        #expect(restarted.outstanding?.operationID == operationA)
    }

    @Test("Check result never clears the rub because the iPhone is not ready")
    func retryNotAcceptedKeepsOperation() async {
        defer { cleanUp() }
        var calls = 0
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in
            calls += 1
            return calls == 1 ? .pending : .notAccepted("phoneNotReady")
        }
        await store.rub(grade: .lesser, skill: .quads)
        await store.checkResult()
        #expect(store.status == .pending)
        #expect(store.outstanding != nil)
    }

    @Test("A second rub during a send leaves the sending state alone")
    func rubDuringSend() async {
        defer { cleanUp() }
        final class Box { var store: WatchLampRitualStore?; var statusInside: WatchLampRitualStore.Status? }
        let box = Box()
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { request in
            await box.store?.rub(grade: .lesser, skill: .chest)
            box.statusInside = box.store?.status
            return .confirmed(response(for: request))
        }
        box.store = store
        await store.rub(grade: .lesser, skill: .quads)
        #expect(box.statusInside == .sending)
    }

    @MainActor
    private final class Gate {
        var continuation: CheckedContinuation<LampRelayReply, Never>?
        func wait() async -> LampRelayReply { await withCheckedContinuation { continuation = $0 } }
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
        gate.continuation?.resume(returning: .confirmed(response(for: request)))
        await rub.value
        #expect(store.outstanding == nil)
        #expect(store.rubOnShow == .init(grade: .radiant, skill: .chest))
        store.acknowledge()
        #expect(store.rubOnShow == nil)
    }

    @Test("A rub waiting for Check result says which lamp it was, and so does one that came to nothing until that is read")
    func rubOnShowAfterAFailure() async {
        defer { cleanUp() }
        let pending = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in .pending }
        await pending.rub(grade: .greater, skill: .back)
        #expect(pending.rubOnShow == .init(grade: .greater, skill: .back))
        let failures: [(LampRelayRequest) throws -> LampRelayReply] = [
            { _ in throw LampRelayTransportError.phoneUnavailable }, { _ in .refused }, { _ in .notAccepted("busy") }]
        for fails in failures {
            let suite = "lamp-ritual-\(UUID().uuidString)"
            defer { UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite) }
            let store = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: suite)!) { try fails($0) }
            await store.rub(grade: .greater, skill: .back)
            #expect(store.outstanding == nil)
            #expect(store.rubOnShow == .init(grade: .greater, skill: .back), "\(store.status)")
            store.acknowledgeAway()
            #expect(store.status == .idle)
            #expect(store.rubOnShow == nil)
        }
    }

    @Test("A clock put back does not make the page wait until the old time comes round again")
    func clockPutBack() async {
        defer { cleanUp() }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var now = start
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults, send: { _ in .refused }, now: { now })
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
        var answers: [(LampRelayRequest) throws -> LampRelayReply] = [
            { _ in throw LampRelayTransportError.phoneUnavailable }, { _ in .refused }, { _ in .notAccepted("busy") },
            { _ in .pending }, { .confirmed(response(for: $0)) }]
        var holder: WatchLampRitualStore?
        var whileSending: [Date?] = []
        let store = WatchLampRitualStore(settings: settings, defaults: defaults, send: { request in
            whileSending.append(holder?.settledAt)
            now += 1
            return try answers.removeFirst()(request)
        }, now: { now })
        holder = store
        #expect(store.settledAt == nil)
        for second in 1...5 {
            if store.status == .pending {
                await store.checkResult()
            } else {
                store.acknowledgeAway()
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
        let scopeA = ReadRequestIdentity.current(settings).scope
        let store = WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            request.readScope == scopeA ? await gateA.wait() : await gateB.wait()
        }
        let a = Task { await store.rub(grade: .lesser, skill: .quads) }
        while gateA.continuation == nil { await Task.yield() }

        settings.readKey = "account-b"
        store.refresh()
        #expect(store.status == .idle)
        let b = Task { await store.rub(grade: .lesser, skill: .chest) }
        while gateB.continuation == nil { await Task.yield() }
        #expect(store.status == .sending)

        gateA.continuation?.resume(returning: .pending)
        await a.value
        #expect(store.status == .sending)

        guard let requestB = store.outstanding else { Issue.record("B rub not saved"); return }
        gateB.continuation?.resume(returning: .confirmed(response(for: requestB)))
        await b.value
        guard case .confirmed = store.status else { Issue.record("B not confirmed"); return }
    }

    @Test("One unreadable saved entry does not wipe another account's rub")
    func corruptEntryIsIsolated() async {
        defer { cleanUp() }
        let settings = makeSettings()
        let first = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .pending }
        await first.rub(grade: .lesser, skill: .quads)
        let operationA = first.outstanding?.operationID
        let key = "ironroad.lampRelay.outstandingByScope.v1"
        let store = defaults
        var raw = (try? JSONDecoder().decode([String: Data].self, from: store.data(forKey: key) ?? Data())) ?? [:]
        raw["corrupt-scope"] = Data("not json".utf8)
        store.set(try? JSONEncoder().encode(raw), forKey: key)

        settings.readKey = "account-b"
        let second = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .pending }
        await second.rub(grade: .lesser, skill: .chest)

        settings.readKey = "secret-read"
        let third = WatchLampRitualStore(settings: settings, defaults: defaults) { _ in .pending }
        #expect(third.outstanding?.operationID == operationA)
        let kept = (try? JSONDecoder().decode([String: Data].self, from: store.data(forKey: key) ?? Data())) ?? [:]
        #expect(kept["corrupt-scope"] != nil)
    }

    @Test("Dismissing a known failure returns to choosing, but never hides a pending rub")
    func acknowledgeAway() async {
        defer { cleanUp() }
        let away = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in throw LampRelayTransportError.phoneUnavailable }
        await away.rub(grade: .lesser, skill: .quads)
        #expect(away.status == .phoneAway)
        away.acknowledgeAway()
        #expect(away.status == .idle)
        let busy = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { _ in .notAccepted("busy") }
        await busy.rub(grade: .lesser, skill: .quads)
        #expect(busy.status == .notAccepted(.busy))
        busy.acknowledgeAway()
        #expect(busy.status == .idle)
        let pendingSuite = "lamp-ritual-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: pendingSuite)!.removePersistentDomain(forName: pendingSuite) }
        let pending = WatchLampRitualStore(settings: makeSettings(), defaults: UserDefaults(suiteName: pendingSuite)!) { _ in .pending }
        await pending.rub(grade: .lesser, skill: .quads)
        pending.acknowledgeAway()
        #expect(pending.status == .pending)
        #expect(pending.outstanding != nil)
    }

    @Test("Returning to a finished rub clears the reward but never a known failure's pending rub")
    func acknowledgeClearsConfirmed() async {
        defer { cleanUp() }
        let store = WatchLampRitualStore(settings: makeSettings(), defaults: defaults) { .confirmed(response(for: $0)) }
        await store.rub(grade: .lesser, skill: .quads)
        guard case .confirmed = store.status else { Issue.record("not confirmed"); return }
        store.acknowledgeAway()
        guard case .confirmed = store.status else { Issue.record("acknowledgeAway hid a reward"); return }
        store.acknowledge()
        #expect(store.status == .idle)
    }

    #if DEBUG
    @Test("The review fake pays exactly what the card previews, for every skill")
    func reviewReplyMatchesPreview() throws {
        let total = Double(LevelCurve.xp(forLevel: 27)) + Double(LevelCurve.xp(forLevel: 28) - LevelCurve.xp(forLevel: 27)) * 0.985
        let request = LampRelayRequest(operationID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", readScope: "s",
                                       itemID: "lamp_lesser", skill: .quads, quantity: 1)
        let preview = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: total, rules: .default).get()
        guard case .confirmed(let reply) = WatchWorkoutHub.lampRitualReviewReply(request, totalXP: total) else {
            Issue.record("not confirmed"); return
        }
        #expect(reply.xp == preview.xp)
        #expect(reply.levelBefore == 27)
        #expect(reply.levelAfter == 28)
        #expect(reply.requestID == request.serverRequestID)
        let maxed = LampRelayRequest(operationID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a3", readScope: "s",
                                     itemID: "lamp_lesser", skill: .chest, quantity: 1)
        #expect(WatchWorkoutHub.lampRitualReviewReply(maxed, totalXP: Double(LevelCurve.xp(forLevel: 99))) == .refused)
        #expect(WatchWorkoutHub.lampRitualReviewReply(maxed, totalXP: nil) == .refused)
    }
    #endif
}
