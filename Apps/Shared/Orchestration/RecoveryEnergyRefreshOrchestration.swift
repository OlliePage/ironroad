import IronroadCore
import Foundation

/// Pure policy for the iPhone's serialized Energy refresh loop.
///
/// Keeping queue decisions here makes absence of the optional app-write key a
/// stable, terminal state for a refresh pass rather than an accidental busy
/// loop. The same policy also makes real scope/configuration drift explicit.
public struct RecoveryEnergyRefreshOrchestration: Sendable {
    /// V1 evidence-freshness safety window. This is not a physiological claim;
    /// it only bounds how long an old local sleep fact may authorize XP.
    public static let sleepEvidenceMaximumAge: TimeInterval = 20 * 60 * 60

    public struct Identity: Sendable, Equatable {
        public let scope: String
        public let configurationVersion: Int

        public init(scope: String, configurationVersion: Int) {
            self.scope = scope
            self.configurationVersion = configurationVersion
        }
    }

    public enum QueueReason: Sendable, Equatable {
        case concurrentRequest
        case scopeDrift
        case configurationDrift
        case staleXPClaim
        case sleepSettingChanged
    }

    public enum XPConfigurationDisposition: Sendable, Equatable {
        case proceed
        /// The server's deadline remains the authoritative neutral fallback.
        case leavePending
        case restartForDrift
    }

    public enum ChallengeCursorDisposition: Sendable, Equatable {
        case drainWorkoutDebits
        case finalize
        /// A debit landed after the challenge snapshot. Re-read the challenge
        /// page so its high-water and nonce come from one newer transaction.
        case refetchChallenges
    }

    public enum AuthoritativeSleepReadDisposition: Sendable, Equatable {
        case acceptCursor
        case retryUnanchored
    }

    public private(set) var refreshQueued = false
    public private(set) var queuedReason: QueueReason?
    public private(set) var lastObservedXPChallengeWorkoutIDs: Set<String>?

    public init() {}

    public mutating func beginPass() {
        refreshQueued = false
        queuedReason = nil
    }

    public mutating func queue(_ reason: QueueReason) {
        guard !refreshQueued else { return }
        refreshQueued = true
        queuedReason = reason
    }

    /// Returns true when workout history may have crossed a terminal boundary.
    /// The first authoritative empty set also emits once so a concurrently
    /// loaded pending UI cannot remain stale after the server deadline wins.
    public mutating func observeXPChallengeWorkoutIDs(
        _ workoutIDs: Set<String>
    ) -> Bool {
        defer { lastObservedXPChallengeWorkoutIDs = workoutIDs }
        guard let previous = lastObservedXPChallengeWorkoutIDs else {
            return workoutIDs.isEmpty
        }
        return !previous.subtracting(workoutIDs).isEmpty
    }

    /// A persisted sleep opt-in/out changes which evidence is authoritative.
    /// Both directions therefore require the complete refresh pipeline, not a
    /// HealthKit-only pull.
    @discardableResult
    public mutating func queueFullRefreshAfterPersistedSleepChange(
        from previousValue: Bool,
        to newValue: Bool
    ) -> Bool {
        guard previousValue != newValue else { return false }
        queue(.sleepSettingChanged)
        return true
    }

    /// Decides whether phase two may use the current read/write credentials.
    /// Missing or internally inconsistent credentials leave the claim pending;
    /// they never request another identical pass. Only evidence that the active
    /// refresh identity moved queues a restart.
    public mutating func xpConfigurationDisposition(
        refreshIdentity: Identity,
        activeScope: String?,
        currentScope: String,
        currentConfigurationVersion: Int,
        hasReadConfiguration: Bool,
        hasWriteConfiguration: Bool,
        readAndWriteURLsMatch: Bool
    ) -> XPConfigurationDisposition {
        if activeScope != refreshIdentity.scope
            || currentScope != refreshIdentity.scope {
            queue(.scopeDrift)
            return .restartForDrift
        }
        if currentConfigurationVersion != refreshIdentity.configurationVersion {
            queue(.configurationDrift)
            return .restartForDrift
        }
        guard hasReadConfiguration,
              hasWriteConfiguration,
              readAndWriteURLsMatch else {
            return .leavePending
        }
        return .proceed
    }

