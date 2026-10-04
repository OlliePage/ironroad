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
        #expect(store.status == .busy)
        #expect(store.outstanding == nil)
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
}
