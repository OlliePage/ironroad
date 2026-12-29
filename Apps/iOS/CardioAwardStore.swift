import Combine
import IronroadCore
import Foundation
import UIKit

/// Turns workouts recorded in Apple Health into derived awards on the
/// server: reads them through `CardioHealthReading`, scores each on this
/// phone with `CardioWorkoutScoring`, queues the exact request bytes in a
/// protected local outbox, and submits them with the app-write key.
///
/// The shape follows `RecoveryEnergyStore` deliberately — one serialized
/// refresh loop, a scope per server connection, durable commits before any
/// mutating request — because that is the store whose failure modes have
/// already been found on a real phone. Raw heart-rate samples live only in
/// `freshWorkoutsByID` for the duration of a scoring pass; nothing raw is
/// written to disk or sent anywhere.
@MainActor
final class CardioAwardStore: ObservableObject {
    struct Constants: Sendable, Equatable {
        /// Workouts recorded this many days before the connection was
        /// enabled are read and scored too, so switching the feature on
        /// after a week of riding does not throw the week away.
        /// **Assumption A5:** a fortnight, the same window decision 7 gives
        /// the Hevy backfill; every recorded workout in it scores, not only
        /// the most recent, because each is a real session the server can
        /// take idempotently.
        var lookbackDays: Double
        /// A workout whose heart-rate series or energy figure has not
        /// arrived keeps being retried until this long after it ended, then
        /// is skipped with a note.
        var evidenceDeadlineHours: Double
        /// How long the cached body mass and maximum heart rate are trusted
        /// before they are read again.
        var inputMaximumAgeHours: Double
        /// The lowest trailing-year maximum heart rate that is believed. A
        /// phone whose only heart-rate history is a few resting readings
        /// would otherwise put a warm-up in band five. **Assumption:** 100.
        var minimumBelievableMaximumHeartRate: Double
        /// How many days of Health's daily resting rates the median is
        /// taken over. **Assumption:** a fortnight, long enough to ride out
        /// a poor night and short enough to follow a change in fitness.
        var restingHeartRateWindowDays: Int
        /// The resting rates believed from Health. Outside this the figure
        /// is treated as absent and the version's assumption is used
        /// instead. **Assumption:** 30 to 120.
        var believableRestingHeartRateRange: ClosedRange<Double>
        var maximumSubmissionsPerPass: Int
        /// Whether Health reaches this device over iCloud, as it does an iPad,
        /// so a workout can arrive long before its heart rate.
        var readsHealthOverSync: Bool

        init(
            lookbackDays: Double = 14,
            evidenceDeadlineHours: Double = 24,
            inputMaximumAgeHours: Double = 24,
            minimumBelievableMaximumHeartRate: Double = 100,
            restingHeartRateWindowDays: Int = 14,
            believableRestingHeartRateRange: ClosedRange<Double> = 30...120,
            maximumSubmissionsPerPass: Int = 20,
            readsHealthOverSync: Bool = false
        ) {
            self.lookbackDays = lookbackDays
            self.evidenceDeadlineHours = evidenceDeadlineHours
            self.inputMaximumAgeHours = inputMaximumAgeHours
            self.minimumBelievableMaximumHeartRate = minimumBelievableMaximumHeartRate
            self.restingHeartRateWindowDays = restingHeartRateWindowDays
            self.believableRestingHeartRateRange = believableRestingHeartRateRange
            self.maximumSubmissionsPerPass = maximumSubmissionsPerPass
            self.readsHealthOverSync = readsHealthOverSync
        }

        static let `default` = Constants()
        @MainActor static var forThisDevice: Constants {
            Constants(readsHealthOverSync: DeviceWords.kind == "iPad")
        }
    }

    typealias BodyMassReader = @Sendable (_ baseURL: URL, _ readKey: String) async throws -> Double?
    typealias AwardSubmitter = @Sendable (
        _ baseURL: URL, _ readKey: String, _ appWriteKey: String, _ body: Data
    ) async throws -> DerivedAwardReceiptPayload
    /// Stage 3: `POST /activities/health`'s submitter, the same shape as
    /// `AwardSubmitter` beside it.
    typealias HealthActivitySubmitter = @Sendable (
        _ baseURL: URL, _ readKey: String, _ appWriteKey: String, _ body: Data
    ) async throws -> HealthActivityReceiptPayload

    @Published private(set) var enabled = false
    @Published private(set) var state: CardioAwardConnectionState = .notEnabled
    @Published private(set) var errorMessage: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var recordedAwardCount = 0
    @Published private(set) var lastRecordedAward: CardioAwardRecordedSummary?
    /// Workouts read from Health that have not yet been recorded by the
    /// server: waiting for evidence, or queued for submission.
    @Published private(set) var pendingWorkoutCount = 0
    /// The denominator every band is measured against, and where it came
    /// from, so the Settings page can show them beside the toggle.
    @Published private(set) var maximumHeartRate: Double?
    @Published private(set) var maximumHeartRateSource: CardioMaximumHeartRateSource?
    /// The resting rate the reserve scale measures from, and where it came
    /// from, for the same page.
    @Published private(set) var restingHeartRate: Double?
    @Published private(set) var restingHeartRateSource: CardioRestingHeartRateSource?
    /// Increments each time the server records an award, so the shell can
    /// refresh skills and the Adventure Log exactly as it does after an
    /// Energy finalisation.
    @Published private(set) var awardRevision = 0
    /// Nothing here says what this player lets Apple Health count: the app was
    /// put back, or this is another iPhone. All four switches are off then, and
    /// outings, sittings, nights and weigh-ins would go uncounted in silence.
    @Published private(set) var asksAboutHealth = false

    private let settings: ConnectionSettings
    private let persistence: CardioAwardPersistence
    private let healthKit: any CardioHealthReading
    private let readBodyMass: BodyMassReader
    private let submitAward: AwardSubmitter
    private let submitHealthActivity: HealthActivitySubmitter
    private let now: @Sendable () -> Date
    private let permitsRefresh: @MainActor () -> Bool
    private let constants: Constants
    /// Stage 3: the activity path (`ActivityScoring`, `POST
    /// /activities/health`) runs only when `version.activity != nil`, as it
    /// is for `ScoringVersion.current` since stage 5's switch-on;
    /// `queuedLegacyAwardStillSendsIdenticalBytesAfterUpgrade` pins that a
    /// legacy queued award is unaffected by this value.
    private let version: ScoringVersion
    private var isSuspended = false

