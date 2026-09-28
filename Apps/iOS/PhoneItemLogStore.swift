import Combine
import Foundation
import IronroadCore

/// Read-only item log from `GET /item-log` (`it-collection-log`, re-briefed
/// 2026-09-22): the OSRS-style "what have I obtained?" log. Kept on disk so
/// the screen opens at once and reads offline, same shape as `PhonePetStore`
/// — nothing here is ever written back, an item once found is never un-found.
@MainActor
final class PhoneItemLogStore: ObservableObject {
    typealias FetchItemLog = @Sendable (URL, String) async throws -> ItemLogPayload

    @Published private(set) var payload: ItemLogPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var isLastKnown = false
    @Published private(set) var errorMessage: String?
    /// False on a definite `404` from `GET /item-log` — an older server that
    /// predates this route (this feature reaches production the same night
    /// it is built), not a connectivity failure. The screen must read this,
    /// not `errorMessage`, to tell "not out yet" apart from "couldn't
    /// connect": the two need different copy and the first should never
    /// look like a broken read the player can retry their way past.
    @Published private(set) var isAvailable = true

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<ItemLogPayload>
    private let fetchItemLog: FetchItemLog
    private var scope: String?
    private var generation = 0
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<ItemLogPayload>? = nil,
         fetchItemLog: FetchItemLog? = nil) {
        self.settings = settings
        self.cache = cache ?? .init(kind: "item-log", validate: ReadPayloadValidation.itemLog)
        self.fetchItemLog = fetchItemLog ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).itemLog() }
        loadScopeIfNeeded()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            self?.loadScopeIfNeeded()
        }
    }

    var isConfigured: Bool { currentScope != "unconfigured" && settings.configuration != nil }

    /// True when `itemID` has never been seen obtained before `payload` last
    /// changed — the phone's own "before" snapshot for the new-item banner
    /// (`ItemLogBook.isNewEntry`), read just before a fresh payload replaces
    /// the stored one.
    func wasObtained(_ slotID: String) -> Bool {
        (payload?.groups.flatMap(\.entries).first { $0.id == slotID }?.obtained) ?? false
    }

    /// The subset of a just-opened workout drop that is new to the log,
    /// judged against the last item-log snapshot this store holds — the
    /// hook `ItemLogBook.newEntries` needs, fed from the same place a drop
    /// is revealed after a workout (`PhoneSealedRewardView`).
    ///
    /// [ASSUMPTION] The snapshot is whatever this store last read from
    /// `GET /item-log`, not a read taken atomically alongside this specific
    /// workout's own drop — on a phone that has not refreshed the log since
    /// before this workout, that is exactly right; on one that already
    /// refreshed afterwards (a second device, a pull-to-refresh on the log
    /// screen in between), an item this workout genuinely introduced could
    /// read as not-new. A full fix would need the server to say so directly;
    /// out of scope here.
    func newEntries(in items: [ItemStack]) -> Set<String> {
        let counts = Dictionary(
            uniqueKeysWithValues: payload?.groups.flatMap(\.entries).map { ($0.id, $0.timesFound) } ?? []
        )
        return Set(ItemLogBook.newEntries(in: items, before: counts))
    }

    func setActive(_ value: Bool) {
        active = value
        if !value { generation &+= 1; isLoading = false }
    }

    func refresh() async {
        guard active, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        guard let connection = settings.configuration, let scope, scope != "unconfigured" else { return }
        generation &+= 1
        let owner = generation
        let configurationVersion = settings.configurationVersion
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        do {
            let fetched = try await fetchItemLog(connection.url, connection.key)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            try ReadPayloadValidation.itemLog(fetched)
            isAvailable = true
            payload = fetched
            isLastKnown = false
            errorMessage = nil
            do { try cache.save(fetched, at: Date(), scope: scope) }
            catch { errorMessage = "The item log updated, but couldn't be saved for offline use." }
        } catch SkillsAPIError.server(status: 404) {
            // A defined answer, not a failure: this server predates the
            // route. Never shown as an error the player can "try again"
            // their way past — the screen falls back to a quiet empty state.
            // Cleared like diaries' own `.disabled`: a stale cached read
            // from before a server was rolled back must never resurface as
            // "available" once the route is confirmed gone.
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            isAvailable = false
            payload = nil
            isLastKnown = false
            errorMessage = nil
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            isAvailable = true
            isLastKnown = payload != nil
            errorMessage = payload == nil
                ? "Your item log couldn't be loaded. Check the connection and try again."
                : "Your item log couldn't refresh. Showing the last one read."
        }
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        payload = nil
        isLoading = false
        isLastKnown = false
        errorMessage = nil
        isAvailable = true
        guard next != "unconfigured" else { return }
        do {
            if let saved = try cache.load(scope: next) {
                payload = saved.value
                isLastKnown = true
            }
        } catch { errorMessage = "The saved item log couldn't be read. Connect to refresh it." }
    }

    private var currentScope: String { ReadRequestIdentity.current(settings).scope }

    private func accepts(_ owner: Int, scope: String, configurationVersion: Int) -> Bool {
        active && !Task.isCancelled && owner == generation && self.scope == scope
            && currentScope == scope && settings.configurationVersion == configurationVersion
    }
}

extension ReadPayloadValidation {
    static func itemLog(_ payload: ItemLogPayload) throws {
        guard payload.obtainedCount >= 0, payload.totalCount >= 0, payload.obtainedCount <= payload.totalCount,
              payload.totalCount == payload.groups.reduce(0, { $0 + $1.totalCount }),
              payload.obtainedCount == payload.groups.reduce(0, { $0 + $1.obtainedCount })
        else { throw SkillsAPIError.malformedResponse }
        for group in payload.groups {
            guard group.obtainedCount >= 0, group.totalCount == group.entries.count,
                  group.obtainedCount == group.entries.count(where: \.obtained),
                  group.entries.allSatisfy({ $0.timesFound >= 0 && ($0.obtained == ($0.timesFound > 0)) })
            else { throw SkillsAPIError.malformedResponse }
        }
    }
}
