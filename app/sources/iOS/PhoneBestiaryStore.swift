import Combine
import Foundation
import IronroadCore
import Observation

/// Read-only bestiary from `GET /fights/records`: every creature, what the
/// player has learned of it, and the lands they have walked. It belongs to an
/// account, so the last read is kept per server scope and never crosses to
/// another. The shell makes one only where the world is open.
@MainActor @Observable
final class PhoneBestiaryStore {
    typealias Fetch = @Sendable (URL, String) async throws -> CompendiumPayload

    private var stored: BestiaryPresentation?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    /// False after a 404: this server has no such route, which is not a failed
    /// read and not worth trying again.
    private var isAvailable = true

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<CompendiumPayload>
    private let fetch: Fetch
    private let isDemo: Bool
    @ObservationIgnored private var scope: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var configurationObservation: AnyCancellable?

    /// With a `demo` book it shows that one and asks no server.
    init(settings: ConnectionSettings, demo: BestiaryPresentation? = nil,
         cache: ReadSnapshotCache<CompendiumPayload>? = nil, fetch: Fetch? = nil) {
        self.settings = settings
        self.cache = cache ?? .init(kind: "bestiary", validate: { try BestiaryPresentation.validate($0) })
        self.fetch = fetch ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).fightRecords() }
        isDemo = demo != nil
        stored = demo
        guard !isDemo else { return }
        loadScopeIfNeeded()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            self?.loadScopeIfNeeded()
        }
    }

    /// Nil until a read, or a saved read, exists for the current account.
    var book: BestiaryPresentation? { isDemo || scope == currentScope ? stored : nil }

    /// How this store stands, for its own section of Collections.
    var reading: LogCollectionsPresentation.Reading {
        if book != nil { return .loaded(errorMessage) }
        if currentScope == "unconfigured" || settings.configuration == nil { return .notConnected }
        if !isAvailable { return .notServed }
        return isLoading ? .loading : .failed(errorMessage)
    }

    func refresh() async {
        guard !isDemo, !Task.isCancelled else { return }
        loadScopeIfNeeded()
        guard let connection = settings.configuration, let scope, scope != "unconfigured" else { return }
        generation &+= 1
        let owner = generation
        isLoading = true
        defer { if generation == owner { isLoading = false } }
        do {
            let payload = try await fetch(connection.url, connection.key)
            guard accepts(owner, scope: scope) else { return }
            stored = try BestiaryPresentation(payload: payload)
            isAvailable = true
            errorMessage = nil
            do { try cache.save(payload, at: Date(), scope: scope) }
            catch { errorMessage = "Your bestiary updated, but couldn't be saved for offline use." }
        } catch SkillsAPIError.server(status: 404) {
            guard accepts(owner, scope: scope) else { return }
            // As for the pets: a saved read must not outlive its route.
            isAvailable = false
            stored = nil
            errorMessage = nil
            do { try cache.invalidate(scope: scope) }
            catch { errorMessage = "The saved bestiary couldn't be cleared." }
        } catch {
            guard accepts(owner, scope: scope) else { return }
            isAvailable = true
            errorMessage = stored == nil
                ? "Your bestiary couldn't be loaded. Check the connection and try again."
                : "Your bestiary couldn't refresh. Showing the last one read."
        }
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        stored = nil
        isLoading = false
        errorMessage = nil
        isAvailable = true
        guard next != "unconfigured" else { return }
        do { stored = try cache.load(scope: next).map { try BestiaryPresentation(payload: $0.value) } }
        catch { errorMessage = "Your saved bestiary couldn't be read. Connect to refresh it." }
    }

    private var currentScope: String { ReadRequestIdentity.current(settings).scope }

    private func accepts(_ owner: Int, scope: String) -> Bool {
        !Task.isCancelled && owner == generation && self.scope == scope && currentScope == scope
    }
}
