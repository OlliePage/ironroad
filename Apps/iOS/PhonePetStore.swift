import Combine
import Foundation
import IronroadCore

/// Read-only skill pets from `GET /pets`, plus the one owned pet the player
/// chose to show off. Pets belong to an account, so both the last read and the
/// choice are kept per server scope, and neither ever crosses to another.
@MainActor
final class PhonePetStore: ObservableObject {
    typealias FetchPets = @Sendable (URL, String) async throws -> SkillPetsPayload

    @Published private var storedPayload: SkillPetsPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var isLastKnown = false
    @Published private(set) var errorMessage: String?
    /// False after a 404: this server has no pets route, which is not a failed
    /// read and not worth trying again.
    @Published private(set) var isAvailable = true
    /// The choice lives in user defaults; bumping this redraws what reads it.
    @Published private var activeRevision = 0

    private let settings: ConnectionSettings
    private weak var skills: SkillGridViewModel?
    private let cache: ReadSnapshotCache<SkillPetsPayload>
    private let defaults: UserDefaults
    private let fetchPets: FetchPets
    private var scope: String?
    private var generation = 0
    private var active = true
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings, skills: SkillGridViewModel?,
         cache: ReadSnapshotCache<SkillPetsPayload>? = nil, defaults: UserDefaults = .standard,
         fetchPets: FetchPets? = nil) {
        self.settings = settings
        self.skills = skills
        self.cache = cache ?? .init(kind: "pets", validate: { try PetCollection.validate($0) })
        self.defaults = defaults
        self.fetchPets = fetchPets ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).pets() }
        loadScopeIfNeeded()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] _ in
            self?.loadScopeIfNeeded()
        }
    }

    var isConfigured: Bool { currentScope != "unconfigured" && settings.configuration != nil }

    /// How this store stands, for its own section of Collections.
    var reading: LogCollectionsPresentation.Reading {
        if collection != nil { return .loaded(errorMessage) }
        if !isConfigured { return .notConnected }
        if !isAvailable { return .notServed }
        return isLoading ? .loading : .failed(errorMessage)
    }

    /// Nil until a read (or a saved read) exists for the current account.
    var collection: PetCollection? {
        guard scope == currentScope, let storedPayload else { return nil }
        return try? PetCollection(payload: storedPayload, activeSkill: storedActive)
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
            let payload = try await fetchPets(connection.url, connection.key)
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            try PetCollection.validate(payload)
            isAvailable = true
            storedPayload = payload
            isLastKnown = false
            errorMessage = nil
            publishToSkills()
            do { try cache.save(payload, at: Date(), scope: scope) }
            catch { errorMessage = "Pets updated, but couldn't be saved for offline use." }
        } catch SkillsAPIError.server(status: 404) {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            // As for the item log: a saved read must not outlive its route.
            isAvailable = false
            storedPayload = nil
            isLastKnown = false
            errorMessage = nil
            publishToSkills()
            do { try cache.invalidate(scope: scope) }
            catch { errorMessage = "The saved pets couldn't be cleared." }
        } catch {
            guard accepts(owner, scope: scope, configurationVersion: configurationVersion) else { return }
            isAvailable = true
            isLastKnown = storedPayload != nil
            errorMessage = storedPayload == nil
                ? "Your pets couldn't be loaded. Check the connection and try again."
                : "Your pets couldn't refresh. Showing the last ones read."
        }
    }

    /// Only an owned pet can be made active; `nil` stops showing one.
    func makeActive(_ skill: Skill?) {
        guard let scope, scope == currentScope, let collection else { return }
        let next: Skill? = if let skill { collection.choosing(skill) } else { nil }
        if let next { defaults.set(next.rawValue, forKey: activeKey(scope)) }
        else { defaults.removeObject(forKey: activeKey(scope)) }
        activeRevision &+= 1
        publishToSkills()
    }

    private var storedActive: Skill? {
        scope.flatMap { defaults.string(forKey: activeKey($0)) }.flatMap(Skill.init(rawValue:))
    }

    private func activeKey(_ scope: String) -> String { "ironroad.activePet." + scope }

    private func publishToSkills() {
        guard let scope else { return }
        let collection = collection
        skills?.setPets(owned: collection?.ownedSkills ?? [], active: collection?.active, scope: scope)
    }

    private func loadScopeIfNeeded() {
        let next = currentScope
        guard scope != next else { return }
        generation &+= 1
        scope = next
        storedPayload = nil
        isLoading = false
        isLastKnown = false
        errorMessage = nil
        isAvailable = true
        defer { publishToSkills() }
        guard next != "unconfigured" else { return }
        do {
            if let saved = try cache.load(scope: next) {
                storedPayload = saved.value
                isLastKnown = true
            }
        } catch { errorMessage = "Saved pets couldn't be read. Connect to refresh them." }
    }

    private var currentScope: String { ReadRequestIdentity.current(settings).scope }

    private func accepts(_ owner: Int, scope: String, configurationVersion: Int) -> Bool {
        active && !Task.isCancelled && owner == generation && self.scope == scope
            && currentScope == scope && settings.configurationVersion == configurationVersion
    }
}