    /// Queues once when an awaited phase observed a different active refresh
    /// identity. Stable optional-credential absence is deliberately unrelated.
    @discardableResult
    public mutating func queueIfIdentityDrifted(
        refreshIdentity: Identity,
        activeScope: String?,
        currentScope: String,
        currentConfigurationVersion: Int
    ) -> Bool {
        if activeScope != refreshIdentity.scope
            || currentScope != refreshIdentity.scope {
            queue(.scopeDrift)
            return true
        }
        if currentConfigurationVersion != refreshIdentity.configurationVersion {
            queue(.configurationDrift)
            return true
        }
        return false
    }

    public static func challengeCursorDisposition(
        localCursor: Int64,
        requiredCursor: Int64
    ) -> ChallengeCursorDisposition {
        if localCursor < requiredCursor { return .drainWorkoutDebits }
        if localCursor > requiredCursor { return .refetchChallenges }
        return .finalize
    }

    /// An empty or awake-only full read cannot distinguish genuinely absent
    /// asleep data from a privacy-hidden result. Keep the unanchored cursor and
    /// authoritative/backfill flags until canonical asleep coverage arrives.
    public static func authoritativeSleepReadDisposition(
        authoritativeEvidencePending: Bool,
        hasUsableAsleepCoverage: Bool
    ) -> AuthoritativeSleepReadDisposition {
        authoritativeEvidencePending && !hasUsableAsleepCoverage
            ? .retryUnanchored
            : .acceptCursor
    }

    /// HealthKit can return awake descriptors while providing no usable sleep
    /// restoration evidence. Only a canonical night containing structurally
    /// valid asleep coverage at/after activation closes this evidence gate.
    public static func hasUsableSleepEvidence(
        samples: [SleepRecoverySample],
        activationAt: Date
    ) -> Bool {
        !canonicalSleepEvidence(
            samples: samples,
            activationAt: activationAt
        ).nights.isEmpty
    }

    /// A complete sleep-enabled XP claim needs a recent canonical asleep night
    /// that had ended by the workout boundary. Exactly 20 hours is accepted;
    /// any older fact, future-ending night, awake-only result or empty/revoked
    /// read remains pending for the neutral server fallback.
    public static func hasFreshSleepEvidence(
        samples: [SleepRecoverySample],
        activationAt: Date,
        workoutStartedAt: Date,
        maximumAge: TimeInterval = sleepEvidenceMaximumAge
    ) -> Bool {
        let started = workoutStartedAt.timeIntervalSince1970
        guard started.isFinite, maximumAge.isFinite, maximumAge >= 0 else {
            return false
        }
        let evidence = canonicalSleepEvidence(
            samples: samples,
            activationAt: activationAt
        )
        let latestEligibleEnd = evidence.nights
            .map(\.end)
            .filter { $0 <= workoutStartedAt }
            .max()
        guard let latestEligibleEnd else { return false }
        let age = workoutStartedAt.timeIntervalSince(latestEligibleEnd)
        return age >= 0 && age <= maximumAge
    }

    /// Sleep is optional. Opting out is complete evidence for the workout and
    /// uses workout/passive facts alone; opting in requires a successful,
    /// authoritative, stage-migrated read plus one fresh canonical night.
    public static func hasCompleteSleepEvidence(
        sleepRecoveryEnabled: Bool,
        lastRefreshFailed: Bool,
        stageBackfillPending: Bool,
        authoritativeReadPending: Bool,
        samples: [SleepRecoverySample],
        activationAt: Date,
        workoutStartedAt: Date
    ) -> Bool {
        guard sleepRecoveryEnabled else { return true }
        guard !lastRefreshFailed,
              !stageBackfillPending,
              !authoritativeReadPending else {
            return false
        }
        return hasFreshSleepEvidence(
            samples: samples,
            activationAt: activationAt,
            workoutStartedAt: workoutStartedAt
        )
    }

