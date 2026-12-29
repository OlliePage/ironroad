import Combine
import Foundation
import IronroadCore

/// Atrophy's manual pause: reads the server's current state and requests a
/// start or end. Mirrors the read/refresh half of `PhoneBodyMassStore` --
/// scoped snapshot, cache, generation-guarded reads -- but keeps no durable
/// outbox: a failed start or end simply surfaces its error and leaves the
/// toggle exactly where the server's last-known state says it is.
@MainActor
final class PhoneDecayPauseStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any DecayPauseAPI)?

    @Published private(set) var snapshot: DecayPauseStatePayload?
    @Published private(set) var isLastKnown = false
    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var isActive = false
    @Published private(set) var errorMessage: String?
    /// Only accepted user start/end responses produce a token. The renderer
    /// consumes each UUID once, possibly after Settings closes. Reads and
    /// failed mutations retain it; account/lifecycle invalidation clears it.
    @Published private(set) var curtainAnimationID: UUID?

    func presentation(at date: Date) -> DecayPausePresentation {
        DecayPausePresentation(snapshot: snapshot, isLastKnown: isLastKnown, now: date)
    }

    var refreshDeadline: Date? { presentation(at: now()).deadline }

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<DecayPauseStatePayload>
    private let clientProvider: ClientProvider
    private let now: @Sendable () -> Date
    private var activeIdentity: ReadRequestIdentity?
    private var readGeneration = 0
    private var writeGeneration = 0
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings,
         cache: ReadSnapshotCache<DecayPauseStatePayload> = .decayPause(),
         now: @escaping @Sendable () -> Date = Date.init,
         clientProvider: ClientProvider? = nil) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return DecayPauseClient(baseURL: connection.url, readKey: connection.key,
                                    appWriteKey: settings.writeConfiguration?.key)
        }
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if !active { cancelOperations() }
    }

    func refresh() async {
        guard isActive, !Task.isCancelled, !isSaving else { return }
        configurationDidChange()
        guard let client = clientProvider(), let identity = activeIdentity,
              identity.scope != "unconfigured" else {
            errorMessage = DecayPauseClientError.readNotConfigured.errorDescription
            return
        }
        readGeneration &+= 1
        let owner = readGeneration
        isLoading = true
        defer { if readGeneration == owner { isLoading = false } }
        do {
            let state = try await client.state()
            guard acceptsRead(owner, identity) else { return }
            publish(state, identity: identity)
        } catch {
            guard acceptsRead(owner, identity) else { return }
            errorMessage = Self.message(error)
            isLastKnown = snapshot != nil
        }
    }

    func start() async {
        await mutate(closing: true) { try await $0.start() }
    }

    func end() async {
        await mutate(closing: false) { try await $0.end() }
    }

    private func mutate(closing: Bool, _ operation: (any DecayPauseAPI) async throws -> DecayPauseStatePayload) async {
        guard isActive, !Task.isCancelled, !isSaving else { return }
        configurationDidChange()
        guard let client = clientProvider(), let identity = activeIdentity,
              identity.scope != "unconfigured" else {
            errorMessage = DecayPauseClientError.writeNotConfigured.errorDescription
            return
        }
        let wasClosed = presentation(at: now()).isClosed
        // A pending read predates the user's operation. Invalidate it now,
        // including failures, rather than allowing it to repaint mid-write.
        readGeneration &+= 1
        isLoading = false
        writeGeneration &+= 1
        let owner = writeGeneration
        isSaving = true
        defer { if writeGeneration == owner { isSaving = false } }
        do {
            let state = try await operation(client)
            guard acceptsWrite(owner, identity) else { return }
            // A read started before this mutation is no longer the final
            // state, even if its response arrives after this one.
            readGeneration &+= 1
            isLoading = false
            publish(state, identity: identity)
            let isClosed = presentation(at: now()).isClosed
            if isClosed == closing, wasClosed != isClosed {
                curtainAnimationID = UUID()
            }
        } catch {
            guard acceptsWrite(owner, identity) else { return }
            errorMessage = Self.message(error)
            isLastKnown = snapshot != nil
        }
    }

    private func configurationDidChange(version: Int? = nil) {
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changesScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelOperations()
        errorMessage = nil
        guard changesScope else { return }
        snapshot = nil
        isLastKnown = false
        guard identity.scope != "unconfigured" else { return }
        do {
            if let cached = try cache.load(scope: identity.scope) {
                snapshot = cached.value
                isLastKnown = true
            }
        } catch { errorMessage = ReadSnapshotCacheError.unreadable.localizedDescription }
    }

    private func publish(_ state: DecayPauseStatePayload, identity: ReadRequestIdentity) {
        snapshot = state
        isLastKnown = false
        errorMessage = nil
        do { try cache.save(state, at: now(), scope: identity.scope) }
        catch { errorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription }
    }

    private func cancelOperations() {
        curtainAnimationID = nil
        readGeneration &+= 1
        writeGeneration &+= 1
        isLoading = false
        isSaving = false
        isLastKnown = snapshot != nil
    }

    private func acceptsRead(_ owner: Int, _ identity: ReadRequestIdentity) -> Bool {
        isActive && !Task.isCancelled && readGeneration == owner
            && identity == activeIdentity && identity == .current(settings)
    }

    private func acceptsWrite(_ owner: Int, _ identity: ReadRequestIdentity) -> Bool {
        isActive && !Task.isCancelled && writeGeneration == owner
            && identity == activeIdentity && identity == .current(settings)
    }

    private static func message(_ error: any Error) -> String {
        ((error as? DecayPauseClientError) ?? .transport).errorDescription
            ?? "Something went wrong. Try again."
    }
}
