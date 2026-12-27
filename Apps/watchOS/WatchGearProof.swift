#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// `--watch-master-proof gear-<state>`: the shipping pages with a server of
/// their own behind them, which keeps what is held and worn and answers as the
/// real one does. A state whose name is an outcome taps the button itself.
@MainActor
final class WatchGearProof {
    enum State: String {
        case wear, worn, equipment, drink
        case refused, sending, offline, unanswered, drunk

        var itemID: ItemID {
            switch self {
            case .drink, .drunk: "creatine_shake"
            case .refused: "plate_helm"
            default: "leather_hood"
            }
        }
        var tapsItself: Bool {
            switch self {
            case .wear, .worn, .equipment, .drink: false
            case .refused, .sending, .offline, .unanswered, .drunk: true
            }
        }
    }

    static let shared: WatchGearProof? = {
        guard let screen = WatchMasterProof.screen, screen.hasPrefix("gear-"),
              let state = State(rawValue: String(screen.dropFirst(5))) else { return nil }
        return WatchGearProof(state: state)
    }()

    let state: State
    private var held: [ItemID: Int]
    private var worn: [WornSlot: ItemID] = [:]
    private var waiting: [ItemID] = []

    private init(state: State) {
        self.state = state
        held = [state.itemID: 1]
        if state == .worn || state == .equipment { worn[.head] = state.itemID }
    }

    var bag: BagPayload {
        .init(stacks: held.filter { $0.value > 0 }.map { .init(itemID: $0.key, quantity: $0.value) },
              worn: worn.map { .init(slot: $0.key.rawValue, itemID: $0.value.rawValue) }, coins: 0,
              mixingAvailable: true, waitingDrinks: waiting)
    }

    func actions(_ settings: ConnectionSettings) -> WatchActions {
        settings.takeWatchGrant(.init(scope: ReadRequestIdentity.current(settings).scope, revision: 1,
                                      watchKey: "irw1_proof-fixture-only", changes: .on, readsOutings: false))
        return WatchActions(settings: settings) { try await self.answer($0) }
    }

    private func answer(_ request: URLRequest) async throws -> (Data, URLResponse) {
        // Long enough to see the button change.
        try await Task.sleep(for: state == .sending ? .seconds(3_600) : .milliseconds(500))
        if state == .offline { throw URLError(.notConnectedToInternet) }
        if state == .unanswered { throw URLError(.timedOut) }
        func reply(_ status: Int, _ body: Data) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if state == .refused, let requirement = ItemCatalog.item(state.itemID)?.requirement {
            return reply(409, try JSONSerialization.data(withJSONObject:
                ["error": ["code": "requirement_not_met", "message": requirement.refusal]]))
        }
        let body = request.httpBody ?? Data()
        if request.url?.lastPathComponent == "drink" {
            let itemID = try JSONDecoder().decode(ItemDrinkRequest.self, from: body).itemID
            held[itemID, default: 0] -= 1
            waiting = [itemID]
            return reply(200, try APIJSONCoding.encode(ItemDrinkResponse(bag: bag, itemID: itemID,
                message: ItemDrinking.message(for: itemID) ?? "", duplicate: false)))
        }
        guard let slot = request.url.flatMap({ WornSlot(rawValue: $0.lastPathComponent) }) else { return reply(404, Data()) }
        worn[slot] = try JSONDecoder().decode(WornSlotUpdateRequest.self, from: body).itemID.map(ItemID.init(rawValue:))
        return reply(200, try APIJSONCoding.encode(bag))
    }

    func page(_ hub: WatchWorkoutHub) -> some View {
        WatchBagItemScreen(bag: hub.bag, itemID: state.itemID, gear: hub.gear, refresh: { await hub.refreshEquipment() })
            .task {
                guard self.state.tapsItself else { return }
                while hub.gear.offer(for: .bag(self.state.itemID)) == nil, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                await hub.gear.act(on: .bag(self.state.itemID))
            }
    }
}
#endif
