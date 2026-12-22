import Combine
import Foundation
import IronroadCore

@MainActor
final class PhoneAdventureLogViewModel: ObservableObject {
    @Published private(set) var workouts: [WorkoutSummaryPayload] = []
    @Published private(set) var isLoading = false
    @Published private(set) var removingIDs: Set<String> = []
    @Published var removalErrorMessage: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var cacheErrorMessage: String?
    @Published private(set) var lastSuccessfulUpdate: Date?
    @Published private(set) var drops: WorkoutLogDrops = .none
    @Published private(set) var openingDropIDs: Set<String> = []

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<WorkoutListPayload>
    private let now: @Sendable () -> Date
    private let request: @Sendable (URL, String) async throws -> WorkoutListPayload
    private let removeRequest: @Sendable (URL, String, String, String) async throws -> Void
    private let dropsRequest: @Sendable (URL, String) async throws -> SessionDropsPayload
    private let openDropRequest: @Sendable (URL, String, String, String) async throws -> OpenDropsResponse
    private let permitsRefresh: @MainActor () -> Bool
    private var isRefreshSuspended = false
    private var activeIdentity: ReadRequestIdentity?
    private var refreshGeneration = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings,
         cache: ReadSnapshotCache<WorkoutListPayload> = .history(),
         now: @escaping @Sendable () -> Date = { Date() },
         request: @escaping @Sendable (URL, String) async throws -> WorkoutListPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).workouts()
         },
         removeRequest: @escaping @Sendable (URL, String, String, String) async throws -> Void = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1, appWriteKey: $2).removeWorkout(id: $3)
         },
         dropsRequest: @escaping @Sendable (URL, String) async throws -> SessionDropsPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).drops()
         },
         openDropRequest: @escaping @Sendable (URL, String, String, String) async throws -> OpenDropsResponse = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1, appWriteKey: $2).openDrop(workoutID: $3)
         },
         permitsRefresh: @escaping @MainActor () -> Bool = { true }) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.request = request
        self.removeRequest = removeRequest
        self.dropsRequest = dropsRequest
        self.openDropRequest = openDropRequest
        self.permitsRefresh = permitsRefresh
        configurationDidChange()
        configurationObservation = Publishers.CombineLatest3(
            settings.$serverURLString, settings.$readKey, settings.$configurationVersion
        ).dropFirst().sink { [weak self] urlString, key, version in
            let scope = RecoveryEnergyScopeIdentity.make(
                baseURL: ConnectionSettings.validatedHTTPSURL(from: urlString), readKey: key
            )
            self?.configurationDidChange(identity: .init(scope: scope, configurationVersion: version))
        }
    }

    @discardableResult
    func refresh() async -> Bool {
        guard !Task.isCancelled, !isRefreshSuspended, permitsRefresh(), removingIDs.isEmpty,
              openingDropIDs.isEmpty else { return false }
        configurationDidChange()
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return false
        }
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let identity = ReadRequestIdentity.current(settings)
        isLoading = true
        defer {
            if generation == refreshGeneration { isLoading = false }
        }
        // Drops ride the same pass and the same guards, but they are extra:
        // a server without the drop routes, a failed read or a malformed
        // listing keeps the last known drops and never fails the log itself.
        let dropsRequest = dropsRequest
        let (url, key) = configuration
        async let dropListing = try? dropsRequest(url, key)
        var succeeded = false
        do {
            let payload = try await request(configuration.url, configuration.key)
            guard accepts(generation, identity: identity) else { return false }
            try ReadPayloadValidation.workouts(payload)
            apply(payload)
            succeeded = true
            let date = now()
            lastSuccessfulUpdate = date
            errorMessage = nil
            do {
                try cache.save(payload, at: date, scope: identity.scope)
                cacheErrorMessage = nil
            } catch {
                cacheErrorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription
            }
        } catch {
            guard accepts(generation, identity: identity) else { return false }
            errorMessage = (error as? SkillsAPIError)?.errorDescription
                ?? SkillsAPIError.transport.errorDescription
        }
        if let listing = await dropListing, accepts(generation, identity: identity),
           let current = try? WorkoutLogDrops(listing) {
            drops = current
        }
        return succeeded && accepts(generation, identity: identity)
    }

    @discardableResult
    func removeWorkout(id: String) async -> Bool {
        guard !removingIDs.contains(id), let configuration = settings.configuration,
              !settings.appWriteKey.isEmpty else {
            removalErrorMessage = "Connect in Settings before removing a workout."
            return false
        }
        let identity = ReadRequestIdentity.current(settings)
        cancelRefresh()
        removingIDs.insert(id)
        removalErrorMessage = nil
        defer { if identity == .current(settings) { removingIDs.remove(id) } }
        do {
            try await removeRequest(configuration.url, configuration.key, settings.appWriteKey, id)
            guard identity == .current(settings) else { return false }
            cancelRefresh()
            workouts.removeAll { $0.id == id }
            do { try cache.save(WorkoutListPayload(workouts: workouts), at: now(), scope: identity.scope) }
            catch { cacheErrorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription }
            return true
        } catch {
            guard identity == .current(settings) else { return false }
            removalErrorMessage = "Couldn't remove this workout. Please try again."
            return false
        }
    }

    /// The chest for one drop: sealed until the player taps it, or already
    /// open if the bag holds its items. `opened` runs once the row has let go
    /// of it.
    func sealedReward(for dropID: String,
                      opened: @escaping @MainActor () async -> Void = {}) -> PhoneSealedRewardDetail? {
        guard let reveal = drops.reveal(for: dropID) else { return nil }
        let row = drops.row(of: dropID)
        return PhoneSealedRewardDetail(
            title: workouts.first { $0.id == row }?.title ?? "Workout",
            chest: SealedRewardOpening(reveal),
            request: { try await self.requestDrop(workoutID: $0) },
            opened: {
                self.dropWasOpened(workoutID: dropID)
                await opened()
            }
        )
    }

    /// Asks the server to open one row's drop, which credits the bag. Shaped
    /// like `removeWorkout`: one request per workout at a time, and any
    /// listing already in flight is retired, because it was read before this
    /// open and would put the casket back on the row.
    private func requestDrop(workoutID: String) async throws -> OpenDropsResponse {
        guard !openingDropIDs.contains(workoutID), drops.isUnopened(workoutID) else {
            throw CancellationError()
        }
        let writeKey = settings.appWriteKey
        guard let configuration = settings.configuration,
              !writeKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SkillsAPIError.writeNotConfigured
        }
        let identity = ReadRequestIdentity.current(settings)
        cancelRefresh()
        openingDropIDs.insert(workoutID)
        defer { if identity == .current(settings) { openingDropIDs.remove(workoutID) } }
        let response = try await openDropRequest(configuration.url, configuration.key, writeKey, workoutID)
        guard identity == .current(settings) else { throw CancellationError() }
        cancelRefresh()
        return response
    }

    /// This workout's drop has been opened, from its row, its result or the
    /// bag, so the row stops offering a chest whose items the player has. A
    /// read still under way may have seen it shut.
    func dropWasOpened(workoutID: String) {
        cancelRefresh()
        drops.markOpened(workoutID)
    }

    func cancelRefresh() {
        refreshGeneration &+= 1
        isLoading = false
    }

    func suspendRefresh() {
        isRefreshSuspended = true
        cancelRefresh()
    }

    func resumeRefresh() { isRefreshSuspended = false }

    func configurationDidChange(version: Int? = nil) {
        configurationDidChange(identity: .current(settings, version: version))
    }

    private func configurationDidChange(identity: ReadRequestIdentity) {
        guard identity != activeIdentity else { return }
        let changedScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelRefresh()
        // A configuration rotation ends the old request's ownership of the
        // drop even when its read scope remains the same account.
        openingDropIDs = []
        guard changedScope else { return }
        workouts = []
        removingIDs = []
        removalErrorMessage = nil
        drops = .none
        openingDropIDs = []
        lastSuccessfulUpdate = nil
        errorMessage = nil
        cacheErrorMessage = nil
        guard identity.scope != "unconfigured" else { return }
        do {
            if let record = try cache.load(scope: identity.scope) {
                apply(record.value)
                lastSuccessfulUpdate = record.savedAt
            }
        } catch {
            cacheErrorMessage = ReadSnapshotCacheError.unreadable.localizedDescription
        }
    }

    private func accepts(_ generation: Int, identity: ReadRequestIdentity) -> Bool {
        !Task.isCancelled && !isRefreshSuspended && permitsRefresh()
            && generation == refreshGeneration
            && identity == activeIdentity && identity == .current(settings)
    }

    private func apply(_ payload: WorkoutListPayload) {
        workouts = payload.workouts.sorted {
            $0.endedAt == $1.endedAt ? $0.id > $1.id : $0.endedAt > $1.endedAt
        }
    }
}

enum WorkoutLogDropCopy {
    static let writeKeyMissing = ConnectionCopy.needsFullAccess(to: "open drops")
    static let pending = "This workout's Energy result isn't final yet. Try again in a moment."
    static let missing = "This workout is no longer on the server, so its drop can't be opened."
    static let unavailable = "Couldn't open this drop. Please try again."

    static func failure(_ error: Error) -> String {
        switch error as? SkillsAPIError {
        case .writeNotConfigured: writeKeyMissing
        // `409 drops_pending`: the roll exists but its workout's Energy XP
        // outcome is not terminal, so the server will not credit it yet.
        case .conflict: pending
        case .server(status: 404): missing
        case .unauthorised: SkillsAPIError.unauthorised.errorDescription ?? unavailable
        default: unavailable
        }
    }
}
