import Combine
import Foundation
import IronroadCore

/// Canonical bag inventory. Grants and consumption remain owned by their
/// existing server routes; reveal animations never add items. The one write
/// here puts an item on or takes a slot off (`PUT /bag/worn/:slot`), whose
/// answer is the whole bag, so it lands exactly as a read does.
@MainActor
final class PhoneBagStore: ObservableObject {
    typealias MixItems = @Sendable (URL, String, String, ItemMixRequest) async throws -> ItemMixResponse
    typealias DrinkItem = @Sendable (URL, String, String, ItemDrinkRequest) async throws -> ItemDrinkResponse
    typealias FetchBag = @Sendable (URL, String) async throws -> BagPayload
    /// Server URL, read key, write key, the item to wear (nil takes the slot's
    /// item off) and the slot.
    typealias WearItem = @Sendable (URL, _ readKey: String, _ writeKey: String, ItemID?, WornSlot) async throws -> BagPayload
    typealias RepairItem = @Sendable (URL, _ readKey: String, _ writeKey: String, GearRepairRequest) async throws -> BagPayload

    @Published private var storedSnapshot: BagPayload?
    @Published private var storedItems: [ItemStack] = []
    @Published private var loadedReady = false
    var snapshot: BagPayload? { isPreview || scope == currentScope ? storedSnapshot : nil }
    var wardrobeOutfit: (worn: [WornSlot: ItemID], readAt: Date)? {
        guard !isPreview, let snapshot, let readAt = outfitReadAt else { return nil }
        return (snapshot.wornBySlot, readAt)
    }
    var items: [ItemStack] { isPreview || scope == currentScope ? storedItems : [] }
    var ready: Bool { isPreview || (scope == currentScope && loadedReady) }
    /// What the server says is worn in each slot, for this account only.
    var worn: [WornSlot: ItemID] { snapshot?.wornBySlot ?? [:] }
    /// What the server says the worn outfit multiplies lifting XP by; nil when
    /// it does not count outfits, so no screen promises a boost nobody pays.
    var liftingXPMultiplier: Double? { snapshot?.liftingXPMultiplier }
    /// The same for the worn Prayer and Endurance gear.
    var skillGear: [SkillGearBoost]? { snapshot?.skillGear }
    /// The held gear below 100, and the Kinetics there are to repair it.
    var gear: GearPayload? { snapshot?.gear }
    /// Whether the server's shop is open, which is what puts a way to it in the bag.
    var shopOpen: Bool { snapshot?.shopOpen == true }
    /// Drinks the server says no workout has used yet, for this account only.
    var waitingDrinks: [ItemID] { snapshot?.waitingDrinks ?? [] }
    @Published private(set) var isLoading = false
    @Published private(set) var isUpdating = false
    /// Why the last wear or take-off did not happen, in the server's own
    /// words where it gave them; cleared by the next successful read or write.
    @Published private(set) var wearErrorMessage: String?
    @Published private(set) var isLastKnown = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastSuccessfulReadStartedAt: Date?
    private var outfitReadAt: Date?
    @Published private(set) var lastSmallCelebration: SmallCelebrationNotice?
    /// Called when a bag from the server changes what the next workout pays:
    /// something was put on or taken off, or a drink began or stopped waiting.
    var onPayChanged: (() -> Void)?

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<BagPayload>
    private let mixItems: MixItems
    private let mixStorage: ItemMixIntentStorage
    @Published private var pendingMix: ItemMixRequest?
    @Published private(set) var mixErrorMessage: String?
    private var mixStorageFailed = false
    var needsMixRecovery: Bool { scope == currentScope && pendingMix != nil }
    var mixingAvailable: Bool { snapshot?.mixingAvailable == true && !mixStorageFailed }
    private let drinkItem: DrinkItem
    private var pendingDrinks = BagDrinkPendingRequests()
    private let fetchBag: FetchBag
    private let wearItem: WearItem
    private let repairItem: RepairItem
    /// Repairs sent and not yet answered, by piece. Asking again goes out under
    /// the same id, so a repair whose answer was lost is never paid for twice.
    private var pendingRepairs: [ItemID: GearRepairRequest] = [:]
    private let feedback: CelebrationFeedbackPlaying
    private let isPreview: Bool
    private var previewItems: [ItemStack] = []
    private var scope: String?
    private var generation = 0
    private var updatingConfigurationVersion: Int?
    /// Whether the last failed wear was the server saying no, as opposed to a
    /// call whose outcome the phone cannot know.
    private var lastWearWasRefused = false
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<BagPayload>? = nil, fetchBag: FetchBag? = nil,
         wearItem: WearItem? = nil, repairItem: RepairItem? = nil, mixItems: MixItems? = nil, drinkItem: DrinkItem? = nil,
         mixStorage: ItemMixIntentStorage = .init(),
         feedback: CelebrationFeedbackPlaying = CelebrationFeedback.shared) {
        self.feedback = feedback
        self.settings = settings
        self.mixStorage = mixStorage
        self.mixItems = mixItems ?? { url, readKey, writeKey, request in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey).mixItems(request)
        }
        self.drinkItem = drinkItem ?? { url, readKey, writeKey, request in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey).drink(request)
        }
        self.isPreview = false
        self.cache = cache ?? .init(kind: "bag", validate: { _ = try BagInventoryProjection.rows($0) })
        self.fetchBag = fetchBag ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).bag() }
        self.wearItem = wearItem ?? { url, readKey, writeKey, itemID, slot in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .wear(itemID: itemID?.rawValue, slot: slot)
        }
        self.repairItem = repairItem ?? { url, readKey, writeKey, request in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey).repair(request)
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
        feedback = CelebrationFeedback.shared
        mixStorage = .init()
        mixItems = { _, _, _, _ in throw SkillsAPIError.notConfigured }
        drinkItem = { _, _, _, _ in throw SkillsAPIError.notConfigured }
        settings = .preview()
        isPreview = true
        cache = .init(kind: "bag-preview", validate: { _ = try BagInventoryProjection.rows($0) })
        fetchBag = { _, _ in BagPayload(stacks: [], worn: [], coins: 0) }
        wearItem = { _, _, _, _, _ in BagPayload(stacks: [], worn: [], coins: 0) }
        repairItem = { _, _, _, _ in throw SkillsAPIError.notConfigured }
        self.previewItems = previewItems
        storedItems = previewItems
        loadedReady = true
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { generation &+= 1; isLoading = false; endUpdating() }
    }

    func refresh() async {
        #if DEBUG
        if ItemMixingReview.requested {
            ItemMixingReview.trace("Bag refresh active=\(active) cancelled=\(Task.isCancelled) configured=\(settings.configuration != nil)")
        }
        #endif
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
        // An earlier read must not visually undo a wear the server is still
        // answering; a configuration change still overrides that write.
        if isUpdating {
            guard updatingConfigurationVersion != settings.configurationVersion else { return }
            endUpdating()
        }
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
            try accept(payload, scope: scope, startedAt: requestStartedAt)
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            isLastKnown = snapshot != nil
            errorMessage = "Your inventory couldn't refresh. Check the connection and try again."
        }
    }

    /// Puts `itemID` on in `slot`, or takes the slot's item off when it is
    /// nil. The server owns every wear rule (ownership, slot, the levels the
    /// traveller has reached, two-handed conflicts), so a refusal is shown in
    /// its words and the bag stays as it was. True when the server accepted
    /// the change for this account.
    @discardableResult
    func wear(_ itemID: ItemID?, in slot: WornSlot) async -> Bool {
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
        // Bumping the generation retires any read already in flight: its bag
        // predates this change and must not overwrite the answer.
        generation &+= 1
        let owner = generation
        let requestStartedAt = Date()
        let configurationVersion = settings.configurationVersion
        isLoading = false
        isUpdating = true
        // An old refusal must not stay on screen, or stick to this attempt if its answer is discarded.
        wearErrorMessage = nil
        lastWearWasRefused = false
        updatingConfigurationVersion = configurationVersion
        let previouslyWorn = worn[slot]
        defer { if generation == owner { endUpdating() } }
        do {
            let payload = try await wearItem(read.url, read.key, write.key, itemID, slot)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion),
                  settings.configuration?.url == read.url, settings.configuration?.key == read.key,
                  settings.writeConfiguration?.url == write.url, settings.writeConfiguration?.key == write.key
            else { return false }
            try accept(payload, scope: scope, startedAt: requestStartedAt, wearAcceptedAt: Date())
            if accepts(owner, scope: scope, configurationVersion: configurationVersion),
               settings.configuration?.url == read.url, settings.configuration?.key == read.key,
               settings.writeConfiguration?.url == write.url, settings.writeConfiguration?.key == write.key,
               let itemID, previouslyWorn != itemID, worn[slot] == itemID,
               let notice = SmallCelebrationNotice.worn(itemID: itemID, configurationVersion: configurationVersion) {
                feedback.celebrate(.small)
                lastSmallCelebration = notice
            }
            return true
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return false }
            wearErrorMessage = Self.wearFailure(error)
            lastWearWasRefused = error is WearRefusal
            return false
        }
    }

    /// `wear` for a screen that shows the outcome itself: nil when the server
    /// accepted it or there is nothing to say, otherwise the sentence to show.
    /// A refusal leaves the bag as it was. Any other failure, or an answer
    /// discarded because the account changed, may still have been applied by
    /// the server, so the bag is read again; that read clears
    /// `wearErrorMessage`, which is why the sentence is handed back here.
    func wearAndCatchUp(_ itemID: ItemID?, in slot: WornSlot) async -> String? {
        // `wear` can fail at its early guards before it clears these, which would replay an old refusal.
        wearErrorMessage = nil
        lastWearWasRefused = false
        if await wear(itemID, in: slot) { return nil }
        let notice = wearErrorMessage
        if !lastWearWasRefused { await refresh() }
        return notice
    }

    /// A lost answer keeps its saved request id, including across app launches.
    /// Another mix cannot replace that unresolved intent.
    func mix(_ first: ItemID, with second: ItemID) async -> ItemMixResponse? {
        guard !isPreview, active, !isUpdating, !Task.isCancelled else { return nil }
        loadScopeIfNeeded()
        guard mixingAvailable else { mixErrorMessage = "Mixing is not available yet."; return nil }
        if let pendingMix {
            guard Set([pendingMix.firstItemID, pendingMix.secondItemID]) == Set([first, second]) else {
                mixErrorMessage = "Retry the interrupted mix before starting another."; return nil
            }
        } else {
            guard let scope, scope != "unconfigured", settings.writeConfiguration != nil else {
                mixErrorMessage = SkillsAPIError.writeNotConfigured.errorDescription; return nil
            }
            let request = ItemMixRequest(requestID: UUID().uuidString.lowercased(), firstItemID: first, secondItemID: second)
            do { try mixStorage.save(request, scope: scope); pendingMix = request }
            catch { mixErrorMessage = "Couldn't save this mix for a safe retry. Try again."; return nil }
        }
        return await retryMix()
    }

    func retryMix() async -> ItemMixResponse? {
        guard !isPreview, active, !isUpdating, !Task.isCancelled else { return nil }
        loadScopeIfNeeded()
        guard !mixStorageFailed, let request = pendingMix, let scope, scope != "unconfigured",
              let read = settings.configuration, let write = settings.writeConfiguration, read.url == write.url else {
            mixErrorMessage = SkillsAPIError.writeNotConfigured.errorDescription; return nil
        }
        generation &+= 1
        let owner = generation
        let version = settings.configurationVersion
        let started = Date()
        isLoading = false; isUpdating = true; updatingConfigurationVersion = version; mixErrorMessage = nil
        defer { if generation == owner { endUpdating() } }
        do {
            let reply = try await mixItems(read.url, read.key, write.key, request)
            guard accepts(owner, scope: scope, configurationVersion: version),
                  settings.writeConfiguration?.key == write.key else { return nil }
            _ = try BagInventoryProjection.rows(reply.bag)
            // A corrupt answer must not retire the only safe retry identity.
            let expected = ItemRecipeBook.builtIn.recipe(first: request.firstItemID, second: request.secondItemID)
            guard reply.recipeID == expected?.id,
                  reply.output == expected.map({ ItemStack(itemID: $0.outputID, quantity: $0.outputQuantity) }) else {
                throw SkillsAPIError.malformedResponse
            }
            try mixStorage.save(nil, scope: scope)
            pendingMix = nil
            try accept(reply.bag, scope: scope, startedAt: started)
            return reply
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: version) else { return nil }
            if let refusal = error as? ItemMixRefusal {
                do { try mixStorage.save(nil, scope: scope); pendingMix = nil }
                catch { mixErrorMessage = "Couldn't save the mixing result. Retry the interrupted mix."; return nil }
                mixErrorMessage = refusal.message
            } else {
                mixErrorMessage = "Couldn't confirm the mix. Retry the interrupted mix to check it safely."
            }
            return nil
        }
    }

    /// Clears a mix's refusal once it has had its say, so that it cannot hide
    /// a later result or a waiting boost. A mix still to be retried keeps its
    /// message, and so does saved recovery that couldn't be read.
    func forgetMixRefusal() {
        if pendingMix == nil, !mixStorageFailed { mixErrorMessage = nil }
    }

    /// Drinks one of `itemID` and returns the sentence to show: the server's
    /// own, or what a lost answer means (`BagDrinkPresentation`). Nil when
    /// nothing was sent, or when the answer was discarded because the account
    /// changed or the app left the screen; the next bag read then shows what
    /// waits.
    func drink(_ itemID: ItemID) async -> String? {
        guard !isPreview, active, !isUpdating, !Task.isCancelled else { return nil }
        loadScopeIfNeeded()
        guard let scope, scope != "unconfigured", let read = settings.configuration else {
            return SkillsAPIError.notConfigured.errorDescription
        }
        guard let write = settings.writeConfiguration, write.url == read.url else {
            return SkillsAPIError.writeNotConfigured.errorDescription
        }
        // As in `wear`: a read already in flight predates this drink.
        generation &+= 1
        let owner = generation
        let requestStartedAt = Date()
        let configurationVersion = settings.configurationVersion
        isLoading = false
        isUpdating = true
        updatingConfigurationVersion = configurationVersion
        forgetMixRefusal()
        defer { if generation == owner { endUpdating() } }
        let request = pendingDrinks.request(for: itemID)
        let answer: BagDrinkPresentation.Answer
        do {
            answer = .reply(try await drinkItem(read.url, read.key, write.key, request))
        } catch let refusal as ItemMixRefusal {
            answer = .refusal(refusal.message)
        } catch {
            answer = .lost
        }
        // Answered is answered, even when nobody is left on screen to be told: the request must not
        // go out again for a later shake, once a workout has used this one's boost.
        let outcome = BagDrinkPresentation.outcome(of: request, answer)
        if outcome != .unconfirmed { pendingDrinks.settle(request) }
        guard accepts(owner, scope: scope, configurationVersion: configurationVersion),
              settings.configuration?.url == read.url, settings.configuration?.key == read.key,
              settings.writeConfiguration?.url == write.url, settings.writeConfiguration?.key == write.key
        else { return nil }
        switch outcome {
        case .drunk(let bag, let notice):
            // `outcome` has already refused a bag that `accept` would.
            try? accept(bag, scope: scope, startedAt: requestStartedAt)
            return notice
        case .refused(let notice):
            return notice
        case .unconfirmed:
            endUpdating()
            await refresh()
            // A read that shows this drink waiting has settled it. The waiting line then goes when the boost does.
            return pendingDrinks.isUnanswered(request)
                ? ItemDrinking.unconfirmedMessage : ItemDrinking.waitingMessage(for: waitingDrinks)
        }
    }

    /// Repairs one held piece for the price shown, and returns the sentence to
    /// show when it did not happen: the server's own for a refusal. Nil once it
    /// is repaired, or when the answer was discarded as `drink` discards one.
    func repair(_ itemID: ItemID, for thousandths: Int64) async -> String? {
        guard !isPreview, active, !isUpdating, !Task.isCancelled else { return nil }
        loadScopeIfNeeded()
        guard let scope, scope != "unconfigured", let read = settings.configuration else {
            return SkillsAPIError.notConfigured.errorDescription
        }
        guard let write = settings.writeConfiguration, write.url == read.url else {
            return SkillsAPIError.writeNotConfigured.errorDescription
        }
        // As in `wear`: a read already in flight predates this repair.
        generation &+= 1
        let owner = generation
        let requestStartedAt = Date()
        let configurationVersion = settings.configurationVersion
        isLoading = false
        isUpdating = true
        updatingConfigurationVersion = configurationVersion
        defer { if generation == owner { endUpdating() } }
        let request = pendingRepairs[itemID].flatMap { $0.thousandths == thousandths ? $0 : nil }
            ?? GearRepairRequest(transactionID: GearRepairRequest.newTransactionID(), itemID: itemID.rawValue, thousandths: thousandths)
        pendingRepairs[itemID] = request
        let answer: Result<BagPayload, any Error>
        do { answer = .success(try await repairItem(read.url, read.key, write.key, request)) } catch { answer = .failure(error) }
        let refusal: WearRefusal? = if case .failure(let error) = answer { error as? WearRefusal } else { nil }
        let bag = (try? answer.get()).flatMap { (try? BagInventoryProjection.rows($0)) == nil ? nil : $0 }
        // Answered is answered, even when nobody is left on screen to be told.
        if (bag != nil || refusal != nil), pendingRepairs[itemID] == request { pendingRepairs[itemID] = nil }
        guard accepts(owner, scope: scope, configurationVersion: configurationVersion),
              settings.configuration?.url == read.url, settings.configuration?.key == read.key,
              settings.writeConfiguration?.url == write.url, settings.writeConfiguration?.key == write.key
        else { return nil }
        if let bag {
            try? accept(bag, scope: scope, startedAt: requestStartedAt)
            return nil
        }
        // The price or the piece is not what this bag says, or nobody knows
        // whether it was repaired. Either way the bag is read again.
        endUpdating()
        await refresh()
        if let refusal { return refusal.message }
        return pendingRepairs[itemID] == nil ? nil : GearWearCopy.unconfirmed
    }

    /// A read or write's bag, once its owner, scope and configuration have
    /// been accepted: shown, then saved for offline use.
    private func accept(_ payload: BagPayload, scope: String, startedAt: Date, wearAcceptedAt: Date? = nil) throws {
        let rows = try BagInventoryProjection.rows(payload)
        let changesPay = BagInventoryProjection.changesPay(from: storedSnapshot, to: payload)
        pendingDrinks.settle(waiting: payload.waitingDrinks)
        // A piece that reads 100 has had its repair.
        pendingRepairs = pendingRepairs.filter { payload.gear?.condition(of: $0.key) != nil }
        // Skills can still read the old outfit while a wear change is in flight.
        let observedAt = wearAcceptedAt ?? startedAt
        outfitReadAt = observedAt
        storedSnapshot = payload
        storedItems = rows.map(\.stack)
        loadedReady = true
        lastSuccessfulReadStartedAt = startedAt
        isLastKnown = false
        errorMessage = nil
        wearErrorMessage = nil
        do { try cache.save(payload, at: Date(), scope: scope, observedAt: observedAt) }
        catch { errorMessage = "Inventory updated, but couldn't be saved for offline use." }
        if changesPay { onPayChanged?() }
    }

    private func endUpdating() {
        isUpdating = false
        updatingConfigurationVersion = nil
    }

    private static func wearFailure(_ error: Error) -> String {
        if let refusal = error as? WearRefusal { return refusal.message }
        if let known = error as? SkillsAPIError, known == .writeNotConfigured { return known.errorDescription ?? "" }
        return "Couldn't change your kit. Try again."
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        lastSmallCelebration = nil
        storedSnapshot = nil
        storedItems = []
        loadedReady = false
        lastSuccessfulReadStartedAt = nil
        outfitReadAt = nil
        isLoading = false
        endUpdating()
        wearErrorMessage = nil
        isLastKnown = false
        errorMessage = nil
        pendingMix = nil; mixErrorMessage = nil; mixStorageFailed = false
        pendingDrinks = .init()
        pendingRepairs = [:]
        guard next != "unconfigured" else { return }
        do { pendingMix = try mixStorage.load(next) }
        catch { mixStorageFailed = true; mixErrorMessage = "Saved mixing recovery couldn't be read. Your ingredients have not been used again." }
        do {
            if let saved = try cache.load(scope: next) {
                storedItems = try BagInventoryProjection.rows(saved.value).map(\.stack)
                storedSnapshot = saved.value
                outfitReadAt = saved.observedAt ?? saved.savedAt
                loadedReady = true
                isLastKnown = true
            }
        } catch { errorMessage = "Saved inventory items couldn't be read. Connect to refresh them." }
    }

    private var currentScope: String {
        settings.accountScope
    }
    private func accepts(_ owner: Int, scope: String, configurationVersion: Int) -> Bool {
        active && !Task.isCancelled && owner == generation && self.scope == scope
            && currentScope == scope && settings.configurationVersion == configurationVersion
    }
}
