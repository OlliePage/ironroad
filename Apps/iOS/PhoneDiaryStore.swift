import Combine
import Foundation
import IronroadCore

/// The Notice Board tab's Achievements diaries: the last book the phone
/// received, kept on disk so the tab opens at once and reads offline (spec
/// §4), refreshed from `GET /diaries`, and the swipe-to-untick/-restore,
/// claim and seen-notices actions that write back to it.
@MainActor
final class PhoneDiaryStore: ObservableObject {
    typealias FetchDiaries = @Sendable (URL, String) async throws -> DiariesPayload
    typealias TaskAction = @Sendable (URL, String, String, String) async throws -> DiariesPayload
    typealias Claim = @Sendable (URL, String, String, DiaryID, DiaryTier) async throws -> DiaryRewardClaimReceipt
    typealias Seen = @Sendable (URL, String, String, [String]) async throws -> DiaryAcknowledgementReceipt
    typealias SubmitOutings = @Sendable (URL, String, String, [DiaryOutingPayload]) async throws -> DiaryOutingReceipt

    /// Whether the server has diaries switched on, as far as the phone
    /// knows. The switch shows only for a definite `.available` — a live
    /// `GET /diaries` that answered, or a cached book saved from an earlier
    /// one (review finding 1: `.unknown` while offline, unconfigured, or
    /// talking to a server that predates this route must never show the
    /// switch, since none of those states is evidence the feature is on).
    /// `.disabled` is the definite `diaries_unavailable` 503; any other
    /// failure leaves whatever the phone already believed, since it is not
    /// evidence either way (spec §4: "must not show a broken screen").
    enum Availability: Equatable, Sendable {
        case unknown
        case available
        case disabled
    }

    @Published private(set) var book: DiariesPayload?
    @Published private(set) var availability: Availability = .unknown
    @Published private(set) var isLoading = false
    @Published private(set) var pendingTaskIDs: Set<String> = []
    @Published private(set) var pendingClaimKeys: Set<String> = []
    @Published var actionMessage: String?

    var showsAchievementsSwitch: Bool { availability == .available }

