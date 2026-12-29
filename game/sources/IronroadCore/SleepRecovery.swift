import Foundation

/// The only sleep states the dependency-free reconciliation layer needs.
///
/// Platform adapters keep a stable asleep/awake value while exact stage identity
/// lives in the optional `SleepRecoverySample.stage` descriptor. Time in bed and
/// unknown future category values never enter this boundary.
public enum SleepRecoverySampleValue: String, Codable, Sendable, Equatable {
    case asleep
    case awake
}

/// Optional local-only detail for an asleep interval. The coarse `value`
/// remains stable so documents written before stage-aware recovery continue to
/// decode. Unknown future values degrade to a neutral stage instead of making
/// the complete Energy document unreadable.
public enum SleepRecoveryStage: String, Codable, Sendable, Equatable {
    case core
    case deep
    case rem
    case unknown

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        self = Self(rawValue: rawValue) ?? .unknown
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A minimal, platform-neutral sleep interval.
///
/// HealthKit UUIDs and source facts remain local to the iPhone. Keeping this
/// type free of HealthKit lets overlap, source-selection and correction rules
/// run identically in package tests and the app.
public struct SleepRecoverySample: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let start: Date
    public let end: Date
    public let value: SleepRecoverySampleValue
    public let stage: SleepRecoveryStage?
    public let sourceKey: String
    public let isUserEntered: Bool
    public let hasSleepStage: Bool
    public let isAppleWatchSource: Bool

    public init(
        id: String,
        start: Date,
        end: Date,
        value: SleepRecoverySampleValue,
        stage: SleepRecoveryStage? = nil,
        sourceKey: String,
        isUserEntered: Bool,
        hasSleepStage: Bool,
        isAppleWatchSource: Bool
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.value = value
        self.stage = stage
        self.sourceKey = sourceKey
        self.isUserEntered = isUserEntered
        self.hasSleepStage = hasSleepStage
        self.isAppleWatchSource = isAppleWatchSource
    }

    /// Structural facts that every platform adapter and persisted descriptor
    /// must agree on. A staged-but-stage-less asleep sample remains valid as a
    /// legacy descriptor so an upgrade can retain its base recovery while a
    /// complete HealthKit read enriches it.
    public var isStructurallyValid: Bool {
        let startSeconds = start.timeIntervalSince1970
        let endSeconds = end.timeIntervalSince1970
        guard !id.isEmpty,
              !sourceKey.isEmpty,
              startSeconds.isFinite,
              endSeconds.isFinite,
              endSeconds > startSeconds
        else { return false }

        switch (value, stage) {
        case (.awake, nil):
            return !hasSleepStage
        case (.awake, .some):
            return false
        case (.asleep, .core), (.asleep, .deep), (.asleep, .rem),
             (.asleep, .unknown):
            return hasSleepStage
        case (.asleep, nil):
            return true
        }
    }

    /// Version-1 documents retained only a fidelity bit for staged sleep. They
    /// need one unanchored read before a Deep interval can be trusted.
    public var requiresStageBackfill: Bool {
        value == .asleep && hasSleepStage && stage == nil
    }
}

/// The selected, unioned source facts for one noon-to-noon UTC bucket.
public struct SleepRecoveryNight: Codable, Sendable, Equatable, Identifiable {
    public let bucket: Int64
    public let selectedSourceKey: String
    public let isUserEntered: Bool
    public let hasSleepStage: Bool
    public let isAppleWatchSource: Bool
    public let start: Date
    public let end: Date
    public let asleepSeconds: TimeInterval
    /// `nil` means exact stages were unavailable. Zero means stages were
    /// present but no unambiguous Deep interval was measured.
    public let deepSleepSeconds: TimeInterval?
    /// `nil` means that the selected source supplied no trustworthy awake
    /// intervals. This is distinct from a measured zero and disables the
    /// continuity term in the Energy formula.
    public let awakeSeconds: TimeInterval?
    public let event: RecoveryEnergyEvent
    public let deepSleepBonusEvent: RecoveryEnergyEvent?

    public var id: String { event.id }
    public var events: [RecoveryEnergyEvent] {
        [event] + [deepSleepBonusEvent].compactMap { $0 }
    }

