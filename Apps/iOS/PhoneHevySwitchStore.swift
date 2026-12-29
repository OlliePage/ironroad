import Combine
import Foundation
import IronroadCore

protocol WorkoutSourcesAPI: Sendable {
    func workoutSources() async throws -> WorkoutSourcesPayload
    func setHevy(isOn: Bool) async throws -> WorkoutSourcesPayload
}

extension SkillsAPIClient: WorkoutSourcesAPI {}

extension ReadSnapshotCache where Value == WorkoutSourcesPayload {
    static func workoutSources(rootURL: URL? = nil) -> Self {
        .init(kind: "workout-sources", rootURL: rootURL, validate: { _ in })
    }
}

/// Whether the player's Hevy workouts count, as the server holds it. A change
/// shows at once and goes back if the server does not take it.
@MainActor
final class PhoneHevySwitchStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any WorkoutSourcesAPI)?

    @Published private var snapshot: WorkoutSourcesPayload?
    /// What the player has just tapped, until the server answers.
    @Published private(set) var choosing: Bool?
    @Published private(set) var errorMessage: String?

    /// Nil where there is no switch to show: this server does not read the
    /// player's Hevy, or it has not said yet.
    var isOn: Bool? { snapshot?.hevy.map { choosing ?? $0.isOn } }
    /// The player's Hevy is no longer read, and something from it is still here.
    var keepsHevys: Bool { snapshot?.keepsHevys == true }
    /// When it was switched off, once the server has taken it.
    var offSince: Date? { choosing == nil && snapshot?.hevy?.isOn == false ? snapshot?.hevy?.changedAt : nil }

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<WorkoutSourcesPayload>
    private let clientProvider: ClientProvider
    private var activeIdentity: ReadRequestIdentity?
    /// Counts every read, change and change of account, so an answer that has
    /// been overtaken is dropped.
    private var generation = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<WorkoutSourcesPayload> = .workoutSources(),
         clientProvider: ClientProvider? = nil) {
        self.settings = settings
        self.cache = cache
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return SkillsAPIClient(baseURL: connection.url, readKey: connection.key,
                                   appWriteKey: settings.writeConfiguration?.key)
        }
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    /// Keeps what it knows when there is no answer.
    func refresh() async {
        guard choosing == nil else { return }
        _ = try? await ask { try await $0.workoutSources() }
    }

    /// True once the server has taken it.
    @discardableResult
    func set(_ on: Bool) async -> Bool {
        guard choosing == nil, let held = snapshot?.hevy, held.isOn != on else { return false }
        errorMessage = nil
        choosing = on
        do { return try await ask { try await $0.setHevy(isOn: on) } }
        catch let error as SkillsAPIError {
            errorMessage = switch error {
            case .transport: WorkoutLogCopy.notChangedWithoutSignal
            case .writeNotConfigured, .unauthorised: ConnectionCopy.needsFullAccess(to: WorkoutLogCopy.chooseWhatCounts)
            default: WorkoutLogCopy.notChanged
            }
        } catch { errorMessage = WorkoutLogCopy.notChanged }
        return false
    }

    /// Throws only what the player should hear of: nothing for an answer that has been overtaken.
    private func ask(_ operation: (any WorkoutSourcesAPI) async throws -> WorkoutSourcesPayload) async throws -> Bool {
        generation &+= 1
        let owner = generation
        defer { if generation == owner { choosing = nil } }
        guard let client = clientProvider(), let identity = activeIdentity, identity.scope != "unconfigured" else {
            throw SkillsAPIError.writeNotConfigured
        }
        func isCurrent() -> Bool {
            generation == owner && identity == activeIdentity && identity == .current(settings)
        }
        do {
            let answer = try await operation(client)
            guard isCurrent() else { return false }
            snapshot = answer
            errorMessage = nil
            // Asked for again each time the page opens, so a full disk costs nothing.
            try? cache.save(answer, at: Date(), scope: identity.scope)
            return true
        } catch {
            guard isCurrent(), !Task.isCancelled else { return false }
            throw error
        }
    }

    private func configurationDidChange(version: Int? = nil) {
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changesScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        generation &+= 1
        choosing = nil
        errorMessage = nil
        guard changesScope else { return }
        snapshot = identity.scope == "unconfigured" ? nil : try? cache.load(scope: identity.scope)?.value
    }
}
