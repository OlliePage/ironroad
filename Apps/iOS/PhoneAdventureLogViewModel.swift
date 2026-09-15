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

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<WorkoutListPayload>
    private let now: @Sendable () -> Date
    private let request: @Sendable (URL, String) async throws -> WorkoutListPayload
    private let removeRequest: @Sendable (URL, String, String, String) async throws -> Void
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
         permitsRefresh: @escaping @MainActor () -> Bool = { true }) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.request = request
        self.removeRequest = removeRequest
        self.permitsRefresh = permitsRefresh
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func refresh() async {
        guard !Task.isCancelled, !isRefreshSuspended, permitsRefresh(), removingIDs.isEmpty else { return }
        configurationDidChange()
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let identity = ReadRequestIdentity.current(settings)
        isLoading = true
        defer {
            if generation == refreshGeneration { isLoading = false }
        }
        do {
            let payload = try await request(configuration.url, configuration.key)
            guard accepts(generation, identity: identity) else { return }
            try ReadPayloadValidation.workouts(payload)
            apply(payload)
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
            guard accepts(generation, identity: identity) else { return }
            errorMessage = (error as? SkillsAPIError)?.errorDescription
                ?? SkillsAPIError.transport.errorDescription
        }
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
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changedScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelRefresh()
        guard changedScope else { return }
        workouts = []
        removingIDs = []
        removalErrorMessage = nil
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