    public init(
        bucket: Int64,
        selectedSourceKey: String,
        isUserEntered: Bool,
        hasSleepStage: Bool,
        isAppleWatchSource: Bool,
        start: Date,
        end: Date,
        asleepSeconds: TimeInterval,
        deepSleepSeconds: TimeInterval?,
        awakeSeconds: TimeInterval?,
        event: RecoveryEnergyEvent,
        deepSleepBonusEvent: RecoveryEnergyEvent?
    ) {
        self.bucket = bucket
        self.selectedSourceKey = selectedSourceKey
        self.isUserEntered = isUserEntered
        self.hasSleepStage = hasSleepStage
        self.isAppleWatchSource = isAppleWatchSource
        self.start = start
        self.end = end
        self.asleepSeconds = asleepSeconds
        self.deepSleepSeconds = deepSleepSeconds
        self.awakeSeconds = awakeSeconds
        self.event = event
        self.deepSleepBonusEvent = deepSleepBonusEvent
    }
}

/// One atomic anchored-query reconciliation result.
///
/// The app persists `sampleIndex` alongside its HealthKit query anchor. Changed
/// events are explicit upserts and an emptied bucket is an explicit removal, so
/// a repeated callback is a complete no-op.
public struct SleepRecoveryReconciliation: Codable, Sendable, Equatable {
    public let sampleIndex: [String: SleepRecoverySample]
    public let nights: [SleepRecoveryNight]
    public let upsertedEvents: [RecoveryEnergyEvent]
    public let removedEventIDs: [String]

    public init(
        sampleIndex: [String: SleepRecoverySample],
        nights: [SleepRecoveryNight],
        upsertedEvents: [RecoveryEnergyEvent],
        removedEventIDs: [String]
    ) {
        self.sampleIndex = sampleIndex
        self.nights = nights
        self.upsertedEvents = upsertedEvents
        self.removedEventIDs = removedEventIDs
    }
}

/// Pure sleep interval and source reconciliation.
public enum SleepRecoveryReconciler {
    private static let secondsPerDay: TimeInterval = 86_400
    private static let noonOffset: TimeInterval = 43_200

    /// UTC day containing `sampleEnd - 12 hours`.
    ///
    /// No calendar or device timezone participates, so travel cannot create a
    /// second event for the same absolute HealthKit intervals.
    public static func nightBucket(containingSampleEndingAt sampleEnd: Date) -> Int64? {
        let seconds = sampleEnd.timeIntervalSince1970
        guard seconds.isFinite else { return nil }
        let bucket = floor((seconds - noonOffset) / secondsPerDay)
        guard bucket >= Double(Int64.min), bucket <= Double(Int64.max) else {
            return nil
        }
        return Int64(bucket)
    }

    public static let measuredNightIDPrefix = "sleep:v1:"

    public static func eventID(forNightBucket bucket: Int64) -> String {
        measuredNightIDPrefix + String(bucket)
    }

