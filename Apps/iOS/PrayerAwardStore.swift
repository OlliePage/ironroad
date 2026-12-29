import Combine
import IronroadCore
import Foundation

/// Turns mindful sessions recorded in Apple Health into derived Prayer
/// awards on the server: reads them through `MindfulHealthReading`, sizes
/// each session's award with `PrayerCredit` (decision 8's curve — the first
/// 60 credited minutes of a day in full, the next 30 at half, nothing
/// beyond), queues the exact request bytes in a protected local outbox, and
/// submits them with the app-write key.
///
/// The shape follows `CardioAwardStore` deliberately — one serialized
/// refresh loop, a scope per server connection, durable commits before any
/// mutating request — because that is the store whose failure modes have
/// already been found on a real phone. Raw mindful or sleep samples are
/// read and turned into minutes within one refresh pass. Merged processed
/// time ranges stay in the protected local document to prevent overlap credit;
/// no raw sample or source metadata is sent to the server.
@MainActor
final class PrayerAwardStore: ObservableObject {
    /// Reuses `CardioAwardStore`'s own typealias: every derived award shares
    /// one wire shape and one write path.
    typealias AwardSubmitter = CardioAwardStore.AwardSubmitter
    /// The minutes of `interval` that were asleep, or `[]` when sleep
    /// recovery is off or nothing is known. A closure, not a direct
    /// dependency on `HealthKitSleepClient`, so a test can script the
    /// answer the same way `CardioAwardStore` scripts `readBodyMass`; the
    /// default calls `HealthKitSleepClient.shared.asleepIntervals(overlapping:)`
    /// exactly as the design calls for, gated on
    /// `HealthKitSleepClient.isRecoveryEnabledInPreferences` (Assumption A3).
    typealias SleepIntervalReader = @Sendable (_ interval: DateInterval) async -> [DateInterval]

    @Published private(set) var isEnabled = false
    /// Today's credited minutes on decision 8's curve (0 to 75 under v5),
    /// not the raw minutes recorded — the figure Settings shows beside
    /// "of 75 minutes credited".
    @Published private(set) var todayCreditedMinutes: Double = 0
    @Published private(set) var lastAward: PrayerAwardRecordedSummary?
    @Published private(set) var lastError: String?
    @Published private(set) var isHealthAvailable = true
    @Published private(set) var isRefreshing = false
    /// Increments each time the server records an award, so the shell can
    /// refresh skills and the Adventure Log exactly as it does after a
    /// cardio award.
    @Published private(set) var awardRevision = 0

    private let settings: ConnectionSettings
    private let persistence: PrayerAwardPersistence
    private let healthKit: any MindfulHealthReading
    private let readSleepIntervals: SleepIntervalReader
    private let submitAward: AwardSubmitter
    private let now: @Sendable () -> Date
    private let permitsRefresh: @MainActor () -> Bool
    private var isSuspended = false

    private var document: PrayerAwardLocalDocument
    private var activeScope: String?
    private var hasStarted = false
    private var refreshQueued = false
    private var operationIsLocked = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []
    /// A queued award's session and credited minutes, held only until it is
    /// recorded or dropped, for `lastAward`'s detail. Not persisted: if the
    /// app relaunches before a queued award is answered, the eventual
    /// summary simply shows zero minutes rather than the working, exactly
    /// as a document written before this detail existed would decode.
    private var pendingAwardDetail: [String: (sessionMinutes: Double, creditedMinutes: Double)] = [:]

    init(
        settings: ConnectionSettings,
        persistence: PrayerAwardPersistence = PrayerAwardPersistence(),
        healthKit: any MindfulHealthReading = HealthKitMindfulClient.shared,
        readSleepIntervals: SleepIntervalReader? = nil,
        submitAward: AwardSubmitter? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        permitsRefresh: @escaping @MainActor () -> Bool = { true }
    ) {
        self.settings = settings
        self.persistence = persistence
        self.healthKit = healthKit
        self.readSleepIntervals = readSleepIntervals ?? { interval in
            guard await HealthKitSleepClient.isRecoveryEnabledInPreferences else { return [] }
            return (try? await HealthKitSleepClient.shared.asleepIntervals(overlapping: interval)) ?? []
        }
        self.submitAward = submitAward ?? { url, readKey, appWriteKey, body in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: appWriteKey)
                .submitDerivedAward(body: body)
        }
        self.now = now
        self.permitsRefresh = permitsRefresh
        document = PrayerAwardLocalDocument(activationAt: now())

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

    /// Nil until this account's saved choice has been read: not read yet is not "off".
    var settledChoice: Bool? {
        guard permitsWork, activeScope == currentScope else { return nil }
        return document.enabled
    }

