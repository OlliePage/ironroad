import Combine
import Foundation
import IronroadCore

enum WatchReadFailure: Equatable {
    case connectionRequired, unauthorized, unavailable, notFound, invalidResponse

    init(_ error: any Error) {
        switch error as? SkillsAPIError {
        case .notConfigured: self = .connectionRequired
        case .unauthorised: self = .unauthorized
        case .server(status: 404): self = .notFound
        case .malformedResponse: self = .invalidResponse
        default:
            switch error as? WorkoutOutcomeClientError {
            case .readNotConfigured, .invalidConfiguration: self = .connectionRequired
            case .unauthorised: self = .unauthorized
            case .notFound, .server(status: 404): self = .notFound
            case .malformedResponse: self = .invalidResponse
            default: self = .unavailable
            }
        }
    }

    var message: String {
        switch self {
        case .connectionRequired: "Set up Ironroad on iPhone. Its settings sync here automatically."
        case .unauthorized: "Ironroad rejected the saved connection. Check its settings on iPhone, then retry."
        case .unavailable: "Ironroad could not be reached. Check this Watch's network and retry."
        case .notFound: "This information is not available on the connected server."
        case .invalidResponse: "Ironroad returned a result that could not be read. Retry to update it."
        }
    }
}

struct WatchResultSnapshot: Codable, Sendable {
    let items: [ProgressionInboxItem]
    /// Nil when a local canonical change makes the last list count stale.
    let unseenCount: Int?
}

@MainActor
final class WatchResultStore: ObservableObject {
    nonisolated static let maximumSavedResults = 50
    @Published private(set) var items: [ProgressionInboxItem] = []
    @Published private(set) var unseenCount: Int?
    @Published private(set) var lastSuccessfulUpdate: Date?
    @Published private(set) var failure: WatchReadFailure?
    @Published private(set) var cacheError: String?
    @Published private(set) var isLoading = false
    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<WatchResultSnapshot>
    private let request: @Sendable (URL, String) async throws -> WorkoutOutcomeListPayload
    private let requestOne: @Sendable (URL, String, _ workoutID: String) async throws -> ProgressionInboxItem?
    private var identity: ReadRequestIdentity?
    private var generation = 0
    private var localRevision = 0
    private var observation: AnyCancellable?