    /// Derives one selected-source night and Energy contribution per bucket.
    public static func nights(
        from samples: [SleepRecoverySample],
        rules: RecoveryEnergyRules = .default
    ) -> [SleepRecoveryNight] {
        let validSamples = samples.filter(isValid)
        let buckets = Dictionary(grouping: validSamples) { sample in
            nightBucket(containingSampleEndingAt: sample.end)
        }

        return buckets.keys.compactMap { $0 }.sorted().compactMap { bucket in
            let samplesInBucket = buckets[bucket] ?? []
            let candidates = Dictionary(grouping: samplesInBucket, by: \.sourceKey)
                .compactMap { sourceKey, sourceSamples in
                    sourceCandidate(
                        sourceKey: sourceKey,
                        samples: sourceSamples
                    )
                }
                .sorted(by: ranksBefore)

            guard let selected = candidates.first else { return nil }
            let requested = RecoveryEnergyCalculator.sleepRestoration(
                asleepSeconds: selected.asleepSeconds,
                awakeSeconds: selected.awakeSeconds,
                rules: rules
            )
            guard requested > 0 else { return nil }

            let durationSeconds = roundedSeconds(selected.asleepSeconds)
            let bonusDeepSleepSeconds = selected.bonusEligibleDeepSleepSeconds
                .map(roundedSeconds)
            let baseEventID = eventID(forNightBucket: bucket)
            let event = RecoveryEnergyEvent(
                id: baseEventID,
                kind: .sleep,
                effectiveAt: selected.end,
                requestedDelta: requested,
                title: "Sleep recovery",
                detail: durationDetail(seconds: durationSeconds),
                sleepDurationSeconds: durationSeconds
            )
            let bonus = RecoveryEnergyCalculator.deepSleepBonus(
                baseRestoration: requested,
                deepSleepSeconds: selected.bonusEligibleDeepSleepSeconds,
                rules: rules
            )
            let bonusEvent = bonus > 0 ? RecoveryEnergyEvent(
                // The base ID is a strict prefix so deterministic same-instant
                // replay presents the ordinary recovery before its top-up.
                id: "\(baseEventID):deep-bonus",
                kind: .sleep,
                effectiveAt: selected.end,
                requestedDelta: bonus,
                title: "Deep sleep bonus",
                detail: bonusDeepSleepSeconds.map(deepSleepDetail),
                sleepDurationSeconds: nil
            ) : nil
            return SleepRecoveryNight(
                bucket: bucket,
                selectedSourceKey: selected.sourceKey,
                isUserEntered: selected.isUserEntered,
                hasSleepStage: selected.hasSleepStage,
                isAppleWatchSource: selected.isAppleWatchSource,
                start: selected.start,
                end: selected.end,
                asleepSeconds: selected.asleepSeconds,
                deepSleepSeconds: selected.deepSleepSeconds,
                awakeSeconds: selected.awakeSeconds,
                event: event,
                deepSleepBonusEvent: bonusEvent
            )
        }
    }

    /// Applies an anchored query's additions and explicit deleted UUIDs, then
    /// diffs the old and new derived events.
    ///
    /// An empty `additions` list removes nothing. Callers must pass an explicit
    /// deleted identifier before known data is removed; that preserves history
    /// when HealthKit read access is absent or revoked.
    ///
    /// `countsNightsEndingAfter` is the rules-v3 boundary with standard
    /// nights: a night ending at or before it was already credited as one
    /// while Sleep recovery was off, so it yields no event to add, change or
    /// remove. Its samples are still indexed, so freshness and later reads see
    /// them. Being a pure filter on both sides of the diff, it keeps a repeated
    /// callback a no-op.
    public static func reconcile(
        existingSamplesByID: [String: SleepRecoverySample],
        additions: [SleepRecoverySample],
        deletedSampleIDs: Set<String>,
        persistedEvents: [RecoveryEnergyEvent] = [],
        authoritativeFullSnapshot: Bool = false,
        rules: RecoveryEnergyRules = .default,
        countsNightsEndingAfter floor: Date? = nil
    ) -> SleepRecoveryReconciliation {
        func counts(_ effectiveAt: Date) -> Bool { floor.map { effectiveAt > $0 } ?? true }
        let validAdditions = additions.filter(isValid)
        let acceptsFullSnapshot = authoritativeFullSnapshot
            && !validAdditions.isEmpty
        let oldIndex = existingSamplesByID.filter {
            $0.key == $0.value.id && isValid($0.value)
        }
        let oldNights = nights(from: Array(oldIndex.values), rules: rules)
        let oldEvents = Dictionary(uniqueKeysWithValues: oldNights
            .flatMap(\.events)
            .filter { counts($0.effectiveAt) }
            .map { ($0.id, $0) })

        // A full query is authoritative only after at least one structurally
        // valid descriptor proves readable HealthKit data. At that point it can
        // also discard legacy descriptors that no longer exist. Empty reads
        // keep the old index because denial and genuine absence are identical.
        var sampleIndex = acceptsFullSnapshot ? [:] : oldIndex
        for id in deletedSampleIDs {
            sampleIndex.removeValue(forKey: id)
        }
        // Anchored results have one current object per UUID. Invalid additions
        // are ignored instead of destroying a previously valid stored sample.
        for sample in validAdditions {
            sampleIndex[sample.id] = sample
        }

        let newNights = nights(from: Array(sampleIndex.values), rules: rules)
        let newEvents = Dictionary(uniqueKeysWithValues: newNights
            .flatMap(\.events)
            .filter { counts($0.effectiveAt) }
            .map { ($0.id, $0) })
        let upsertedEvents = newEvents.values.filter { event in
            oldEvents[event.id] != event
        }.sorted(by: eventOrder)
        var removedEventIDs = Set(oldEvents.keys.filter { newEvents[$0] == nil })

        // After disabling sleep recovery the privacy boundary deliberately
        // clears the sample index but retains derived history. A normal anchored
        // read can only revise buckets represented in its additions. A proven
        // nonempty full snapshot can audit every persisted paired bonus. Empty
        // results remain neutral because HealthKit read denial looks identical.
        let authoritativeBuckets = Set(validAdditions
            .compactMap { nightBucket(containingSampleEndingAt: $0.end) })
        let persistedBonusIDs = Set(persistedEvents
            .filter { $0.isDeepSleepBonus && counts($0.effectiveAt) }
            .map(\.id))
        if acceptsFullSnapshot, !authoritativeBuckets.isEmpty {
            // A nonempty unanchored query proves that HealthKit returned a full
            // readable snapshot for the activation window. Reconcile every
            // persisted paired bonus against it, including nights whose samples
            // were deleted while local sleep descriptors were disabled.
            for bonusID in persistedBonusIDs where newEvents[bonusID] == nil {
                removedEventIDs.insert(bonusID)
            }
        } else {
            for bucket in authoritativeBuckets {
                let bonusID = "\(eventID(forNightBucket: bucket)):deep-bonus"
                if persistedBonusIDs.contains(bonusID), newEvents[bonusID] == nil {
                    removedEventIDs.insert(bonusID)
                }
            }
        }

        return SleepRecoveryReconciliation(
            sampleIndex: sampleIndex,
            nights: newNights,
            upsertedEvents: upsertedEvents,
            removedEventIDs: removedEventIDs.sorted()
        )
    }

