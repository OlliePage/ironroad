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
    /// When the server last answered with a book. The saved copy does not count.
    private(set) var answeredAt = Date.distantPast
    /// "Moments ago", for anything the player may have opened on another
    /// device since: less time than it takes to put this one down, open the
    /// app on the other and get to the end of a page there.
    static let moments: TimeInterval = 5
    var bookIsFromMomentsAgo: Bool { now().timeIntervalSince(answeredAt) < Self.moments }

    var showsAchievementsSwitch: Bool { availability == .available }

    /// Every task of some diary is done, which earns the skills their border.
    /// The same rule turns that diary's crest gold.
    var hasWholeDiary: Bool {
        book?.diaries.contains { DiariesPresentation.listRow($0).isComplete } ?? false
    }

    /// What Achievements says when there is no book to show. Unconnected,
    /// `refresh()` never asks the server, so availability stays unknown;
    /// that must read as "connect", never as "switched off".
    enum EmptyState: Equatable, Sendable {
        case notConnected
        case switchedOff
        case unavailable
    }

    var emptyState: EmptyState {
        if settings.configuration == nil { return .notConnected }
        // Only the server's own answer may say the diaries are off; an
        // unread or failed read says so instead.
        return availability == .disabled ? .switchedOff : .unavailable
    }

    private let settings: ConnectionSettings
    private let persistence: PhoneDiaryPersistence
    private let fetchDiaries: FetchDiaries
    private let strikeCall: TaskAction
    private let restoreCall: TaskAction
    private let claimCall: Claim
    private let seenCall: Seen
    /// Whether the player signed in now has Health-derived activity switched
    /// on (`CardioAwardStore.isOnForThisPlayer`), so diary outings ask for no
    /// permission of their own (review finding: "the same Health
    /// permissions pattern the app already uses").
    private let healthEnabled: @MainActor () -> Bool
    private let health: any DiaryOutingHealthReading
    private let outingLedger: PhoneDiaryOutingLedger
    private let submitOutingsCall: SubmitOutings
    private let now: @Sendable () -> Date
    /// When the last live `GET /diaries` attempt started (set whether it
    /// succeeded, failed, or answered "disabled") — read by `refreshIfStale`
    /// (review R2, PR #227) to skip a redundant live fetch on a passive
    /// on-appear nudge, and by `askForNotices`. `refresh()` itself is never throttled:
    /// an explicit pull-to-refresh, or Challenges' own `.task` on the
    /// Achievements tab, always calls it directly.
    private var lastRefreshedAt: Date?
    /// Marked seen here since that read began, so its answer may still list them.
    private var seenSinceAsking: Set<String> = []
    /// The one-off send of older workouts. The store's own, because years of
    /// them take a while: no page waits for it, and leaving one does not stop it.
    private(set) var olderOutingsTask: Task<Void, Never>?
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
            answeredAt = .distantFuture // No server is behind it, so it never goes stale.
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
                // The pages may be read offline, but only the server knows
                // which notices another device has already celebrated.
                book = cached.removingNotices(Set(cached.notices.map(\.taskID)))
                if availability == .unknown { availability = .available }
            }
        }

        // Taken together: read after a wait, the key that sends could be the
        // next player's.
        guard let connection = settings.configuration else { return }
        let writeKey = settings.appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let configurationVersion = settings.configurationVersion
        isLoading = true
        lastRefreshedAt = now()
        seenSinceAsking = []
        defer { if generation == owner { isLoading = false } }
        do {
            let payload = try await fetchDiaries(connection.url, connection.key)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            take(payload.removingNotices(seenSinceAsking))
            try? await persistence.save(payload, scope: scope)
            // Only now that this fetch has confirmed diaries are on (review
            // finding 2): uploading on a guess would risk sending outings a
            // server with the feature off has nowhere to put.
            await uploadHealthOutingsIfNeeded(
                scope: scope, connection: connection, writeKey: writeKey, evidenceSince: payload.evidenceSince,
                owner: owner, configurationVersion: configurationVersion)
            if payload.wantsOlderOutings == true, accepts(owner, scope: scope, configurationVersion: configurationVersion) {
                sendOlderOutings(scope: scope, connection: connection, writeKey: writeKey, before: payload.evidenceSince)
            }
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

    /// A cheap on-appear nudge (review R2, PR #227): opening the Log tab's
    /// Lifts list or a lift record calls this rather than `refresh()`
    /// directly, so repeatedly opening either — each of which re-judges the
    /// whole history inside a write transaction — does not re-hit the
    /// server more than once every `cooldown` seconds. Within the cooldown
    /// this is a no-op and the book already held (live, or the disk cache)
    /// is used as-is. An explicit pull-to-refresh, or Challenges' own
    /// `.task` on the Achievements tab, calls `refresh()` directly and is
    /// never throttled by this.
    func refreshIfStale(cooldown: TimeInterval = 60) async {
        if let lastRefreshedAt, now().timeIntervalSince(lastRefreshedAt) < cooldown { return }
        await refresh()
    }

    /// Asks for the book again when a celebration has waited too long to
    /// trust the one held. A read begun moments ago will answer for it; an
    /// older one may never answer, so another replaces it.
    func askForNotices() {
        Task { [weak self] in
            // Looked at only now, for a tapped notification may have begun its own read meanwhile.
            guard let self else { return }
            if let lastRefreshedAt, isLoading, lastRefreshedAt > answeredAt,
               now().timeIntervalSince(lastRefreshedAt) < Self.moments { return }
            await refresh()
        }
    }

    private func take(_ payload: DiariesPayload) {
        book = payload
        availability = .available
        answeredAt = now()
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
        // Bumps `generation` so a `GET /diaries` refresh already in flight
        // when this call started — holding an older `owner` — is ignored if
        // it resolves after this write lands, rather than overwriting a
        // fresh strike/restore with a stale read (review finding 8).
        generation &+= 1
        let owner = generation
        pendingTaskIDs.insert(taskID)
        defer { pendingTaskIDs.remove(taskID) }
        actionMessage = nil
        do {
            let payload = try await call(connection.url, connection.key, writeKey, taskID)
            guard scope == self.scope, scope == currentScope, owner == generation else { return }
            take(payload)
            if let scope { try? await persistence.save(payload, scope: scope) }
        } catch SkillsAPIError.conflict {
            guard scope == self.scope, scope == currentScope, owner == generation else { return }
            // The server has already moved this task on since the phone's
            // last read — another device struck/restored it, or a claim
            // changed its tier. Review finding 7: this is not "couldn't
            // reach the server" (it answered), so it gets its own message,
            // followed by a refresh so the row lands on the real state
            // rather than staying on the guess the swipe made.
            actionMessage = DiaryCopy.taskChangedMessage
            await refresh()
        } catch {
            guard scope == self.scope, scope == currentScope, owner == generation else { return }
            actionMessage = DiaryCopy.swipeOfflineMessage
        }
    }

    /// Claims a complete tier's reward, then re-reads the book so every
    /// other tier's own state (another claim, a strike) stays authoritative
    /// rather than being hand-patched here.
    ///
    /// Restored (coordinator review 28 Sep, should-fix 7) to the pre-
    /// celebration behaviour: only a genuine network failure sets the
    /// offline message. A tap landing while another claim of the same
    /// tier is already in flight, or while the app has no write
    /// credentials at all, was always silent here — the refactor that
    /// split this into `performClaim` briefly collapsed all three into one
    /// `Bool`, which made a same-tier double tap show a false "couldn't
    /// reach the server" instead of just doing nothing.
    func claim(diary: DiaryID, tier: DiaryTier) async {
        if case .failed = await performClaim(diary: diary, tier: tier) {
            actionMessage = DiaryCopy.swipeOfflineMessage
        }
    }

    enum CelebrationClaimOutcome: Equatable { case succeeded, failed, inFlight }

    /// The diary celebration's Claim now (DESIGN.md §3 "Claim now"): the
    /// same idempotent claim as `claim(diary:tier:)` — a double tap pays
    /// once — but reports a result the celebration can react to on its own
    /// terms: `.failed` shows its offline line ("Your reward waits in the
    /// diary."), `.inFlight` is never shown as a failure (should-fix 7).
    func claimForCelebration(diary: DiaryID, tier: DiaryTier) async -> CelebrationClaimOutcome {
        switch await performClaim(diary: diary, tier: tier) {
        case .succeeded: .succeeded
        case .inFlight: .inFlight
        case .failed, .notConfigured: .failed
        }
    }

    private enum ClaimAttempt { case succeeded, failed, inFlight, notConfigured }

    private func performClaim(diary: DiaryID, tier: DiaryTier) async -> ClaimAttempt {
        let key = "\(diary.rawValue).\(tier.rawValue)"
        guard !pendingClaimKeys.contains(key) else { return .inFlight }
        guard let (connection, writeKey) = writeCredentials() else { return .notConfigured }
        let scope = scope
        pendingClaimKeys.insert(key)
        defer { pendingClaimKeys.remove(key) }
        actionMessage = nil
        do {
            _ = try await claimCall(connection.url, connection.key, writeKey, diary, tier)
            guard scope == self.scope, scope == currentScope else { return .succeeded }
        } catch {
            return .failed
        }
        await refresh()
        return .succeeded
    }

    /// Marks the book's current notices as seen. Best-effort: a failed
    /// acknowledgement only means the same notices show again next time.
    @discardableResult
    func markNoticesSeen() async -> Bool {
        guard let book, !book.notices.isEmpty else { return true }
        return await markNoticesSeen(taskIDs: book.notices.map(\.taskID))
    }

    /// Marks a specific subset of notices as seen: the diary celebration
    /// (`PhoneDiaryCelebrationQueue`) acknowledges only the page it just
    /// advanced past, per task id, rather than the whole book at once
    /// (DESIGN.md §2 rule 5). Safe to call with the same id twice — the
    /// server route is idempotent. Returns whether it reached the server;
    /// the caller decides what a failure means (the celebration queue
    /// retries quietly and, in the meantime, does not rebuild a session
    /// from notices its own acknowledgement already tried and failed to
    /// clear — coordinator review 28 Sep, should-fix 4: "offline reopen
    /// loop").
    @discardableResult
    func markNoticesSeen(taskIDs: [String]) async -> Bool {
        guard !taskIDs.isEmpty else { return true }
        guard let (connection, writeKey) = writeCredentials() else { return false }
        let scope = scope
        do {
            _ = try await seenCall(connection.url, connection.key, writeKey, taskIDs)
            guard scope == self.scope, scope == currentScope else { return true }
            seenSinceAsking.formUnion(taskIDs)
            let updated = self.book?.removingNotices(Set(taskIDs))
            self.book = updated
            if let updated, let scope { try? await persistence.save(updated, scope: scope) }
            return true
        } catch {
            // Left exactly as it was; the caller retries.
            return false
        }
    }

    /// Health is read for the player signed in now, and its outings are sent
    /// under their name, only while their own switch is on.
    private func readsHealth(for scope: String) -> Bool {
        scope == currentScope && healthEnabled()
    }

    private func sendOlderOutings(scope: String, connection: (url: URL, key: String), writeKey: String, before evidenceSince: Date?) {
        guard olderOutingsTask == nil else { return }
        olderOutingsTask = Task { [weak self] in
            await self?.uploadOlderOutingsOnce(scope: scope, connection: connection, writeKey: writeKey, before: evidenceSince)
            self?.olderOutingsTask = nil
        }
    }

    /// Sends the runs, walks, rides, rows and swims from before Ironroad, once,
    /// to race and rank (Ollie, 28 December 2026). They pay no XP and tick
    /// nothing: only a server that keeps them out of the diaries asks for them.
    /// It is told when each was, how far and how long, and nothing else.
    private func uploadOlderOutingsOnce(
        scope: String, connection: (url: URL, key: String), writeKey: String, before evidenceSince: Date?
    ) async {
        guard !writeKey.isEmpty, await outingLedger.canSendOlder(scope: scope), readsHealth(for: scope) else { return }
        let until = evidenceSince ?? now().addingTimeInterval(-30 * 86_400)
        guard let found = try? await health.outings(since: .distantPast, until: until) else { return }
        let raced = found.filter { Self.racedKinds.contains($0.kind) && ($0.distanceMetres ?? 0) > 0 }
            .map { DiaryOutingPayload(id: $0.id, kind: $0.kind, startedAt: $0.startedAt, endedAt: $0.endedAt,
                                      durationSeconds: $0.durationSeconds, distanceMetres: $0.distanceMetres, ascentMetres: nil) }
            .filter { $0.validate(now: now()) == nil }
        // Health never says it refused, so finding none is asked again.
        guard !raced.isEmpty, let own = try? await outingLedger.claimOlder(raced.map(\.id), scope: scope) else { return }
        let older = raced.filter { own.contains($0.id) }
        for start in stride(from: 0, to: older.count, by: 50) {
            guard readsHealth(for: scope),
                  (try? await submitOutingsCall(connection.url, connection.key, writeKey,
                                                Array(older[start..<min(start + 50, older.count)]))) != nil
            else { return } // The next refresh starts again, and what arrived is only a repeat.
        }
        try? await outingLedger.recordOlderSent(scope: scope)
    }

    private static let racedKinds: Set<DiaryOutingKind> = [.running, .walking, .rowing, .swimming, .cycling, .indoorCycling]

    /// Uploads the Health activities the Hills, Water and Mobility diaries
    /// need (spec §4, plan Task 9), in batches of 50, skipping any outing
    /// already recorded in the ledger. An outing belongs to the player it was
    /// read for, so one whose turn has not come when another player signs in
    /// waits for its own to come back.
    ///
    /// Review N2: the server refuses a whole batch the instant any one
    /// outing in it fails validation (`SQLiteDiaryStore.recordOutings`
    /// checks every outing before writing any of them) — a client that just
    /// retried the same batch untouched would stall on that one workout
    /// forever. Two defences: each outing is checked against the same
    /// bounds the server uses (`DiaryOutingPayload.validate`, shared code)
    /// before it is even sent, and quarantined in the ledger immediately if
    /// it fails; and if the server still refuses a batch for a reason the
    /// client's own check missed, the batch is split and resubmitted until
    /// the specific refused outing is isolated and quarantined, so every
    /// other outing in the batch still gets through this same visit.
    private func uploadHealthOutingsIfNeeded(
        scope: String, connection: (url: URL, key: String), writeKey: String, evidenceSince: Date?,
        owner: Int, configurationVersion: Int
    ) async {
        guard readsHealth(for: scope), !writeKey.isEmpty else { return }
        let until = now()
        let since = evidenceSince ?? until.addingTimeInterval(-30 * 86_400)
        guard since < until else { return }

        let outings: [DiaryOutingPayload]
        do {
            outings = try await health.outings(since: since, until: until)
        } catch {
            return
        }
        guard !outings.isEmpty,
              let toSend = try? await outingLedger.claim(outings.map(\.id), scope: scope) else { return }

        var unsent: [DiaryOutingPayload] = []
        var invalid: [String] = []
        for outing in outings where toSend.contains(outing.id) {
            if outing.validate(now: now()) != nil {
                invalid.append(outing.id)
            } else {
                unsent.append(outing)
            }
        }
        if !invalid.isEmpty { try? await outingLedger.record(invalid, scope: scope) }
        guard !unsent.isEmpty else { return }

        var recordedAny = false

        // Submits one batch; on `.invalidRequest` (the server refusing the
        // whole batch over one bad outing) splits it in half and retries
        // each half, down to isolating and quarantining the single outing
        // the server itself refuses. Returns whether upload should continue
        // to the next batch (false only for a connectivity-style failure,
        // which the next refresh retries from the ledger's state).
        func submit(_ batch: [DiaryOutingPayload]) async -> Bool {
            guard !batch.isEmpty else { return true }
            guard readsHealth(for: scope) else { return false }
            do {
                let receipt = try await submitOutingsCall(connection.url, connection.key, writeKey, batch)
                try? await outingLedger.record(batch.map(\.id), refused: Set(receipt.conflicts), scope: scope)
                recordedAny = true
                return true
            } catch SkillsAPIError.invalidRequest where batch.count > 1 {
                let middle = batch.count / 2
                let first = await submit(Array(batch[..<middle]))
                let second = await submit(Array(batch[middle...]))
                return first && second
            } catch SkillsAPIError.invalidRequest {
                // The server refuses this one specifically for a reason the
                // client's own check missed: quarantine it so it can never
                // block any other outing again, and move on.
                try? await outingLedger.record(batch.map(\.id), scope: scope)
                return true
            } catch {
                // Transport or another opaque failure: stop here untouched;
                // the next refresh retries the rest from the ledger.
                return false
            }
        }

        var index = 0
        while index < unsent.count {
            let batch = Array(unsent[index..<min(index + 50, unsent.count)])
            guard await submit(batch) else { break }
            index += 50
        }

        guard recordedAny else { return }
        // A newly ticked Hills/Water/Mobility task's "Well done!" should
        // show this same visit, not only on a later refresh (review N3).
        // Guarded exactly like every other write into `book`: a strike or a
        // scope/configuration change while this upload was in flight makes
        // this result stale, and it is dropped rather than overwriting
        // whatever is now current (review finding 8's same reasoning).
        if let refreshed = try? await fetchDiaries(connection.url, connection.key),
           accepts(owner, scope: scope, configurationVersion: configurationVersion) {
            take(refreshed.removingNotices(seenSinceAsking))
            try? await persistence.save(refreshed, scope: scope)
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
        answeredAt = .distantPast
        availability = .unknown
        isLoading = false
        pendingTaskIDs = []
        pendingClaimKeys = []
        actionMessage = nil
    }

    private var currentScope: String {
        settings.accountScope
    }

    private func accepts(_ owner: Int, scope: String, configurationVersion: Int? = nil) -> Bool {
        guard active, !Task.isCancelled, owner == generation, self.scope == scope, currentScope == scope
        else { return false }
        guard let configurationVersion else { return true }
        return settings.configurationVersion == configurationVersion
    }
}
