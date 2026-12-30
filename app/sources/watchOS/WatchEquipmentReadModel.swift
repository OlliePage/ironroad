import Combine
import Foundation
import IronroadCore

/// Read-only equipment facts shared by Inventory and Worn Equipment;
/// `WatchGearStore` is what changes them. The hub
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
        (state?.items ?? []).sorted { $0.id < $1.id }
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

    func item(copyID: String) -> OwnedEquipmentItemPayload? {
        items.first { $0.id == copyID }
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
                  owned.item == EquipmentCatalog.item(owned.item.id)
                      && !owned.sourceWorkoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      && owned.acquiredAt.timeIntervalSinceReferenceDate.isFinite
              }) else {
            throw SkillsAPIError.malformedResponse
        }
    }
}

/// Read-only canonical bag stacks — lamps, fragments, the session table's
/// ledger-side potions — for the Inventory screen's `WatchBagArt` quantities
/// (`sh-watch-bag-stack-art`). Requested lazily, exactly like `equipment`
/// (`WatchWorkoutHub.refreshEquipment`), since only the Inventory tab needs it.
@MainActor
final class WatchBagReadModel: ObservableObject {
    var stacks: [ItemStack] {
        guard let payload = read.value, let rows = try? BagInventoryProjection.rows(payload) else { return [] }
        return rows.map(\.stack)
    }
    /// What the server says is worn from the bag. The Barbell is not here: its
    /// own record says whether it is (`WatchEquipmentReadModel`).
    var worn: [WornSlot: ItemID] { read.value?.wornBySlot ?? [:] }
    var wardrobeOutfit: (worn: [WornSlot: ItemID], readAt: Date)? {
        guard let bag = read.valueInCurrentScope, let readAt = read.lastSuccessfulReadStartedAt ?? read.lastSuccessfulUpdate else { return nil }
        return (bag.wornBySlot, readAt)
    }
    /// Whether the server pays lifting XP by outfit, and whether shakes and potions can be drunk.
    var outfitsCount: Bool { read.value?.liftingXPMultiplier != nil }
    var mixingAvailable: Bool { read.value?.mixingAvailable == true }
    func smithPiece(_ itemID: ItemID) -> SmithGear? { read.value?.gear?.smithPiece(itemID) }
    /// What a held piece has left. Nil for a thing that never wears out.
    func gearLeft(_ itemID: ItemID) -> Int? { GearWear.left(itemID, in: read.value?.gear) }
    var repairsStopped: Bool { read.value?.gear?.repairsStopped == true }
    /// Drinks the server says no lifting has used yet.
    var waitingDrinks: [ItemID] { read.value?.waitingDrinks ?? [] }
    var lastSuccessfulReadStartedAt: Date? { read.lastSuccessfulReadStartedAt }
    var isLoading: Bool { read.isLoading }
    var failure: WatchReadFailure? { read.failure }
    var hasLoadedOnce: Bool { read.value != nil }
    /// Whether an answer has come in that was asked for at `moment` or later. Only
    /// such a one can say that something is gone: an older one knows no better.
    func hasAnswered(since moment: Date) -> Bool { lastSuccessfulReadStartedAt.map { $0 >= moment } ?? false }
    var requestIdentity: ReadRequestIdentity { .current(settings) }
    private let settings: ConnectionSettings
    private let read: WatchScopedRead<BagPayload>
    private var observation: AnyCancellable?

    init(settings: ConnectionSettings, rootURL: URL? = nil,
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String) async throws -> BagPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).bag()
         }) {
        self.settings = settings
        read = .init(settings: settings,
            cache: .init(kind: "watch-bag", rootURL: rootURL, validate: { _ = try BagInventoryProjection.rows($0) }),
            validate: { _ = try BagInventoryProjection.rows($0) }, now: now, request: request)
        observation = read.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// nil for an item that the last answer does not hold, and for every item
    /// before there is one: `hasAnswered(since:)` tells the two apart.
    func quantity(for itemID: ItemID) -> Int? {
        stacks.first { $0.itemID == itemID }?.quantity
    }

    func refresh() async { await read.refresh() }
    func cancelRefresh() { read.cancelRefresh() }
    func configurationDidChange(version: Int? = nil) { read.configurationDidChange(version: version) }
}