    private struct SourceCandidate {
        let sourceKey: String
        let isUserEntered: Bool
        let hasSleepStage: Bool
        let isAppleWatchSource: Bool
        let start: Date
        let end: Date
        let asleepSeconds: TimeInterval
        let deepSleepSeconds: TimeInterval?
        let bonusEligibleDeepSleepSeconds: TimeInterval?
        let awakeSeconds: TimeInterval?
    }

    private static func sourceCandidate(
        sourceKey: String,
        samples: [SleepRecoverySample]
    ) -> SourceCandidate? {
        let asleep = samples.filter { $0.value == .asleep }
        guard !asleep.isEmpty else { return nil }

        let asleepSeconds = unionedDuration(of: asleep)
        guard asleepSeconds.isFinite, asleepSeconds > 0 else { return nil }

        let detailedStages = asleep.filter { sample in
            sample.stage == .core || sample.stage == .deep || sample.stage == .rem
        }
        let deepSleepSeconds: TimeInterval? = detailedStages.isEmpty
            ? nil
            : min(
                asleepSeconds,
                unambiguousDeepDuration(in: detailedStages)
            )
        let automaticDetailedStages = detailedStages.filter { !$0.isUserEntered }
        let bonusEligibleDeepSleepSeconds: TimeInterval? = automaticDetailedStages.isEmpty
            ? nil
            : min(
                asleepSeconds,
                unambiguousDeepDuration(in: automaticDetailedStages)
            )

        let awake = samples.filter { $0.value == .awake }
        let measuredAwakeSeconds = unionedDuration(of: awake)
        let awakeSeconds = measuredAwakeSeconds > 0 ? measuredAwakeSeconds : nil

        guard let start = samples.map(\.start).min(),
              let end = samples.map(\.end).max()
        else { return nil }

        return SourceCandidate(
            sourceKey: sourceKey,
            // A mixed source contains automatic evidence and therefore ranks
            // with automatic sources. HealthKit normally keeps these cohorts
            // separate; this definition also remains deterministic if it does
            // not.
            isUserEntered: asleep.allSatisfy(\.isUserEntered),
            hasSleepStage: asleep.contains(where: \.hasSleepStage),
            isAppleWatchSource: asleep.contains(where: \.isAppleWatchSource),
            start: start,
            end: end,
            asleepSeconds: asleepSeconds,
            deepSleepSeconds: deepSleepSeconds,
            bonusEligibleDeepSleepSeconds: bonusEligibleDeepSleepSeconds,
            awakeSeconds: awakeSeconds
        )
    }

