import Combine
import IronroadCore
import Foundation

@MainActor
final class SkillGridViewModel: ObservableObject {
    @Published private(set) var snapshots: [SkillSnapshot]
    @Published private(set) var kinetics: KineticsWallet?
    @Published private(set) var totalLevel: Int
    @Published private(set) var fitnessLevel: Int
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var lastSuccessfulUpdate: Date?
    @Published private(set) var lastSuccessfulReadStartedAt: Date?
    @Published private(set) var cacheErrorMessage: String?

    private let settings: ConnectionSettings?
    private var activeIdentity: ReadRequestIdentity?
    private var refreshGeneration = 0
    private var configurationObservation: AnyCancellable?
    private var cache = ReadSnapshotCache<SkillsPayload>.skills()
    private var request: @Sendable (URL, String) async throws -> SkillsPayload = {
        try await SkillsAPIClient(baseURL: $0, readKey: $1).skills()
    }
    private var now: @Sendable () -> Date = { Date() }

    init(settings: ConnectionSettings,
         cache: ReadSnapshotCache<SkillsPayload> = .skills(),
         now: @escaping @Sendable () -> Date = { Date() },
         request: @escaping @Sendable (URL, String) async throws -> SkillsPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).skills()
         }) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.request = request
        let seed = Self.seedState
        snapshots = seed.snapshots
        totalLevel = seed.totalLevel
        fitnessLevel = seed.fitnessLevel
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    private init(previewing snapshots: [SkillSnapshot], totalLevel: Int, fitnessLevel: Int) {
        settings = nil
        self.snapshots = snapshots
        self.totalLevel = totalLevel
        self.fitnessLevel = fitnessLevel
        hasLoadedOnce = true
    }

    /// A deterministic fixture that never reads defaults, Keychain, disk or
    /// WatchConnectivity while Xcode renders a preview.
    static func preview(kineticsBalance: Int64? = nil) -> SkillGridViewModel {
        let model = SkillGridViewModel(
            previewing: PreviewSkillState.skills,
            totalLevel: PreviewSkillState.totalLevel,
            fitnessLevel: PreviewSkillState.fitnessLevel
        )
        model.kinetics = kineticsBalance.map { .init(balance: $0, remainderUnits: 0) }
        return model
    }

    /// Fetches without clearing the current grid. A cache or the level-1 seed
    /// remains visible beneath every error.
    func refresh() async {
        guard !Task.isCancelled else { return }
        // Xcode preview models intentionally have no settings or side effects.
        guard let settings else { return }
        configurationDidChange()

        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        let identity = ReadRequestIdentity.current(settings)
        let requestStartedAt = now()
        isLoading = true
        defer {
            if generation == refreshGeneration { isLoading = false }
        }

        do {
            let payload = try await request(configuration.url, configuration.key)

            guard accepts(generation, identity: identity) else { return }
            try ReadPayloadValidation.skills(payload)

            apply(payload, marksLoaded: true)
            lastSuccessfulReadStartedAt = requestStartedAt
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

    func cancelRefresh() {
        refreshGeneration &+= 1
        isLoading = false
    }

    func configurationDidChange(version: Int? = nil) {
        guard let settings else { return }
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changedScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelRefresh()
        guard changedScope else { return }
        resetToSeed()
        guard identity.scope != "unconfigured" else { return }
        do {
            if let record = try cache.load(scope: identity.scope) {
                apply(record.value, marksLoaded: true)
                lastSuccessfulUpdate = record.savedAt
            }
        } catch {
            cacheErrorMessage = ReadSnapshotCacheError.unreadable.localizedDescription
        }
    }

    private func accepts(_ generation: Int, identity: ReadRequestIdentity) -> Bool {
        guard let settings else { return false }
        return !Task.isCancelled && generation == refreshGeneration
            && identity == activeIdentity && identity == .current(settings)
    }

    private func apply(_ payload: SkillsPayload, marksLoaded: Bool) {
        kinetics = payload.kinetics
        let states = HeadlineNumbers.displayStates(from: payload)
        let entriesBySkill = payload.skills.reduce(into: [Skill: SkillPayload]()) {
            entries, entry in
            guard let skill = entry.resolvedSkill else { return }
            entries[skill] = entry
        }
        // The server does not award the neglect multiplier in the MVP. Keep
        // the eligibility signal in shared maths, but do not present a tint or
        // a fictitious 1.5x bonus in the live grid.
        snapshots = states.map {
            let entry = entriesBySkill[$0.skill]
            return SkillSnapshot(
                skill: $0.skill,
                level: $0.level,
                progress: $0.progress,
                earnedXP: entry?.earnedXP ?? 0,
                grantedXP: entry?.grantedXP ?? 0,
                totalXP: entry?.totalXP ?? 0,
                xpToNextLevel: entry == nil
                    ? LevelCurve.xpToNextLevel(fromXP: 0)
                    : entry?.xpToNextLevel,
                decayDaysRemaining: nil,
                hasPet: false,
                isLagging: false
            )
        }
        let levels = Dictionary(uniqueKeysWithValues: states.map { ($0.skill, $0.level) })
        totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levels)
        fitnessLevel = HeadlineNumbers.fitnessLevel(levelsBySkill: levels)
        hasLoadedOnce = marksLoaded
    }

    private func resetToSeed() {
        kinetics = nil
        let seed = Self.seedState
        snapshots = seed.snapshots
        totalLevel = seed.totalLevel
        fitnessLevel = seed.fitnessLevel
        hasLoadedOnce = false
        lastSuccessfulUpdate = nil
        lastSuccessfulReadStartedAt = nil
        errorMessage = nil
        cacheErrorMessage = nil
    }

    private static let seedState: (
        snapshots: [SkillSnapshot],
        totalLevel: Int,
        fitnessLevel: Int
    ) = {
        let payload = SkillsPayload(skills: [], totalLevel: Skill.allCases.count)
        let states = HeadlineNumbers.displayStates(from: payload)
        let snapshots = states.map {
            SkillSnapshot(
                skill: $0.skill,
                level: $0.level,
                progress: $0.progress,
                earnedXP: 0,
                grantedXP: 0,
                totalXP: 0,
                xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0),
                decayDaysRemaining: nil,
                hasPet: false,
                isLagging: false
            )
        }
        let levels = Dictionary(uniqueKeysWithValues: states.map { ($0.skill, $0.level) })
        return (
            snapshots,
            HeadlineNumbers.totalLevel(levelsBySkill: levels),
            HeadlineNumbers.fitnessLevel(levelsBySkill: levels)
        )
    }()
}
