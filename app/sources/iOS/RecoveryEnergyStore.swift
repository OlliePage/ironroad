import Combine
import IronroadCore
import Foundation

@MainActor
final class RecoveryEnergyStore: ObservableObject {
    private enum XPSubmissionDisposition {
        case missing
        case terminal
        case pending
        case retryableFailure
        case stale
        case terminalConflict
        case invalidRequest
        case fatalFailure
    }

    @Published private(set) var deviceSnapshot: RecoveryEnergyDeviceSnapshot
    @Published private(set) var isRefreshing = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var sleepRecoveryEnabled = false
    /// False until the saved document for the current account has been read.
    /// `sleepRecoveryEnabled` starts as the default `false`, so Settings must
    /// not present or accept the toggle before this is true: a stale "off"
    /// could otherwise be shown, or written back over the saved "on".
    @Published private(set) var sleepSettingIsLoaded = false
    /// The player's tap on the switch until it has been saved or has failed.
    @Published private var sleepTap = SleepRecoverySettingPolicy.PendingTap()
    @Published private(set) var sleepState: SleepRecoveryConnectionState = .notEnabled
    @Published private(set) var lastXPFinalization: RecoveryEnergyXPOutcomePayload?
    @Published private(set) var xpFinalizationRevision = 0
    /// Another of the player's devices keeps their Energy, and this is how
    /// recent its last word is. Nil on the device that keeps it.
    @Published private(set) var followedAsOf: Date?
    /// That device counts real sleep, and a morning has passed since.
    @Published private(set) var followedNightIsMissing = false
    @Published private(set) var sleepCountsElsewhere = false
    /// Health has shown no real night for a while, so standard ones count.
    @Published private(set) var nightsAreMissing = false
    /// Last night, while it waits to be shown on Home. Nil once it has been.
    @Published private(set) var morning: MorningEnergyMoment?

    private struct SnapshotUploadCapture {
        let scope: String
        let configurationVersion: Int
        let url: URL
        let readKey: String
        let writeKey: String
        let payload: RecoveryEnergySnapshotUploadPayload

        var receipt: LastSnapshotUpload {
            LastSnapshotUpload(storeInstanceID: payload.storeInstanceID, revision: payload.ledgerRevision,
                               uploadedAt: payload.asOf, costRevisionCursor: payload.costRevisionCursor,
                               sleepSource: payload.sleepSource?.rawValue)
        }
    }

    private var snapshotUploadTask: Task<Void, Never>?
    private var pendingSnapshotUpload: SnapshotUploadCapture?
    private let apiTransport: SkillsAPIClient.Transport?
    private let settings: ConnectionSettings
    private let persistence: RecoveryEnergyPersistence
    private let healthKit: HealthKitSleepClient
    private let now: @Sendable () -> Date
    private let permitsRefresh: @MainActor () -> Bool
    /// Places each standard night at local 07:00; injectable so tests can move
    /// the phone across time zones.
    private let timeZone: @Sendable () -> TimeZone
    /// Holds the player's own sleep choices, apart from the Energy files.
    private let preferences: UserDefaults
    /// Whether iOS has asked for sleep on this phone; injectable because a test
    /// simulator has never been asked.
    private let sleepAccessWasRequested: @MainActor () async -> Bool
    /// Asks iOS for sleep access; injectable because a test can't answer the
    /// permission sheet.
    private let requestSleepAccess: @MainActor () async throws -> Void
    /// Sleep in Health since an instant, looked at without keeping it;
    /// injectable because a test simulator's Health is empty.
    private let readSleep: @MainActor (Data?, Date) async throws -> HealthKitSleepChanges
    private var isSuspended = false
    private var workoutReadError: String?
    /// Health here holds sleep, though another device counts the nights. A
    /// following ledger keeps no samples of its own to tell the page by.
    private var followedSleepIsReadable = false
    /// The last pass had everything Health holds, so last night is all there.
    private var nightsAreRead = false