    /// A complete claim needs every passive interval due at the workout start
    /// to be durably materialized. A start beyond the exact refresh clock is
    /// intentionally incomplete, even when it falls before the next interval.
    public static func hasCompletePassiveEvidence(
        activationAt: Date,
        lastMaterializedIntervalIndex: Int?,
        workoutStartedAt: Date,
        materializedThrough: Date,
        rules: RecoveryEnergyRules = .default
    ) -> Bool {
        let activation = activationAt.timeIntervalSince1970
        let started = workoutStartedAt.timeIntervalSince1970
        let through = materializedThrough.timeIntervalSince1970
        guard activation.isFinite,
              started.isFinite,
              through.isFinite,
              started >= activation,
              started <= through,
              (lastMaterializedIntervalIndex ?? -1) >= -1 else {
            return false
        }
        return RecoveryEnergyCalculator.passiveEvents(
            activationAt: activationAt,
            after: lastMaterializedIntervalIndex,
            through: workoutStartedAt,
            rules: rules
        ).isEmpty
    }

    /// Schedule-aware completeness: every passive tick due before the workout
    /// start, under whichever rules were in force, is already in the ledger.
    /// `passiveAnchor` is where ticks count from on a ledger that carried on
    /// another device's Energy; it is the activation on any other.
    public static func hasCompletePassiveEvidence(
        activationAt: Date,
        passiveAnchor: Date? = nil,
        schedule: RecoveryEnergyRulesSchedule,
        events: [RecoveryEnergyEvent],
        workoutStartedAt: Date,
        materializedThrough: Date
    ) -> Bool {
        let activation = activationAt.timeIntervalSince1970
        let started = workoutStartedAt.timeIntervalSince1970
        let through = materializedThrough.timeIntervalSince1970
        guard activation.isFinite, started.isFinite, through.isFinite,
              started >= activation, started <= through else {
            return false
        }
        return schedule.passiveEvents(
            anchor: passiveAnchor ?? activationAt,
            after: passiveWatermark(events: events, activationAt: activationAt),
            through: workoutStartedAt
        ).isEmpty
    }

    /// The newest materialised passive tick, or the activation itself. Passive
    /// facts are never pruned, so the ledger is its own watermark.
    public static func passiveWatermark(events: [RecoveryEnergyEvent], activationAt: Date) -> Date {
        events.lazy.filter { $0.kind == .passiveRest }.map(\.effectiveAt).max().map { max($0, activationAt) }
            ?? activationAt
    }

    /// Where the next standard night search starts: the newest one already
    /// credited, the instant Sleep recovery was last switched off, or the
    /// ledger's activation, whichever is latest. Standard nights are ordinary
    /// ledger events, so like passive ticks the ledger is its own watermark.
    public static func assumedNightWatermark(
        events: [RecoveryEnergyEvent], activationAt: Date, standardNightsFrom: Date?
    ) -> Date {
        let newest = events.lazy.filter(\.isAssumedNight).map(\.effectiveAt).max()
        return [activationAt, standardNightsFrom, newest].compactMap { $0 }.max() ?? activationAt
    }

    /// A standard night at local 07:00 stands for the sleep that ended that
    /// morning, and real sleep often ends after 07:00. Any sleep ending within
    /// this window after a standard night is that same night.
    public static let sameNightWindow: TimeInterval = 12 * 60 * 60

    /// How long Health may show no real night before standard ones count
    /// again. Two real nights are never this far apart in a week of ordinary
    /// sleep, lie-ins included; after a missed one it falls that evening.
    public static let missingNightWait: TimeInterval = 36 * 60 * 60

