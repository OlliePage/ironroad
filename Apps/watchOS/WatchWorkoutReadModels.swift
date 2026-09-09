import Combine
import Foundation
import IronroadCore

@MainActor
final class WatchWorkoutListViewModel: ObservableObject {
    @Published private(set) var workouts: [WorkoutSummaryPayload] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasLoadedOnce = false

    private let settings: ConnectionSettings
    private var refreshGeneration = 0
    private var activeConfigurationVersion: Int?

    private let request: @Sendable (URL, String) async throws -> WorkoutListPayload

    init(settings: ConnectionSettings,
         request: @escaping @Sendable (URL, String) async throws -> WorkoutListPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).workouts()
         }) {
        self.settings = settings
        self.request = request
    }

    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion

        if activeConfigurationVersion != configurationVersion {
            activeConfigurationVersion = configurationVersion
            workouts = []
            errorMessage = nil
            hasLoadedOnce = false
        }

        guard let configuration = settings.configuration else {
            workouts = []
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            hasLoadedOnce = false
            isLoading = false
            return
        }

        isLoading = true

        do {
            let payload = try await request(configuration.url, configuration.key)
            guard generation == refreshGeneration,
                  configurationVersion == settings.configurationVersion
            else { return }
            workouts = payload.workouts.sorted {
                if $0.endedAt != $1.endedAt { return $0.endedAt > $1.endedAt }
                return $0.id > $1.id
            }
            errorMessage = nil
            hasLoadedOnce = true
        } catch {
            guard generation == refreshGeneration,
                  configurationVersion == settings.configurationVersion
            else { return }
            errorMessage = WatchAdventureLogError.message(for: error)
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }
}

@MainActor
final class WatchWorkoutDetailViewModel: ObservableObject {
    @Published private(set) var detail: WorkoutDetailPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let workoutID: String
    private let settings: ConnectionSettings
    private var refreshGeneration = 0

    private let request: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload

    init(workoutID: String, settings: ConnectionSettings,
         request: @escaping @Sendable (URL, String, String) async throws -> WorkoutDetailPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).workout(id: $2)
         }) {
        self.workoutID = workoutID
        self.settings = settings
        self.request = request
    }

    func refresh() async {
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        isLoading = true

        do {
            let payload = try await request(configuration.url, configuration.key, workoutID)
            guard generation == refreshGeneration else { return }
            detail = payload
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = WatchAdventureLogError.message(for: error)
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }
}

