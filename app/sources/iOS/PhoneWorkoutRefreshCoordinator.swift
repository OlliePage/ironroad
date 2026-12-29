import Combine
import Foundation
import IronroadCore

@MainActor
final class PhoneWorkoutRefreshCoordinator: ObservableObject {
    var onNewWorkouts: (@MainActor (Set<String>) -> Void)?
    /// The player's progress moved: a receipt, an award, settled Energy or a
    /// weigh-in arrived, or the history gained, lost or re-scored a workout.
    /// Called once at the end of the pass that read it, and never for a pass
    /// that found nothing new.
    var onProgressionChanged: (@MainActor () -> Void)?
    /// Every pass that ran to its end, whatever it found.
    var onCycleFinished: (@MainActor () -> Void)?
    /// The same, for the page that is open, which comes and goes.
    let cycleFinished = PassthroughSubject<Void, Never>()
    private var seenWorkoutIDs: Set<String>?
    /// The last history read, to tell a changed one from an unchanged one.
    private var lastWorkouts: [WorkoutSummaryPayload]?
    private var progressionChanged = false

    let skills: SkillGridViewModel
    let history: PhoneAdventureLogViewModel
    let syncStatus: PhoneWorkoutSyncStatusViewModel
    let bodyMass: PhoneBodyMassStore
    let inbox: PhoneOutcomeInbox
    @Published private(set) var character: WatchCharacterPayload?
    @Published private(set) var isActive = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var nextRefreshDelay: Duration?
    private let settings: ConnectionSettings
    private let characterRequest: @Sendable (URL, String) async throws -> WatchCharacterPayload
    private let sleep: @Sendable (Duration) async throws -> Void
    private var observations: Set<AnyCancellable> = []
    private var cycle: Task<Void, Never>?
    private var scheduledWait: Task<Void, Never>?
    private var generation = 0
    private var consecutiveFailures = 0
    private var needsCanonicalFollowUp = false
    private var observedCanonicalRevision: Int
    private var observedBodyMassRevision: Int
    private var hasRequestedLaunchDiscovery = false

