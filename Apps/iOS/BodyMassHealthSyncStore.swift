import Combine
import IronroadCore
import Foundation

/// Turns weigh-ins recorded in Apple Health into `POST /body-mass` readings
/// on the server, through the exact same authenticated route and request
/// shape the manual weight field in Settings already uses — only the
/// `source` differs (`healthKit` instead of `manual`). Manual entry stays
/// independent: this store never reads or clears it, and a manual entry
/// does not override a Health reading or vice versa — the server's
/// seven-day rolling average simply folds together whichever readings
/// exist for a day, from either source.
///
/// The shape follows `CardioAwardStore` deliberately: one serialized refresh
/// loop, a scope per server connection, a durable local outbox committed
/// before any mutating request, byte-identical retries. There is no scoring
/// step and so no `awaitingEvidence` state — a weigh-in is a single
/// complete number the moment Health reports it, so it goes straight from
/// "read" to "queued".
@MainActor
final class BodyMassHealthSyncStore: ObservableObject {
    struct Constants: Sendable, Equatable {
        /// Weigh-ins recorded this many days before the connection was
        /// enabled are read and sent too, so switching the feature on after
        /// a week of manual entries does not throw the week away.
        /// **Assumption**, matching `CardioAwardStore.Constants.lookbackDays`
        /// and decision 7's own Hevy backfill window.
        var lookbackDays: Double
        var maximumSubmissionsPerPass: Int

        init(lookbackDays: Double = 14, maximumSubmissionsPerPass: Int = 20) {
            self.lookbackDays = lookbackDays
            self.maximumSubmissionsPerPass = maximumSubmissionsPerPass
        }

        static let `default` = Constants()
    }

    typealias ReadingSubmitter = @Sendable (
        _ baseURL: URL, _ readKey: String, _ appWriteKey: String, _ reading: PreparedBodyMassReading
    ) async throws -> BodyMassReceiptPayload

    @Published private(set) var enabled = false
    @Published private(set) var state: BodyMassHealthSyncConnectionState = .notEnabled
    @Published private(set) var errorMessage: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var recordedCount = 0
    @Published private(set) var lastRecordedKilograms: Double?
    @Published private(set) var lastRecordedAt: Date?
    /// Weigh-ins read from Health that have not yet been confirmed by the
    /// server.
    @Published private(set) var pendingSampleCount = 0
    /// Increments each time the server records a reading, so the Body
    /// weight screen can refresh its average exactly as it does after a
    /// manual save.
    @Published private(set) var syncRevision = 0

    private let settings: ConnectionSettings
    private let persistence: BodyMassHealthSyncPersistence
    private let healthKit: any BodyMassHealthReading
    private let submitReading: ReadingSubmitter
    private let now: @Sendable () -> Date
    private let permitsRefresh: @MainActor () -> Bool
    private let constants: Constants
    private var isSuspended = false

