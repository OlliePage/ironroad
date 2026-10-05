import Combine
import Foundation
import IronroadCore

/// Read-only canonical bag inventory. Grants, consumption and equipment writes
/// remain owned by their existing server routes; reveal animations never add items.
@MainActor
final class PhoneBagStore: ObservableObject {
    typealias FetchBag = @Sendable (URL, String) async throws -> BagPayload

    @Published private var storedSnapshot: BagPayload?
    @Published private var storedItems: [ItemStack] = []
    @Published private var loadedReady = false
    var snapshot: BagPayload? { isPreview || scope == currentScope ? storedSnapshot : nil }
    var items: [ItemStack] { isPreview || scope == currentScope ? storedItems : [] }
    var ready: Bool { isPreview || (scope == currentScope && loadedReady) }
    @Published private(set) var isLoading = false
    @Published private(set) var isLastKnown = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastSuccessfulReadStartedAt: Date?

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<BagPayload>
    private let fetchBag: FetchBag
    private let isPreview: Bool
    private var previewItems: [ItemStack] = []
    private var scope: String?
    private var generation = 0
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<BagPayload>? = nil, fetchBag: FetchBag? = nil) {
        self.settings = settings
        self.isPreview = false
        self.cache = cache ?? .init(kind: "bag", validate: { _ = try BagInventoryProjection.rows($0) })
        self.fetchBag = fetchBag ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).bag() }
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
        self.previewItems = previewItems
        storedItems = previewItems
        loadedReady = true
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { generation &+= 1; isLoading = false }
    }

    func refresh() async {
        if isPreview {
            #if DEBUG
            // The lamp ritual review's rubs come off the bag, as the server's would.
            storedItems = previewItems.compactMap(LampRitualReviewServer.shared.remaining)
            #endif
            lastSuccessfulReadStartedAt = Date()
            return
        }
        guard active, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        guard let connection = settings.configuration, let scope, scope != "unconfigured" else { return }
        generation &+= 1
        let owner = generation
        let requestStartedAt = Date()
        let configurationVersion = settings.configurationVersion
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        do {
            let payload = try await fetchBag(connection.url, connection.key)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            let rows = try BagInventoryProjection.rows(payload)
            storedSnapshot = payload
            storedItems = rows.map(\.stack)
            loadedReady = true
            lastSuccessfulReadStartedAt = requestStartedAt
            isLastKnown = false
            errorMessage = nil
            do { try cache.save(payload, at: Date(), scope: scope) }
            catch { errorMessage = "Inventory updated, but couldn't be saved for offline use." }
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            isLastKnown = snapshot != nil
            errorMessage = "Your inventory couldn't refresh. Check the connection and try again."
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
        lastSuccessfulReadStartedAt = nil
        isLoading = false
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
        } catch { errorMessage = "Saved inventory items couldn't be read. Connect to refresh them." }
    }

    private var currentScope: String {
        RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
    }
    private func accepts(_ owner: Int, scope: String, configurationVersion: Int) -> Bool {
        active && !Task.isCancelled && owner == generation && self.scope == scope
            && currentScope == scope && settings.configurationVersion == configurationVersion
    }
}