    private let settings: ConnectionSettings
    private let persistence: PhoneDiaryPersistence
    private let fetchDiaries: FetchDiaries
    private let strikeCall: TaskAction
    private let restoreCall: TaskAction
    private let claimCall: Claim
    private let seenCall: Seen
    /// Whether the player has Health-derived activity switched on — the
    /// same gate `CardioAwardStore.enabled` is, so diary outings ask for no
    /// permission of their own (review finding: "the same Health
    /// permissions pattern the app already uses").
    private let healthEnabled: @MainActor () -> Bool
    private let health: any DiaryOutingHealthReading
    private let outingLedger: PhoneDiaryOutingLedger
    private let submitOutingsCall: SubmitOutings
    private let now: @Sendable () -> Date
    private var scope: String?
    private var loadedCacheForScope: String?
    private var generation = 0
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(
        settings: ConnectionSettings,
        persistence: PhoneDiaryPersistence = PhoneDiaryPersistence(),
        // Seeds `book`/`availability` directly, bypassing the network and
        // the disk cache: the no-network review harness
        // (`PhoneDiaryReviewScreen`) and SwiftUI previews use this rather
        // than a fetch closure that never gets called.
        initialBook: DiariesPayload? = nil,
        fetchDiaries: FetchDiaries? = nil,
        strike: TaskAction? = nil,
        restore: TaskAction? = nil,
        claim: Claim? = nil,
        seen: Seen? = nil,
        healthEnabled: @escaping @MainActor () -> Bool = { false },
        health: (any DiaryOutingHealthReading)? = nil,
        outingLedger: PhoneDiaryOutingLedger = PhoneDiaryOutingLedger(),
        submitOutings: SubmitOutings? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.settings = settings
        self.persistence = persistence
        self.fetchDiaries = fetchDiaries ?? { try await SkillsAPIClient(baseURL: $0, readKey: $1).diaries() }
        self.strikeCall = strike ?? { url, readKey, writeKey, taskID in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .diaryStrike(taskID: taskID)
        }
        self.restoreCall = restore ?? { url, readKey, writeKey, taskID in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .diaryRestore(taskID: taskID)
        }
        self.claimCall = claim ?? { url, readKey, writeKey, diary, tier in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .diaryClaim(diary: diary, tier: tier)
        }
        self.seenCall = seen ?? { url, readKey, writeKey, taskIDs in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .diarySeen(taskIDs: taskIDs)
        }
        self.healthEnabled = healthEnabled
        self.health = health ?? HealthKitDiaryOutingClient()
        self.outingLedger = outingLedger
        self.submitOutingsCall = submitOutings ?? { url, readKey, writeKey, outings in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey)
                .diarySubmitOutings(outings)
        }
        self.now = now
        loadScopeIfNeeded()
        if let initialBook {
            book = initialBook
            availability = .available
        }
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            self?.loadScopeIfNeeded()
        }
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { generation &+= 1; isLoading = false }
    }

    /// Reads the cached book first — so a caller reading `book` right after
    /// this returns already sees it, even with no connection — then asks
    /// the server for the live one.
    func refresh() async {
        guard active, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        guard let scope, scope != "unconfigured" else { return }
        generation &+= 1
        let owner = generation

        if loadedCacheForScope != scope {
            loadedCacheForScope = scope
            if let cached = try? await persistence.load(scope: scope), accepts(owner, scope: scope) {
                book = cached
                if availability == .unknown { availability = .available }
            }
        }

        guard let connection = settings.configuration else { return }
        let configurationVersion = settings.configurationVersion
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        do {
            let payload = try await fetchDiaries(connection.url, connection.key)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            book = payload
            availability = .available
            try? await persistence.save(payload, scope: scope)
            // Only now that this fetch has confirmed diaries are on (review
            // finding 2): uploading on a guess would risk sending outings a
            // server with the feature off has nowhere to put. A newly
            // ticked Hills/Water/Mobility task from this batch shows up on
            // the next refresh, not this one.
            await uploadHealthOutingsIfNeeded(scope: scope, connection: connection, evidenceSince: payload.evidenceSince)
        } catch SkillsAPIError.diariesDisabled {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            availability = .disabled
            book = nil
            // A stale cache must never resurface as "available" on a later
            // offline launch: this definite answer outranks it.
            try? await persistence.delete(scope: scope)
        } catch {
            // A failed read proves nothing about whether diaries are
            // switched on, or that the cached book is stale: keep both.
        }
    }

    /// Swipe left on a ticked task. On failure the row springs back: `book`
    /// is left untouched (so the task keeps showing ticked) and a short
    /// message is shown (spec §4).
    func untick(_ taskID: String) async {
        await performTaskAction(taskID, call: strikeCall)
    }

    /// Swipe right on a struck task.
    func restoreTask(_ taskID: String) async {
        await performTaskAction(taskID, call: restoreCall)
    }

    private func performTaskAction(_ taskID: String, call: @escaping TaskAction) async {
        guard !pendingTaskIDs.contains(taskID) else { return }
        guard let (connection, writeKey) = writeCredentials() else { return }
        let scope = scope
        pendingTaskIDs.insert(taskID)
        defer { pendingTaskIDs.remove(taskID) }
        actionMessage = nil
        do {
            let payload = try await call(connection.url, connection.key, writeKey, taskID)
            guard scope == self.scope, scope == currentScope else { return }
            book = payload
            availability = .available
            if let scope { try? await persistence.save(payload, scope: scope) }
        } catch {
            guard scope == self.scope, scope == currentScope else { return }
            actionMessage = DiaryCopy.swipeOfflineMessage
        }
    }

    /// Claims a complete tier's reward, then re-reads the book so every
    /// other tier's own state (another claim, a strike) stays authoritative
    /// rather than being hand-patched here.
    func claim(diary: DiaryID, tier: DiaryTier) async {
        let key = "\(diary.rawValue).\(tier.rawValue)"
        guard !pendingClaimKeys.contains(key) else { return }
        guard let (connection, writeKey) = writeCredentials() else { return }
        let scope = scope
        pendingClaimKeys.insert(key)
        defer { pendingClaimKeys.remove(key) }
        actionMessage = nil
        do {
            _ = try await claimCall(connection.url, connection.key, writeKey, diary, tier)
            guard scope == self.scope, scope == currentScope else { return }
        } catch {
            guard scope == self.scope, scope == currentScope else { return }
            actionMessage = DiaryCopy.swipeOfflineMessage
            return
        }
        await refresh()
    }

    /// Marks the book's current notices as seen. Best-effort: a failed
    /// acknowledgement only means the same notices show again next time.
    func markNoticesSeen() async {
        guard let book, !book.notices.isEmpty else { return }
        let taskIDs = book.notices.map(\.taskID)
        guard let (connection, writeKey) = writeCredentials() else { return }
        let scope = scope
        do {
            _ = try await seenCall(connection.url, connection.key, writeKey, taskIDs)
            guard scope == self.scope, scope == currentScope else { return }
            let updated = self.book?.removingNotices(Set(taskIDs))
            self.book = updated
            if let updated, let scope { try? await persistence.save(updated, scope: scope) }
        } catch {
            // Left exactly as it was; nothing else depends on this call.
        }
    }

    /// Uploads the Health activities the Hills, Water and Mobility diaries
    /// need (spec §4, plan Task 9), in batches of 50, skipping any outing
    /// already recorded in the ledger. Best-effort throughout: a failed
    /// batch simply stops here and tries again on the next refresh, since
    /// the whole call runs only after a successful `GET /diaries` — nothing
    /// here blocks the book the player is looking at.
    private func uploadHealthOutingsIfNeeded(
        scope: String, connection: (url: URL, key: String), evidenceSince: Date?
    ) async {
        guard healthEnabled() else { return }
        let writeKey = settings.appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !writeKey.isEmpty else { return }
        let until = now()
        let since = evidenceSince ?? until.addingTimeInterval(-30 * 86_400)
        guard since < until else { return }

        let outings: [DiaryOutingPayload]
        do {
            outings = try await health.outings(since: since, until: until)
        } catch {
            return
        }
        guard !outings.isEmpty else { return }

        let alreadySent = (try? await outingLedger.sentIDs(scope: scope)) ?? []
        let unsent = outings.filter { !alreadySent.contains($0.id) }
        guard !unsent.isEmpty else { return }

        var index = 0
        while index < unsent.count {
            let batch = Array(unsent[index..<min(index + 50, unsent.count)])
            do {
                _ = try await submitOutingsCall(connection.url, connection.key, writeKey, batch)
                try? await outingLedger.record(batch.map(\.id), scope: scope)
            } catch {
                // A batch that fails (a rejected body, a dropped
                // connection) stops here; the ledger only ever names what
                // actually succeeded, so the next refresh retries the rest.
                return
            }
            index += 50
        }
    }

    private func writeCredentials() -> (connection: (url: URL, key: String), writeKey: String)? {
        let writeKey = settings.appWriteKey
        guard let connection = settings.configuration,
              !writeKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            actionMessage = SkillsAPIError.writeNotConfigured.errorDescription
            return nil
        }
        return (connection, writeKey)
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        loadedCacheForScope = nil
        book = nil
        availability = .unknown
        isLoading = false
        pendingTaskIDs = []
        pendingClaimKeys = []
        actionMessage = nil
    }

    private var currentScope: String {
        RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
    }

    private func accepts(_ owner: Int, scope: String, configurationVersion: Int? = nil) -> Bool {
        guard active, !Task.isCancelled, owner == generation, self.scope == scope, currentScope == scope
        else { return false }
        guard let configurationVersion else { return true }
        return settings.configurationVersion == configurationVersion
    }
}