    /// Whether the standard night of `morning` stands in for one nobody
    /// recorded: no real night ended within `sameNightWindow` of it, and those
    /// either side of it are at least `missingNightWait` apart. Until a later
    /// one comes the far side is `now`. With no earlier one the near side is
    /// `since`, the instant Health has been read from.
    public static func nightIsMissing(at morning: Date, realNightEnds: [Date], since: Date, now: Date) -> Bool {
        let before = realNightEnds.filter { $0 <= morning }.max()
        let after = realNightEnds.filter { $0 > morning }.min()
        if let before, morning.timeIntervalSince(before) < sameNightWindow { return false }
        if let after, after.timeIntervalSince(morning) <= sameNightWindow { return false }
        return (after ?? now).timeIntervalSince(before ?? since) >= missingNightWait
    }

    /// Measured sleep counts only for nights ending after this: the newest
    /// standard night plus `sameNightWindow`, or no limit when none was ever
    /// credited. These stay in the ledger, so the ledger is the durable record
    /// and nothing else needs persisting when sleep is turned on. One that
    /// only stands in for a real night gives way to it, and is left out here.
    public static func measuredSleepFloor(events: [RecoveryEnergyEvent]) -> Date? {
        events.lazy.filter(\.isAssumedNight).map(\.effectiveAt).max()?.addingTimeInterval(sameNightWindow)
    }

    /// Where standard nights start when Sleep recovery is turned off: the
    /// switch-off instant, or later when a measured night already covers that
    /// morning (sleep ending 06:30, switched off at 06:40, before 07:00).
    public static func standardNightsStart(disabledAt: Date, events: [RecoveryEnergyEvent]) -> Date {
        let newestMeasured = events.lazy
            .filter { $0.id.hasPrefix(SleepRecoveryReconciler.measuredNightIDPrefix) && !$0.isDeepSleepBonus }
            .map(\.effectiveAt).max()
        return max(disabledAt, newestMeasured?.addingTimeInterval(sameNightWindow) ?? disabledAt)
    }

    /// When the night before a workout at `instant` is taken as missing, if
    /// Health still lacks it: 19:00 that day, `sameNightWindow` after 07:00.
    public static func lastNightIsAwaitedUntil(_ instant: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: instant) ?? instant
    }

    private static func canonicalSleepEvidence(
        samples: [SleepRecoverySample],
        activationAt: Date
    ) -> (samples: [SleepRecoverySample], nights: [SleepRecoveryNight]) {
        guard activationAt.timeIntervalSince1970.isFinite else {
            return ([], [])
        }
        let relevant = samples.filter {
            $0.isStructurallyValid && $0.end >= activationAt
        }
        return (
            relevant,
            SleepRecoveryReconciler.nights(from: relevant)
        )
    }
}

public enum RecoveryEnergyXPOutboxRequestError: Error, Sendable, Equatable {
    case invalidBody
    case bodyDoesNotMatchAttestation
}

/// One durable second-phase request, including the exact bytes that URLSession
/// must retry. The custom decoder accepts the original typed-only outbox value
/// and synthesizes its one canonical sorted-key body for a safe migration.
public struct RecoveryEnergyXPOutboxRequest: Codable, Sendable, Equatable {
    public static let maximumBodyBytes = 64 * 1_024

    public let attestation: RecoveryEnergyXPAttestationPayload
    public let body: Data
    public private(set) var requiresPersistenceMigration: Bool

    public init(attestation: RecoveryEnergyXPAttestationPayload) throws {
        let attestation = try attestation.validated()
        self.attestation = attestation
        body = try Self.sortedBody(for: attestation)
        requiresPersistenceMigration = false
    }

    private enum CodingKeys: String, CodingKey {
        case attestation
        case body
    }