    init(settings: ConnectionSettings, rootURL: URL? = nil,
         request: @escaping @Sendable (URL, String) async throws -> WorkoutOutcomeListPayload = {
             try await WorkoutOutcomeClient(baseURL: $0, readKey: $1).unseenOutcomes(limit: 20)
         },
         requestOne: @escaping @Sendable (URL, String, _ workoutID: String) async throws -> ProgressionInboxItem? = {
             try await WatchWorkoutResult.read($0, $1, $2)
         }) {
        self.settings = settings
        self.request = request
        self.requestOne = requestOne
        cache = .init(kind: "watch-results", rootURL: rootURL, validate: Self.validate)
        configurationDidChange()
        observation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func refresh() async {
        guard !Task.isCancelled else { return }
        configurationDidChange()
        guard let configuration = settings.configuration else {
            failure = .connectionRequired
            return
        }
        generation &+= 1
        let owner = generation
        let scope = ReadRequestIdentity.current(settings)
        let revision = localRevision
        isLoading = true
        defer { if owner == generation { isLoading = false } }
        do {
            let page = try await request(configuration.url, configuration.key)
            guard accepts(owner, scope), revision == localRevision else { return }
            // The transport validates order/count/identity. Validate fake/cache
            // boundaries too before any facts reach the Watch display.
            guard page.schemaVersion == 1, page.items.count <= 50,
                  page.unseenCount >= page.items.count,
                  page.hasMore == (page.unseenCount > page.items.count),
                  page.items.allSatisfy({ $0.seenAt == nil }),
                  Set(page.items.map(\.id)).count == page.items.count else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            for item in page.items { try Self.validateItem(item) }
            var merged = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            let contradictsSeen = page.items.contains { merged[$0.id]?.seenAt != nil }
            for item in page.items where merged[item.id]?.seenAt == nil { merged[item.id] = item }
            // Always retain this capped unread page, so older backlog cannot be
            // pushed off screen by a cache full of recently viewed results.
            let priority = Set(page.items.map(\.id))
            items = Self.bounded(Array(merged.values), prioritizing: priority)
            unseenCount = contradictsSeen ? nil : page.unseenCount
            lastSuccessfulUpdate = Date()
            failure = nil
            save(scope: scope.scope)
        } catch {
            guard accepts(owner, scope), revision == localRevision else { return }
            failure = WatchReadFailure(error)
        }
    }

    func recordCanonical(_ item: ProgressionInboxItem, scope: String) {
        guard identity?.scope == scope, ReadRequestIdentity.current(settings).scope == scope else { return }
        do { try Self.validateItem(item) } catch { return }
        localRevision &+= 1
        var merged = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        // A stale unseen copy must not undo a confirmed server seen timestamp.
        if merged[item.id]?.seenAt == nil || item.seenAt != nil { merged[item.id] = item }
        items = Self.bounded(Array(merged.values), prioritizing: [item.id])
        unseenCount = nil
        save(scope: scope)
    }

    func result(for workoutID: String) -> ProgressionInboxItem? {
        items.first { $0.workoutOutcome?.workoutID == workoutID }
    }

    /// The same, and asks the server for that one alone if the page of unread
    /// results left it out. Nil when it has none, or cannot be had just now.
    func find(_ workoutID: String) async -> ProgressionInboxItem? {
        if let known = result(for: workoutID) { return known }
        guard let configuration = settings.configuration else { return nil }
        let scope = ReadRequestIdentity.current(settings).scope
        guard let item = try? await requestOne(configuration.url, configuration.key, workoutID),
              item.workoutOutcome?.workoutID == workoutID else { return nil }
        recordCanonical(item, scope: scope)
        return result(for: workoutID)
    }

    func cancelRefresh() { generation &+= 1; isLoading = false }

    func configurationDidChange(version: Int? = nil) {
        let next = ReadRequestIdentity.current(settings, version: version)
        guard next != identity else { return }
        let changesScope = next.scope != identity?.scope
        identity = next
        cancelRefresh()
        localRevision &+= 1
        guard changesScope else { return }
        items = []; unseenCount = nil; lastSuccessfulUpdate = nil
        failure = nil; cacheError = nil
        guard next.scope != "unconfigured" else { return }
        do {
            if let stored = try cache.load(scope: next.scope) {
                // Only unread results are fetched, so a saved copy of a seen one
                // is put right here, as the server does when it is read.
                items = stored.value.items.map { $0.restoringProgressionBeforeAward() }
                unseenCount = stored.value.unseenCount
                lastSuccessfulUpdate = stored.savedAt
            }
        } catch { cacheError = ReadSnapshotCacheError.unreadable.localizedDescription }
    }

    private func accepts(_ owner: Int, _ scope: ReadRequestIdentity) -> Bool {
        !Task.isCancelled && generation == owner && identity == scope && scope == .current(settings)
    }

    private func save(scope: String) {
        do {
            try cache.save(.init(items: items, unseenCount: unseenCount),
                at: lastSuccessfulUpdate ?? Date(), scope: scope)
            cacheError = nil
        } catch { cacheError = ReadSnapshotCacheError.cannotSave.localizedDescription }
    }

    private nonisolated static func bounded(_ values: [ProgressionInboxItem],
                                            prioritizing priority: Set<String>) -> [ProgressionInboxItem] {
        Array(values.withoutDeletedWorkouts().sorted {
            if priority.contains($0.id) != priority.contains($1.id) { return priority.contains($0.id) }
            if $0.finalizedAt != $1.finalizedAt { return $0.finalizedAt > $1.finalizedAt }
            return $0.id > $1.id
        }.prefix(maximumSavedResults))
    }

    private nonisolated static func validate(_ value: WatchResultSnapshot) throws {
        guard value.items.count <= maximumSavedResults,
              value.unseenCount.map({ $0 >= 0 }) ?? true,
              Set(value.items.map(\.id)).count == value.items.count else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        for item in value.items { try validateItem(item) }
    }

    private nonisolated static func validateItem(_ item: ProgressionInboxItem) throws {
        switch item {
        case .outcome(let value): try value.validated()
        case .correction(let value): try value.validated()
        case .decayDigest(let digest): try digest.validated()
        }
    }
}

/// Owns foreground reads. A joining gesture does not own cancellation; leaving
/// the active Watch scene does. Canonical arrival during a read forces a later
/// pass, so a pre-arrival response cannot be the final displayed Stats/history.
@MainActor
final class WatchWorkoutHub: ObservableObject {
    let skills: SkillGridViewModel
    let history: WatchWorkoutListViewModel
    let source: WatchScopedRead<WorkoutSyncPayload>
    let results: WatchResultStore
    let equipment: WatchEquipmentReadModel
    let bag: WatchBagReadModel
    let lampRitual: WatchLampRitualStore
    let gear: WatchGearStore
    let character: WatchScopedRead<WatchCharacterPayload>
    let journey: WatchScopedRead<JourneyStatePayload>
    let quests: WatchScopedRead<QuestsPayload>
    /// Read when Challenges opens, not with every pass: a visit lasts days.
    let visits: WatchScopedRead<RandomEventsPayload>
    /// What the player can change from this Watch, with its own key.
    let actions: WatchActions
    private(set) lazy var boxes = WatchResultBoxStore(requests: boxRequests(account: account))
    private(set) lazy var questions = WatchQuestionStore(requests: questionRequests(account: account))
    /// The outings found on this Watch, each kept until the server has it.
    let outings: WatchOutingStore
    /// The result of an outing just taken, for the app to open once or let go.
    @Published var outingResult: ProgressionInboxItem?
    /// Goes up when an outing was taken or a "Same activity?" settled, so that an open entry reads itself again.
    @Published var outingsTaken = 0
    @Published private(set) var isActive = false
    @Published private(set) var isRefreshing = false
    private let settings: ConnectionSettings
    private let notifications: WatchNotificationCoordinator
    private let readDrops: @Sendable (URL, String) async throws -> SessionDropsPayload
    private let sleep: @Sendable (Duration) async throws -> Void
    private var observations: Set<AnyCancellable> = []
    private var cycle: Task<Void, Never>?
    private var scheduled: Task<Void, Never>?
    private var generation = 0
    private var needsFollowUp = false
    private var equipmentRequested = false
    private var complicationPublisher: WatchComplicationPublisher?