    private var document: BodyMassHealthSyncLocalDocument
    private var activeScope: String?
    private var hasStarted = false
    private var refreshQueued = false
    private var operationIsLocked = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        settings: ConnectionSettings,
        persistence: BodyMassHealthSyncPersistence = BodyMassHealthSyncPersistence(),
        healthKit: any BodyMassHealthReading = HealthKitBodyMassClient.shared,
        submitReading: ReadingSubmitter? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        permitsRefresh: @escaping @MainActor () -> Bool = { true },
        constants: Constants = .default
    ) {
        self.settings = settings
        self.persistence = persistence
        self.healthKit = healthKit
        self.submitReading = submitReading ?? { url, readKey, appWriteKey, reading in
            try await BodyMassClient(baseURL: url, readKey: readKey, appWriteKey: appWriteKey).record(reading)
        }
        self.now = now
        self.permitsRefresh = permitsRefresh
        self.constants = constants
        document = BodyMassHealthSyncLocalDocument(activationAt: now())

        healthKit.changeHandler = { [weak self] in
            await self?.handleHealthKitChange()
        }
    }

    /// Retire a departing instance. A newly selected one constructs its own
    /// store; the old instance cannot revive if a late read completes.
    func suspend() { isSuspended = true }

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
            refreshQueued = true
            return
        }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        await runRefreshLoop()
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
                HealthKitBodyMassClient.setEnabledPreference(true)
                await healthKit.startObserving()
                errorMessage = nil
                await runRefreshLoop()
            } catch {
                var candidate = document
                candidate.presentationState = .needsAttention
                try? await commitIfChanged(candidate)
                errorMessage = "Apple Health weigh-ins couldn't be enabled."
            }
        } else {
            var candidate = document
            candidate.enabled = false
            candidate.healthKitAnchor = nil
            candidate.lastRefreshFailed = false
            candidate.presentationState = .notEnabled
            do {
                try await commit(candidate)
                await healthKit.stopObserving()
                HealthKitBodyMassClient.setEnabledPreference(false)
                errorMessage = nil
            } catch {
                errorMessage = "Health weigh-ins were disabled, but the local setting couldn't be saved."
            }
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

        _ = await pullWeighIns()
        guard permitsWork else { return }
        await submitOutbox()
        guard permitsWork else { return }

        var candidate = document
        candidate.presentationState = Self.resolvedState(for: candidate, healthDataAvailable: true)
        try? await commitIfChanged(candidate)
    }

    /// Read every weigh-in the anchor has not yet delivered and queue each
    /// as an exact `POST /body-mass` request. Unlike a recorded workout,
    /// there is no missing evidence to wait for: a weight sample is either
    /// inside the scoring contract's 40-250 kg range and a representable
    /// date, or it never will be, so one out of range is skipped once
    /// rather than retried.
    private func pullWeighIns() async -> Bool {
        do {
            let changes = try await healthKit.changes(after: document.healthKitAnchor, since: document.activationAt)
            guard permitsWork else { return false }
            let instant = now()
            var candidate = document
            for sample in changes.addedSamples {
                guard sample.measuredAt >= candidate.activationAt else { continue }
                let readingID = BodyMassReadings.readingIDPrefix + sample.id
                guard candidate.outboxByReadingID[readingID] == nil else {
                    // Never replace queued bytes: a retry must be identical,
                    // and the id is content-derived so a re-delivered sample
                    // can only ever produce the same body anyway.
                    continue
                }
                guard let reading = try? PreparedBodyMassReading.prepare(
                    kilograms: sample.kilograms, measuredAt: sample.measuredAt,
                    readingID: readingID, now: instant, source: .healthKit
                ), let entry = try? BodyMassHealthOutboxEntry(reading: reading) else {
                    // Out of the scoring contract's range, or a date HealthKit
                    // could not have produced honestly (clock skew). The
                    // reading is skipped, not the whole batch.
                    continue
                }
                candidate.outboxByReadingID[readingID] = entry
            }
            for id in changes.deletedSampleIDs {
                // A reading already sent stands: nothing is ever taken back
                // once the server holds it. Only an unsent one is forgotten.
                candidate.outboxByReadingID.removeValue(forKey: BodyMassReadings.readingIDPrefix + id)
            }
            candidate.healthKitAnchor = changes.anchorData ?? candidate.healthKitAnchor
            candidate.lastRefreshFailed = false
            try await commitIfChanged(candidate)
            clearError(prefix: "Apple Health")
            return true
        } catch HealthKitBodyMassClientError.invalidSavedAnchor {
            var candidate = document
            candidate.healthKitAnchor = nil
            do {
                try await commit(candidate)
                return await pullWeighIns()
            } catch {
                setError("Apple Health weigh-ins couldn't be read. Existing weight is unchanged.")
                return false
            }
        } catch {
            guard permitsWork else { return false }
            var candidate = document
            candidate.lastRefreshFailed = true
            candidate.presentationState = .needsAttention
            try? await commitIfChanged(candidate)
            setError("Apple Health weigh-ins couldn't be read. Existing weight is unchanged.")
            return false
        }
    }

    /// Submit queued readings, oldest measurement first, byte-identical
    /// every time.
    private func submitOutbox() async {
        guard !document.outboxByReadingID.isEmpty else { return }
        guard let read = settings.configuration,
              let write = settings.writeConfiguration,
              read.url == write.url
        else {
            setError("Health weigh-ins need the app write key in Settings before they can be recorded.")
            return
        }

        var encounteredFailure = false
        let ordered = document.outboxByReadingID.values
            .sorted { $0.reading.request.measuredAt < $1.reading.request.measuredAt }
            .prefix(constants.maximumSubmissionsPerPass)

        for queued in ordered {
            guard permitsWork else { return }
            let readingID = queued.reading.request.readingID
            do {
                let receipt = try await submitReading(read.url, read.key, write.key, queued.reading)
                guard permitsWork else { return }
                guard receipt.readingID == readingID else { throw BodyMassClientError.malformedResponse }
                try await markRecorded(readingID: readingID, receipt: receipt)
            } catch let error as BodyMassClientError {
                guard permitsWork else { return }
                switch error {
                case .conflict:
                    // The server already holds this reading id with a
                    // different body. It cannot be resolved by retrying:
                    // Health's own sample id will never produce another
                    // value, so this entry is dropped rather than queued
                    // forever.
                    try? await dropFromOutbox(
                        readingID: readingID,
                        note: "Already recorded by the server with a different figure."
                    )
                case .rejected, .invalidInput:
                    try? await dropFromOutbox(readingID: readingID, note: "The server rejected this weigh-in.")
                case .readNotConfigured, .writeNotConfigured, .invalidConfiguration, .unauthorised:
                    setError("Health weigh-ins couldn't authenticate: \(error.errorDescription ?? "check Settings")")
                    return
                case .unavailable, .transport, .malformedResponse, .payloadTooLarge:
                    encounteredFailure = true
                    setError("Health weigh-ins are waiting to reach the server: \(error.errorDescription ?? "temporary server error")")
                }
            } catch {
                guard permitsWork else { return }
                encounteredFailure = true
                setError("Health weigh-ins are waiting to reach the server.")
            }
        }

        if !encounteredFailure {
            clearError(prefix: "Health weigh-ins")
            // The cap is a per-pass limit, not a per-refresh one: a backlog
            // bigger than one pass must not stall until the next unrelated
            // trigger (a new Health delivery, the app returning to the
            // foreground). If nothing failed and the cap was the reason more
            // are still queued, loop the refresh immediately to drain it.
            if ordered.count == constants.maximumSubmissionsPerPass, !document.outboxByReadingID.isEmpty {
                refreshQueued = true
            }
        }
    }

    private func markRecorded(readingID: String, receipt: BodyMassReceiptPayload) async throws {
        var candidate = document
        guard candidate.outboxByReadingID.removeValue(forKey: readingID) != nil else { return }
        let instant = now()
        candidate.recordedCount += 1
        candidate.lastRecordedReadingID = readingID
        candidate.lastRecordedKilograms = receipt.kilograms
        candidate.lastRecordedAt = instant
        try await commit(candidate)
        syncRevision &+= 1
    }

    private func dropFromOutbox(readingID: String, note: String) async throws {
        var candidate = document
        guard candidate.outboxByReadingID.removeValue(forKey: readingID) != nil else { return }
        try await commit(candidate)
        setError(note)
    }

    // MARK: - Scope, commits and publication

    private func switchScopeIfNeeded(force: Bool = false) async -> Bool {
        guard permitsWork else { return false }
        let scope = currentScope
        guard force || activeScope != scope else { return true }

        activeScope = nil
        do {
            let stored = try await persistence.load(scope: scope)
            guard permitsWork else { return false }
            switch stored {
            case .loaded(let stored):
                document = stored
                errorMessage = nil
            case .missing:
                let replacement = BodyMassHealthSyncLocalDocument(activationAt: now())
                try await persistence.save(replacement, scope: scope)
                document = replacement
                errorMessage = nil
            case .quarantined:
                let replacement = BodyMassHealthSyncLocalDocument(activationAt: now())
                try await persistence.save(replacement, scope: scope)
                document = replacement
                errorMessage = "Health weigh-in records restarted because their saved data couldn't be read. The invalid file was preserved; weight already recorded by the server is unchanged."
            }
            guard permitsWork else { return false }
            guard scope == currentScope else {
                refreshQueued = true
                return false
            }
            activeScope = scope

            let resolved = Self.resolvedState(for: document, healthDataAvailable: healthKit.isHealthDataAvailable)
            if document.presentationState != resolved {
                var candidate = document
                candidate.presentationState = resolved
                try await commit(candidate)
            }
        } catch {
            guard permitsWork else { return false }
            activeScope = nil
            errorMessage = "Health weigh-in records couldn't open their protected local store."
            publish()
            return false
        }
        guard permitsWork else { return false }
        HealthKitBodyMassClient.setEnabledPreference(document.enabled)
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

    private func commit(_ candidate: BodyMassHealthSyncLocalDocument) async throws {
        guard permitsWork else { throw CancellationError() }
        guard let activeScope, activeScope == currentScope else {
            refreshQueued = true
            throw BodyMassHealthSyncPersistenceError.inactiveScope
        }
        var candidate = candidate
        candidate.revision = document.revision &+ 1
        _ = try candidate.validated()
        try await persistence.save(candidate, scope: activeScope)
        guard permitsWork else { throw CancellationError() }
        document = candidate
        publish()
    }

    private func commitIfChanged(_ candidate: BodyMassHealthSyncLocalDocument) async throws {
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
        recordedCount = document.recordedCount
        lastRecordedKilograms = document.lastRecordedKilograms
        lastRecordedAt = document.lastRecordedAt
        pendingSampleCount = document.outboxByReadingID.count
    }

    private static func resolvedState(
        for document: BodyMassHealthSyncLocalDocument, healthDataAvailable: Bool
    ) -> BodyMassHealthSyncConnectionState {
        guard healthDataAvailable else { return .unavailable }
        guard document.enabled else {
            return document.presentationState == .needsAttention ? .needsAttention : .notEnabled
        }
        if document.lastRefreshFailed { return .needsAttention }
        return document.recordedCount > 0 ? .active : .enabledNoData
    }

    private func handleHealthKitChange() async {
        guard permitsWork, document.enabled else { return }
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
        RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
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
