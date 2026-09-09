import Combine
import Foundation
import IronroadCore

/// Read-only equipment facts shared by Inventory and Worn Equipment. The hub
/// owns refresh/cancellation; this uses the same scoped acceptance and durable
/// last-successful cache as the other Watch reads.
@MainActor
final class WatchEquipmentReadModel: ObservableObject {
    var state: EquipmentStatePayload? { read.value }
    var isLoading: Bool { read.isLoading }
    var failure: WatchReadFailure? { read.failure }
    var lastSuccessfulUpdate: Date? { read.lastSuccessfulUpdate }
    var cacheError: String? { read.cacheError }
    var hasLoadedOnce: Bool { state != nil }
    var items: [OwnedEquipmentItemPayload] {
        (state?.items ?? []).sorted { $0.id.rawValue < $1.id.rawValue }
    }
    var equippedItems: [OwnedEquipmentItemPayload] { items.filter(\.isEquipped) }
    var errorMessage: String? { failure?.message }
    var requestIdentity: ReadRequestIdentity { .current(settings) }
    private let settings: ConnectionSettings
    private let read: WatchScopedRead<EquipmentStatePayload>
    private var observation: AnyCancellable?

    init(settings: ConnectionSettings, rootURL: URL? = nil,
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String) async throws -> EquipmentStatePayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).equipment()
         }) {
        self.settings = settings
        read = .init(settings: settings,
            cache: .init(kind: "watch-equipment", rootURL: rootURL,
                         validate: WatchEquipmentReadValidation.equipment),
            validate: WatchEquipmentReadValidation.equipment, now: now, request: request)
        observation = read.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    func item(id: EquipmentItemID) -> OwnedEquipmentItemPayload? {
        items.first { $0.id == id }
    }

    func refresh() async { await read.refresh() }
    func cancelRefresh() { read.cancelRefresh() }
    func configurationDidChange(version: Int? = nil) { read.configurationDidChange(version: version) }
}

enum WatchEquipmentReadValidation {
    static func equipment(_ value: EquipmentStatePayload) throws {
        let worn = value.items.filter(\.isEquipped)
        guard Set(value.items.map(\.id)).count == value.items.count,
              Set(worn.map(\.item.slot)).count == worn.count,
              value.items.allSatisfy({ owned in
                  // Known IDs cannot smuggle a different asset, slot or effect.
                  // The client displays the same released catalog as the phone.
                  owned.item == EquipmentCatalog.item(owned.id)
                      && !owned.sourceWorkoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      && owned.acquiredAt.timeIntervalSinceReferenceDate.isFinite
              }) else {
            throw SkillsAPIError.malformedResponse
        }
    }
}