    init(settings: ConnectionSettings, notifications: WatchNotificationCoordinator,
         skills: SkillGridViewModel? = nil, history: WatchWorkoutListViewModel? = nil,
         source: WatchScopedRead<WorkoutSyncPayload>? = nil, results: WatchResultStore? = nil,
         equipment: WatchEquipmentReadModel? = nil,
         bag: WatchBagReadModel? = nil,
         lampRitual: WatchLampRitualStore? = nil,
         character: WatchScopedRead<WatchCharacterPayload>? = nil,
         journey: WatchScopedRead<JourneyStatePayload>? = nil,
         quests: WatchScopedRead<QuestsPayload>? = nil,
         visits: WatchScopedRead<RandomEventsPayload>? = nil,
         actions: WatchActions? = nil,
         outings: WatchOutingStore? = nil,
         drops: @escaping @Sendable (URL, String) async throws -> SessionDropsPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).drops()
         },
         publishesComplications: Bool = false,
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.settings = settings
        self.notifications = notifications
        let skills = skills ?? SkillGridViewModel(settings: settings)
        self.skills = skills
        self.history = history ?? WatchWorkoutListViewModel(settings: settings)
        self.source = source ?? WatchScopedRead(settings: settings, cache: .syncStatus(),
            validate: ReadPayloadValidation.syncStatus,
            request: { try await SkillsAPIClient(baseURL: $0, readKey: $1).workoutSync() })
        self.results = results ?? WatchResultStore(settings: settings)
        self.equipment = equipment ?? WatchEquipmentReadModel(settings: settings)
        self.bag = bag ?? WatchBagReadModel(settings: settings)
        let actions = actions ?? WatchActions(settings: settings)
        self.actions = actions
        gear = WatchGearStore(settings: settings, actions: actions, equipment: self.equipment, bag: self.bag)
        #if DEBUG
        if let lampRitual {
            self.lampRitual = lampRitual
        } else if CommandLine.arguments.contains("--watch-lamp-ritual-review") {
            self.lampRitual = Self.lampRitualReviewStore(settings: settings, skills: skills)
        } else {
            self.lampRitual = WatchLampRitualStore(settings: settings) { await actions.rubLamp($0) }
        }
        #else
        self.lampRitual = lampRitual ?? WatchLampRitualStore(settings: settings) { await actions.rubLamp($0) }
        #endif
        self.character = character ?? WatchScopedRead(settings: settings,
            cache: ReadSnapshotCache<WatchCharacterPayload>.character(),
            validate: WatchResourceValidation.character,
            request: { try await SkillsAPIClient(baseURL: $0, readKey: $1).watchCharacter() })
        self.journey = journey ?? WatchScopedRead(settings: settings,
            cache: .init(kind: "watch-journey", validate: WatchResourceValidation.journey),
            validate: WatchResourceValidation.journey,
            request: { try await SkillsAPIClient(baseURL: $0, readKey: $1).watchJourney() })
        self.quests = quests ?? WatchScopedRead(settings: settings,
            cache: .init(kind: "watch-quests", validate: WatchResourceValidation.quests),
            validate: WatchResourceValidation.quests,
            request: { try await SkillsAPIClient(baseURL: $0, readKey: $1).watchQuests() })
        self.visits = visits ?? WatchScopedRead(settings: settings,
            cache: .init(kind: "watch-visits", validate: WatchResourceValidation.visits),
            validate: WatchResourceValidation.visits,
            request: { try await SkillsAPIClient(baseURL: $0, readKey: $1).randomEvents() })
        readDrops = drops
        self.sleep = sleep
        self.outings = outings ?? WatchOutingStore(reader: HealthKitOutingReader(), sender: self.actions,
                                                   permission: { .current(settings) })
        settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version)
        }.store(in: &observations)
        notifications.$acceptedResult.compactMap { $0 }.sink { [weak self] accepted in
            self?.canonicalDidChange(accepted)
        }.store(in: &observations)
        followOutings(settings).store(in: &observations)
        if publishesComplications {
            complicationPublisher = WatchComplicationPublisher(settings: settings, skills: self.skills, character: self.character)
        }
    }

    #if DEBUG
    /// The lamp review's server. Each launch starts with no rub outstanding, unless `IRONROAD_LAMP_REVIEW_KEEPS_RUBS`.
    /// - `IRONROAD_LAMP_REVIEW_NOT_SENT`: every rub stops at this reason (W4), a case of
    ///   `WatchNotSent` such as `noSignal`; `refused` has the server turn it down. With
    ///   `IRONROAD_LAMP_REVIEW_SIGNAL_RETURNS` only the first one does.
    /// - `IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY`: the first rub that is sent lands, and the server's answer is lost.
    /// - `IRONROAD_LAMP_REVIEW_NEW_XP`: while the first rub is sent a workout lands, which puts
    ///   Hamstrings one Lesser Lamp short of its next level too.
    private static func lampRitualReviewStore(settings: ConnectionSettings, skills: SkillGridViewModel) -> WatchLampRitualStore {
        let environment = ProcessInfo.processInfo.environment
        var stops = environment["IRONROAD_LAMP_REVIEW_NOT_SENT"]
        var losesAnswer = environment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] == "1"
        var landed: LampSpendResponse?
        var workoutLands = environment["IRONROAD_LAMP_REVIEW_NEW_XP"] == "1"
        let suite = "lamp-ritual-review", server = LampRitualReviewServer.shared
        let defaults = UserDefaults(suiteName: suite)!
        if environment["IRONROAD_LAMP_REVIEW_KEEPS_RUBS"] != "1" { defaults.removePersistentDomain(forName: suite) }
        return WatchLampRitualStore(settings: settings, defaults: defaults) { request in
            try? await Task.sleep(for: .milliseconds(500))
            if workoutLands {
                workoutLands = false
                server.award(WatchMasterProof.hamstringsWorkoutXP, to: .hamstrings)
            }
            let stop = stops
            if environment["IRONROAD_LAMP_REVIEW_SIGNAL_RETURNS"] == "1" { stops = nil }
            if stop == "refused" { return .refused(.insufficientHeld) }
            if let reason = WatchNotSent.allCases.first(where: { "\($0)" == stop }) { return .notSent(reason) }
            if let landed, landed.requestID == request.requestID { return .done(landed) }
            let reply = lampRitualReviewReply(request, totalXP: skills.snapshots.first { $0.skill == request.skill }?.totalXP)
            if case .done(let response) = reply {
                server.spend(1, of: ItemID(rawValue: request.itemID), awarding: response.xp, to: request.skill)
                if losesAnswer {
                    losesAnswer = false
                    landed = .init(requestID: response.requestID, itemID: response.itemID, skill: response.skill,
                        quantity: response.quantity, xpByLamp: response.xpByLamp, levelBefore: response.levelBefore,
                        levelAfter: response.levelAfter, bag: response.bag, duplicate: true)
                    return .unanswered
                }
            }
            return reply
        }
    }

    /// The review fake's answer: the same Core rule the card previews, on the
    /// demo totals the review shows, so the reward never contradicts the card.
    static func lampRitualReviewReply(_ request: LampSpendRequest, totalXP: Double?)
        -> WatchActionResult<LampSpendResponse, LampSpendRefusal> {
        guard let totalXP, let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)),
              case .success(let outcome) = LampSpend.spend(grade: grade, quantity: 1, atTotalXP: totalXP, rules: .default)
        else { return .refused(.skillAtMaximumLevel) }
        return .done(LampSpendResponse(requestID: request.requestID, itemID: request.itemID, skill: request.skill,
            quantity: 1, xpByLamp: outcome.lamps.map(\.xp), levelBefore: outcome.levelBefore, levelAfter: outcome.levelAfter,
            bag: .init(stacks: [], worn: [], coins: 0), duplicate: false))
    }
    #endif

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if active { _ = beginRefresh() } else { cancelOwnedWork() }
        outingsFollowActivity()
    }

    func refresh() async {
        guard let work = beginRefresh() else { return }
        await work.value
    }

    func refreshEquipment() async {
        equipmentRequested = true
        if cycle != nil { needsFollowUp = true }
        await refresh()
    }

    private var account: @MainActor () -> String {
        { [settings] in ReadRequestIdentity.current(settings).scope }
    }

    /// Which loot boxes and clue caskets are open. Asked while a page with one is on show, and never saved:
    /// the iPhone opens them too, so an answer from before may be out of date.
    func drops() async throws -> WorkoutLogDrops {
        guard let configuration = settings.configuration else { return .none }
        return try await WorkoutLogDrops(readDrops(configuration.url, configuration.key))
    }

    private func refreshEquipmentIfRequested() async {
        guard equipmentRequested else { return }
        // The bag rides the same demand gate as equipment: Inventory and
        // Equipment each show both, what is held and what is worn.
        async let gear: Void = equipment.refresh()
        async let stacks: Void = bag.refresh()
        _ = await (gear, stacks)
    }

    private func beginRefresh() -> Task<Void, Never>? {
        guard isActive else { return nil }
        scheduled?.cancel(); scheduled = nil
        if let cycle { return cycle }
        generation &+= 1
        let owner = generation
        isRefreshing = true
        let work = Task<Void, Never> { @MainActor [weak self] in await self?.runCycle(owner) }
        cycle = work
        return work
    }

    private func runCycle(_ owner: Int) async {
        repeat {
            guard current(owner) else { return }
            needsFollowUp = false
            async let stats: Void = skills.refresh()
            async let workouts: Void = history.refresh()
            async let sync: Void = source.refresh()
            async let inbox: Void = results.refresh()
            async let receipts: Void = notifications.retryPendingReceipts()
            async let gear: Void = refreshEquipmentIfRequested()
            async let characterRead: Void = character.refresh()
            async let journeyRead: Void = journey.refresh()
            async let clueRead: Void = quests.refresh()
            _ = await (stats, workouts, sync, inbox, receipts, gear, characterRead, journeyRead, clueRead)
            guard current(owner) else { return }
        } while needsFollowUp
        cycle = nil
        isRefreshing = false
        outingsMayGo()
        let delay: Duration = skills.errorMessage == nil && history.errorMessage == nil
            && source.failure == nil && results.failure == nil ? .seconds(30) : .seconds(60)
        scheduled = Task { @MainActor [weak self, sleep] in
            do { try await sleep(delay) } catch { return }
            guard let self, self.current(owner) else { return }
            self.scheduled = nil
            _ = self.beginRefresh()
        }
    }

    private func canonicalDidChange(_ accepted: WatchAcceptedResult) {
        guard accepted.readScope == ReadRequestIdentity.current(settings).scope else { return }
        skills.invalidateDecayWarnings()
        results.recordCanonical(accepted.item, scope: accepted.readScope)
        guard isActive else { return }
        if cycle != nil { needsFollowUp = true } else { _ = beginRefresh() }
    }

    private func configurationDidChange(_ version: Int) {
        cancelOwnedWork()
        skills.configurationDidChange(version: version)
        history.configurationDidChange(version: version)
        source.configurationDidChange(version: version)
        results.configurationDidChange(version: version)
        equipment.configurationDidChange(version: version)
        bag.configurationDidChange(version: version)
        character.configurationDidChange(version: version)
        journey.configurationDidChange(version: version)
        quests.configurationDidChange(version: version)
        visits.configurationDidChange(version: version)
        boxes.accountMayHaveChanged()
        questions.accountMayHaveChanged()
        equipmentRequested = false
        outingResult = nil
        if isActive { _ = beginRefresh() }
    }

    private func cancelOwnedWork() {
        generation &+= 1
        cycle?.cancel(); cycle = nil
        scheduled?.cancel(); scheduled = nil
        skills.cancelRefresh(); history.cancelRefresh(); source.cancelRefresh(); results.cancelRefresh()
        equipment.cancelRefresh(); bag.cancelRefresh()
        character.cancelRefresh(); journey.cancelRefresh(); quests.cancelRefresh()
        visits.cancelRefresh()
        needsFollowUp = false
        isRefreshing = false
    }

    private func current(_ owner: Int) -> Bool {
        isActive && !Task.isCancelled && generation == owner
    }
}

extension WatchWorkoutHub {
    /// What a change made on this Watch can leave out of date. The list of boxes
    /// is not among them, because `drops()` keeps no copy.
    enum Reread: CaseIterable { case bag, equipment, skills, history, results, quests }

    /// Reads these again after a change, also after one that got no answer: the
    /// server may have made it. Each is asked directly and never through
    /// `refresh()`, which can hand back a pass that began before the change. An
    /// older answer still on its way is then dropped by the model itself.
    func reread(_ what: Set<Reread>) async {
        await withTaskGroup(of: Void.self) { group in
            for model in what { group.addTask { await self.read(model) } }
        }
    }

    private func read(_ model: Reread) async {
        switch model {
        case .bag: await bag.refresh()
        case .equipment: await equipment.refresh()
        case .skills: await skills.refresh()
        case .history: await history.refresh()
        case .results: await results.refresh()
        case .quests: await quests.refresh()
        }
    }
}
