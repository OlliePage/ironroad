import Combine
import IronroadCore
import Foundation

struct SkillGridAcceptedRead: Sendable {
    let payload: SkillsPayload
    let identity: ReadRequestIdentity
    let updatedAt: Date
    let outfitObservedAt: Date

    init(payload: SkillsPayload, identity: ReadRequestIdentity, updatedAt: Date,
         outfitObservedAt: Date, previous: Self? = nil) {
        self.identity = identity
        self.updatedAt = updatedAt
        // Skills can succeed while the server cannot read the bag. Carry
        // forward only that player's last known kit and its original time.
        if payload.worn == nil, let previous, previous.identity == identity, let worn = previous.payload.worn {
            self.payload = SkillsPayload(skills: payload.skills, totalLevel: payload.totalLevel,
                                         kinetics: payload.kinetics, decayForecast: payload.decayForecast,
                                         bonusWeekend: payload.bonusWeekend, levelFalls: payload.levelFalls,
                                         bestPower: payload.bestPower, worn: worn)
            self.outfitObservedAt = previous.outfitObservedAt
        } else {
            self.payload = payload
            self.outfitObservedAt = outfitObservedAt
        }
    }

    /// Compare when each request started (or a wear change was confirmed).
    /// A missing list tells us nothing. An empty list takes every bag item off.
    typealias Outfit = (worn: [WornSlot: ItemID], readAt: Date)
    func outfitForDisplay(bag: Outfit?) -> Outfit? {
        if let bag, payload.worn == nil || bag.readAt >= outfitObservedAt { return bag }
        return payload.wornBySlot.map { ($0, outfitObservedAt) }
    }
}

@MainActor
final class SkillGridViewModel: ObservableObject {
    @Published private(set) var snapshots: [SkillSnapshot]
    @Published private(set) var kinetics: KineticsWallet?
    @Published private(set) var totalLevel: Int
    @Published private(set) var fitnessLevel: Int
    /// The highest Power has been, while it is lower now. An older server does not say, and nothing here can work it out.
    @Published private(set) var bestFitnessLevel: Int?
    /// The skills in the order that every grid shows them. `snapshots` keeps the
    /// order of the wire, which the Watch face's figures are checked against.
    func gridSnapshots(across columns: Int = 3) -> [SkillSnapshot] {
        let bySkill = Dictionary(snapshots.map { ($0.skill, $0) }) { first, _ in first }
        return Skill.grid(across: columns).compactMap { bySkill[$0] }
    }
    var levelsToWinBack: Int { snapshots.reduce(0) { $0 + $1.levelsLost } }
    /// What every Home surface leads with; see `HomeHeadline`.
    var bonusWeekend: BonusWeekend? { acceptedRead?.payload.bonusWeekend }
    var headline: HomeHeadline { HomeHeadline(power: fitnessLevel, total: totalLevel) }
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var lastSuccessfulUpdate: Date?
    @Published private(set) var lastSuccessfulReadStartedAt: Date?
    @Published private(set) var cacheErrorMessage: String?
    /// The owned pet the player chose to show, for the account being shown.
    @Published private(set) var activePet: Skill?
    /// Only validated reads that survived scope/generation checks. Unlike
    /// snapshots this never contains the level-one seed or preview fixtures.
    @Published private(set) var acceptedRead: SkillGridAcceptedRead?

    /// Levels lost to atrophy that this device has yet to tell its player of.
    @Published private(set) var levelsLost: LevelsLost?

    private var levelsLostMemory = LevelsLostMemory()
    private let settings: ConnectionSettings?
    private var activeIdentity: ReadRequestIdentity?
    /// Pets come from their own read and are tagged with the account they
    /// were read for, so a late or early arrival never marks another's tiles.
    private var pets: (scope: String, owned: Set<Skill>, active: Skill?)?
    private var refreshGeneration = 0
    private var warningExpiryTask: Task<Void, Never>?
    private var warningSleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    private var configurationObservation: AnyCancellable?
    private var cache = ReadSnapshotCache<SkillsPayload>.skills()
    private var request: @Sendable (URL, String) async throws -> SkillsPayload = {
        try await SkillsAPIClient(baseURL: $0, readKey: $1).skills()
    }
    private var now: @Sendable () -> Date = { Date() }

