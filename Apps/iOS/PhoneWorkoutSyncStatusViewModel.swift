import Combine
import Foundation
import IronroadCore

enum PhoneWorkoutSyncReadFailure: Equatable {
    case configurationRequired, unauthorised, routeUnavailable, unavailable, invalidResponse

    var message: String {
        switch self {
        case .configurationRequired: "Connect Ironroad in Settings to read source status."
        case .unauthorised: "Source status couldn't be read with this connection. Check Settings."
        case .routeUnavailable: "Source status isn't available on this server yet."
        case .unavailable: "Source status couldn't be updated. Ironroad will try again."
        case .invalidResponse: "Source status couldn't be read. Ironroad will try again."
        }
    }
}

/// The phone's last read of upstream facts. Neither the local read timestamp
/// nor a transport failure establishes whether Hevy was checked successfully.
@MainActor
final class PhoneWorkoutSyncStatusViewModel: ObservableObject {
    @Published private(set) var snapshot: WorkoutSyncPayload?
    @Published private(set) var lastSuccessfulUpdate: Date?
    @Published private(set) var isLastKnown = false
    @Published private(set) var isLoading = false
    @Published private(set) var readFailure: PhoneWorkoutSyncReadFailure?
    @Published private(set) var cacheErrorMessage: String?

    var errorMessage: String? { readFailure?.message }
    var hasRetryableReadFailure: Bool {
        switch readFailure {
        case .unavailable, .invalidResponse, .unauthorised: true
        case .configurationRequired, .routeUnavailable, nil: false
        }
    }

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<WorkoutSyncPayload>
    private let now: @Sendable () -> Date
    private let request: @Sendable (URL, String) async throws -> WorkoutSyncPayload
    private var activeIdentity: ReadRequestIdentity?
    private var generation = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings,
         cache: ReadSnapshotCache<WorkoutSyncPayload> = .syncStatus(),
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String) async throws -> WorkoutSyncPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).workoutSync()
         }) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.request = request
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func refresh() async {
        guard !Task.isCancelled else { return }
        configurationDidChange()
        guard let configuration = settings.configuration else {
            readFailure = .configurationRequired
            return
        }
        generation &+= 1
        let owner = generation
        let identity = ReadRequestIdentity.current(settings)
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        do {
            let value = try await request(configuration.url, configuration.key)
            guard accepts(owner, identity: identity) else { return }
            try ReadPayloadValidation.syncStatus(value)
            let date = now()
            snapshot = value
            lastSuccessfulUpdate = date
            isLastKnown = false
            readFailure = nil
            do {
                try cache.save(value, at: date, scope: identity.scope)
                cacheErrorMessage = nil
            } catch {
                cacheErrorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription
            }
        } catch {
            guard accepts(owner, identity: identity) else { return }
            readFailure = Self.failure(for: error)
            isLastKnown = snapshot != nil
        }
    }

    func cancelRefresh() {
        generation &+= 1
        isLoading = false
        isLastKnown = snapshot != nil
    }

    func configurationDidChange(version: Int? = nil) {
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changedScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelRefresh()
        guard changedScope else { return }
        snapshot = nil
        lastSuccessfulUpdate = nil
        isLastKnown = false
        readFailure = nil
        cacheErrorMessage = nil
        guard identity.scope != "unconfigured" else {
            readFailure = .configurationRequired
            return
        }
        do {
            if let record = try cache.load(scope: identity.scope) {
                snapshot = record.value
                lastSuccessfulUpdate = record.savedAt
                isLastKnown = true
            }
        } catch {
            cacheErrorMessage = ReadSnapshotCacheError.unreadable.localizedDescription
        }
    }

    private func accepts(_ owner: Int, identity: ReadRequestIdentity) -> Bool {
        !Task.isCancelled && generation == owner
            && identity == activeIdentity && identity == .current(settings)
    }

    private static func failure(for error: any Error) -> PhoneWorkoutSyncReadFailure {
        switch error as? SkillsAPIError {
        case .notConfigured: .configurationRequired
        case .unauthorised: .unauthorised
        case .server(status: 404), .server(status: 410): .routeUnavailable
        case .malformedResponse: .invalidResponse
        default: .unavailable
        }
    }
}