    public init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           container.contains(.attestation) {
            attestation = try container.decode(
                RecoveryEnergyXPAttestationPayload.self,
                forKey: .attestation
            )
            body = try container.decode(Data.self, forKey: .body)
            requiresPersistenceMigration = false
        } else {
            let legacy = try RecoveryEnergyXPAttestationPayload(from: decoder)
            attestation = try legacy.validated()
            body = try Self.sortedBody(for: attestation)
            requiresPersistenceMigration = true
        }
        _ = try validated()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(attestation, forKey: .attestation)
        try container.encode(body, forKey: .body)
    }

    @discardableResult
    public func validated() throws -> Self {
        let attestation = try attestation.validated()
        guard !body.isEmpty, body.count <= Self.maximumBodyBytes else {
            throw RecoveryEnergyXPOutboxRequestError.invalidBody
        }
        let decoded: RecoveryEnergyXPAttestationPayload
        do {
            decoded = try JSONDecoder().decode(
                RecoveryEnergyXPAttestationPayload.self,
                from: body
            )
        } catch {
            throw RecoveryEnergyXPOutboxRequestError.invalidBody
        }
        guard try decoded.validated() == attestation else {
            throw RecoveryEnergyXPOutboxRequestError
                .bodyDoesNotMatchAttestation
        }
        return self
    }

    /// Clears the in-memory compatibility marker. Encoding always writes the
    /// body-bearing shape, so the caller must durably save this value before a
    /// migrated legacy request is allowed onto the network.
    public func persisted() throws -> Self {
        var copy = try validated()
        copy.requiresPersistenceMigration = false
        return copy
    }

    public static func sortedBody(
        for attestation: RecoveryEnergyXPAttestationPayload
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(try attestation.validated())
    }
}

public enum RecoveryEnergyXPOutboxPolicy {
    public static let maximumExistingAttemptsPerRefresh = 50

    public static func orderedWorkoutIDs(
        in outbox: [String: RecoveryEnergyXPOutboxRequest],
        limit: Int = maximumExistingAttemptsPerRefresh
    ) -> [String] {
        guard limit > 0 else { return [] }
        return outbox.values.sorted {
            if $0.attestation.computedAt != $1.attestation.computedAt {
                return $0.attestation.computedAt < $1.attestation.computedAt
            }
            return $0.attestation.workoutID < $1.attestation.workoutID
        }
        .prefix(limit)
        .map(\.attestation.workoutID)
    }

    /// Challenge polling must never replace bytes that may already have been
    /// committed by the server while its response was lost.
    @discardableResult
    public static func insertIfAbsent(
        _ request: RecoveryEnergyXPOutboxRequest,
        workoutID: String,
        into outbox: inout [String: RecoveryEnergyXPOutboxRequest]
    ) -> Bool {
        guard request.attestation.workoutID == workoutID,
              outbox[workoutID] == nil else {
            return false
        }
        outbox[workoutID] = request
        return true
    }

    /// An empty challenge list is an authoritative statement that the server
    /// has no pending XP work. This is the only list response allowed to retire
    /// requests absent from the response: nonempty pages may be capped.
    @discardableResult
    public static func clearAfterAuthoritativeEmptyChallengeSet(
        challengeWorkoutIDs: Set<String>,
        outbox: inout [String: RecoveryEnergyXPOutboxRequest]
    ) -> Bool {
        guard challengeWorkoutIDs.isEmpty, !outbox.isEmpty else {
            return false
        }
        outbox.removeAll(keepingCapacity: false)
        return true
    }
}

/// Shared, deterministic cap for challenge re-fetches. A continuously moving
/// feed cannot hold one foreground refresh open forever.
public struct RecoveryEnergyXPChallengePageBudget: Sendable, Equatable {
    public static let defaultMaximumAttempts = 10

    public let maximumAttempts: Int
    public private(set) var attempts = 0

    public init(maximumAttempts: Int = Self.defaultMaximumAttempts) {
        precondition(maximumAttempts > 0)
        self.maximumAttempts = maximumAttempts
    }

    public mutating func beginAttempt() -> Bool {
        guard attempts < maximumAttempts else { return false }
        attempts += 1
        return true
    }
}
