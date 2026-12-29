import Foundation
import IronroadCore
import Security
@testable import Ironroad

/// A connected Watch with a key, and a server that keeps what is held and worn.
/// It does as it is asked unless told to answer otherwise.
@MainActor
final class WatchGearBench {
    enum Answer {
        /// Does it, then answers.
        case done
        /// Does it, and the answer is lost on the way back.
        case doneButLost
        /// It never gets there, or nobody can tell.
        case fails(URLError.Code)
        case refuses(Int, code: String, message: String?)
    }

    let settings: ConnectionSettings
    let defaults: UserDefaults
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let suite = "watch-gear-\(UUID().uuidString)"

    // MARK: The server
    var held: [ItemID: Int] = ["leather_hood": 1, "creatine_shake": 1, "bonus_xp_potion": 1, "bread": 2]
    var worn: [WornSlot: ItemID] = [:]
    var wieldsBarbell = false
    var waiting: [ItemID] = []
    /// What a piece reads, where it is not 100.
    var left: [ItemID: Int] = [:]
    var repairsStopped: Bool?
    var drunk: [String: ItemID] = [:]
    /// Used once each, in order. After them it does as it is asked.
    var answers: [Answer] = []
    var readsFail = false
    /// The key it knows.
    var key = "irw1_fixture-gear"
    private(set) var writes: [String] = []
    private(set) var drinkIDs: [String] = []
    private(set) var finds: [EquipmentDiscoveryActionRequest] = []
    private(set) var reads: [String] = []
    /// What the next find's action answers with.
    var find: EquipmentDiscoveryPayload?
    var whileOut: (() -> Void)?

    lazy var actions = WatchActions(settings: settings) { try await self.answer($0) }
    lazy var equipment = WatchEquipmentReadModel(settings: settings, rootURL: root, request: { _, _ in try await self.readEquipment() })
    lazy var bag = WatchBagReadModel(settings: settings, rootURL: root, request: { _, _ in try await self.readBag() })
    lazy var gear = WatchGearStore(settings: settings, actions: actions, equipment: equipment, bag: bag)

    static let copyID = "ironbound_barbell@workout-1"
    static let barbell = WatchGearStore.Piece.barbell(copyID: copyID)

    init() {
        defaults = UserDefaults(suiteName: suite)!
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                      bundledCredentials: { _ in nil })
        settings.watchGrantHolder = .inMemory()
        connect("a", generation: 1)
        giveKey(key, revision: 1)
    }

    func clean() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    func connect(_ account: String, generation: Int64) {
        _ = settings.applyTransferredContext(.init(configuration: .init(serverURL: "https://\(account).invalid/api",
            readKey: "\(account)-read", notificationWriteKey: "", connectivityGeneration: generation), snapshot: .initial()))
    }

    func giveKey(_ key: String?, revision: Int64, changes: WatchGrant.Changes = .on) {
        settings.takeWatchGrant(.init(scope: ReadRequestIdentity.current(settings).scope, revision: revision,
                                      watchKey: key, changes: changes, readsOutings: true))
    }

    func readAll() async {
        await equipment.refresh()
        await bag.refresh()
    }

    private func readEquipment() throws -> EquipmentStatePayload {
        reads.append("equipment")
        if readsFail { throw SkillsAPIError.transport }
        return equipmentNow
    }

    private func readBag() throws -> BagPayload {
        reads.append("bag")
        if readsFail { throw SkillsAPIError.transport }
        return bagNow
    }

    var equipmentNow: EquipmentStatePayload {
        .init(items: [.init(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "workout-1",
                            acquiredAt: Date(timeIntervalSince1970: 1_799_000_000), isEquipped: wieldsBarbell)])
    }
    /// Held counts what is worn too, as the server's does.
    var bagNow: BagPayload {
        .init(stacks: held.filter { $0.value > 0 }.map { .init(itemID: $0.key, quantity: $0.value) }.sorted { $0.itemID.rawValue < $1.itemID.rawValue },
              worn: worn.map { .init(slot: $0.key.rawValue, itemID: $0.value.rawValue) }.sorted { $0.slot < $1.slot },
              coins: 0, mixingAvailable: true, waitingDrinks: waiting,
              gear: left.isEmpty ? nil : GearPayload(kineticsThousandths: 0, pieces: left.map {
                  .init(itemID: $0.key, left: $0.value, repairThousandths: 3_000)
              }, repairsStopped: repairsStopped))
    }

    private func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        func reply(_ status: Int, _ body: Data) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let path = request.url!.path.replacingOccurrences(of: "/api/", with: "")
        let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]) ?? [:]
        writes.append("\(path) \(body["itemID"] as? String ?? "nothing")")
        if let whileOut { self.whileOut = nil; whileOut() }
        if path == "bag/drink", let id = body["requestID"] as? String { drinkIDs.append(id) }
        if path.hasPrefix("equipment-discoveries") {
            finds.append(try APIJSONCoding.decode(EquipmentDiscoveryActionRequest.self, from: request.httpBody ?? Data()))
        }
        guard request.value(forHTTPHeaderField: "Authorization") == key else { return reply(401, Data("{}".utf8)) }
        switch answers.isEmpty ? .done : answers.removeFirst() {
        case .done:
            return reply(200, try act(path, body))
        case .doneButLost:
            _ = try act(path, body)
            throw URLError(.networkConnectionLost)
        case .fails(let code): throw URLError(code)
        case .refuses(let status, let code, let message):
            var error = ["code": code]
            error["message"] = message
            return reply(status, try JSONSerialization.data(withJSONObject: ["error": error]))
        }
    }

    private func act(_ path: String, _ body: [String: Any]) throws -> Data {
        let itemID = (body["itemID"] as? String).map(ItemID.init(rawValue:))
        switch path {
        case "equipment/slots/weapon":
            wieldsBarbell = itemID != nil
            if wieldsBarbell { worn[.weapon] = nil }
            // This route writes its dates as plain numbers, unlike the others.
            return try JSONEncoder().encode(equipmentNow)
        case "bag/drink":
            let id = body["requestID"] as? String ?? "", itemID = itemID!
            let isRepeat = drunk[id] != nil
            if !isRepeat {
                drunk[id] = itemID
                held[itemID, default: 0] -= 1
                waiting = [itemID]
            }
            return try APIJSONCoding.encode(ItemDrinkResponse(bag: bagNow, itemID: itemID,
                message: ItemDrinking.message(for: itemID)!, duplicate: isRepeat))
        case _ where path.hasPrefix("bag/worn/"):
            let slot = WornSlot(rawValue: String(path.dropFirst("bag/worn/".count)))!
            worn[slot] = itemID
            if slot == .weapon, itemID != nil { wieldsBarbell = false }
            return try APIJSONCoding.encode(bagNow)
        default:
            return try APIJSONCoding.encode(find!)
        }
    }
}
