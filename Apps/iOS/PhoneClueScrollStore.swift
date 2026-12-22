import Combine
import Foundation
import IronroadCore

/// The clue scroll's place in the phone bag. Reads `GET /quests` beside
/// `GET /drops`, because a completed scroll's casket is the completing
/// workout's drop bundle, and opens that casket through the same route the
/// workout log uses, once the player taps the chest `sealedReward(for:)`
/// shows. It never grants anything itself.
@MainActor
final class PhoneClueScrollStore: ObservableObject {
    typealias FetchQuests = @Sendable (URL, String) async throws -> QuestsPayload
    typealias FetchDrops = @Sendable (URL, String) async throws -> SessionDropsPayload
    typealias OpenDrop = @Sendable (URL, String, String, String) async throws -> OpenDropsResponse

    @Published private var storedBag: ClueScrollBag = .unavailable
    @Published private(set) var isLoading = false
    @Published private(set) var openingIDs: Set<String> = []
    var bag: ClueScrollBag { scope == currentScope ? storedBag : .unavailable }

    private let settings: ConnectionSettings
    private let fetchQuests: FetchQuests
    private let fetchDrops: FetchDrops
    private let openDrop: OpenDrop
    private var scope: String?
    private var generation = 0
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings,
         fetchQuests: FetchQuests? = nil,
         fetchDrops: FetchDrops? = nil,
         openDrop: OpenDrop? = nil) {
        self.settings = settings
        self.fetchQuests = fetchQuests ?? { try await SkillsAPIClient(baseURL: $0, readKey: $1).watchQuests() }
        self.fetchDrops = fetchDrops ?? { try await SkillsAPIClient(baseURL: $0, readKey: $1).drops() }
        self.openDrop = openDrop ?? {
            try await SkillsAPIClient(baseURL: $0, readKey: $1, appWriteKey: $2).openDrop(workoutID: $3)
        }
        loadScopeIfNeeded()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            self?.openingIDs = []
            self?.loadScopeIfNeeded()
        }
    }

    #if DEBUG
    /// A review bag that never reaches a server, for `--ironroad-review-art-slots`.
    func seedForReview(_ bag: ClueScrollBag) { storedBag = bag }
    #endif

    func setActive(_ value: Bool) {
        active = value
        if !value { generation &+= 1; isLoading = false }
    }

    func refresh() async {
        guard active, !Task.isCancelled, openingIDs.isEmpty else { return }
        loadScopeIfNeeded()
        guard let connection = settings.configuration, let scope, scope != "unconfigured" else { return }
        generation &+= 1
        let owner = generation
        let configurationVersion = settings.configurationVersion
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        let (fetchQuests, fetchDrops) = (fetchQuests, fetchDrops)
        let (url, key) = connection
        async let quests = fetchQuests(url, key)
        async let drops = fetchDrops(url, key)
        do {
            let next = try ClueScrollBag(quests: try await quests, drops: try await drops)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            storedBag = next
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            // Keep what the bag already shows, but a failed read cannot prove
            // that a placed scroll has gone.
            storedBag = storedBag.losingAuthority()
        }
    }

    /// A completed scroll's casket, still sealed, for the bag to show. Nil
    /// while it is being opened, and for anything that is not a casket.
    /// `opened` runs once the casket has left the bag, with its workout's id.
    func sealedReward(for id: String, opened: @escaping @MainActor (String) async -> Void = { _ in }) -> PhoneSealedRewardDetail? {
        guard !openingIDs.contains(id), case .casket(let workoutID)? = bag.entry(for: id)?.kind,
              let reveal = SealedRewardReveal(reward: .sealed(dropID: workoutID, clueCasket: true)) else { return nil }
        return PhoneSealedRewardDetail(
            title: "Clue scroll",
            chest: SealedRewardOpening(reveal),
            request: { _ in try await self.requestCasket(id) },
            opened: {
                self.casketWasOpened(id)
                await opened(workoutID)
            }
        )
    }

    /// Asks the server to open a completed scroll's casket, which is its
    /// workout's drop bundle. The bag keeps the casket until `casketWasOpened`.
    private func requestCasket(_ id: String) async throws -> OpenDropsResponse {
        guard !openingIDs.contains(id), case .casket(let workoutID)? = bag.entry(for: id)?.kind else {
            throw CancellationError()
        }
        let writeKey = settings.appWriteKey
        guard let connection = settings.configuration,
              !writeKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SkillsAPIError.writeNotConfigured
        }
        let scope = scope
        let configurationVersion = settings.configurationVersion
        // A listing already in flight was read before this open and would
        // put the casket back.
        generation &+= 1
        isLoading = false
        openingIDs.insert(id)
        defer {
            if scope == self.scope, configurationVersion == settings.configurationVersion { openingIDs.remove(id) }
        }
        let response = try await openDrop(connection.url, connection.key, writeKey, workoutID)
        guard !Task.isCancelled, scope == self.scope, scope == currentScope,
              configurationVersion == settings.configurationVersion else { throw CancellationError() }
        return response
    }

    private func casketWasOpened(_ id: String) {
        generation &+= 1
        storedBag.markOpened(id)
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        storedBag = .unavailable
        isLoading = false
        openingIDs = []
    }

    private var currentScope: String {
        RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
    }

    private func accepts(_ owner: Int, scope: String, configurationVersion: Int) -> Bool {
        active && !Task.isCancelled && owner == generation && self.scope == scope
            && currentScope == scope && settings.configurationVersion == configurationVersion
    }
}