    private var document: CardioAwardLocalDocument
    private var activeScope: String?
    private var hasStarted = false
    private var refreshQueued = false
    private var operationIsLocked = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []
    /// Workouts read this session, samples included, held only until they
    /// are scored or skipped. Never persisted.
    private var freshWorkoutsByID: [String: RecordedCardioWorkout] = [:]

    init(
        settings: ConnectionSettings,
        persistence: CardioAwardPersistence = CardioAwardPersistence(),
        healthKit: any CardioHealthReading = HealthKitWorkoutClient.shared,
        readBodyMass: BodyMassReader? = nil,
        submitAward: AwardSubmitter? = nil,
        submitHealthActivity: HealthActivitySubmitter? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        permitsRefresh: @escaping @MainActor () -> Bool = { true },
        constants: Constants = .forThisDevice,
        version: ScoringVersion = .current
    ) {
        self.settings = settings
        self.persistence = persistence
        self.healthKit = healthKit
        self.readBodyMass = readBodyMass ?? { url, key in
            try await BodyMassClient(baseURL: url, readKey: key).state().averageKilograms
        }
        self.submitAward = submitAward ?? { url, readKey, appWriteKey, body in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: appWriteKey)
                .submitDerivedAward(body: body)
        }
        self.submitHealthActivity = submitHealthActivity ?? { url, readKey, appWriteKey, body in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: appWriteKey)
                .submitHealthActivity(body: body, isRecordedHere: false)
        }
        self.now = now
        self.permitsRefresh = permitsRefresh
        self.constants = constants
        self.version = version
        document = CardioAwardLocalDocument(activationAt: now())

        healthKit.changeHandler = { [weak self] in
            await self?.handleHealthKitChange()
        }
    }

    struct RandomEventEvidence: Sendable {
        let workout: RecordedCardioWorkout
        let skill: Skill
        let awardID: String
    }

    /// Returns only the classification already durably scored for this account.
    /// Raw Health evidence is reread on demand and remains on this phone.
    func randomEventEvidence(since arrival: Date) async throws -> [RandomEventEvidence] {
        try await savedOutings(since: arrival) { record, workoutID in
            record.skill == .endurance && Self.acceptedClaimID(record, workoutID: workoutID) != nil
        } onItsWay: { $0.skill == .endurance }
            .map { RandomEventEvidence(workout: $0.workout, skill: .endurance, awardID: $0.awardID) }
    }

    /// The same for a visitor who asks for minutes of `skill`.
    func visitorSittings(of skill: Skill, since arrival: Date) async throws -> [RandomEventHealthProof.Sitting] {
        try await savedOutings(since: arrival) { record, _ in
            record.visitorSkill == skill && record.state == .recorded && record.visitorSkillPaid == true
        } onItsWay: { $0.visitorSkill == skill }
            .map { outing in
                .init(awardID: outing.awardID, skill: skill, start: outing.workout.start, end: outing.workout.end,
                      seconds: outing.workout.activeSeconds ?? outing.workout.duration)
            }
    }

    /// The outings since the arrival that are paid, or on their way and right
    /// all the same, read from Health again.
    private func savedOutings(
        since arrival: Date, paid: (CardioAwardWorkoutRecord, String) -> Bool,
        onItsWay: (CardioAwardWorkoutRecord) -> Bool
    ) async throws -> [(workout: RecordedCardioWorkout, awardID: String)] {
        guard permitsWork, document.enabled, activeScope == currentScope else { return [] }
        let scope = currentScope
        let records = document.workoutsByID.filter { workoutID, record in
            guard record.start >= arrival else { return false }
            if record.state == .queued || awaitsAnswer(record) { return onItsWay(record) }
            return paid(record, workoutID)
        }
        let workouts = try await healthKit.workouts(ids: Set(records.keys))
        guard permitsWork, activeScope == scope, currentScope == scope else { return [] }
        return workouts.compactMap { workout in
            guard let record = records[workout.id],
                  let awardID = RandomEventHealthProof.claimID(savedAwardID: record.awardID, workoutID: workout.id),
                  record.start == workout.start, record.end == workout.end else { return nil }
            return (workout, awardID)
        }
    }

    var acceptedRandomEventAwardIDs: Set<String> {
        guard permitsWork, activeScope == currentScope else { return [] }
        return Set(document.workoutsByID.compactMap { Self.acceptedClaimID($0.value, workoutID: $0.key) })
    }

    /// What the server has said of an outing claimed for a visitor who asks for minutes.
    func visitorStanding(of awardID: String) -> RandomEventHealthProof.Standing {
        let workoutID = String(awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count))
        guard permitsWork, activeScope == currentScope, let record = document.workoutsByID[workoutID],
              record.state == .recorded || record.state == .skipped,
              RandomEventHealthProof.claimID(savedAwardID: record.awardID, workoutID: workoutID) == awardID
        else { return .onItsWay }
        return record.state == .recorded && record.visitorSkillPaid == true ? .paid : .answeredWithoutPay
    }

    /// Whether the server has answered this claim's outing without paying it:
    /// refused it, held it with a different figure, or asked "Same activity?".
    /// Nothing is being checked for it then, though the last may yet be paid.
    func isRandomEventAwardUnpaid(_ awardID: String) -> Bool {
        let workoutID = String(awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count))
        guard permitsWork, activeScope == currentScope, let record = document.workoutsByID[workoutID],
              record.state == .recorded || record.state == .skipped,
              RandomEventHealthProof.claimID(savedAwardID: record.awardID, workoutID: workoutID) == awardID
        else { return false }
        return Self.acceptedClaimID(record, workoutID: workoutID) == nil
    }

    /// Whether the server holds this outing but has asked "Same activity?"
    /// first. Its request is kept until that is answered.
    private func awaitsAnswer(_ record: CardioAwardWorkoutRecord) -> Bool {
        record.state == .recorded && record.awardID.map { document.activityOutboxBySubmissionID[$0] != nil } == true
    }

    private static func acceptedClaimID(_ record: CardioAwardWorkoutRecord, workoutID: String) -> String? {
        RandomEventHealthProof.acceptedClaimID(
            savedAwardID: record.awardID, workoutID: workoutID, isRecorded: record.state == .recorded,
            accepted: record.randomEventAwardAccepted, note: record.note
        )
    }

    /// Retire a departing instance. A newly selected one constructs its own
    /// store; the old instance cannot revive if a late read completes.
    func suspend() { isSuspended = true }

    private var permitsWork: Bool {
        !isSuspended && permitsRefresh() && !Task.isCancelled
    }

    /// Nil until this account's saved choice has been read: not read yet is not "off".
    var settledChoice: Bool? {
        guard permitsWork, activeScope == currentScope else { return nil }
        return document.enabled
    }

    /// For reading Health on this player's behalf. `enabled` will not do: it is
    /// the last player's until this one's choice has been read.
    var isOnForThisPlayer: Bool { settledChoice == true }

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
            refreshQueued = true
            return
        }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        await runRefreshLoop()
    }

    /// The saved switch, without a store: `enabled` says off until a screen has
    /// started one, and the Watch can ask with no screen open. Nil: not known.
    static func savedSwitch(scope: String, persistence: CardioAwardPersistence = CardioAwardPersistence()) async -> Bool? {
        await persistence.savedSwitch(scope: scope)
    }

    func setEnabled(_ enabled: Bool) async {
        guard permitsWork else { return }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        guard await switchScopeIfNeeded() else { return }
        guard enabled != document.enabled else {
            if enabled { await runRefreshLoop() }
            return
        }

        if enabled {
            guard healthKit.isHealthDataAvailable else {
                var candidate = document
                candidate.presentationState = .unavailable
                try? await commitIfChanged(candidate)
                errorMessage = "Apple Health isn't available on this device."
                return
            }
            do {
                try await healthKit.requestReadAuthorization()
                var candidate = document
                candidate.enabled = true
                candidate.activationAt = now().addingTimeInterval(-constants.lookbackDays * 86_400)
                candidate.healthKitAnchor = nil
                candidate.lastRefreshFailed = false
                candidate.presentationState = .enabledNoData
                try await commit(candidate)
                HealthKitWorkoutClient.setEnabledPreference(true)
                await healthKit.startObserving()
                errorMessage = nil
                await runRefreshLoop()
            } catch {
                var candidate = document
                candidate.presentationState = .needsAttention
                try? await commitIfChanged(candidate)
                errorMessage = "Apple Health workouts couldn't be enabled."
            }
        } else {
            var candidate = document
            candidate.enabled = false
            candidate.healthKitAnchor = nil
            candidate.lastRefreshFailed = false
            candidate.presentationState = .notEnabled
            // Awaiting workouts are forgotten with the connection; recorded
            // and queued ones stand, exactly as the server's ledger does.
            candidate.workoutsByID = candidate.workoutsByID.filter { $0.value.state != .awaitingEvidence }
            do {
                try await commit(candidate)
                freshWorkoutsByID = [:]
                await healthKit.stopObserving()
                HealthKitWorkoutClient.setEnabledPreference(false)
                errorMessage = nil
            } catch {
                errorMessage = "Health workouts were disabled, but the local setting couldn't be saved."
            }
        }
    }

    /// The player has seen what Apple Health can count, whatever they chose.
    /// False when that could not be written down.
    func healthWasAsked() async -> Bool {
        guard permitsWork else { return false }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork, await switchScopeIfNeeded() else { return false }
        var candidate = document
        candidate.healthIsUnasked = nil
        do { try await commitIfChanged(candidate) } catch { return false }
        return true
    }

    /// A maximum heart rate set by hand, or nil to return to Health's
    /// figure. It applies to workouts scored from now on; awards the
    /// server already holds stand, as every recorded award does.
    func setMaximumHeartRateOverride(_ beatsPerMinute: Double?) async {
        guard permitsWork else { return }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        guard await switchScopeIfNeeded() else { return }
        if let beatsPerMinute {
            guard beatsPerMinute.isFinite,
                  CardioAwardLocalDocument.manualMaximumRange.contains(beatsPerMinute)
            else {
                errorMessage = "A maximum heart rate must be between 100 and 230."
                return
            }
        }
        var candidate = document
        candidate.maximumHeartRateOverride = beatsPerMinute
        // Lifting the override must not leave the manual figure in place
        // until the daily read comes round: forget when and where the figure
        // was last read so Health is asked again straight away.
        candidate.maximumHeartRateReadAt = nil
        if beatsPerMinute == nil {
            candidate.maximumHeartRateSource = nil
        }
        do {
            try await commitIfChanged(candidate)
            clearError(prefix: "A maximum heart rate")
            // Resolve now, not at the next scoring pass, so the page shows
            // the figure that will be used the moment it is set.
            _ = await resolveMaximumHeartRate(at: now())
            await runRefreshLoop()
        } catch {
            errorMessage = "The maximum heart rate couldn't be saved."
        }
    }

    /// A resting heart rate set by hand, or nil to return to Health's
    /// figure. Like the maximum, it applies to workouts scored from now on.
    func setRestingHeartRateOverride(_ beatsPerMinute: Double?) async {
        guard permitsWork else { return }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        guard await switchScopeIfNeeded() else { return }
        if let beatsPerMinute {
            guard beatsPerMinute.isFinite,
                  CardioAwardLocalDocument.manualRestingRange.contains(beatsPerMinute)
            else {
                errorMessage = "A resting heart rate must be between 30 and 100."
                return
            }
        }
        var candidate = document
        candidate.restingHeartRateOverride = beatsPerMinute
        candidate.restingHeartRateReadAt = nil
        if beatsPerMinute == nil {
            // A removed manual value is not a Health cache. If the read
            // below fails, use the labelled assumption instead of silently
            // continuing to score with the value the person just removed.
            candidate.restingHeartRate = nil
            candidate.restingHeartRateSource = nil
        }
        do {
            try await commitIfChanged(candidate)
            clearError(prefix: "A resting heart rate")
            _ = await resolveRestingHeartRate(at: now())
            await runRefreshLoop()
        } catch {
            errorMessage = "The resting heart rate couldn't be saved."
        }
    }

    // MARK: - The refresh pass

    private func runRefreshLoop() async {
        guard permitsWork else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshQueued = false
            await performRefresh()
        } while permitsWork && refreshQueued
    }

    private func performRefresh() async {
        guard permitsWork else { return }
        guard await switchScopeIfNeeded() else { return }
        guard permitsWork else { return }
        guard document.enabled else {
            publish()
            return
        }
        guard healthKit.isHealthDataAvailable else {
            var candidate = document
            candidate.presentationState = .unavailable
            try? await commitIfChanged(candidate)
            return
        }

        _ = await pullWorkouts()
        guard permitsWork else { return }
        await scorePendingWorkouts()
        guard permitsWork else { return }
        await submitOutbox()
        guard permitsWork else { return }

        var candidate = document
        candidate.presentationState = Self.resolvedState(for: candidate, healthDataAvailable: true)
        try? await commitIfChanged(candidate)
    }

    /// Read every workout the anchor has not yet delivered and remember it
    /// as awaiting evidence. The samples stay in memory only.
    private func pullWorkouts() async -> Bool {
        do {
            let changes = try await healthKit.workoutChanges(
                after: document.healthKitAnchor,
                since: document.activationAt
            )
            guard permitsWork else { return false }
            let instant = now()
            var candidate = document
            for workout in changes.addedWorkouts {
                guard workout.end >= candidate.activationAt else { continue }
                // Older history is still arriving, so the rates worked out from
                // what was here before it are read again rather than kept a day.
                if constants.readsHealthOverSync, let readAt = candidate.maximumHeartRateReadAt,
                   workout.end < readAt.addingTimeInterval(-86_400) {
                    if candidate.maximumHeartRateSource != .manual { candidate.maximumHeartRateReadAt = nil }
                    if candidate.restingHeartRateSource != .manual { candidate.restingHeartRateReadAt = nil }
                }
                // Stage 3: `HealthKitWorkoutClient.stub` now also admits a
                // workout of one of five types (yoga, Pilates, golf, tennis,
                // badminton) the legacy `CardioActivity` table maps to
                // nothing (`.other`), so its D6 `activityType` can be read.
                // Under a version with no activity rules neither path can
                // score it, so it must never even become a tracked,
                // eventually-skipped record: invisible, not "skipped".
                if workout.activity == .other, version.activity == nil { continue }
                if let existing = candidate.workoutsByID[workout.id],
                   existing.state != .awaitingEvidence {
                    // Already scored, queued or skipped: a re-read (an
                    // anchor reset, a Health re-sync) changes nothing.
                    continue
                }
                freshWorkoutsByID[workout.id] = workout
                let firstSeenAt = candidate.workoutsByID[workout.id]?.firstSeenAt ?? instant
                candidate.workoutsByID[workout.id] = CardioAwardWorkoutRecord(
                    state: .awaitingEvidence,
                    activity: workout.activity,
                    start: workout.start,
                    end: workout.end,
                    awardID: nil,
                    skill: nil,
                    xp: nil,
                    note: nil,
                    updatedAt: instant,
                    firstSeenAt: firstSeenAt
                )
            }
            for id in changes.deletedWorkoutIDs {
                // A recorded award stands: nothing is ever taken from
                // training that actually happened. Only an unscored one is
                // let go.
                guard var record = candidate.workoutsByID[id],
                      record.state == .awaitingEvidence else { continue }
                record.state = .skipped
                record.note = "Removed from Apple Health before it was scored."
                record.updatedAt = instant
                candidate.workoutsByID[id] = record
                freshWorkoutsByID.removeValue(forKey: id)
            }
            candidate.healthKitAnchor = changes.anchorData ?? candidate.healthKitAnchor
            candidate.lastRefreshFailed = false
            try await commitIfChanged(candidate)
            clearError(prefix: "Apple Health")
            return true
        } catch HealthKitWorkoutClientError.invalidSavedAnchor {
            // The anchor is only a cursor; rebuild it from a full read.
            // Recorded workouts are skipped by id on the way back in.
            var candidate = document
            candidate.healthKitAnchor = nil
            do {
                try await commit(candidate)
                return await pullWorkouts()
            } catch {
                setError("Apple Health workouts couldn't be read. Existing XP is unchanged.")
                return false
            }
        } catch {
            guard permitsWork else { return false }
            var candidate = document
            candidate.lastRefreshFailed = true
            candidate.presentationState = .needsAttention
            try? await commitIfChanged(candidate)
            setError("Apple Health workouts couldn't be read. Existing XP is unchanged.")
            return false
        }
    }

    /// Score every workout still awaiting evidence, queueing an exact
    /// request for each that can be scored. A refused activity due its second
    /// try goes with them.
    private func scorePendingWorkouts() async {
        let pendingIDs = document.workoutsByID
            .filter { $0.value.state == .awaitingEvidence || isDueSecondTry($0.value, workoutID: $0.key) }
            .keys
            .sorted()
        guard !pendingIDs.isEmpty else { return }
        let instant = now()

        let maximumHeartRate = await resolveMaximumHeartRate(at: instant)
        guard permitsWork else { return }
        let restingHeartRate = await resolveRestingHeartRate(at: instant)
        guard permitsWork else { return }
        let bodyMass = await resolveBodyMass(at: instant)
        guard permitsWork else { return }

        let missing = Set(pendingIDs.filter { freshWorkoutsByID[$0] == nil })
        if !missing.isEmpty {
            do {
                for workout in try await healthKit.workouts(ids: missing) {
                    freshWorkoutsByID[workout.id] = workout
                }
            } catch {
                setError("Apple Health workouts couldn't be read. Existing XP is unchanged.")
                return
            }
            guard permitsWork else { return }
        }

        // Without activity rules every workout is measured against the
        // maximum. With them only heart rate is, so the rest go ahead.
        let missingMaximum = "Apple Health has no heart-rate history or date of birth for Ironroad to read, so recorded workouts are waiting."
        if maximumHeartRate == nil, version.activity == nil {
            setError(missingMaximum)
            return
        }

        var candidate = document
        for id in pendingIDs {
            guard var record = candidate.workoutsByID[id] else { continue }
            guard let workout = freshWorkoutsByID[id] else {
                // Health no longer returns it. Give it the evidence deadline
                // like any other missing input, then let it go. A refused one
                // was let go before, and keeps its second try.
                if record.state != .skipped,
                   instant.timeIntervalSince(record.end) > constants.evidenceDeadlineHours * 3_600 {
                    record.state = .skipped
                    record.note = "No longer readable from Apple Health."
                    record.updatedAt = instant
                    candidate.workoutsByID[id] = record
                }
                continue
            }
            if record.state == .skipped {
                // A second try. The mark is saved with whatever comes of it,
                // so nothing is sent a third time.
                record.hadSecondTry = true
                guard HealthActivitySecondTry.wasRefusedForRounding(workout) else {
                    record.updatedAt = instant
                    candidate.workoutsByID[id] = record
                    freshWorkoutsByID.removeValue(forKey: id)
                    continue
                }
                record.state = .awaitingEvidence
            }
            do {
                // A resting rate at or above the maximum leaves no reserve;
                // the scorer would refuse it, so fall to the version's
                // assumption rather than skip the workout.
                let resting = maximumHeartRate.flatMap { maximum in
                    restingHeartRate.flatMap { $0 < maximum ? $0 : nil }
                }
                // Stage 3: the activity path is a single, global switch — it
                // never runs per workout type. On since stage 5, so this is
                // the path every new workout takes.
                if workout.activityType != nil, version.activity != nil {
                    switch try HealthActivityAdapter.outcome(
                        for: workout, maximumHeartRate: maximumHeartRate, restingHeartRate: resting,
                        version: version, now: instant,
                        firstSeenOverSyncAt: constants.readsHealthOverSync ? record.firstSeenAt : nil
                    ) {
                    case .submit(let submission, let activityScore):
                        let queued = try HealthActivityOutboxRequest(request: submission)
                        if candidate.activityOutboxBySubmissionID[submission.submissionID] == nil {
                            // Never replace queued bytes: a retry must be identical.
                            candidate.activityOutboxBySubmissionID[submission.submissionID] = queued
                        }
                        record.state = .queued
                        record.awardID = submission.submissionID
                        record.skill = activityScore.skillShares.max(by: { $0.value < $1.value })?.key
                        record.visitorSkill = RandomEventOuting.mainSkill(paying: activityScore.skillShares)
                        record.xp = activityScore.baseXP
                        record.note = nil
                        record.maximumHeartRate = maximumHeartRate
                        record.restingHeartRate = resting
                    case .waitForHeartRate:
                        // The copy in memory was read without its samples, so
                        // drop it: the next refresh reads Health again.
                        freshWorkoutsByID.removeValue(forKey: id)
                        record.note = "Waiting for heart-rate or energy data."
                        // Rates worked out before the readings came are read
                        // again with them, not kept for a day.
                        if constants.readsHealthOverSync {
                            if candidate.maximumHeartRateSource != .manual { candidate.maximumHeartRateReadAt = nil }
                            if candidate.restingHeartRateSource != .manual { candidate.restingHeartRateReadAt = nil }
                        }
                    case .needsMaximumHeartRate:
                        setError(missingMaximum)
                        continue
                    case .cannotBeScored:
                        // The same "wait, then let go" policy as the
                        // kilocalorie fallback's missing evidence: caught
                        // below.
                        throw CardioXP.Error.noEvidence
                    }
                } else {
                    guard let maximumHeartRate else {
                        setError(missingMaximum)
                        continue
                    }
                    let score = try CardioWorkoutScoring.score(
                        workout,
                        bodyMassKilograms: bodyMass,
                        maximumHeartRate: maximumHeartRate,
                        restingHeartRate: resting,
                        version: version
                    )
                    let award = try CardioWorkoutScoring.award(
                        for: workout,
                        bodyMassKilograms: bodyMass,
                        maximumHeartRate: maximumHeartRate,
                        restingHeartRate: resting,
                        version: version
                    )
                    _ = try DerivedAwards.validate(award, now: instant)
                    let queued = try CardioAwardOutboxRequest(request: award)
                    if candidate.outboxByAwardID[award.awardID] == nil {
                        // Never replace queued bytes: a retry must be identical.
                        candidate.outboxByAwardID[award.awardID] = queued
                    }
                    record.state = .queued
                    record.awardID = award.awardID
                    record.skill = award.skill
                    record.xp = award.xp
                    record.note = nil
                    record.points = score.award.mepTotal
                    record.scoredMinutes = score.scoredMinutes
                    record.medianIntensityPercent = score.medianIntensityPercent
                    record.maximumHeartRate = maximumHeartRate
                    record.bandMinutes = score.bandMinutes
                    record.intensityBasis = score.award.basis
                    record.restingHeartRate = score.restingHeartRate
                }
            } catch CardioXP.Error.noEvidence, CardioXP.Error.invalidBodyMass {
                if instant.timeIntervalSince(workout.end) > constants.evidenceDeadlineHours * 3_600 {
                    record.state = .skipped
                    record.note = "No heart-rate or energy data arrived for this workout."
                } else {
                    record.note = "Waiting for heart-rate or energy data."
                }
            } catch {
                record.state = .skipped
                record.note = "This workout couldn't be scored."
            }
            record.updatedAt = instant
            candidate.workoutsByID[id] = record
            if record.state != .awaitingEvidence {
                freshWorkoutsByID.removeValue(forKey: id)
            }
        }
        do {
            try await commitIfChanged(candidate)
        } catch {
            setError("Recorded workouts couldn't be saved locally. Existing XP is unchanged.")
        }
    }

    private func isDueSecondTry(_ record: CardioAwardWorkoutRecord, workoutID: String) -> Bool {
        version.activity != nil && HealthActivitySecondTry.isDue(
            savedAwardID: record.awardID, workoutID: workoutID, isSkipped: record.state == .skipped,
            note: record.note, hadSecondTry: record.hadSecondTry
        )
    }

    /// The denominator for the bands: a figure set by hand first; else the
    /// highest rate held inside a recorded workout this year, read from
    /// Health and cached for a day; else the age formula.
    private func resolveMaximumHeartRate(at instant: Date) async -> Double? {
        if let override = document.maximumHeartRateOverride {
            if document.maximumHeartRate != override || document.maximumHeartRateSource != .manual {
                var candidate = document
                candidate.maximumHeartRate = override
                candidate.maximumHeartRateSource = .manual
                candidate.maximumHeartRateReadAt = instant
                try? await commitIfChanged(candidate)
            }
            return override
        }
        let isStale = document.maximumHeartRateReadAt.map {
            instant.timeIntervalSince($0) > constants.inputMaximumAgeHours * 3_600
        } ?? true
        if isStale || document.maximumHeartRateSource == .manual || document.maximumHeartRateSource == nil {
            do {
                var observed = try await healthKit.maximumHeartRate(inYearEnding: instant)
                guard permitsWork else { return document.maximumHeartRate }
                if let value = observed, value < constants.minimumBelievableMaximumHeartRate {
                    observed = nil
                }
                let age = (try? healthKit.ageInYears(at: instant)) ?? nil
                if let resolved = try? CardioXP.maximumHeartRate(
                    observedInTrailingYear: observed,
                    ageInYears: age
                ) {
                    var candidate = document
                    candidate.maximumHeartRate = resolved
                    candidate.maximumHeartRateSource = observed != nil ? .recordedWorkouts : .ageFormula
                    candidate.maximumHeartRateReadAt = instant
                    try? await commitIfChanged(candidate)
                }
            } catch {
                // Keep whatever was cached; the pass below reports if nothing is.
            }
        }
        return document.maximumHeartRate
    }

    /// The resting rate the reserve scale measures from: a figure set by
    /// hand first; else the median of Health's daily figures over the
    /// window, read and cached for a day; else the current version's
    /// assumed rate, recorded as assumed so the page can say so. Never nil
    /// once resolved: unlike the maximum, an unknown resting rate does not
    /// stop scoring, because the assumption is a stated constant and the
    /// figure used is written beside every award.
    private func resolveRestingHeartRate(at instant: Date) async -> Double? {
        if let override = document.restingHeartRateOverride {
            if document.restingHeartRate != override || document.restingHeartRateSource != .manual {
                var candidate = document
                candidate.restingHeartRate = override
                candidate.restingHeartRateSource = .manual
                candidate.restingHeartRateReadAt = instant
                try? await commitIfChanged(candidate)
            }
            return override
        }
        let isStale = document.restingHeartRateReadAt.map {
            instant.timeIntervalSince($0) > constants.inputMaximumAgeHours * 3_600
        } ?? true
        if isStale || document.restingHeartRateSource == .manual || document.restingHeartRateSource == nil {
            var observed: Double?
            do {
                observed = try await healthKit.restingHeartRate(
                    inDaysEnding: instant, days: constants.restingHeartRateWindowDays
                )
                guard permitsWork else { return document.restingHeartRate }
            } catch {
                // Health could not be read: keep whatever was cached, and
                // take the assumption only if nothing was.
                if document.restingHeartRate != nil { return document.restingHeartRate }
            }
            if let value = observed, !constants.believableRestingHeartRateRange.contains(value) {
                observed = nil
            }
            var candidate = document
            if let observed {
                candidate.restingHeartRate = observed
                candidate.restingHeartRateSource = .health
            } else {
                candidate.restingHeartRate = ScoringVersion.current.cardio.assumedRestingHeartRate
                candidate.restingHeartRateSource = .assumed
            }
            candidate.restingHeartRateReadAt = instant
            try? await commitIfChanged(candidate)
        }
        return document.restingHeartRate
    }

    /// The server's seven-day body-mass average, for the kilocalorie
    /// fallback only, cached for a day. Unreachable is not fatal: a workout
    /// with heart rate never needs it.
    private func resolveBodyMass(at instant: Date) async -> Double? {
        let isStale = document.bodyMassReadAt.map {
            instant.timeIntervalSince($0) > constants.inputMaximumAgeHours * 3_600
        } ?? true
        if isStale, let configuration = settings.configuration {
            do {
                if let kilograms = try await readBodyMass(configuration.url, configuration.key),
                   kilograms.isFinite, kilograms > 0 {
                    guard permitsWork else { return document.bodyMassKilograms }
                    var candidate = document
                    candidate.bodyMassKilograms = kilograms
                    candidate.bodyMassReadAt = instant
                    try? await commitIfChanged(candidate)
                }
            } catch {
                // Keep the cached figure.
            }
        }
        return document.bodyMassKilograms
    }

    /// Submit queued requests, oldest first, byte-identical every time.
    /// Every legacy entry is sent first, unchanged; only then do activity
    /// entries go to `/activities/health` (stage 3) — a version upgrade
    /// must never reorder or touch a legacy body already queued.
    private func submitOutbox() async {
        guard !document.outboxByAwardID.isEmpty || !document.activityOutboxBySubmissionID.isEmpty else { return }
        // The server holds a recorded one and is only being asked about it
        // again (`awaitsAnswer`), so nothing that stops the asking is an error.
        func isRecorded(_ queued: HealthActivityOutboxRequest) -> Bool {
            document.workoutsByID[queued.request.workoutUUID]?.state == .recorded
        }
        guard let read = settings.configuration,
              let write = settings.writeConfiguration,
              read.url == write.url
        else {
            if !document.outboxByAwardID.isEmpty
                || document.activityOutboxBySubmissionID.values.contains(where: { !isRecorded($0) }) {
                setError(ConnectionCopy.needsFullAccess(to: "record cardio XP"))
            }
            return
        }

        var encounteredFailure = false

        let ordered = document.outboxByAwardID.values
            .sorted { $0.request.occurredAt < $1.request.occurredAt }
            .prefix(constants.maximumSubmissionsPerPass)
        for queued in ordered {
            guard permitsWork else { return }
            let awardID = queued.request.awardID
            do {
                let receipt = try await submitAward(read.url, read.key, write.key, queued.body)
                guard permitsWork else { return }
                guard receipt.awardID == awardID else { throw SkillsAPIError.malformedResponse }
                try await markRecorded(awardID: awardID, receipt: receipt, note: nil)
            } catch let error as SkillsAPIError {
                guard permitsWork else { return }
                switch error {
                case .conflict:
                    // The server already holds this id with a different body.
                    // History is authoritative, never a rewritten local claim.
                    try? await markRecorded(
                        awardID: awardID, receipt: nil,
                        note: "Already recorded by the server with a different figure."
                    )
                case .invalidRequest:
                    try? await dropFromOutbox(
                        awardID: awardID, note: "The server rejected this workout's XP claim."
                    )
                case .notConfigured, .writeNotConfigured, .unauthorised:
                    setError("Cardio XP couldn't authenticate: \(error.errorDescription ?? "check Settings")")
                    return
                case .stale, .server, .transport, .malformedResponse, .replayMismatch, .fightRetired,
                     .diariesDisabled:
                    encounteredFailure = true
                    setError("Cardio XP is waiting to reach the server: \(error.errorDescription ?? "temporary server error")")
                }
            } catch {
                guard permitsWork else { return }
                encounteredFailure = true
                setError("Cardio XP is waiting to reach the server.")
            }
        }

        let activities = document.activityOutboxBySubmissionID.values
            .sorted { $0.request.startedAt < $1.request.startedAt }
        // The questions wait behind every outing still to be sent. The newest
        // go first: a visitor may still be here for those.
        let orderedActivities = (activities.filter { !isRecorded($0) } + activities.filter { isRecorded($0) }.reversed())
            .prefix(constants.maximumSubmissionsPerPass)
        for queued in orderedActivities {
            guard permitsWork else { return }
            let submissionID = queued.request.submissionID
            do {
                let receipt = try await submitHealthActivity(read.url, read.key, write.key, queued.body)
                guard permitsWork else { return }
                guard receipt.submissionID == submissionID else { throw SkillsAPIError.malformedResponse }
                try await markActivityRecorded(submissionID: submissionID, receipt: receipt, note: nil)
            } catch let error where error as? SkillsAPIError != .conflict && isRecorded(queued) {
                // Only questions are left, and they can wait for the next pass.
                break
            } catch let error as SkillsAPIError {
                guard permitsWork else { return }
                switch error {
                case .conflict:
                    try? await markActivityRecorded(
                        submissionID: submissionID, receipt: nil,
                        note: "Already recorded by the server with a different figure."
                    )
                case .invalidRequest:
                    try? await dropActivityFromOutbox(
                        submissionID: submissionID, note: HealthActivitySecondTry.refusalNote
                    )
                case .notConfigured, .writeNotConfigured, .unauthorised:
                    setError("Cardio XP couldn't authenticate: \(error.errorDescription ?? "check Settings")")
                    return
                case .stale, .server, .transport, .malformedResponse, .replayMismatch, .fightRetired,
                     .diariesDisabled:
                    // Covers a 404 (an older server, no route yet) and a 503
                    // (`ACTIVITY_SCORING_ENABLED` off): the submission stays
                    // queued, byte-identical, for a later retry rather than
                    // being dropped as invalid.
                    encounteredFailure = true
                    setError("Cardio XP is waiting to reach the server: \(error.errorDescription ?? "temporary server error")")
                }
            } catch {
                guard permitsWork else { return }
                encounteredFailure = true
                setError("Cardio XP is waiting to reach the server.")
            }
        }

        if !encounteredFailure {
            clearError(prefix: "Cardio XP")
        }
    }

    private func markRecorded(
        awardID: String,
        receipt: DerivedAwardReceiptPayload?,
        note: String?
    ) async throws {
        var candidate = document
        guard let queued = candidate.outboxByAwardID.removeValue(forKey: awardID) else { return }
        let instant = now()
        let workoutID = String(awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count))
        let scored = candidate.workoutsByID[workoutID]
        if var record = scored {
            record.state = .recorded
            record.note = note
            record.randomEventAwardAccepted = receipt.map {
                $0.awardID == queued.request.awardID && $0.skill == queued.request.skill
                    && $0.source == queued.request.source && $0.occurredAt == queued.request.occurredAt
                    && $0.formulaVersion == queued.request.formulaVersion
            } ?? false
            record.updatedAt = instant
            candidate.workoutsByID[workoutID] = record
        }
        candidate.recordedAwardCount += 1
        candidate.lastRecordedAward = CardioAwardRecordedSummary(
            awardID: awardID,
            skill: receipt?.skill ?? queued.request.skill,
            xp: receipt?.xp ?? queued.request.xp,
            occurredAt: queued.request.occurredAt,
            recordedAt: instant,
            duplicate: receipt?.duplicate ?? true,
            points: scored?.points,
            scoredMinutes: scored?.scoredMinutes,
            medianIntensityPercent: scored?.medianIntensityPercent,
            maximumHeartRate: scored?.maximumHeartRate,
            bandMinutes: scored?.bandMinutes,
            intensityBasis: scored?.intensityBasis,
            restingHeartRate: scored?.restingHeartRate
        )
        try await commit(candidate)
        awardRevision &+= 1
    }

    private func dropFromOutbox(awardID: String, note: String) async throws {
        var candidate = document
        guard candidate.outboxByAwardID.removeValue(forKey: awardID) != nil else { return }
        let workoutID = String(awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count))
        if var record = candidate.workoutsByID[workoutID] {
            record.state = .skipped
            record.note = note
            record.updatedAt = now()
            candidate.workoutsByID[workoutID] = record
        }
        try await commit(candidate)
    }

    /// Stage 3's counterpart to `markRecorded`, for a `health-<uuid>`
    /// submission id rather than a `derived-<uuid>` award id. No
    /// `lastRecordedAward`/`recordedAwardCount` bump: those surface the
    /// legacy award's own receipt fields (skill, xp) on the Settings page,
    /// which an activity receipt does not carry in the same shape; the
    /// workout record itself still moves to `.recorded`.
    ///
    /// A pending receipt has asked "Same activity?" and paid nothing. The exact
    /// request stays, so a later pass hears the answer and what it paid.
    private func markActivityRecorded(
        submissionID: String,
        receipt: HealthActivityReceiptPayload?,
        note: String?
    ) async throws {
        var candidate = document
        guard candidate.activityOutboxBySubmissionID[submissionID] != nil else { return }
        let instant = now()
        let workoutID = String(submissionID.dropFirst("health-".count))
        if receipt?.linkState == .pending, let record = candidate.workoutsByID[workoutID] {
            // The same question again changes nothing.
            if record.state == .recorded { return }
        } else {
            candidate.activityOutboxBySubmissionID.removeValue(forKey: submissionID)
        }
        if var record = candidate.workoutsByID[workoutID] {
            record.state = .recorded
            record.note = note
            record.randomEventAwardAccepted = receipt.map {
                RandomEventHealthProof.isAccepted($0, submissionID: submissionID)
            } ?? false
            let paidSkill = receipt.flatMap { RandomEventHealthProof.paidSkill($0, submissionID: submissionID) }
            record.visitorSkill = paidSkill ?? record.visitorSkill
            record.visitorSkillPaid = paidSkill != nil
            record.updatedAt = instant
            candidate.workoutsByID[workoutID] = record
        }
        try await commit(candidate)
        awardRevision &+= 1
    }

    private func dropActivityFromOutbox(submissionID: String, note: String) async throws {
        var candidate = document
        guard candidate.activityOutboxBySubmissionID.removeValue(forKey: submissionID) != nil else { return }
        let workoutID = String(submissionID.dropFirst("health-".count))
        if var record = candidate.workoutsByID[workoutID] {
            record.state = .skipped
            record.note = note
            record.updatedAt = now()
            candidate.workoutsByID[workoutID] = record
        }
        try await commit(candidate)
    }

    // MARK: - Scope, commits and publication

    private func freshDocument(for scope: String) -> CardioAwardLocalDocument {
        var fresh = CardioAwardLocalDocument(activationAt: now())
        if scope != RecoveryEnergyScopeIdentity.unconfigured { fresh.healthIsUnasked = true }
        return fresh
    }

    private func switchScopeIfNeeded(force: Bool = false) async -> Bool {
        guard permitsWork else { return false }
        let scope = currentScope
        guard force || activeScope != scope else { return true }

        // Stop all durable writes until the requested scope has been loaded.
        activeScope = nil
        freshWorkoutsByID = [:]
        do {
            let stored = try await persistence.load(scope: scope)
            guard permitsWork else { return false }
            switch stored {
            case .loaded(let stored):
                document = stored
                errorMessage = nil
            case .missing:
                let replacement = freshDocument(for: scope)
                try await persistence.save(replacement, scope: scope)
                document = replacement
                errorMessage = nil
            case .quarantined:
                let replacement = freshDocument(for: scope)
                try await persistence.save(replacement, scope: scope)
                document = replacement
                errorMessage = "Health workout records restarted because their saved data couldn't be read. The invalid file was preserved; XP already recorded by the server is unchanged."
            }
            guard permitsWork else { return false }
            guard scope == currentScope else {
                refreshQueued = true
                return false
            }
            activeScope = scope

            let resolved = Self.resolvedState(
                for: document, healthDataAvailable: healthKit.isHealthDataAvailable
            )
            if document.presentationState != resolved {
                var candidate = document
                candidate.presentationState = resolved
                try await commit(candidate)
            }
        } catch {
            guard permitsWork else { return false }
            activeScope = nil
            errorMessage = "Health workout records couldn't open their protected local store."
            publish()
            return false
        }
        guard permitsWork else { return false }
        HealthKitWorkoutClient.setEnabledPreference(document.enabled)
        if document.enabled {
            await healthKit.startObserving()
        } else {
            await healthKit.stopObserving()
        }
        guard permitsWork else { return false }
        guard activeScope == currentScope else {
            activeScope = nil
            refreshQueued = true
            return false
        }
        publish()
        return true
    }

    private func commit(_ candidate: CardioAwardLocalDocument) async throws {
        guard permitsWork else { throw CancellationError() }
        guard let activeScope, activeScope == currentScope else {
            refreshQueued = true
            throw CardioAwardPersistenceError.inactiveScope
        }
        var candidate = candidate
        candidate.revision = document.revision &+ 1
        _ = try candidate.validated()
        // The complete document is durably replaced before published state
        // or the Health cursor moves in memory.
        try await persistence.save(candidate, scope: activeScope)
        guard permitsWork else { throw CancellationError() }
        document = candidate
        publish()
    }

    private func commitIfChanged(_ candidate: CardioAwardLocalDocument) async throws {
        if candidate != document {
            try await commit(candidate)
        } else {
            publish()
        }
    }

    private func publish() {
        guard permitsWork else { return }
        enabled = document.enabled
        state = document.presentationState
        recordedAwardCount = document.recordedAwardCount
        lastRecordedAward = document.lastRecordedAward
        pendingWorkoutCount = document.workoutsByID.values.filter {
            $0.state == .awaitingEvidence || $0.state == .queued
        }.count
        maximumHeartRate = document.maximumHeartRate
        maximumHeartRateSource = document.maximumHeartRateSource
        restingHeartRate = document.restingHeartRate
        restingHeartRateSource = document.restingHeartRateSource
        settings.publishHeartReference(.init(maximum: maximumHeartRate, resting: restingHeartRate))
        asksAboutHealth = document.healthIsUnasked == true && healthKit.isHealthDataAvailable
    }

    private static func resolvedState(
        for document: CardioAwardLocalDocument,
        healthDataAvailable: Bool
    ) -> CardioAwardConnectionState {
        guard healthDataAvailable else { return .unavailable }
        guard document.enabled else {
            return document.presentationState == .needsAttention ? .needsAttention : .notEnabled
        }
        if document.lastRefreshFailed { return .needsAttention }
        let hasRecorded = document.recordedAwardCount > 0
            || document.workoutsByID.values.contains { $0.state == .recorded }
        return hasRecorded ? .active : .enabledNoData
    }

    private func handleHealthKitChange() async {
        guard permitsWork, document.enabled else { return }
        // Enter through the same serialized refresh path as foreground work;
        // an observer callback can arrive while a scope load is in flight.
        await refresh()
    }

    private func setError(_ message: String) {
        errorMessage = message
    }

    private func clearError(prefix: String) {
        guard errorMessage?.hasPrefix(prefix) == true else { return }
        errorMessage = nil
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
