import Combine
import Foundation
import IronroadCore

/// How fast the player's skills fade, as the server holds it. A choice shows
/// at once and goes back if the server refuses it.
@MainActor
final class PhoneFadingSpeedStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any FadingSpeedAPI)?

    @Published private(set) var snapshot: DecaySpeedPayload?
    @Published private(set) var isLastKnown = false
    /// What the player has just tapped, until the server answers.
    @Published private(set) var choosing: SkillDecay.Speed?
    @Published private(set) var errorMessage: String?

    var speed: SkillDecay.Speed? { choosing ?? snapshot?.speed }

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<DecaySpeedPayload>
    private let clientProvider: ClientProvider
    private let now: @Sendable () -> Date
    private var activeIdentity: ReadRequestIdentity?
    /// Counts every read, choice and change of account, so an answer that has
    /// been overtaken is dropped.
    private var generation = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, cache: ReadSnapshotCache<DecaySpeedPayload> = .fadingSpeed(),
         now: @escaping @Sendable () -> Date = Date.init, clientProvider: ClientProvider? = nil) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return FadingSpeedClient(baseURL: connection.url, readKey: connection.key,
                                     appWriteKey: settings.writeConfiguration?.key)
        }
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func refresh() async {
        guard choosing == nil else { return }
        await ask(orElse: .readNotConfigured) { try await $0.speed() }
    }

    /// True once the server has taken it, so the levels can be read again.
    @discardableResult
    func choose(_ speed: SkillDecay.Speed) async -> Bool {
        guard choosing == nil, speed != snapshot?.speed || isLastKnown else { return false }
        choosing = speed
        return await ask(orElse: .writeNotConfigured) { try await $0.choose(speed) }
    }

    @discardableResult
    private func ask(orElse missing: FadingSpeedClientError,
                     _ operation: (any FadingSpeedAPI) async throws -> DecaySpeedPayload) async -> Bool {
        generation &+= 1
        let owner = generation
        defer { if generation == owner { choosing = nil } }
        guard let client = clientProvider(), let identity = activeIdentity, identity.scope != "unconfigured" else {
            errorMessage = missing.errorDescription
            return false
        }
        func isCurrent() -> Bool {
            generation == owner && identity == activeIdentity && identity == .current(settings)
        }
        do {
            let answer = try await operation(client)
            guard isCurrent() else { return false }
            snapshot = answer
            isLastKnown = false
            errorMessage = nil
            do { try cache.save(answer, at: now(), scope: identity.scope) }
            catch { errorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription }
            return true
        } catch {
            guard isCurrent(), !Task.isCancelled else { return false }
            errorMessage = ((error as? FadingSpeedClientError) ?? .transport).errorDescription
            isLastKnown = snapshot != nil
            return false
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
        snapshot = nil
        isLastKnown = false
        guard identity.scope != "unconfigured" else { return }
        do {
            snapshot = try cache.load(scope: identity.scope)?.value
            isLastKnown = snapshot != nil
        } catch { errorMessage = ReadSnapshotCacheError.unreadable.localizedDescription }
    }
}
