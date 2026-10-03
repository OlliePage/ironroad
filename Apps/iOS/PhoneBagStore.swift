import Combine
import Foundation
import IronroadCore

/// Canonical bag inventory. Grants and consumption remain owned by their
/// existing server routes; reveal animations never add items. The one write
/// here is the worn slot (`PUT /bag/worn/:slot`, audit F34), whose answer is
/// the whole bag, so it lands exactly as a read does.
@MainActor
final class PhoneBagStore: ObservableObject {
    typealias FetchBag = @Sendable (URL, String) async throws -> BagPayload
    /// Server URL, read key, write key, the item to wear (nil takes the slot's
    /// item off) and the slot.
    typealias WearItem = @Sendable (URL, String, String, ItemID?, WornSlot) async throws -> BagPayload

    @Published private var storedSnapshot: BagPayload?
    @Published private var storedItems: [ItemStack] = []
    @Published private var loadedReady = false
    var snapshot: BagPayload? { isPreview || scope == currentScope ? storedSnapshot : nil }
    var items: [ItemStack] { isPreview || scope == currentScope ? storedItems : [] }
    var ready: Bool { isPreview || (scope == currentScope && loadedReady) }
    /// What the server says is worn in each slot, for this account only.
    var worn: [WornSlot: ItemID] { snapshot.map(BagInventoryProjection.worn) ?? [:] }
    @Published private(set) var isLoading = false
    @Published private(set) var isUpdating = false
    /// Why the last Wear or Remove did not happen, in plain words; cleared by
    /// the next successful bag read or write.
    @Published private(set) var wearErrorMessage: String?
    @Published private(set) var isLastKnown = false
    @Published private(set) var errorMessage: String?

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<BagPayload>
    private let fetchBag: FetchBag
    private let wearItem: WearItem
    private let isPreview: Bool
    private var scope: String?
    private var generation = 0
    private var updatingConfigurationVersion: Int?
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<BagPayload>? = nil, fetchBag: FetchBag? = nil,
         wearItem: WearItem? = nil) {
        self.settings = settings
        self.isPreview = false
        self.cache = cache ?? .init(kind: "bag", validate: { _ = try BagInventoryProjection.rows($0) })
        self.fetchBag = fetchBag ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).bag() }
        self.wearItem = wearItem ?? { url, readKey, writeKey, itemID, slot in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .wear(itemID: itemID?.rawValue, slot: slot)
        }
        loadScopeIfNeeded()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            self?.loadScopeIfNeeded()
        }
    }

    /// A review/demo bag that never reaches a real server, for the same
    /// isolated `--ironroad-inventory-review` harness `PhoneEquipmentViewModel`
    /// and `SkillGridViewModel` already support (see their own `.preview`).
    /// Without this, the inventory screen's reconcile gate -- which rightly
    /// waits for a real bag read before concluding an item is gone -- waits
    /// forever in review mode, since there is no server to read from, and no
    /// item (not even the Kinetics stack) is ever placed into a slot.
    static func preview(items: [ItemStack] = []) -> PhoneBagStore {
        PhoneBagStore(previewItems: items)
    }

    private init(previewItems: [ItemStack]) {
        settings = .preview()
        isPreview = true
        cache = .init(kind: "bag-preview", validate: { _ = try BagInventoryProjection.rows($0) })
        fetchBag = { _, _ in BagPayload(stacks: [], worn: [], coins: 0) }
        wearItem = { _, _, _, _, _ in BagPayload(stacks: [], worn: [], coins: 0) }
        storedItems = previewItems
        loadedReady = true
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { generation &+= 1; isLoading = false; endUpdating() }
    }

    func refresh() async {
        guard active, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        // An earlier read must not visually undo a Wear the server is still
        // answering; a configuration change still overrides that write.
        if isUpdating {
            guard updatingConfigurationVersion != settings.configurationVersion else { return }
            endUpdating()
        }
        guard let connection = settings.configuration, let scope, scope != "unconfigured" else { return }
        generation &+= 1
        let owner = generation
        let configurationVersion = settings.configurationVersion
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        do {
            let payload = try await fetchBag(connection.url, connection.key)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            try accept(payload, scope: scope)
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            isLastKnown = snapshot != nil
            errorMessage = "Your inventory couldn't refresh. Check the connection and try again."
        }
    }

    /// Puts `itemID` on in `slot`, or takes the slot's item off when it is
    /// nil, through the server's one wear rule (`bagWear`: ownership, slot,
    /// level, and the two-handed and Barbell conflicts). The answer is the
    /// whole bag. True when the server accepted it for this account.
    /// `levelsBySkill`, when the skills have been read, turns a refusal into
    /// the level the item needs.
    @discardableResult
    func wear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int]? = nil) async -> Bool {
        guard !isPreview, active, !isUpdating, !Task.isCancelled else { return false }
        loadScopeIfNeeded()
        guard let scope, scope != "unconfigured", let read = settings.configuration else {
            wearErrorMessage = SkillsAPIError.notConfigured.errorDescription
            return false
        }
        guard let write = settings.writeConfiguration, write.url == read.url else {
            wearErrorMessage = SkillsAPIError.writeNotConfigured.errorDescription
            return false
        }
        if let itemID, let levelsBySkill,
           let refusal = BagWearAction.refusal(for: itemID, levelsBySkill: levelsBySkill) {
            wearErrorMessage = refusal
            return false
        }
        generation &+= 1
        let owner = generation
        let configurationVersion = settings.configurationVersion
        isLoading = false
        isUpdating = true
        updatingConfigurationVersion = configurationVersion
        defer { if generation == owner { endUpdating() } }
        do {
            let payload = try await wearItem(read.url, read.key, write.key, itemID, slot)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion),
                  settings.writeConfiguration?.url == write.url, settings.writeConfiguration?.key == write.key
            else { return false }
            try accept(payload, scope: scope)
            return true
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return false }
            wearErrorMessage = Self.wearFailure(error, itemID: itemID, levelsBySkill: levelsBySkill)
            return false
        }
    }

    /// A read or write's bag, once its owner, scope and configuration have
    /// been accepted: shown, then saved for offline use.
    private func accept(_ payload: BagPayload, scope: String) throws {
        let rows = try BagInventoryProjection.rows(payload)
        storedSnapshot = payload
        storedItems = rows.map(\.stack)
        loadedReady = true
        isLastKnown = false
        errorMessage = nil
        wearErrorMessage = nil
        do { try cache.save(payload, at: Date(), scope: scope) }
        catch { errorMessage = "Bag updated, but couldn't be saved for offline use." }
    }

    private func endUpdating() {
        isUpdating = false
        updatingConfigurationVersion = nil
    }

    /// The route answers 409 both for a level the player lacks and for an
    /// item no longer in the bag; `SkillsAPIError.conflict`'s own words are
    /// about Energy XP, so they are never shown here.
    private static func wearFailure(_ error: Error, itemID: ItemID?, levelsBySkill: [Skill: Int]?) -> String {
        let known = error as? SkillsAPIError
        if known == .conflict, let itemID, let levelsBySkill,
           let refusal = BagWearAction.refusal(for: itemID, levelsBySkill: levelsBySkill) {
            return refusal
        }
        switch known {
        case .notConfigured?, .writeNotConfigured?, .unauthorised?, .transport?:
            return known?.errorDescription ?? "Couldn't reach the server."
        default:
            return itemID == nil
                ? "That couldn't be taken off. Try again in a moment."
                : "That couldn't be worn. Check its level and that it's still in your bag."
        }
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        storedSnapshot = nil
        storedItems = []
        loadedReady = false
        isLoading = false
        endUpdating()
        wearErrorMessage = nil
        isLastKnown = false
        errorMessage = nil
        guard next != "unconfigured" else { return }
        do {
            if let saved = try cache.load(scope: next) {
                storedItems = try BagInventoryProjection.rows(saved.value).map(\.stack)
                storedSnapshot = saved.value
                loadedReady = true
                isLastKnown = true
            }
        } catch { errorMessage = "Saved bag items couldn't be read. Connect to refresh them." }
    }

    private var currentScope: String {
        RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
    }
    private func accepts(_ owner: Int, scope: String, configurationVersion: Int) -> Bool {
        active && !Task.isCancelled && owner == generation && self.scope == scope
            && currentScope == scope && settings.configurationVersion == configurationVersion
    }
}
