import Combine
import FitnessXPCore
import Foundation

@MainActor
final class SkillGridViewModel: ObservableObject {
    @Published private(set) var snapshots: [SkillSnapshot]
    @Published private(set) var totalLevel: Int
    @Published private(set) var fitnessLevel: Int
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false

    private let settings: ConnectionSettings?
    private var activeCacheScope: String?
    private var refreshGeneration = 0

    init(settings: ConnectionSettings) {
        self.settings = settings
        let seed = Self.seedState
        snapshots = seed.snapshots
        totalLevel = seed.totalLevel
        fitnessLevel = seed.fitnessLevel
        switchCacheScopeIfNeeded()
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
    static func preview() -> SkillGridViewModel {
        SkillGridViewModel(
            previewing: PreviewSkillState.skills,
            totalLevel: PreviewSkillState.totalLevel,
            fitnessLevel: PreviewSkillState.fitnessLevel
        )
    }

    /// Fetches without clearing the current grid. A cache or the level-1 seed
    /// remains visible beneath every error.
    func refresh() async {
        // Xcode preview models intentionally have no settings or side effects.
        guard let settings else { return }
        switchCacheScopeIfNeeded()

        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion
        isLoading = true

        do {
            let payload = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).skills()

            guard generation == refreshGeneration,
                  configurationVersion == settings.configurationVersion
            else { return }

            apply(payload, marksLoaded: true)
            saveCache(payload, for: configuration.url)
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = (error as? SkillsAPIError)?.errorDescription
                ?? error.localizedDescription
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }

    private func switchCacheScopeIfNeeded() {
        let baseURL = settings?.cacheBaseURL
        let scope = baseURL.map(Self.cacheScope)
        guard scope != activeCacheScope else { return }

        activeCacheScope = scope
        resetToSeed()
        guard let baseURL,
              let data = try? Data(contentsOf: cacheURL(for: baseURL)),
              let payload = try? JSONDecoder().decode(SkillsPayload.self, from: data)
        else { return }
        apply(payload, marksLoaded: true)
    }

    private func apply(_ payload: SkillsPayload, marksLoaded: Bool) {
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
        let seed = Self.seedState
        snapshots = seed.snapshots
        totalLevel = seed.totalLevel
        fitnessLevel = seed.fitnessLevel
        hasLoadedOnce = false
        errorMessage = nil
    }

    private func saveCache(_ payload: SkillsPayload, for baseURL: URL) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let url = cacheURL(for: baseURL)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    private func cacheURL(for baseURL: URL) -> URL {
        let manager = FileManager.default
        let root = manager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? manager.temporaryDirectory
        return root
            .appendingPathComponent("FitnessXP", isDirectory: true)
            .appendingPathComponent("skills-\(Self.cacheScope(baseURL)).json")
    }

    private static func cacheScope(_ baseURL: URL) -> String {
        // FNV-1a keeps credentials and arbitrary URL characters out of the
        // filename while remaining stable across launches.
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in baseURL.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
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