    private static func ranksBefore(_ lhs: SourceCandidate, _ rhs: SourceCandidate) -> Bool {
        if lhs.isUserEntered != rhs.isUserEntered {
            return !lhs.isUserEntered
        }
        if lhs.hasSleepStage != rhs.hasSleepStage {
            return lhs.hasSleepStage
        }
        if lhs.isAppleWatchSource != rhs.isAppleWatchSource {
            return lhs.isAppleWatchSource
        }
        if lhs.asleepSeconds != rhs.asleepSeconds {
            return lhs.asleepSeconds > rhs.asleepSeconds
        }
        return lhs.sourceKey < rhs.sourceKey
    }

    private static func unionedDuration(of samples: [SleepRecoverySample]) -> TimeInterval {
        duration(of: unionedIntervals(of: samples))
    }

    private static func unionedIntervals(
        of samples: [SleepRecoverySample]
    ) -> [(start: Date, end: Date)] {
        let ordered = samples.sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.end < rhs.end
        }
        guard let first = ordered.first else { return [] }

        var result: [(start: Date, end: Date)] = []
        var currentStart = first.start
        var currentEnd = first.end
        for interval in ordered.dropFirst() {
            if interval.start <= currentEnd {
                currentEnd = max(currentEnd, interval.end)
            } else {
                result.append((currentStart, currentEnd))
                currentStart = interval.start
                currentEnd = interval.end
            }
        }
        result.append((currentStart, currentEnd))
        return result
    }

    private static func duration(
        of intervals: [(start: Date, end: Date)]
    ) -> TimeInterval {
        intervals.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }

    private static func unambiguousDeepDuration(
        in detailedStages: [SleepRecoverySample]
    ) -> TimeInterval {
        let deep = unionedIntervals(of: detailedStages.filter { $0.stage == .deep })
        let conflicting = unionedIntervals(of: detailedStages.filter {
            $0.stage == .core || $0.stage == .rem
        })
        let overlap = deep.reduce(0.0) { total, deepInterval in
            total + conflicting.reduce(0.0) { subtotal, otherInterval in
                let start = max(deepInterval.start, otherInterval.start)
                let end = min(deepInterval.end, otherInterval.end)
                return subtotal + max(0, end.timeIntervalSince(start))
            }
        }
        return max(0, duration(of: deep) - overlap)
    }

    private static func isValid(_ sample: SleepRecoverySample) -> Bool {
        sample.isStructurallyValid
    }

    private static func roundedSeconds(_ seconds: TimeInterval) -> Int {
        let rounded = seconds.rounded()
        if rounded >= Double(Int.max) { return Int.max }
        return max(0, Int(rounded))
    }

    private static func durationDetail(seconds: Int) -> String {
        let totalMinutes = Int((Double(seconds) / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        switch (hours, minutes) {
        case (0, let minutes):
            return "\(minutes)m asleep"
        case (let hours, 0):
            return "\(hours)h asleep"
        case (let hours, let minutes):
            return "\(hours)h \(minutes)m asleep"
        }
    }

    private static func deepSleepDetail(seconds: Int) -> String {
        let totalMinutes = Int((Double(seconds) / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        let duration: String
        switch (hours, minutes) {
        case (0, let minutes):
            duration = "\(minutes)m"
        case (let hours, 0):
            duration = "\(hours)h"
        case (let hours, let minutes):
            duration = "\(hours)h \(minutes)m"
        }
        return "\(duration) Deep sleep · 1.1× recovery"
    }

    private static func eventOrder(_ lhs: RecoveryEnergyEvent, _ rhs: RecoveryEnergyEvent) -> Bool {
        if lhs.effectiveAt != rhs.effectiveAt {
            return lhs.effectiveAt < rhs.effectiveAt
        }
        return lhs.id < rhs.id
    }
}