    init(settings: ConnectionSettings, inbox: PhoneOutcomeInbox,
         skills: SkillGridViewModel? = nil, history: PhoneAdventureLogViewModel? = nil,
         syncStatus: PhoneWorkoutSyncStatusViewModel? = nil,
         bodyMass: PhoneBodyMassStore? = nil,
         characterRequest: @escaping @Sendable (URL, String) async throws -> WatchCharacterPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).watchCharacter()
         },
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.settings = settings
        self.characterRequest = characterRequest
        self.skills = skills ?? SkillGridViewModel(settings: settings)
        self.history = history ?? PhoneAdventureLogViewModel(settings: settings)
        self.syncStatus = syncStatus ?? PhoneWorkoutSyncStatusViewModel(settings: settings)
        self.bodyMass = bodyMass ?? PhoneBodyMassStore(settings: settings)
        self.inbox = inbox
        self.sleep = sleep
        observedCanonicalRevision = inbox.canonicalRevision
        observedBodyMassRevision = self.bodyMass.mutationRevision
        inbox.$canonicalRevision.dropFirst().sink { [weak self] revision in
            self?.canonicalDidChange(revision)
        }.store(in: &observations)
        self.bodyMass.$mutationRevision.dropFirst().sink { [weak self] revision in
            self?.bodyMassDidChange(revision)
        }.store(in: &observations)
        settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version)
        }.store(in: &observations)
        // The shell derives history and body-mass state from this retained
        // owner. Forward child changes without creating another read owner.
        self.history.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }.store(in: &observations)
        self.bodyMass.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }.store(in: &observations)
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if active {
            consecutiveFailures = 0
            _ = beginRefresh()
        } else {
            cancelOwnedWork()
        }
    }

    func refresh() async {
        guard let work = beginRefresh() else { return }
        // The active app owns the operation. Cancelling a joining pull
        // gesture cannot discard the pass another caller is still awaiting.
        await work.value
    }

    /// A separately owned Energy finalization may arrive during a read.
    /// Join the same post-arrival follow-up used by receipts and weigh-ins.
    func progressionDidChange() {
        schedulePostArrivalRefresh()
    }

    private func beginRefresh() -> Task<Void, Never>? {
        guard isActive else { return nil }
        bodyMass.setActive(true)
        scheduledWait?.cancel()
        scheduledWait = nil
        nextRefreshDelay = nil
        if let cycle { return cycle }
        generation &+= 1
        let owner = generation
        isRefreshing = true
        let work = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.runCycle(owner: owner)
        }
        // Keep the actual operation as owner, so suspending the app
        // propagates into its structured child reads.
        cycle = work
        return work
    }

    private func runCycle(owner: Int) async {
        var includesOutcomes = true
        repeat {
            guard isCurrent(owner) else { return }
            needsCanonicalFollowUp = false
            let readsOutcomes = includesOutcomes
            async let readCharacter: Void = refreshCharacter(owner: owner)
            async let readSkills: Void = skills.refresh()
            async let readHistory: Bool = history.refresh()
            async let readSync: Void = syncStatus.refresh()
            async let readBodyMass: Void = bodyMass.refresh()
            async let readOutcomes: Void = refreshOutcomes(ifNeeded: readsOutcomes)
            let (_, historySucceeded, _, _, _, _) = await (readSkills, readHistory, readSync, readBodyMass, readOutcomes, readCharacter)
            guard isCurrent(owner) else { return }
            if historySucceeded {
                if let lastWorkouts, lastWorkouts != history.workouts { progressionChanged = true }
                lastWorkouts = history.workouts
                let ids = Set(history.workouts.map(\.id))
                if let seenWorkoutIDs {
                    let newIDs = ids.subtracting(seenWorkoutIDs)
                    self.seenWorkoutIDs = seenWorkoutIDs.union(ids)
                    if !newIDs.isEmpty { onNewWorkouts?(newIDs) }
                } else {
                    seenWorkoutIDs = ids
                }
            }
            includesOutcomes = false
        } while needsCanonicalFollowUp

        let failed = skills.errorMessage != nil || history.errorMessage != nil
            || syncStatus.hasRetryableReadFailure || bodyMass.hasRetryableReadFailure || inbox.errorMessage != nil
        consecutiveFailures = failed ? min(2, consecutiveFailures + 1) : 0
        let delay: Duration = switch consecutiveFailures {
        case 0: .seconds(15)
        case 1: .seconds(30)
        default: .seconds(60)
        }
        cycle = nil
        isRefreshing = false
        nextRefreshDelay = delay
        scheduledWait = Task { @MainActor [weak self, sleep] in
            do { try await sleep(delay) } catch { return }
            guard let self, self.isCurrent(owner) else { return }
            self.scheduledWait = nil
            _ = self.beginRefresh()
        }
        if progressionChanged {
            progressionChanged = false
            onProgressionChanged?()
        }
        onCycleFinished?()
        cycleFinished.send()
    }

    private func refreshCharacter(owner: Int) async {
        guard let configuration = settings.configuration else { return }
        let identity = ReadRequestIdentity.current(settings)
        do {
            let value = try await characterRequest(configuration.url, configuration.key)
            guard isCurrent(owner), identity == .current(settings),
                  value.maximumHitPoints > 0, value.combatLevel > 0,
                  value.currentHitPoints.map({ (0...value.maximumHitPoints).contains($0) }) ?? true else { return }
            if character != value { character = value }
        } catch { /* Retain the last known character during a temporary outage. */ }
    }

    private func refreshOutcomes(ifNeeded: Bool) async {
        guard ifNeeded else { return }
        let evaluatesLaunch = !hasRequestedLaunchDiscovery
        hasRequestedLaunchDiscovery = true
        await inbox.refresh(evaluateLaunchRule: evaluatesLaunch)
    }

    private func canonicalDidChange(_ revision: Int) {
        guard revision != observedCanonicalRevision else { return }
        observedCanonicalRevision = revision
        schedulePostArrivalRefresh()
    }

    private func bodyMassDidChange(_ revision: Int) {
        guard revision != observedBodyMassRevision else { return }
        observedBodyMassRevision = revision
        schedulePostArrivalRefresh()
    }

    private func schedulePostArrivalRefresh() {
        skills.invalidateDecayWarnings()
        progressionChanged = true
        guard isActive else { return }
        if cycle != nil {
            needsCanonicalFollowUp = true
        } else {
            _ = beginRefresh()
        }
    }

    private func configurationDidChange(_ version: Int) {
        seenWorkoutIDs = nil
        lastWorkouts = nil
        progressionChanged = false
        cancelOwnedWork()
        character = nil
        skills.configurationDidChange(version: version)
        history.configurationDidChange(version: version)
        syncStatus.configurationDidChange(version: version)
        bodyMass.configurationDidChange(version: version)
        consecutiveFailures = 0
        hasRequestedLaunchDiscovery = false
        if isActive { _ = beginRefresh() }
    }

    private func cancelOwnedWork() {
        generation &+= 1
        cycle?.cancel()
        cycle = nil
        scheduledWait?.cancel()
        scheduledWait = nil
        skills.cancelRefresh()
        history.cancelRefresh()
        syncStatus.cancelRefresh()
        bodyMass.setActive(false)
        needsCanonicalFollowUp = false
        isRefreshing = false
        nextRefreshDelay = nil
    }

    private func isCurrent(_ owner: Int) -> Bool {
        isActive && !Task.isCancelled && generation == owner
    }
}