    /// The single sittings a visitor may be answered with: those paid, and
    /// those still on their way to the server.
    func visitorSittings(since arrival: Date) -> [RandomEventHealthProof.Sitting] {
        guard settledChoice == true else { return [] }
        return (document.sittings ?? []).filter { $0.isPaid != false && $0.start >= arrival }.map {
            .init(awardID: $0.awardID, skill: .prayer, start: $0.start, end: $0.end, seconds: $0.creditedMinutes * 60)
        }
    }

    /// What the server has said of a sitting claimed for a visitor.
    func visitorStanding(of awardID: String) -> RandomEventHealthProof.Standing {
        guard permitsWork, activeScope == currentScope,
              let isPaid = document.sittings?.first(where: { $0.awardID == awardID })?.isPaid
        else { return .onItsWay }
        return isPaid ? .paid : .answeredWithoutPay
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

    func enable() async {
        guard permitsWork else { return }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        guard await switchScopeIfNeeded() else { return }
        guard !document.enabled else {
            await runRefreshLoop()
            return
        }
        guard healthKit.isHealthDataAvailable else {
            isHealthAvailable = false
            lastError = "Apple Health isn't available on this device."
            return
        }
        do {
            try await healthKit.requestReadAuthorization()
            var candidate = document
            candidate.enabled = true
            // Assumption A6: no lookback, unlike cardio's fortnight
            // backfill — only sessions ending from this moment on are ever
            // credited, so enabling the feature never pays out history.
            candidate.activationAt = now()
            candidate.anchorData = nil
            try await commit(candidate)
            HealthKitMindfulClient.setEnabledPreference(true)
            await healthKit.startObserving()
            lastError = nil
            await runRefreshLoop()
        } catch {
            lastError = "Apple Health mindful minutes couldn't be enabled."
        }
    }

    func disable() async {
        guard permitsWork else { return }
        await acquireOperation()
        defer { releaseOperation() }
        guard permitsWork else { return }
        guard await switchScopeIfNeeded() else { return }
        guard document.enabled else { return }
        var candidate = document
        candidate.enabled = false
        candidate.anchorData = nil
        do {
            try await commit(candidate)
            await healthKit.stopObserving()
            HealthKitMindfulClient.setEnabledPreference(false)
            lastError = nil
        } catch {
            lastError = "Mindful minutes were disabled, but the local setting couldn't be saved."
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
            publish()
            return
        }

        await pullAndCreditSessions()
        guard permitsWork else { return }
        await submitOutbox()
        guard permitsWork else { return }
        publish()
    }

    /// One session's credit: the minutes not overlapping sleep, and — when
    /// the day's curve still has room — the award those minutes earn.
    private struct SessionCreditOutcome {
        let sessionMinutes: Double
        let creditedMinutes: Double
        let awardID: String?
        let outboxEntry: CardioAwardOutboxRequest?
    }

    private func creditSession(
        _ session: PrayerCredit.Session, dayMinutesBefore: Double,
        previouslyProcessed: [DateInterval], protectionStart: Date?
    ) async -> SessionCreditOutcome {
        // `DateInterval` traps if `end < start`; a session that does not end
        // after it starts is degenerate and earns nothing, exactly as
        // `PrayerCredit.creditableMinutes` treats it, but that guard runs
        // too late to protect the `DateInterval` built just below it.
        guard session.start.timeIntervalSince1970.isFinite,
              session.end.timeIntervalSince1970.isFinite,
              session.end > session.start,
              let sampleID = UUID(uuidString: session.id) else {
            return SessionCreditOutcome(
                sessionMinutes: 0, creditedMinutes: 0, awardID: nil, outboxEntry: nil
            )
        }
        let sleep = await readSleepIntervals(DateInterval(start: session.start, end: session.end))
        let sessionMinutes = max(0, session.end.timeIntervalSince(session.start)) / 60
        let eligibleStart = max(session.start, protectionStart ?? session.start)
        let eligible = PrayerCredit.Session(id: session.id, start: eligibleStart, end: session.end)
        let creditedMinutes = PrayerCredit.creditableMinutes(
            of: eligible, excludingSleep: sleep, previouslyProcessed: previouslyProcessed
        )
        let xp = (try? PrayerCredit.awardXP(
            sessionMinutes: creditedMinutes, dayMinutesBefore: dayMinutesBefore,
            constants: ScoringVersion.current.cardio
        )) ?? 0
        guard xp > 0 else {
            return SessionCreditOutcome(
                sessionMinutes: sessionMinutes, creditedMinutes: creditedMinutes,
                awardID: nil, outboxEntry: nil
            )
        }
        let awardID = DerivedAwardConstants.awardIDPrefix + sampleID.uuidString.lowercased()
        let request = DerivedAwardRequest(
            awardID: awardID, source: "healthkit.mindful-minutes", skill: .prayer,
            xp: xp, occurredAt: session.end, formulaVersion: ScoringVersion.current.id,
            // With these the server pays no minute twice, and runs the day's
            // limit once, however many devices read the same Health.
            startedAt: session.start, creditedMinutes: creditedMinutes,
            localDay: PrayerCredit.dayKey(for: session.end, calendar: .current)
        )
        // A request that somehow fails its own shape guard (an unreachable
        // path: every field above is well-formed) is treated exactly like a
        // day already past its ceiling — credited, no award — rather than
        // retried forever.
        let queued = try? CardioAwardOutboxRequest(request: request)
        return SessionCreditOutcome(
            sessionMinutes: sessionMinutes, creditedMinutes: creditedMinutes,
            awardID: queued != nil ? awardID : nil, outboxEntry: queued
        )
    }

    /// Read every session the anchor has not yet delivered and credit each
    /// one against the day it ended on.
    private func pullAndCreditSessions() async {
        do {
            let changes = try await healthKit.changes(
                after: document.processedIntervals == nil ? nil : document.anchorData, since: document.activationAt
            )
            guard permitsWork else { return }
            let instant = now()
            var candidate = document
            // Old documents did not retain intervals. Recover only already-known
            // IDs from a full read; never recompute their totals or queued requests.
            if candidate.processedIntervals == nil {
                let knownIDs = Set(candidate.creditedSessions.keys.map { $0.lowercased() })
                let recovered = changes.added.filter {
                    knownIDs.contains($0.id.lowercased()) && validInterval($0)
                }
                candidate.processedIntervals = PrayerCredit.union(recovered.map {
                    DateInterval(start: $0.start, end: $0.end)
                })
                let recoveredIDs = Set(recovered.map { $0.id.lowercased() })
                if !knownIDs.isSubset(of: recoveredIDs) {
                    candidate.overlapProtectionStartedAt = instant
                }
            }
            let ordered = changes.added.filter { validInterval($0) }.sorted {
                if $0.start != $1.start { return $0.start < $1.start }
                if $0.end != $1.end { return $0.end < $1.end }
                return $0.id.lowercased() < $1.id.lowercased()
            }
            var processedIDs = Set(candidate.creditedSessions.keys.map { $0.lowercased() })
            for rawSession in ordered {
                guard validInterval(rawSession), let uuid = UUID(uuidString: rawSession.id) else { continue }
                let session = PrayerCredit.Session(id: uuid.uuidString.lowercased(),
                    start: rawSession.start, end: rawSession.end)
                guard session.end > candidate.activationAt, session.end <= instant else { continue }
                guard !processedIDs.contains(session.id) else { continue }
                processedIDs.insert(session.id)

                let dayKey = PrayerCredit.dayKey(for: session.end, calendar: .current)
                let dayMinutesBefore = candidate.dayMinutes[dayKey] ?? 0
                let outcome = await creditSession(session, dayMinutesBefore: dayMinutesBefore,
                    previouslyProcessed: candidate.processedIntervals ?? [],
                    protectionStart: candidate.overlapProtectionStartedAt)
                guard permitsWork else { return }

                candidate.processedIntervals = PrayerCredit.union(
                    (candidate.processedIntervals ?? []) + [DateInterval(start: session.start, end: session.end)]
                )
                candidate.dayMinutes[dayKey] = dayMinutesBefore + outcome.creditedMinutes
                if let outboxEntry = outcome.outboxEntry, let awardID = outcome.awardID {
                    candidate.outbox.append(outboxEntry)
                    candidate.creditedSessions[session.id] = awardID
                    candidate.keepSitting(.init(awardID: awardID, start: session.start, end: session.end,
                        creditedMinutes: outcome.creditedMinutes), at: instant)
                    pendingAwardDetail[awardID] = (
                        sessionMinutes: outcome.sessionMinutes, creditedMinutes: outcome.creditedMinutes
                    )
                } else {
                    // Credited (against the day's total) but earned nothing,
                    // or already at the day's ceiling: recorded so it is
                    // never re-processed, with no award id.
                    candidate.creditedSessions[session.id] = ""
                }
            }
            candidate.anchorData = changes.anchorData ?? candidate.anchorData
            try await commitIfChanged(candidate)
            clearError(prefix: "Apple Health")
            if candidate.overlapProtectionStartedAt != nil {
                lastError = "Some earlier mindful records are unavailable. Existing XP is unchanged; only time after the overlap-protection upgrade can earn new XP."
            }
        } catch HealthKitMindfulClientError.invalidSavedAnchor {
            // The anchor is only a cursor; rebuild it from a full read.
            // Already-credited sessions are skipped by id on the way back in.
            var candidate = document
            candidate.anchorData = nil
            do {
                try await commit(candidate)
                await pullAndCreditSessions()
                return
            } catch {
                lastError = "Apple Health mindful minutes couldn't be read. Existing XP is unchanged."
            }
        } catch {
            guard permitsWork else { return }
            lastError = "Apple Health mindful minutes couldn't be read. Existing XP is unchanged."
        }
    }

    private func validInterval(_ session: PrayerCredit.Session) -> Bool {
        session.start.timeIntervalSince1970.isFinite && session.end.timeIntervalSince1970.isFinite
            && session.end > session.start
    }

    /// Submit queued requests in the order they were credited, byte-identical
    /// every time. The server takes out time it has already paid, so of two
    /// sittings that overlap the one credited first must arrive first.
    private func submitOutbox() async {
        guard !document.outbox.isEmpty else { return }
        // One account's sittings never go out with another's keys.
        guard activeScope == currentScope else {
            refreshQueued = true
            return
        }
        guard let read = settings.configuration,
              let write = settings.writeConfiguration,
              read.url == write.url
        else {
            lastError = ConnectionCopy.needsFullAccess(to: "record Prayer XP")
            return
        }

        var encounteredFailure = false
        var hasPlainerRequest = false
        var waiting: [DateInterval] = []
        for queued in document.outbox {
            guard permitsWork else { return }
            let awardID = queued.request.awardID
            let sitting = queued.request.startedAt.map { DateInterval(start: $0, end: max($0, queued.request.occurredAt)) }
            if let sitting, waiting.contains(where: { $0.intersects(sitting) }) {
                waiting.append(sitting) // A third may have been credited around this one.
                continue
            }
            do {
                let receipt = try await submitAward(read.url, read.key, write.key, queued.body)
                guard permitsWork else { return }
                guard receipt.awardID == awardID else { throw SkillsAPIError.malformedResponse }
                try await markRecorded(awardID: awardID, receipt: receipt)
            } catch let error as SkillsAPIError {
                guard permitsWork else { return }
                switch error {
                case .conflict:
                    // The server already holds this id with a different
                    // body. History is authoritative, never a rewritten
                    // local claim.
                    try? await markRecorded(awardID: awardID, receipt: nil)
                case .invalidRequest:
                    // A server older than the sitting's own times refuses
                    // them, so it is asked once more in the old words.
                    if queued.request.startedAt != nil {
                        do {
                            try await askPlainly(queued.request)
                            hasPlainerRequest = true
                        } catch {
                            // Not saved, so the same words would be refused again.
                            guard permitsWork else { return }
                            encounteredFailure = true
                            if let sitting { waiting.append(sitting) }
                            lastError = "Prayer XP is waiting to reach the server."
                        }
                    } else {
                        try? await dropFromOutbox(awardID: awardID)
                    }
                case .notConfigured, .writeNotConfigured, .unauthorised:
                    lastError = "Prayer XP couldn't authenticate: \(error.errorDescription ?? "check Settings")"
                    return
                case .stale, .server, .transport, .malformedResponse, .replayMismatch, .fightRetired,
                     .diariesDisabled:
                    encounteredFailure = true
                    if let sitting { waiting.append(sitting) }
                    lastError = "Prayer XP is waiting to reach the server: \(error.errorDescription ?? "temporary server error")"
                }
            } catch {
                guard permitsWork else { return }
                encounteredFailure = true
                if let sitting { waiting.append(sitting) }
                lastError = "Prayer XP is waiting to reach the server."
            }
        }
        if !encounteredFailure {
            clearError(prefix: "Prayer XP")
            if hasPlainerRequest { await submitOutbox() }
        }
    }

    private func askPlainly(_ request: DerivedAwardRequest) async throws {
        var candidate = document
        guard let index = candidate.outbox.firstIndex(where: { $0.request.awardID == request.awardID }) else { return }
        candidate.outbox[index] = try CardioAwardOutboxRequest(request: DerivedAwardRequest(
            awardID: request.awardID, source: request.source, skill: request.skill, xp: request.xp,
            occurredAt: request.occurredAt, formulaVersion: request.formulaVersion))
        try await commit(candidate)
    }

    private func markRecorded(
        awardID: String,
        receipt: DerivedAwardReceiptPayload?
    ) async throws {
        var candidate = document
        guard let index = candidate.outbox.firstIndex(where: { $0.request.awardID == awardID })
        else { return }
        let queued = candidate.outbox.remove(at: index)
        // A server that was asked in the old words, or holds this award with a
        // different figure, has no such sitting to show a visitor.
        candidate.answerSitting(awardID, isPaid: queued.request.startedAt != nil && (receipt?.xp ?? 0) > 0)
        let instant = now()
        let detail = pendingAwardDetail.removeValue(forKey: awardID)
        // A sitting another device had already sent pays nothing here, and one
        // the server holds with a different figure was not paid as asked:
        // neither is this device's last award.
        if let receipt, receipt.xp > 0 {
            candidate.lastAward = PrayerAwardRecordedSummary(
                awardID: awardID,
                xp: receipt.xp,
                occurredAt: queued.request.occurredAt,
                recordedAt: instant,
                duplicate: receipt.duplicate,
                sessionMinutes: detail?.sessionMinutes ?? 0,
                creditedMinutes: detail?.creditedMinutes ?? 0,
                dayKey: PrayerCredit.dayKey(for: queued.request.occurredAt, calendar: .current)
            )
        }
        try await commit(candidate)
        awardRevision &+= 1
    }

    private func dropFromOutbox(awardID: String) async throws {
        var candidate = document
        guard let index = candidate.outbox.firstIndex(where: { $0.request.awardID == awardID })
        else { return }
        candidate.outbox.remove(at: index)
        candidate.answerSitting(awardID, isPaid: false)
        try await commit(candidate)
        pendingAwardDetail.removeValue(forKey: awardID)
    }

    // MARK: - Scope, commits and publication

    private func switchScopeIfNeeded(force: Bool = false) async -> Bool {
        guard permitsWork else { return false }
        let scope = currentScope
        guard force || activeScope != scope else { return true }

        // Stop all durable writes until the requested scope has been loaded.
        activeScope = nil
        pendingAwardDetail = [:]
        do {
            let stored = try await persistence.load(scope: scope)
            guard permitsWork else { return false }
            switch stored {
            case .loaded(let stored):
                document = stored
                lastError = nil
            case .missing:
                let replacement = PrayerAwardLocalDocument(activationAt: now())
                try await persistence.save(replacement, scope: scope)
                document = replacement
                lastError = nil
            case .quarantined:
                let replacement = PrayerAwardLocalDocument(activationAt: now())
                try await persistence.save(replacement, scope: scope)
                document = replacement
                lastError = "Mindful minutes restarted because their saved data couldn't be read. The invalid file was preserved; XP already recorded by the server is unchanged."
            }
            guard permitsWork else { return false }
            guard scope == currentScope else {
                refreshQueued = true
                return false
            }
            activeScope = scope
        } catch {
            guard permitsWork else { return false }
            activeScope = nil
            lastError = "Mindful minutes couldn't open their protected local store."
            publish()
            return false
        }
        guard permitsWork else { return false }
        HealthKitMindfulClient.setEnabledPreference(document.enabled)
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

    private func commit(_ candidate: PrayerAwardLocalDocument) async throws {
        guard permitsWork else { throw CancellationError() }
        guard let activeScope, activeScope == currentScope else {
            refreshQueued = true
            throw PrayerAwardPersistenceError.inactiveScope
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

    private func commitIfChanged(_ candidate: PrayerAwardLocalDocument) async throws {
        if candidate != document {
            try await commit(candidate)
        } else {
            publish()
        }
    }

    private func publish() {
        guard permitsWork else { return }
        isEnabled = document.enabled
        lastAward = document.lastAward
        isHealthAvailable = healthKit.isHealthDataAvailable

        let today = PrayerCredit.dayKey(for: now(), calendar: .current)
        let rawMinutesToday = document.dayMinutes[today] ?? 0
        let constants = ScoringVersion.current.cardio
        let xpToday = (try? CardioXP.prayerXP(mindfulMinutes: rawMinutesToday, constants: constants)) ?? 0
        todayCreditedMinutes = constants.prayerXPPerMinute > 0 ? xpToday / constants.prayerXPPerMinute : 0
    }

    private func handleHealthKitChange() async {
        guard permitsWork, document.enabled else { return }
        // Enter through the same serialized refresh path as foreground work;
        // an observer callback can arrive while a scope load is in flight.
        await refresh()
    }

    private func clearError(prefix: String) {
        guard lastError?.hasPrefix(prefix) == true else { return }
        lastError = nil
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