    private var document: RecoveryEnergyLocalDocument
    private var activeScope: String?
    private var hasStarted = false
    private var refreshOrchestration = RecoveryEnergyRefreshOrchestration()
    private var operationIsLocked = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        settings: ConnectionSettings,
        persistence: RecoveryEnergyPersistence = RecoveryEnergyPersistence(),
        healthKit: HealthKitSleepClient = .shared,
        now: @escaping @Sendable () -> Date = Date.init,
        permitsRefresh: @escaping @MainActor () -> Bool = { true },
        apiTransport: SkillsAPIClient.Transport? = nil,
        timeZone: @escaping @Sendable () -> TimeZone = { TimeZone.current },
        preferences: UserDefaults = .standard,
        sleepAccessWasRequested: (@MainActor () async -> Bool)? = nil,
        requestSleepAccess: (@MainActor () async throws -> Void)? = nil,
        readSleep: (@MainActor (Data?, Date) async throws -> HealthKitSleepChanges)? = nil
    ) {
        self.timeZone = timeZone
        self.preferences = preferences
        self.sleepAccessWasRequested = sleepAccessWasRequested
            ?? { await healthKit.sleepAccessWasRequested() }
        self.requestSleepAccess = requestSleepAccess
            ?? { try await healthKit.requestSleepReadAuthorization() }
        self.readSleep = readSleep
            ?? { try await healthKit.changes(after: $0, since: $1) }
        let instant = now()
        self.apiTransport = apiTransport
        self.settings = settings
        self.persistence = persistence
        self.healthKit = healthKit
        self.now = now
        self.permitsRefresh = permitsRefresh
        document = RecoveryEnergyLocalDocument(activationAt: instant)
        deviceSnapshot = settings.recoveryEnergySnapshot

        healthKit.changeHandler = { [weak self] in
            await self?.handleHealthKitChange()
        }
    }

    /// False until this account's Energy has been read or worked out.
    var isKnown: Bool { deviceSnapshot.storeInstanceID != "uninitialised" }
    var balance: Int { deviceSnapshot.balance }
    var band: RecoveryEnergyBand { deviceSnapshot.band }
    var recentEntries: [RecoveryEnergyLedgerEntry] {
        recentRows.compactMap(\.entry)
    }
    /// The Energy page's list, newest first: this device's changes, those it
    /// had shown before it last carried on from another, and where it did.
    var recentRows: [RecoveryEnergyPastRow] {
        let present = deviceSnapshot.entries.map {
            RecoveryEnergyPastRow(id: $0.id, kind: .change, at: $0.effectiveAt, balanceBefore: $0.balanceBefore,
                                  balanceAfter: $0.balanceAfter, entry: $0)
        }
        // A workout the reading had missed was counted again after it.
        let counted = Set(present.map(\.id))
        let past = deviceSnapshot.storeInstanceID != document.storeInstanceID ? []
            : (document.pastRows ?? []).filter { !counted.contains($0.id) }
        return (past + present).suffix(RecoveryEnergyDeviceSnapshot.maximumEntryCount).reversed()
    }

    /// Retire a departing Journey instance. A newly selected Journey constructs
    /// its own store; the old instance cannot revive if a late read completes.
    func suspend() {
        isSuspended = true
        pendingSnapshotUpload = nil
        snapshotUploadTask?.cancel()
    }

    private var permitsWork: Bool {
        !isSuspended && permitsRefresh() && !Task.isCancelled
    }

    func start() async {
        guard permitsWork else { return }
        guard !hasStarted else {
            await refresh()
            return
        }
        hasStarted = true

        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        guard await switchScopeIfNeeded(force: true) else { return }
        await runRefreshLoop()
    }

    func refresh() async {
        guard permitsWork else { return }
        if isRefreshing {
            refreshOrchestration.queue(.concurrentRequest)
            return
        }

        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        await runRefreshLoop()
    }

    /// What the Settings switch shows: a tap still being saved, or else the
    /// saved setting.
    var sleepSwitchIsOn: Bool { sleepTap.shows(saved: sleepRecoveryEnabled) }
    var sleepChangeIsPending: Bool { sleepTap.isPending }

    /// A tap on the Settings switch. The switch shows it at once, but the save
    /// waits its turn behind any refresh, and until it has been saved or has
    /// failed further taps are ignored. Nil when this tap is ignored.
    @discardableResult
    func setSleepRecoveryEnabled(_ enabled: Bool) -> Task<Void, Never>? {
        guard permitsWork, let scope = activeScope, scope == currentScope,
              sleepTap.begin(enabled) else { return nil }
        return Task {
            await acquireOperation()
            defer { releaseOperation() }
            let needsRefresh = await saveSleepRecovery(enabled, scope: scope)
            sleepTap.finish()
            if needsRefresh { await runRefreshLoop() }
        }
    }

    /// Saves the setting, then the tap as this account's choice. True when
    /// Energy has to be refreshed for it.
    private func saveSleepRecovery(_ enabled: Bool, scope: String) async -> Bool {
        guard permitsWork else { return false }
        guard await switchScopeIfNeeded() else { return false }
        // The tap was for the account it was made on, not one opened since.
        guard activeScope == scope else { return true }
        let previouslyEnabled = document.sleepRecoveryEnabled
        guard enabled != document.sleepRecoveryEnabled else {
            recordSleepChoice(enabled, scope: scope)
            return enabled
        }

        if enabled {
            guard healthKit.isHealthDataAvailable else {
                var candidate = document
                candidate.sleepPresentationState = .unavailable
                try? await commitIfChanged(candidate)
                errorMessage = "Apple Health isn't available on this device. Passive Energy recovery still works."
                sleepState = .unavailable
                return false
            }
            var healthFailed = true
            do {
                try await requestSleepAccess()
                healthFailed = false
                // Nights owed while it was off are credited before Health takes over.
                var candidate = try document.creditingOwedNights(through: now(), timeZone: timeZone())
                candidate.turnSleepRecoveryOn()
                try await commit(candidate)
                recordSleepChoice(true, scope: scope)
                await healthKit.startObserving()
                errorMessage = nil
                refreshOrchestration.queueFullRefreshAfterPersistedSleepChange(
                    from: previouslyEnabled,
                    to: true
                )
                return true
            } catch {
                var candidate = document
                candidate.sleepPresentationState = .needsAttention
                try? await commitIfChanged(candidate)
                errorMessage = healthFailed
                    ? "Apple Health sleep couldn't be enabled. Passive Energy recovery still works."
                    : SleepRecoveryCopy.notSaved(stillOn: sleepRecoveryEnabled)
                sleepState = .needsAttention
                return false
            }
        } else {
            do {
                // Until Health shows a real night standard ones are owed, and
                // one may be owed already.
                var candidate = try document.creditingOwedNights(through: now(), timeZone: timeZone())
                // Standard nights start now, or the next morning when this
                // morning's night was measured. One that was missing is owed
                // at once: with sleep off there is nothing to wait for.
                candidate.standardNightsFrom = document.standardNightsStart(disabledAt: now())
                candidate.sleepRecoveryEnabled = false
                candidate.standInNightIDs = nil // they stay, whatever Health shows later
                candidate.carriedStart?.countsMeasuredSleep = false
                if candidate.carriedStart == nil { candidate.hasSeenRealNight = false }
                candidate.healthKitAnchor = nil
                candidate.sleepSamplesByID = [:]
                candidate.sleepStageBackfillPending = false
                candidate.sleepAuthoritativeReadPending = true
                candidate.lastSleepRefreshFailed = false
                candidate.sleepPresentationState = .notEnabled
                try await commit(candidate)
                recordSleepChoice(false, scope: scope)
                await healthKit.stopObserving()
                errorMessage = nil
                refreshOrchestration.queueFullRefreshAfterPersistedSleepChange(
                    from: previouslyEnabled,
                    to: false
                )
                return true
            } catch {
                errorMessage = SleepRecoveryCopy.notSaved(stillOn: sleepRecoveryEnabled)
                return false
            }
        }
    }

    private func recordSleepChoice(_ enabled: Bool, scope: String) {
        SleepRecoverySettingPolicy.update(in: preferences) { $0.recordTap(enabled, scope: scope) }
        HealthKitSleepClient.openAccountHasSleepOn = enabled
    }

    private func runRefreshLoop() async {
        guard permitsWork else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshOrchestration.beginPass()
            nightsAreRead = false
            await performRefresh()
        } while permitsWork && refreshOrchestration.refreshQueued
        lookForMorning()
    }

    /// Only after a pass that could read the nights: the file alone may hold
    /// the first half of one, from a reading taken before the player got up.
    private func lookForMorning() {
        guard permitsWork, nightsAreRead, let activeScope, activeScope == currentScope else { return }
        morning = latestMorning(of: activeScope, asOf: now())
    }

    private func latestMorning(of account: String, asOf: Date) -> MorningEnergyMoment? {
        guard let entries = try? document.replay().entries else { return nil }
        return MorningEnergyMoment.latest(
            in: entries, readsSleep: document.sleepRecoveryEnabled,
            sleepWasRead: document.sleepRecoveryEnabled && !document.lastSleepRefreshFailed,
            shown: MorningEnergyMemory.shown(account: account, in: preferences), asOf: asOf, now: now(), timeZone: timeZone())
    }

    /// The Watch can only tell how old its copy of Energy is, not that the
    /// night in it was read again and is whole. So once a night has settled,
    /// one new copy goes out, even with nothing in it changed.
    private func sendSettledNight() async {
        guard nightsAreRead, let activeScope,
              latestMorning(of: activeScope, asOf: deviceSnapshot.refreshedAt) == nil,
              latestMorning(of: activeScope, asOf: now()) != nil else { return }
        try? await commit(document)
    }

    /// Gives the morning to the screen about to show it, and not to this
    /// account here again. The app may have been away since it was found, so
    /// one whose time has passed is dropped.
    func takeMorning() -> MorningEnergyMoment? {
        guard let found = morning else { return nil }
        morning = nil
        guard let activeScope else { return found } // Only a review has no account open.
        guard let current = latestMorning(of: activeScope, asOf: now()) else { return nil }
        MorningEnergyMemory.record(current.kind, at: now(), account: activeScope, in: preferences)
        return current
    }

    private func performRefresh() async {
        guard permitsWork else { return }
        let refreshIdentity = RecoveryEnergyRefreshOrchestration.Identity(
            scope: currentScope,
            configurationVersion: settings.configurationVersion
        )
        guard await switchScopeIfNeeded() else { return }
        guard permitsWork else { return }
        guard await withdrawClaim() else { return }
        let passiveRecoveryThrough = now()
        var (passiveRecoveryIsDurable, workoutFeedIsComplete) = await catchUp(through: passiveRecoveryThrough)
        guard permitsWork else { return }
        // Whose Energy is it? Asked once this ledger is up to date, or a
        // device that is only behind would look as if it disagreed.
        let standing = await settleWhoKeepsEnergy(
            refreshIdentity: refreshIdentity,
            caughtUpThrough: passiveRecoveryIsDurable && workoutFeedIsComplete ? passiveRecoveryThrough : nil
        )
        guard permitsWork else { return }
        if standing.changed {
            (passiveRecoveryIsDurable, workoutFeedIsComplete) = await catchUp(through: passiveRecoveryThrough)
            guard permitsWork else { return }
        }
        let presentationIsDurable = await synchronizeSleepPresentationState()
        guard permitsWork else { return }
        var healthEvidenceIsComplete = true
        if document.sleepRecoveryEnabled, !document.isFollowing {
            healthEvidenceIsComplete = await refreshHealthKit()
        }
        guard permitsWork else { return }
        nightsAreRead = passiveRecoveryIsDurable && healthEvidenceIsComplete
        guard standing.speaks else {
            await noticeSettledWorkouts()
            publishCurrentDocument(at: now())
            return
        }
        await sendSettledNight()
        guard permitsWork else { return }
        if document.carriedStart?.standing == .claiming {
            // Without all of its evidence this device would hand the player a
            // worse figure than the one it means to take over from.
            guard presentationIsDurable, passiveRecoveryIsDurable, workoutFeedIsComplete, healthEvidenceIsComplete,
                  await takeOver(), !refreshIdentityHasDrifted(refreshIdentity) else {
                if permitsWork, await withdrawClaim() { _ = await materialisePassiveRecovery(through: now()) }
                publishCurrentDocument(at: now())
                return
            }
        }
        if presentationIsDurable,
           passiveRecoveryIsDurable,
           workoutFeedIsComplete,
           healthEvidenceIsComplete {
            await finalizePendingWorkoutXP(
                refreshIdentity: refreshIdentity,
                passiveRecoveryThrough: passiveRecoveryThrough
            )
        }
        guard permitsWork, !refreshOrchestration.queueIfIdentityDrifted(
            refreshIdentity: refreshIdentity,
            activeScope: activeScope,
            currentScope: currentScope,
            currentConfigurationVersion: settings.configurationVersion
        ) else {
            return
        }
        // Reads and XP finalization can cross a passive tick. Materialise the
        // final clock boundary before stating the balance/cursor at that time.
        if passiveRecoveryIsDurable {
            for _ in 0..<3 {
                let through = now()
                guard await materialisePassiveRecovery(through: through),
                      !refreshIdentityHasDrifted(refreshIdentity) else { return }
                let asOf = now()
                guard pendingPassiveEvents(through: asOf).isEmpty else { continue }
                publishCurrentDocument(at: asOf)
                enqueueSnapshotUpload(asOf: asOf)
                return
            }
        }
        publishCurrentDocument(at: now())
    }

    /// Brings rest and workouts up to date. The first is true when the rest is
    /// saved, the second when every workout the server has is in.
    private func catchUp(through instant: Date) async -> (Bool, Bool) {
        var restIsDurable = await materialisePassiveRecovery(through: instant)
        guard permitsWork else { return (false, false) }
        // Revisions only ever name workouts whose debits the server has
        // already served, so they are read once the debit feed is complete.
        var workoutsAreIn = await refreshWorkoutDebits()
        if workoutsAreIn { workoutsAreIn = await refreshWorkoutCostRevisions() }
        guard permitsWork else { return (false, false) }
        // A newly learnt rules switch withdraws passive ticks derived under
        // the old rules; restore them under the new ones before any claim.
        if restIsDurable { restIsDurable = await materialisePassiveRecovery(through: instant) }
        return (restIsDurable, workoutsAreIn)
    }

    /// `speaks`: this device may send readings and answer questions about
    /// workouts, because it keeps the Energy or may take it over. `changed`:
    /// its ledger owes different rest or workouts from a moment ago.
    private typealias EnergyStanding = (speaks: Bool, changed: Bool)

    /// Asks the server which device keeps the player's Energy, and puts this
    /// one in step with the answer.
    private func settleWhoKeepsEnergy(refreshIdentity: RecoveryEnergyRefreshOrchestration.Identity,
                                      caughtUpThrough: Date?) async -> EnergyStanding {
        guard permitsWork, let configuration = settings.configuration else { return (false, false) }
        let scope = currentScope
        let version = settings.configurationVersion
        let client = SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key, transport: apiTransport)
        let answer: RecoveryEnergyReadingPayload
        do {
            // A server from before keepers takes what it is sent, as it always
            // did, but a device that was following must not start speaking.
            guard let heard = try await client.recoveryEnergyReading() else { return (document.mayAnswer, false) }
            answer = heard
        } catch {
            // One the server has heard from goes on as it was: if another has
            // taken over since, the server refuses what it sends.
            return (document.mayAnswer && document.lastSnapshotUpload != nil, false)
        }
        do {
            guard permitsWork, activeScope == scope, currentScope == scope, settings.configurationVersion == version else {
                refreshOrchestration.queue(.scopeDrift)
                return (false, false)
            }
            guard let keeper = answer.keeper, let reading = answer.reading,
                  keeper.storeInstanceID != document.storeInstanceID else {
                guard document.isFollowing else { return (true, false) }
                // The server took this device's claim, but its answer was lost.
                try await commit(document.keeping(asOf: answer.reading, timeZone: timeZone()))
                return (true, true)
            }
            // A phone that may only read never sent a reading, so one from an
            // install before it says nothing about its Energy.
            guard document.carriedStart != nil || settings.writeConfiguration != nil
                    || reading.asOf >= document.activationAt else { return (true, false) }
            let instant = now()
            let night = await freshNight(besides: reading, at: instant)
            guard permitsWork else { return (false, false) }
            let role = RecoveryEnergyCarryOver.role(ownStoreInstanceID: document.storeInstanceID, reading: answer,
                sleepRecoveryEnabled: document.sleepRecoveryEnabled, hasFreshNight: night != nil, now: instant)
            guard role == .claims, settings.writeConfiguration?.url == configuration.url else {
                if document.agrees(with: reading) {
                    let confirmed = document.confirmed(by: reading)
                    if confirmed != document { try await commit(confirmed) }
                    return (false, false)
                }
                guard await sayWhatOnlyThisDeviceKnows(refreshIdentity, through: caughtUpThrough) else { return (false, false) }
                try await carryOn(from: reading, as: .following, holdsFreshNight: false, using: client)
                return (false, true)
            }
            if document.agrees(with: reading) {
                try await commit(document.claiming(reading, freshNight: night, timeZone: timeZone()))
            } else {
                guard await sayWhatOnlyThisDeviceKnows(refreshIdentity, through: caughtUpThrough) else { return (false, false) }
                try await carryOn(from: reading, as: .claiming, holdsFreshNight: night != nil, using: client)
            }
            return (true, true)
        } catch {
            // Not saved, or the rules history could not be read. The next
            // refresh asks again, and until then this device says nothing.
            return (false, false)
        }
    }

    /// This device kept the Energy until the server named another. The new
    /// keeper's ledger starts at this one's last reading, so a workout that
    /// began before it can only be answered from here, before this ledger goes.
    /// False while that waits for a connection, or for a missing night to be
    /// settled, for a day and a half at most.
    private func sayWhatOnlyThisDeviceKnows(_ refreshIdentity: RecoveryEnergyRefreshOrchestration.Identity,
                                            through caughtUpThrough: Date?) async -> Bool {
        guard document.mayAnswer, let last = document.lastSnapshotUpload else { return true }
        let nightsShown = document.standInNightIDs ?? []
        var isSaid = false
        if let caughtUpThrough {
            if document.sleepRecoveryEnabled { _ = await refreshHealthKit() }
            isSaid = await finalizePendingWorkoutXP(refreshIdentity: refreshIdentity,
                passiveRecoveryThrough: caughtUpThrough, startedBefore: last.uploadedAt)
        }
        guard permitsWork, !refreshIdentityHasDrifted(refreshIdentity),
              isSaid || now().timeIntervalSince(last.uploadedAt) >= RecoveryEnergyKeeping.longSilence else { return false }
        // The new keeper's figure lacks a night that was counted only now, to
        // answer with. Leaving it in would list 24 points and take them back.
        let candidate = document.forgettingStandIns(besides: nightsShown)
        return candidate == document ? true : (try? await commit(candidate)) != nil
    }

    /// A device that follows answers no questions about workouts, but still
    /// notices when one has been settled, so that its XP is read again.
    private func noticeSettledWorkouts() async {
        guard document.isFollowing, let configuration = settings.configuration else { return }
        let scope = currentScope
        guard let page = try? await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key,
                                                    transport: apiTransport).recoveryEnergyXPChallenges(),
              (try? page.validated()) != nil, permitsWork, activeScope == scope, currentScope == scope else { return }
        if refreshOrchestration.observeXPChallengeWorkoutIDs(Set(page.challenges.map(\.workoutID))) {
            signalXPHistoryRefresh()
        }
    }

    /// When the newest night Health on this device holds, and the reading
    /// lacks, ended. Only looked at: the device that keeps the Energy counts it.
    private func freshNight(besides reading: RecoveryEnergyReadingPayload.Reading, at instant: Date) async -> Date? {
        guard document.sleepRecoveryEnabled else { return nil }
        let since = min(reading.asOf.addingTimeInterval(-RecoveryEnergyCarryOver.healthReadsBefore),
                        instant.addingTimeInterval(-RecoveryEnergyRefreshOrchestration.sleepEvidenceMaximumAge))
        let samples = (try? await readSleep(nil, since))?.addedSamples ?? []
        followedSleepIsReadable = samples.contains { $0.value == .asleep }
        return RecoveryEnergyCarryOver.freshNight(samples: samples, reading: reading,
            sleepKnownThrough: document.sleepKnownThrough(reading), now: instant)
    }

    /// A claim lasts one refresh. Until the server accepts it this device goes
    /// on showing what the keeper says, and the next refresh judges it afresh.
    /// False only if that could not be saved.
    private func withdrawClaim() async -> Bool {
        guard document.carriedStart?.standing == .claiming else { return true }
        return (try? await commit(document.followingAgain())) != nil
    }

    private func carryOn(from reading: RecoveryEnergyReadingPayload.Reading,
                         as standing: RecoveryEnergyCarriedStart.Standing, holdsFreshNight: Bool,
                         using client: SkillsAPIClient) async throws {
        var schedule = document.schedule
        // A device new to the account has not read the rules history yet, and
        // under the first rules a figure below zero would be refused.
        if document.rulesSchedule == nil || schedule.rules(at: reading.asOf).schemaVersion != reading.energyRulesVersion {
            let page = try await client.recoveryEnergyWorkoutDebits(after: reading.workoutCursor, limit: 1)
            schedule = page.energyRulesSchedule ?? schedule
        }
        try await commit(document.carriedOver(from: reading, standing: standing, holdsFreshNight: holdsFreshNight,
                                              schedule: schedule, timeZone: timeZone()))
    }

    /// Sends the reading that takes the Energy over. True once the server has
    /// agreed; until then nothing is answered on this device's word.
    private func takeOver() async -> Bool {
        let through = now()
        guard await materialisePassiveRecovery(through: through),
              let capture = snapshotCapture(asOf: through), capture.payload.continuesSnapshotID != nil else { return false }
        do {
            _ = try await SkillsAPIClient(baseURL: capture.url, readKey: capture.readKey, appWriteKey: capture.writeKey,
                                          transport: apiTransport).putRecoveryEnergySnapshot(capture.payload)
            guard acceptsSnapshotUpload(capture) else { return false }
            var candidate = document
            candidate.carriedStart?.standing = .keeping
            candidate.lastSnapshotUpload = capture.receipt
            try await persistence.save(candidate, scope: capture.scope)
            guard acceptsSnapshotUpload(capture) else { return false }
            document = candidate
            return true
        } catch {
            // Another device spoke first, or the answer was lost.
            return false
        }
    }

    private func snapshotCapture(asOf: Date) -> SnapshotUploadCapture? {
        guard permitsWork, activeScope == currentScope,
              let read = settings.configuration, let write = settings.writeConfiguration,
              read.url == write.url,
              document.activationAt <= asOf,
              document.events.allSatisfy({ $0.effectiveAt <= asOf }),
              let balance = try? document.replay().balance else { return nil }
        return SnapshotUploadCapture(scope: currentScope,
            configurationVersion: settings.configurationVersion, url: write.url,
            readKey: read.key, writeKey: write.key,
            payload: RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: balance,
                asOf: asOf, snapshotID: UUID().uuidString.lowercased(),
                timeZoneIdentifier: timeZone().identifier))
    }

    private func enqueueSnapshotUpload(asOf: Date) {
        let fields = RecoveryEnergySnapshotUploadPolicy.v3Fields(of: document)
        guard document.mayAnswer,
              RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: document.lastSnapshotUpload,
                storeInstanceID: document.storeInstanceID, revision: document.revision,
                now: asOf, passiveIsDurable: true, hasWriteConfiguration: true,
                costRevisionCursor: fields?.costRevisionCursor, sleepSource: fields?.sleepSource.rawValue),
              let capture = snapshotCapture(asOf: asOf) else { return }
        pendingSnapshotUpload = capture
        guard snapshotUploadTask == nil else { return }
        snapshotUploadTask = Task { @MainActor [weak self] in
            await self?.runSnapshotUploads()
        }
    }

    private func acceptsSnapshotUpload(_ capture: SnapshotUploadCapture) -> Bool {
        permitsWork && activeScope == capture.scope && currentScope == capture.scope
            && settings.configurationVersion == capture.configurationVersion
            && settings.configuration?.url == capture.url
            && settings.configuration?.key == capture.readKey
            && settings.writeConfiguration?.url == capture.url
            && settings.writeConfiguration?.key == capture.writeKey
            && document.storeInstanceID == capture.payload.storeInstanceID
            && document.revision >= capture.payload.ledgerRevision
            && !document.isFollowing
    }

    private func runSnapshotUploads() async {
        defer { snapshotUploadTask = nil }
        while let capture = pendingSnapshotUpload {
            pendingSnapshotUpload = nil
            guard acceptsSnapshotUpload(capture),
                  RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: document.lastSnapshotUpload,
                    storeInstanceID: capture.payload.storeInstanceID,
                    revision: capture.payload.ledgerRevision, now: capture.payload.asOf,
                    passiveIsDurable: true, hasWriteConfiguration: true,
                    costRevisionCursor: capture.payload.costRevisionCursor,
                    sleepSource: capture.payload.sleepSource?.rawValue) else { continue }
            do {
                _ = try await SkillsAPIClient(baseURL: capture.url, readKey: capture.readKey,
                    appWriteKey: capture.writeKey, transport: apiTransport)
                    .putRecoveryEnergySnapshot(capture.payload)
                guard acceptsSnapshotUpload(capture) else { continue }
                // Network work never owns the refresh lock. Only the durable
                // receipt merge joins serialized mutations, retaining newer
                // facts and acknowledging the captured revision alone.
                await acquireOperation()
                if acceptsSnapshotUpload(capture) {
                    var candidate = document
                    candidate.lastSnapshotUpload = capture.receipt
                    do {
                        try await persistence.save(candidate, scope: capture.scope)
                        if acceptsSnapshotUpload(capture) { document = candidate }
                    } catch { /* The next refresh retries without a receipt. */ }
                }
                releaseOperation()
            } catch { /* Snapshots are superseded; visible Energy stays usable. */ }
        }
    }

    private func switchScopeIfNeeded(force: Bool = false) async -> Bool {
        guard permitsWork else { return false }
        let scope = currentScope
        guard force || activeScope != scope else { return true }

        // Stop all durable writes until the requested scope has been loaded.
        // A transient protected-file read failure must never redirect new
        // server or HealthKit events into the previously active document.
        activeScope = nil
        sleepSettingIsLoaded = false
        followedSleepIsReadable = false
        // Nor may the last account's Energy be shown while this one's is asked for.
        deviceSnapshot = settings.recoveryEnergySnapshot
        followedAsOf = nil
        followedNightIsMissing = false
        sleepCountsElsewhere = false
        nightsAreMissing = false
        morning = nil
        do {
            let stored = try await persistence.load(scope: scope)
            guard permitsWork else { return false }
            // The connection may have changed meanwhile, and the reading asked
            // for next must be this account's.
            guard scope == currentScope else {
                refreshOrchestration.queue(.scopeDrift)
                return false
            }
            let opening = await openingReading(for: stored, scope: scope)
            guard permitsWork else { return false }
            if case .notYet = opening {
                // Nothing is saved, so the next refresh opens it again.
                errorMessage = "Your Energy will show once Ironroad reaches its server."
                return false
            }
            let sleepIsOn = await openingSleepSetting(for: stored, scope: scope)
            guard permitsWork else { return false }
            switch stored {
            case .loaded(let stored):
                document = stored
                errorMessage = nil
            case .missing:
                var replacement = RecoveryEnergyLocalDocument(activationAt: now())
                if sleepIsOn { replacement.turnSleepRecoveryOn() }
                try carry(opening, into: &replacement)
                try await persistence.save(replacement, scope: scope)
                document = replacement
                errorMessage = nil
            case .quarantined:
                var replacement = RecoveryEnergyLocalDocument(activationAt: now())
                if sleepIsOn { replacement.turnSleepRecoveryOn() }
                try carry(opening, into: &replacement)
                try await persistence.save(replacement, scope: scope)
                document = replacement
                errorMessage = replacement.carriedStart == nil
                    ? "Energy restarted at 100 because its saved data couldn't be read. The invalid file was preserved."
                    : "Energy's saved data couldn't be read, so it carries on from your last reading. The invalid file was preserved."
            }
            guard permitsWork else { return false }
            guard scope == currentScope else {
                refreshOrchestration.queue(.scopeDrift)
                return false
            }
            activeScope = scope

            let containsLegacyStageDescriptors = document.sleepSamplesByID
                .values.contains(where: \.requiresStageBackfill)
            let needsSleepSampleMigration = (document.sleepSampleModelVersion ?? 1)
                < RecoveryEnergyLocalDocument.currentSleepSampleModelVersion
                || document.sleepStageBackfillPending == nil
                || document.sleepAuthoritativeReadPending == nil
                || (containsLegacyStageDescriptors
                    && document.sleepStageBackfillPending != true)
            if needsSleepSampleMigration {
                var candidate = document
                candidate.sleepSampleModelVersion = RecoveryEnergyLocalDocument
                    .currentSleepSampleModelVersion
                candidate.sleepStageBackfillPending = containsLegacyStageDescriptors
                candidate.sleepAuthoritativeReadPending =
                    candidate.sleepAuthoritativeReadPending
                    ?? (
                        candidate.sleepRecoveryEnabled
                            && candidate.sleepSamplesByID.isEmpty
                            && candidate.events.contains(where: \.isDeepSleepBonus)
                    )
                // Existing anchored descriptors have already discarded Core,
                // Deep and REM identity. Preserve those samples and events as a
                // safe fallback, but force one complete read so matching UUIDs
                // can be enriched by the stage-aware adapter.
                if candidate.sleepStageBackfillPending == true
                    || candidate.sleepAuthoritativeReadPending == true {
                    candidate.healthKitAnchor = nil
                }
                try await commit(candidate)
            }

            if let outbox = document.xpAttestationOutboxByWorkoutID,
               outbox.values.contains(where: \.requiresPersistenceMigration) {
                var candidate = document
                candidate.xpAttestationOutboxByWorkoutID = try outbox.mapValues {
                    try $0.persisted()
                }
                // Legacy typed claims acquire one canonical body and reach
                // protected storage before any retry can begin.
                try await commit(candidate)
            }

            let resolvedState = Self.resolvedSleepState(
                for: document,
                healthDataAvailable: healthKit.isHealthDataAvailable
            )
            if document.sleepPresentationState != resolvedState {
                var candidate = document
                candidate.sleepPresentationState = resolvedState
                try await commit(candidate)
            }
        } catch {
            guard permitsWork else { return false }
            activeScope = nil
            errorMessage = "Energy couldn't open its protected local store."
            return false
        }
        guard permitsWork else { return false }
        sleepRecoveryEnabled = document.sleepRecoveryEnabled
        sleepSettingIsLoaded = true
        HealthKitSleepClient.openAccountHasSleepOn = document.sleepRecoveryEnabled
        if document.sleepRecoveryEnabled {
            await healthKit.startObserving()
        } else {
            await healthKit.stopObserving()
        }
        guard permitsWork else { return false }
        guard activeScope == currentScope else {
            activeScope = nil
            refreshOrchestration.queue(.scopeDrift)
            return false
        }
        publishCurrentDocument(at: now())
        return true
    }

    private enum OpeningReading {
        case startsHere
        case notYet
        case carriesOn(RecoveryEnergyReadingPayload.Reading, RecoveryEnergyRulesSchedule)
    }

    /// Where a device with no saved Energy begins. One that showed 100 before
    /// asking would have to take it back.
    private func openingReading(for stored: RecoveryEnergyPersistence.LoadResult, scope: String) async -> OpeningReading {
        if case .loaded = stored { return .startsHere }
        guard scope != RecoveryEnergyScopeIdentity.unconfigured, let configuration = settings.configuration else { return .startsHere }
        let client = SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key, transport: apiTransport)
        do {
            guard let reading = try await client.recoveryEnergyReading()?.reading else { return .startsHere }
            // A figure below zero means nothing without the rules history.
            let page = try await client.recoveryEnergyWorkoutDebits(after: reading.workoutCursor, limit: 1)
            return .carriesOn(reading, page.energyRulesSchedule ?? .v1Only)
        } catch {
            return .notYet
        }
    }

    private func carry(_ opening: OpeningReading, into document: inout RecoveryEnergyLocalDocument) throws {
        guard case .carriesOn(let reading, let schedule) = opening else { return }
        document = try document.carriedOver(from: reading, standing: .following, holdsFreshNight: false,
                                            schedule: schedule, timeZone: timeZone())
    }

    /// Which way sleep is set as this account's Energy opens. A valid file
    /// keeps its own setting; a new one starts from the player's last choice
    /// for this account, if iOS has asked for Health on this phone. Other
    /// accounts' files are read only when this one's is lost and the value
    /// earlier builds kept for the whole phone remains.
    private func openingSleepSetting(
        for stored: RecoveryEnergyPersistence.LoadResult, scope: String
    ) async -> Bool {
        var inFile: Bool?
        var anotherFileMayBeOn = false
        var healthWasAsked = false
        if case .loaded(let saved) = stored {
            inFile = saved.sleepRecoveryEnabled
        } else {
            let choices = SleepRecoverySettingPolicy(defaults: preferences)
            // With nothing saved as on, a new player's launch leaves Health alone.
            if choices.isOnForAnyAccount { healthWasAsked = await sleepAccessWasRequested() }
            if choices.phoneWideValue != nil {
                anotherFileMayBeOn = (try? await persistence.anotherFileHasSleepOn(besides: scope)) ?? true
            }
        }
        guard permitsWork else { return false }
        return SleepRecoverySettingPolicy.update(in: preferences) {
            $0.open(inFile: inFile, scope: scope, anotherFileMayBeOn: anotherFileMayBeOn,
                    healthWasAsked: healthWasAsked)
        }
    }

    /// Ticks the schedule owes that are not in the ledger yet: passive recovery
    /// plus, while Sleep recovery is off, standard nights.
    private func pendingPassiveEvents(through instant: Date) -> [RecoveryEnergyEvent] {
        document.pendingRecovery(through: instant, timeZone: timeZone())
    }

    private func materialisePassiveRecovery(through instant: Date) async -> Bool {
        let passiveEvents = pendingPassiveEvents(through: instant)
        guard !passiveEvents.isEmpty else { return true }

        do {
            var candidate = try document.crediting(passiveEvents)
            candidate.lastPassiveIntervalIndex = Self.legacyPassiveIndex(in: candidate)
            try await commit(candidate)
            return true
        } catch {
            errorMessage = "Passive Energy recovery couldn't be saved."
            return false
        }
    }

    /// Takes the server's rules history. Passive ticks from the first moment
    /// the old and new histories disagree were derived under the wrong rules,
    /// so they are withdrawn and rematerialised; every earlier fact stands.
    static func adopt(_ schedule: RecoveryEnergyRulesSchedule, into document: inout RecoveryEnergyLocalDocument) {
        guard let changedFrom = schedule.firstDifference(from: document.schedule) else { return }
        document.events.removeAll { $0.kind == .passiveRest && $0.effectiveAt >= changedFrom }
        document.rulesSchedule = schedule
        document.lastPassiveIntervalIndex = legacyPassiveIndex(in: document)
    }

    /// The v1 index watermark kept for older builds: the newest tick of the
    /// original activation-anchored v1 series.
    static func legacyPassiveIndex(in document: RecoveryEnergyLocalDocument) -> Int? {
        let prefix = "passive:v1:\(String(document.activationAt.timeIntervalSince1970.bitPattern, radix: 16)):"
        return document.events.compactMap { event in
            event.id.hasPrefix(prefix) ? Int(event.id.dropFirst(prefix.count)) : nil
        }.max()
    }

    private func refreshWorkoutDebits() async -> Bool {
        guard permitsWork, let configuration = settings.configuration else { return false }

        let scope = currentScope
        let version = settings.configurationVersion
        do {
            var hasMore = true
            while hasMore {
                guard permitsWork else { return false }
                let requestedCursor = document.workoutCursor
                let page = try await SkillsAPIClient(
                    baseURL: configuration.url,
                    readKey: configuration.key, transport: apiTransport
                ).recoveryEnergyWorkoutDebits(
                    after: requestedCursor,
                    limit: 50
                )
                guard permitsWork, activeScope == scope, currentScope == scope,
                      settings.configurationVersion == version else {
                    refreshOrchestration.queue(.scopeDrift)
                    return false
                }
                try page.validated(after: requestedCursor)

                var candidate = document
                if let schedule = page.energyRulesSchedule {
                    Self.adopt(schedule, into: &candidate)
                }
                for debit in page.debits {
                    guard let event = candidate.event(for: debit) else { continue }
                    candidate.events = try RecoveryEnergyLedger.inserting(
                        event,
                        into: candidate.events,
                        schedule: candidate.schedule
                    )
                    candidate.carriedStart?.workoutsSince[event.id] = debit.sequence
                }
                candidate.workoutCursor = page.nextCursor
                if candidate != document {
                    try await commit(candidate)
                }
                hasMore = page.hasMore
            }
            clearWorkoutReadError()
            return true
        } catch let error as SkillsAPIError {
            setWorkoutReadError(error.errorDescription)
            return false
        } catch {
            setWorkoutReadError("Workout Energy changes couldn't be refreshed. Your saved balance is unchanged.")
            return false
        }
    }

    /// Applies the server's re-priced workouts. A revision for a workout this
    /// ledger does not hold (before activation) is skipped but the cursor still
    /// moves past it; re-delivery is harmless because the cursor is durable.
    private func refreshWorkoutCostRevisions() async -> Bool {
        guard permitsWork, let configuration = settings.configuration else { return false }
        let scope = currentScope
        let version = settings.configurationVersion
        do {
            var hasMore = true
            while hasMore {
                guard permitsWork else { return false }
                let requestedCursor = document.costRevisionCursor ?? 0
                let page = try await SkillsAPIClient(
                    baseURL: configuration.url, readKey: configuration.key, transport: apiTransport
                ).recoveryEnergyWorkoutCostRevisions(after: requestedCursor, limit: 50)
                guard permitsWork, activeScope == scope, currentScope == scope,
                      settings.configurationVersion == version else {
                    refreshOrchestration.queue(.scopeDrift)
                    return false
                }
                var candidate = document
                for revision in page.revisions
                where candidate.events.contains(where: { $0.id == "workout:\(revision.workoutID)" }) {
                    candidate.events = try RecoveryEnergyLedger.revisingWorkoutCost(
                        workoutID: revision.workoutID, to: revision.cost,
                        formulaVersion: revision.formulaVersion,
                        in: candidate.events, schedule: candidate.schedule)
                }
                candidate.costRevisionCursor = page.nextCursor
                candidate.serverServesCostRevisions = true
                if candidate != document {
                    try await commit(candidate)
                }
                hasMore = page.hasMore
            }
            return true
        } catch let error as SkillsAPIError {
            // An older server has no such feed; its phone readings are never
            // gated on a cursor, so the ledger stays usable without it, and
            // readings keep the nine-key body it accepts.
            if error == .server(status: 404) { return true }
            setWorkoutReadError(error.errorDescription)
            return false
        } catch {
            setWorkoutReadError("Workout Energy corrections couldn't be applied. Your saved balance is unchanged.")
            return false
        }
    }

    private func refreshHealthKit() async -> Bool {
        guard permitsWork else { return false }
        guard document.sleepRecoveryEnabled else { return true }
        guard healthKit.isHealthDataAvailable else {
            var candidate = document
            candidate.sleepPresentationState = .unavailable
            do {
                try await commitIfChanged(candidate)
            } catch {
                errorMessage = "Apple Health state couldn't be saved. Existing Energy is unchanged."
                sleepState = .unavailable
            }
            return false
        }

        do {
            let changes = try await readSleep(document.healthKitAnchor, document.healthReadsFrom)
            let hasUsableAsleepAdditions = RecoveryEnergyRefreshOrchestration
                .hasUsableSleepEvidence(
                    samples: changes.addedSamples,
                    activationAt: document.healthReadsFrom
                )
            let isAuthoritativeFullSnapshot = document.healthKitAnchor == nil
                && hasUsableAsleepAdditions
            // Turning sleep on starts a full HealthKit read, which returns
            // nights already credited as standard nights while it was off.
            let reconciliation = document.reconcilingSleep(
                additions: changes.addedSamples,
                deletedSampleIDs: Set(changes.deletedSampleIDs),
                authoritativeFullSnapshot: isAuthoritativeFullSnapshot
            )
            let hasUsableAsleepCoverage = RecoveryEnergyRefreshOrchestration
                .hasUsableSleepEvidence(
                    samples: Array(reconciliation.sampleIndex.values),
                    activationAt: document.healthReadsFrom
                )

            var candidate = document
            let wasStageBackfillPending = document.sleepStageBackfillPending == true
            let wasAuthoritativeReadPending =
                document.sleepAuthoritativeReadPending == true
            let sleepReadDisposition = RecoveryEnergyRefreshOrchestration
                .authoritativeSleepReadDisposition(
                    authoritativeEvidencePending: wasStageBackfillPending
                        || wasAuthoritativeReadPending,
                    hasUsableAsleepCoverage: hasUsableAsleepCoverage
                )
            if sleepReadDisposition == .retryUnanchored {
                // Empty and awake-only reads cannot establish usable recovery
                // evidence. Do not consume the full-read cursor: a later sleep
                // sample must still be able to redeliver the complete snapshot
                // and enrich any legacy stage descriptors.
                candidate.healthKitAnchor = nil
            } else {
                candidate.healthKitAnchor = changes.anchorData
                    ?? candidate.healthKitAnchor
                if wasStageBackfillPending {
                    candidate.sleepStageBackfillPending = reconciliation.sampleIndex
                        .values.contains(where: \.requiresStageBackfill)
                    if candidate.sleepStageBackfillPending == true {
                        candidate.healthKitAnchor = nil
                    }
                }
                if wasAuthoritativeReadPending {
                    candidate.sleepAuthoritativeReadPending = false
                }
            }
            candidate.sleepSamplesByID = reconciliation.sampleIndex
            candidate.lastSleepRefreshFailed = false
            candidate.sleepPresentationState = Self.containsAsleepSample(
                reconciliation.sampleIndex
            )
                ? .active
                : .enabledNoData
            // Real nights count from the first recent one Health shows, even if
            // that morning's standard night is already in.
            if reconciliation.nights.contains(where: {
                now().timeIntervalSince($0.end) <= RecoveryEnergyRefreshOrchestration.sleepEvidenceMaximumAge
            }) || !reconciliation.upsertedEvents.isEmpty {
                if candidate.carriedStart == nil { candidate.hasSeenRealNight = true }
                candidate.carriedStart?.countsMeasuredSleep = true
            }
            candidate.events.removeAll { reconciliation.removedEventIDs.contains($0.id) }
            for event in reconciliation.upsertedEvents {
                candidate.events = try RecoveryEnergyLedger.upsertingSleepEvent(
                    event,
                    in: candidate.events,
                    schedule: candidate.schedule
                )
            }
            if document.countsRealNights {
                candidate = try candidate.settlingMissingNights(since: document, now: now(), timeZone: timeZone())
            }
            if candidate != document {
                try await commit(candidate)
            } else {
                publishCurrentDocument(at: now())
            }
            if errorMessage?.contains("sleep") == true
                || errorMessage?.contains("Health") == true {
                errorMessage = nil
            }
            return true
        } catch HealthKitSleepClientError.invalidSavedAnchor {
            // The anchor is only a cursor. Preserve known samples/events and
            // safely rebuild it from an initial anchored read.
            var candidate = document
            candidate.healthKitAnchor = nil
            candidate.sleepAuthoritativeReadPending = true
            candidate.lastSleepRefreshFailed = false
            candidate.sleepPresentationState = Self.containsAsleepSample(
                candidate.sleepSamplesByID
            )
                ? .active
                : .enabledNoData
            do {
                try await commit(candidate)
                return await refreshHealthKit()
            } catch {
                errorMessage = "Apple Health sleep couldn't be refreshed. Existing Energy is unchanged."
                return false
            }
        } catch {
            var candidate = document
            candidate.lastSleepRefreshFailed = true
            candidate.sleepPresentationState = .needsAttention
            try? await commit(candidate)
            errorMessage = "Apple Health sleep couldn't be refreshed. Existing Energy is unchanged."
            return false
        }
    }

    /// Completes the second phase of workout scoring using only a bounded,
    /// derived pre-workout balance. Raw HealthKit data never leaves this store.
    /// True unless an answer has to be sent again. `startedBefore` leaves out
    /// every later workout, and makes it false while an earlier one still
    /// waits for its nights to be settled.
    @discardableResult
    private func finalizePendingWorkoutXP(
        refreshIdentity: RecoveryEnergyRefreshOrchestration.Identity,
        passiveRecoveryThrough: Date,
        startedBefore: Date? = nil
    ) async -> Bool {
        let readConfiguration = settings.configuration
        let writeConfiguration = settings.writeConfiguration
        let URLsMatch = readConfiguration.map { read in
            writeConfiguration.map { $0.url == read.url } ?? false
        } ?? false
        let configurationDisposition = refreshOrchestration
            .xpConfigurationDisposition(
                refreshIdentity: refreshIdentity,
                activeScope: activeScope,
                currentScope: currentScope,
                currentConfigurationVersion: settings.configurationVersion,
                hasReadConfiguration: readConfiguration != nil,
                hasWriteConfiguration: writeConfiguration != nil,
                readAndWriteURLsMatch: URLsMatch
            )
        guard configurationDisposition == .proceed,
              let readConfiguration,
              let writeConfiguration else {
            // A stable missing write credential deliberately leaves the claim
            // for the server's neutral deadline. It must not busy-loop locally.
            return true
        }

        let client = SkillsAPIClient(
            baseURL: readConfiguration.url,
            readKey: readConfiguration.key,
            appWriteKey: writeConfiguration.key, transport: apiTransport
        )
        // Retry a bounded snapshot of durable requests before asking for new
        // work. A retryable failure stays queued but cannot prevent later
        // byte-stable requests from reaching the server.
        let queuedIDs = RecoveryEnergyXPOutboxPolicy.orderedWorkoutIDs(
            in: document.xpAttestationOutboxByWorkoutID ?? [:]
        )
        var encounteredSubmissionFailure = false
        var observedStaleClaim = false
        var observedFatalFailure = false
        existingOutbox: for workoutID in queuedIDs {
            do {
                switch try await submitPersistedXPAttestation(
                    workoutID: workoutID,
                    using: client
                ) {
                case .retryableFailure, .invalidRequest:
                    encounteredSubmissionFailure = true
                case .stale:
                    observedStaleClaim = true
                case .fatalFailure:
                    observedFatalFailure = true
                    break existingOutbox
                case .missing, .terminal, .pending, .terminalConflict:
                    continue
                }
            } catch {
                setXPError(
                    "Energy-adjusted XP couldn't update its protected retry queue. Base XP remains safely recorded."
                )
                return false
            }
        }
        if observedStaleClaim {
            // Drain the newer debit high-water in a complete refresh before
            // rebuilding any stale request that was just removed.
            refreshOrchestration.queue(.staleXPClaim)
            return false
        }
        guard !observedFatalFailure else { return true }

        // Applying a page removes it from the pending query. The shared budget
        // also bounds a continuously advancing debit/challenge race.
        var pageBudget = RecoveryEnergyXPChallengePageBudget()
        while pageBudget.beginAttempt() {
            do {
                let page = try await client.recoveryEnergyXPChallenges()
                try page.validated()
                guard !refreshIdentityHasDrifted(refreshIdentity) else {
                    return false
                }
                let challengeWorkoutIDs = Set(page.challenges.map(\.workoutID))
                guard !page.challenges.isEmpty else {
                    // A timeout can make the set disappear without a PUT
                    // response reaching this phone. The empty pending set is
                    // authoritative, so retire every exact body durably before
                    // publishing the corresponding history invalidation.
                    var candidate = document
                    var outbox = candidate.xpAttestationOutboxByWorkoutID ?? [:]
                    if RecoveryEnergyXPOutboxPolicy
                        .clearAfterAuthoritativeEmptyChallengeSet(
                            challengeWorkoutIDs: challengeWorkoutIDs,
                            outbox: &outbox
                        ) {
                        candidate.xpAttestationOutboxByWorkoutID = outbox
                        try await commit(candidate)
                    }
                    if refreshOrchestration.observeXPChallengeWorkoutIDs(
                        challengeWorkoutIDs
                    ) {
                        signalXPHistoryRefresh()
                    }
                    clearXPError()
                    return true
                }
                if refreshOrchestration.observeXPChallengeWorkoutIDs(
                    challengeWorkoutIDs
                ) {
                    signalXPHistoryRefresh()
                }

                let requiredCursor = page.challenges
                    .map(\.requiredDebitCursor)
                    .max() ?? document.workoutCursor
                switch RecoveryEnergyRefreshOrchestration
                    .challengeCursorDisposition(
                        localCursor: document.workoutCursor,
                        requiredCursor: requiredCursor
                    ) {
                case .drainWorkoutDebits:
                    guard await refreshWorkoutDebits() else { return false }
                    guard !refreshIdentityHasDrifted(refreshIdentity) else {
                        return false
                    }
                    switch RecoveryEnergyRefreshOrchestration
                        .challengeCursorDisposition(
                            localCursor: document.workoutCursor,
                            requiredCursor: requiredCursor
                        ) {
                    case .finalize:
                        break
                    case .refetchChallenges:
                        // A newer debit arrived after the challenge snapshot.
                        // Re-read both challenge and high-water atomically.
                        continue
                    case .drainWorkoutDebits:
                        setXPError(
                            "Energy-adjusted XP is waiting for the complete workout history. Base XP remains safely recorded."
                        )
                        return false
                    }
                case .refetchChallenges:
                    continue
                case .finalize:
                    break
                }

                var finalizedAny = false
                var awaitsNights = false
                var pageObservedStaleClaim = false
                for challenge in page.challenges {
                    if let startedBefore, challenge.startedAt.map({ $0 >= startedBefore }) ?? true { continue }
                    // An existing request may already be committed remotely.
                    // It is retried only by the bounded queue snapshot above;
                    // a newer challenge response must never replace its bytes.
                    guard document.xpAttestationOutboxByWorkoutID?[
                        challenge.workoutID
                    ] == nil else { continue }
                    // Incomplete HealthKit/ledger evidence must keep the
                    // challenge open for a later retry. The server owns the
                    // neutral deadline; the phone never closes a potential
                    // Fresh-legs award merely because one refresh failed.
                    guard let attestation = try makeXPAttestation(
                        for: challenge,
                        passiveRecoveryThrough: passiveRecoveryThrough
                    ) else {
                        if startedBefore != nil, let startedAt = challenge.startedAt,
                           document.awaitsNights(before: startedAt, now: now()) { awaitsNights = true }
                        continue
                    }
                    let queuedRequest = try RecoveryEnergyXPOutboxRequest(
                        attestation: attestation
                    )
                    var candidate = document
                    var outbox = candidate.xpAttestationOutboxByWorkoutID ?? [:]
                    guard RecoveryEnergyXPOutboxPolicy.insertIfAbsent(
                        queuedRequest,
                        workoutID: challenge.workoutID,
                        into: &outbox
                    ) else { continue }
                    candidate.xpAttestationOutboxByWorkoutID = outbox
                    // The exact claim reaches durable protected storage before
                    // URLSession is allowed to begin the mutating request.
                    try await commit(candidate)
                    switch try await submitPersistedXPAttestation(
                        workoutID: challenge.workoutID,
                        using: client
                    ) {
                    case .terminal, .terminalConflict:
                        finalizedAny = true
                    case .retryableFailure, .invalidRequest:
                        encounteredSubmissionFailure = true
                    case .stale:
                        pageObservedStaleClaim = true
                    case .fatalFailure:
                        return true
                    case .missing, .pending:
                        break
                    }
                }
                if pageObservedStaleClaim {
                    refreshOrchestration.queue(.staleXPClaim)
                    return false
                }
                if !encounteredSubmissionFailure {
                    clearXPError()
                }
                // If every challenge is waiting on authoritative evidence,
                // another identical GET in this refresh cannot make progress.
                guard finalizedAny else { return !encounteredSubmissionFailure && !awaitsNights }
            } catch SkillsAPIError.stale {
                // A debit arrived between the challenge read and the server's
                // transaction. Re-enter the full refresh loop and drain the
                // new cursor before retrying; a stale balance is never used.
                refreshOrchestration.queue(.staleXPClaim)
                return false
            } catch let error as SkillsAPIError {
                setXPError(
                    "Energy-adjusted XP couldn't synchronize: \(error.errorDescription ?? "unknown server error")."
                )
                return false
            } catch {
                setXPError(
                    "Energy-adjusted XP couldn't be finalized yet. Base XP remains safe and a refresh will retry it."
                )
                return false
            }
        }
        setXPError(
            "Energy-adjusted XP couldn't synchronize after several moving updates. Base XP remains safe and a later refresh will retry it."
        )
        return false
    }

    /// Submits the exact durable body. Retryable failures and defensive pending
    /// responses retain it; only terminal or permanently invalid states remove it.
    private func submitPersistedXPAttestation(
        workoutID: String,
        using client: SkillsAPIClient
    ) async throws -> XPSubmissionDisposition {
        guard permitsWork else { throw CancellationError() }
        guard let queuedRequest = document.xpAttestationOutboxByWorkoutID?[workoutID]
        else { return .missing }

        let outcome: RecoveryEnergyXPOutcomePayload
        do {
            outcome = try await client.applyRecoveryEnergyXP(queuedRequest)
            guard permitsWork else { throw CancellationError() }
        } catch let error as SkillsAPIError {
            guard permitsWork else { throw CancellationError() }
            switch error {
            case .stale:
                // This exact claim cannot become current. Remove it only after
                // that removal is durable, then rebuild after draining debits.
                try await removeXPAttestationFromOutbox(workoutID: workoutID)
                return .stale
            case .conflict:
                // The server already has a different terminal fingerprint.
                // History, not a rewritten local request, is authoritative.
                try await removeXPAttestationFromOutbox(workoutID: workoutID)
                signalXPHistoryRefresh()
                return .terminalConflict
            case .invalidRequest:
                try await removeXPAttestationFromOutbox(workoutID: workoutID)
                setXPError(
                    "Energy-adjusted XP rejected an invalid local claim. Base XP remains safely recorded."
                )
                return .invalidRequest
            case .server, .transport, .malformedResponse, .replayMismatch, .fightRetired, .diariesDisabled:
                // Includes a rolling-deploy/terminal-race 404. Neither fight
                // case, nor diaries being switched off, is reachable from
                // this route; treat them the same as any other opaque
                // failure. Keep the exact body and continue through the
                // bounded queue.
                setXPError(
                    "Energy-adjusted XP retry is still pending: \(error.errorDescription ?? "temporary server error")"
                )
                return .retryableFailure
            case .notConfigured, .writeNotConfigured, .unauthorised:
                setXPError(
                    "Energy-adjusted XP couldn't authenticate: \(error.errorDescription ?? "check Settings")"
                )
                return .fatalFailure
            }
        }
        guard outcome.status != .pending else { return .pending }

        try await removeXPAttestationFromOutbox(workoutID: workoutID)
        signalXPHistoryRefresh(outcome: outcome)
        return .terminal
    }

    private func removeXPAttestationFromOutbox(
        workoutID: String
    ) async throws {
        guard document.xpAttestationOutboxByWorkoutID?[workoutID] != nil else {
            return
        }
        var candidate = document
        var outbox = candidate.xpAttestationOutboxByWorkoutID ?? [:]
        outbox.removeValue(forKey: workoutID)
        candidate.xpAttestationOutboxByWorkoutID = outbox
        try await commit(candidate)
    }

    private func signalXPHistoryRefresh(
        outcome: RecoveryEnergyXPOutcomePayload? = nil
    ) {
        if let outcome {
            lastXPFinalization = outcome
        }
        xpFinalizationRevision &+= 1
    }

    /// Remembered word for word, because a refusal or a lost signal does not say
    /// what was being read. The next read that works takes back this and nothing else.
    private func setWorkoutReadError(_ message: String?) {
        workoutReadError = message
        errorMessage = message
    }

    private func clearWorkoutReadError() {
        if workoutReadError != nil, errorMessage == workoutReadError { errorMessage = nil }
        workoutReadError = nil
    }

    private func setXPError(_ message: String) {
        errorMessage = message
    }

    private func clearXPError() {
        guard errorMessage?.hasPrefix("Energy-adjusted XP") == true else {
            return
        }
        errorMessage = nil
    }

    private func makeXPAttestation(
        for challenge: RecoveryEnergyXPChallengePayload,
        passiveRecoveryThrough: Date
    ) throws -> RecoveryEnergyXPAttestationPayload? {
        let targetIsPresent = document.events.contains {
            $0.id == "workout:\(challenge.workoutID)"
        }
        guard targetIsPresent, document.mayAnswer,
              let startedAt = challenge.startedAt,
              startedAt >= document.activationAt,
              let energyRules = RecoveryEnergyRules.supported(
            schemaVersion: challenge.energyRulesVersion
        ), RecoveryEnergyXPRules.supported(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion
        ) != nil else {
            return nil
        }
        let hasFreshSleep = RecoveryEnergyRefreshOrchestration
            .hasCompleteSleepEvidence(
                sleepRecoveryEnabled: document.countsRealNights,
                lastRefreshFailed: document.lastSleepRefreshFailed,
                stageBackfillPending: document.sleepStageBackfillPending == true,
                authoritativeReadPending:
                    document.sleepAuthoritativeReadPending == true,
                samples: document.sleepSamplesByID.values.filter { $0.end <= startedAt },
                activationAt: document.healthReadsFrom,
                workoutStartedAt: startedAt
            )
        let sleepEvidenceIsComplete = document.nightsAreSettled(before: startedAt, isFresh: hasFreshSleep,
                                                                now: now(), timeZone: timeZone())
        // The challenge names the rules in force at the workout's start; a
        // phone whose schedule disagrees has not seen the switch yet and
        // waits for the next debit page rather than attesting under the wrong era.
        let passiveEvidenceIsComplete = document.schedule.rules(at: startedAt) == energyRules
            && RecoveryEnergyRefreshOrchestration.hasCompletePassiveEvidence(
                activationAt: document.activationAt,
                passiveAnchor: document.passiveAnchor,
                schedule: document.schedule,
                events: document.events,
                workoutStartedAt: startedAt,
                materializedThrough: passiveRecoveryThrough
            )
        let assumedNightsAreComplete = document.pendingAssumedNights(through: startedAt, timeZone: timeZone()).isEmpty
        guard sleepEvidenceIsComplete, passiveEvidenceIsComplete, assumedNightsAreComplete else {
            return nil
        }
        let balance = try RecoveryEnergyLedger.replayImmediatelyBeforeWorkout(
            startedAt: startedAt,
            excludingWorkoutID: challenge.workoutID,
            events: document.events(asOf: startedAt),
            schedule: document.schedule,
            startingBalance: document.carriedStart?.balance
        ).balance

        let attestation = RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion,
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: balance,
            energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: document.storeInstanceID,
            ledgerRevision: document.revision,
            workoutCursor: document.workoutCursor,
            computedAt: now(),
            evidenceStatus: .complete
        )
        return try attestation.validated()
    }

    private func handleHealthKitChange() async {
        guard permitsWork, document.sleepRecoveryEnabled else { return }
        // Enter through the same serialized refresh path as foreground and
        // pull-to-refresh work. An observer callback can arrive while a server
        // scope or file write is suspended.
        await refresh()
    }

    private func refreshIdentityHasDrifted(
        _ refreshIdentity: RecoveryEnergyRefreshOrchestration.Identity
    ) -> Bool {
        guard permitsWork else { return true }
        return refreshOrchestration.queueIfIdentityDrifted(
            refreshIdentity: refreshIdentity,
            activeScope: activeScope,
            currentScope: currentScope,
            currentConfigurationVersion: settings.configurationVersion
        )
    }

    private func commit(_ candidate: RecoveryEnergyLocalDocument) async throws {
        guard permitsWork else { throw CancellationError() }
        guard let activeScope,
              activeScope == currentScope else {
            refreshOrchestration.queue(.scopeDrift)
            throw RecoveryEnergyPersistenceError.inactiveScope
        }
        var candidate = candidate
        candidate.revision = document.revision &+ 1
        _ = try candidate.validated()
        // The complete document is durably replaced before published state or
        // the feed cursor moves in memory.
        try await persistence.save(candidate, scope: activeScope)
        guard permitsWork else { throw CancellationError() }
        document = candidate
        sleepRecoveryEnabled = candidate.sleepRecoveryEnabled
        publishCurrentDocument(at: now())
    }

    private func commitIfChanged(
        _ candidate: RecoveryEnergyLocalDocument
    ) async throws {
        if candidate != document {
            try await commit(candidate)
        } else {
            publishCurrentDocument(at: now())
        }
    }

    private func publishCurrentDocument(at instant: Date) {
        // The connection may have changed while this account's file was open.
        guard permitsWork, activeScope == currentScope else { return }
        let snapshot: RecoveryEnergySnapshot
        do {
            snapshot = try document.replay()
        } catch {
            snapshot = RecoveryEnergySnapshot(
                balance: 100,
                band: .energized,
                entries: []
            )
            errorMessage = "Energy history couldn't be reconciled."
        }

        sleepState = document.sleepPresentationState
        let snapshotDate = deviceSnapshot.storeInstanceID == document.storeInstanceID
            && deviceSnapshot.revision == document.revision
            ? deviceSnapshot.refreshedAt
            : instant
        sleepCountsElsewhere = document.isFollowing && document.carriedStart?.sleepSource == .measured
        let replica = RecoveryEnergyDeviceSnapshot(
            storeInstanceID: document.storeInstanceID,
            revision: document.revision,
            balance: snapshot.balance,
            band: snapshot.band,
            entries: snapshot.entries,
            sleepState: sleepState,
            refreshedAt: snapshotDate,
            sleepCountsElsewhere: sleepCountsElsewhere,
            usualNight: MorningEnergyMoment.usualNight(in: snapshot.entries, timeZone: timeZone())
        )
        deviceSnapshot = replica
        nightsAreMissing = document.nightsAreMissing(at: instant)
        followedAsOf = document.isFollowing ? document.carriedStart?.confirmedAt : nil
        followedNightIsMissing = document.followedNightIsMissing(at: instant, timeZone: timeZone())
        settings.publishRecoveryEnergySnapshot(replica)
    }

    private func synchronizeSleepPresentationState() async -> Bool {
        let resolvedState = Self.resolvedSleepState(
            for: document,
            healthDataAvailable: healthKit.isHealthDataAvailable,
            seesSleep: followedSleepIsReadable
        )
        guard document.sleepPresentationState != resolvedState else {
            return true
        }
        var candidate = document
        candidate.sleepPresentationState = resolvedState
        do {
            try await commit(candidate)
            return true
        } catch {
            errorMessage = "Apple Health state couldn't be saved. Existing Energy is unchanged."
            return false
        }
    }

    private static func resolvedSleepState(
        for document: RecoveryEnergyLocalDocument,
        healthDataAvailable: Bool,
        seesSleep: Bool = false
    ) -> SleepRecoveryConnectionState {
        guard healthDataAvailable else { return .unavailable }
        guard document.sleepRecoveryEnabled else {
            return document.sleepPresentationState == .needsAttention
                ? .needsAttention
                : .notEnabled
        }
        if document.lastSleepRefreshFailed { return .needsAttention }
        return containsAsleepSample(document.sleepSamplesByID) || (document.isFollowing && seesSleep)
            ? .active
            : .enabledNoData
    }

    private static func containsAsleepSample(
        _ samplesByID: [String: SleepRecoverySample]
    ) -> Bool {
        samplesByID.values.contains { $0.value == .asleep }
    }

    private var currentScope: String {
        settings.accountScope
    }

    private func acquireOperation() async {
        if !operationIsLocked {
            operationIsLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            operationWaiters.append(continuation)
        }
    }

    private func releaseOperation() {
        guard !operationWaiters.isEmpty else {
            operationIsLocked = false
            return
        }
        operationWaiters.removeFirst().resume()
    }
}

#if DEBUG
    extension RecoveryEnergyStore {
        /// Presentation-only construction path. It deliberately does not start
        /// persistence, networking, HealthKit, or WatchConnectivity work.
        static func preview(
            snapshot: RecoveryEnergyDeviceSnapshot,
            errorMessage: String? = nil
        ) -> RecoveryEnergyStore {
            let settings = ConnectionSettings.preview(snapshot: snapshot)
            let store = RecoveryEnergyStore(
                settings: settings,
                now: { RecoveryEnergyPreviewFixtures.now }
            )
            store.sleepRecoveryEnabled = switch snapshot.sleepState {
            case .active, .enabledNoData, .needsAttention: true
            case .notEnabled, .unavailable: false
            }
            store.sleepSettingIsLoaded = true
            store.sleepState = snapshot.sleepState
            store.errorMessage = errorMessage
            return store
        }

        /// A morning to look at, in an app that reads nothing.
        func review(_ morning: MorningEnergyMoment?) { self.morning = morning }
    }
#endif