    init(settings: ConnectionSettings,
         cache: ReadSnapshotCache<SkillsPayload> = .skills(),
         now: @escaping @Sendable () -> Date = { Date() },
         warningSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         levelsLostMemory: LevelsLostMemory = LevelsLostMemory(),
         request: @escaping @Sendable (URL, String) async throws -> SkillsPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).skills()
         }) {
        self.settings = settings
        self.cache = cache
        self.now = now
        self.warningSleep = warningSleep
        self.levelsLostMemory = levelsLostMemory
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

    #if DEBUG
    static func bonusWeekendReview(_ weekend: BonusWeekend?) -> SkillGridViewModel {
        let model = preview(kineticsBalance: 8)
        let date = Date()
        model.acceptedRead = .init(payload: .init(skills: [], totalLevel: model.totalLevel, bonusWeekend: weekend),
            identity: .init(scope: "bonus-weekend-proof", configurationVersion: 0), updatedAt: date, outfitObservedAt: date)
        return model
    }
    /// The lamp ritual review: the render's illustrative levels marked as freshly
    /// read, so the ritual's "levels are live" gate opens without a server.
    static func lampRitualReview() -> SkillGridViewModel {
        let model = SkillGridViewModel(previewing: [], totalLevel: 0, fitnessLevel: 0)
        model.readsLampRitualReview = true
        model.applyLampRitualReview()
        model.kinetics = .init(balance: 8, remainderUnits: 0)
        return model
    }

    /// A board's levels: each named skill at its level, that much XP short of the next.
    static func trainReview(_ levels: [(skill: Skill, level: Int, xpLeft: Int)], coins: Int64 = 12) -> SkillGridViewModel {
        let skills = PreviewSkillState.skills.map { held -> SkillSnapshot in
            // Any other stands below the strongest of these, as on Home's board.
            let row = levels.first { $0.skill == held.skill } ?? (held.skill, min(held.level, 54), 1_000)
            let floor = Double(LevelCurve.xp(forLevel: row.level)), goal = Double(LevelCurve.xp(forLevel: row.level + 1))
            let total = goal - Double(row.xpLeft)
            return SkillSnapshot(skill: held.skill, level: row.level, progress: (total - floor) / (goal - floor), earnedXP: total,
                                 grantedXP: 0, totalXP: total, xpToNextLevel: row.xpLeft, decayDaysRemaining: nil, hasPet: held.hasPet,
                                 isLagging: false, best: row.level, peakLevel: row.level, decayedXP: 0)
        }
        let levelsBySkill = Dictionary(uniqueKeysWithValues: skills.map { ($0.skill, $0.level) })
        let model = SkillGridViewModel(previewing: skills, totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill),
                                       fitnessLevel: HeadlineNumbers.powerLevel(levelsBySkill: levelsBySkill))
        model.kinetics = .init(balance: coins, remainderUnits: 0)
        return model
    }

    private var readsLampRitualReview = false

    /// A "read" of the lamp review's fake server: its starting levels plus what it has awarded.
    private func applyLampRitualReview() {
        let skills = PreviewSkillState.lampRitualReviewSkills(awarded: LampRitualReviewServer.shared.awarded)
        let levels = Dictionary(uniqueKeysWithValues: skills.map { ($0.skill, $0.level) })
        snapshots = skills
        totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levels)
        fitnessLevel = HeadlineNumbers.powerLevel(levelsBySkill: levels)
        lastSuccessfulReadStartedAt = .distantFuture
    }
    #endif

    /// Fetches without clearing the current grid. A cache or the level-1 seed
    /// remains visible beneath every error.
    func refresh() async {
        guard !Task.isCancelled else { return }
        #if DEBUG
        if readsLampRitualReview { return applyLampRitualReview() }
        #endif
        // Xcode preview models intentionally have no settings or side effects.
        guard let settings else { return }
        clearDecayWarnings()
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
            let read = SkillGridAcceptedRead(payload: payload, identity: identity, updatedAt: date,
                                             outfitObservedAt: requestStartedAt, previous: acceptedRead)
            acceptedRead = read
            levelsLost = levelsLostMemory.untold(in: payload, scope: identity.scope, now: date)
            errorMessage = nil
            do {
                try cache.save(read.payload, at: date, scope: identity.scope, observedAt: read.outfitObservedAt)
                cacheErrorMessage = nil
            } catch {
                cacheErrorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription
            }
        } catch {
            guard accepts(generation, identity: identity) else { return }
            clearDecayWarnings()
            errorMessage = (error as? SkillsAPIError)?.errorDescription
                ?? SkillsAPIError.transport.errorDescription
        }
    }

    func cancelRefresh() {
        clearDecayWarnings()
        refreshGeneration &+= 1
        isLoading = false
    }

    /// Pause/XP changes invalidate both visible forecasts and in-flight reads.
    func invalidateDecayWarnings() { cancelRefresh() }

    func expireDecayWarnings(at date: Date) {
        guard snapshots.contains(where: { $0.decayWarning.map { !$0.isFresh(at: date) } ?? false }) else { return }
        clearDecayWarnings()
    }

    private func clearDecayWarnings() {
        warningExpiryTask?.cancel()
        warningExpiryTask = nil
        if snapshots.contains(where: { $0.decayWarning != nil }) {
            snapshots = snapshots.map { var snapshot = $0; snapshot.decayWarning = nil; return snapshot }
        }
    }

    private func scheduleWarningExpiry(_ forecast: SkillDecayForecastPayload) {
        warningExpiryTask?.cancel()
        let delay = max(0, forecast.validUntil.timeIntervalSince(now()))
        let sleep = warningSleep
        warningExpiryTask = Task { [weak self] in
            do { try await sleep(.seconds(delay)) }
            catch { return }
            guard !Task.isCancelled else { return }
            // The monotonic delay has elapsed even if the wall clock moved back.
            self?.clearDecayWarnings()
        }
    }

    func configurationDidChange(version: Int? = nil) {
        guard let settings else { return }
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changedScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelRefresh()
        acceptedRead = nil
        guard changedScope else { return }
        resetToSeed()
        guard identity.scope != "unconfigured" else { return }
        do {
            let record = try cache.load(scope: identity.scope)
            levelsLostMemory.begin(scope: identity.scope, lastSeen: record?.savedAt, now: now())
            if let record {
                apply(SkillsPayload(skills: record.value.skills, totalLevel: record.value.totalLevel,
                                    kinetics: record.value.kinetics, bestPower: record.value.bestPower), marksLoaded: true)
                lastSuccessfulUpdate = record.savedAt
                acceptedRead = .init(payload: record.value, identity: identity, updatedAt: record.savedAt,
                                     outfitObservedAt: record.observedAt ?? record.savedAt)
            }
        } catch {
            levelsLostMemory.begin(scope: identity.scope, lastSeen: nil, now: now())
            cacheErrorMessage = ReadSnapshotCacheError.unreadable.localizedDescription
        }
    }

    /// The player as the training screens draw them, or nil before the first read, when the levels here are nobody's.
    func ownBody(bag: SkillGridAcceptedRead.Outfit?) -> OwnBody? {
        guard hasLoadedOnce else { return nil }
        // A draft connection can change account scope before a saved
        // configuration change clears the last accepted skills.
        if let settings, acceptedRead?.identity.scope != settings.accountScope { return nil }
        return OwnBody(levels: Dictionary(uniqueKeysWithValues: snapshots.map { ($0.skill, $0.level) }),
                       worn: acceptedRead?.outfitForDisplay(bag: bag)?.worn ?? [:])
    }

    /// Its page is up, so this device never tells of these again.
    func told(of page: LevelsLost) {
        guard let acceptedRead else { return }
        levelsLostMemory.told(page, in: acceptedRead.payload, scope: acceptedRead.identity.scope)
        levelsLost = levelsLostMemory.untold(in: acceptedRead.payload, scope: acceptedRead.identity.scope, now: now())
    }

    private func accepts(_ generation: Int, identity: ReadRequestIdentity) -> Bool {
        guard let settings else { return false }
        return !Task.isCancelled && generation == refreshGeneration
            && identity == activeIdentity && identity == .current(settings)
    }

    private func apply(_ payload: SkillsPayload, marksLoaded: Bool) {
        clearDecayWarnings()
        kinetics = payload.kinetics
        let forecast = payload.decayForecast.flatMap { $0.isFresh(at: now()) ? $0 : nil }
        let warnedSkills = Set(forecast?.skills.map(\.skill) ?? [])
        let states = HeadlineNumbers.displayStates(from: payload)
        let entriesBySkill = payload.skills.reduce(into: [Skill: SkillPayload]()) {
            entries, entry in
            guard let skill = entry.resolvedSkill else { return }
            entries[skill] = entry
        }
        let bestLiftingLevel = Skill.lifting.compactMap { entriesBySkill[$0] }.filter(\.peakLevelIsKnown).map(\.peakLevel).max()
        let readAt = now()
        // The grid does not mark a skill that is earning the neglect bonus.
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
                hasPet: ownedPets.contains($0.skill),
                isLagging: false,
                decayWarning: warnedSkills.contains($0.skill) ? forecast.map {
                    SkillDecayWarning(generatedAt: $0.generatedAt, validUntil: $0.validUntil, forecastAt: $0.forecastAt)
                } : nil,
                best: entry?.bestLevel,
                peakLevel: entry?.peakLevelIsKnown == true ? entry?.peakLevel : nil,
                bestLiftingLevel: bestLiftingLevel,
                decayedXP: entry?.decayedIsKnown == true ? entry?.decayed : nil,
                decayStartsAt: entry?.decayStartsAt,
                decayClockIsKnown: entry?.decayClockIsKnown ?? false,
                fading: entry?.fading(at: readAt)
            )
        }
        if let forecast, !warnedSkills.isEmpty { scheduleWarningExpiry(forecast) }
        let levels = Dictionary(uniqueKeysWithValues: states.map { ($0.skill, $0.level) })
        totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levels)
        fitnessLevel = HeadlineNumbers.powerLevel(levelsBySkill: levels)
        bestFitnessLevel = payload.bestPower.flatMap { $0 > fitnessLevel ? $0 : nil }
        hasLoadedOnce = marksLoaded
    }

    func setPets(owned: Set<Skill>, active: Skill?, scope: String) {
        pets = (scope, owned, active)
        applyPets()
    }

    private var ownedPets: Set<Skill> {
        guard let pets, pets.scope == activeIdentity?.scope else { return [] }
        return pets.owned
    }

    private func applyPets() {
        let owned = ownedPets
        if snapshots.contains(where: { $0.hasPet != owned.contains($0.skill) }) {
            snapshots = snapshots.map { var snapshot = $0; snapshot.hasPet = owned.contains($0.skill); return snapshot }
        }
        let active = pets?.active.flatMap { owned.contains($0) ? $0 : nil }
        if activePet != active { activePet = active }
    }

    private func resetToSeed() {
        acceptedRead = nil
        levelsLost = nil
        clearDecayWarnings()
        kinetics = nil
        let seed = Self.seedState
        snapshots = seed.snapshots
        totalLevel = seed.totalLevel
        fitnessLevel = seed.fitnessLevel
        bestFitnessLevel = nil
        hasLoadedOnce = false
        lastSuccessfulUpdate = nil
        lastSuccessfulReadStartedAt = nil
        errorMessage = nil
        cacheErrorMessage = nil
        applyPets()
    }

    private static let seedState: (
        snapshots: [SkillSnapshot],
        totalLevel: Int,
        fitnessLevel: Int
    ) = {
        // No server read yet: standing metadata stays unknown, rather than
        // presenting the empty seed as a confirmed new account.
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
            HeadlineNumbers.powerLevel(levelsBySkill: levels)
        )
    }()
}

#if DEBUG
/// The lamp ritual review's stand-in for the server's skill ledger: the lamps its fake spends have
/// used and the XP they awarded, read back by the review's bag and skill grid.
@MainActor
final class LampRitualReviewServer {
    static let shared = LampRitualReviewServer()
    private(set) var awarded: [Skill: Int] = [:]
    private var spent: [ItemID: Int] = [:]

    func spend(_ quantity: Int, of item: ItemID, awarding xp: Int, to skill: Skill) {
        spent[item, default: 0] += quantity
        award(xp, to: skill)
    }

    func award(_ xp: Int, to skill: Skill) { awarded[skill, default: 0] += xp }

    func remaining(_ stack: ItemStack) -> ItemStack? {
        let left = stack.quantity - (spent[stack.itemID] ?? 0)
        return left > 0 ? ItemStack(itemID: stack.itemID, quantity: left) : nil
    }
}
#endif
