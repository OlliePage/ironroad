import Foundation

/// One switch of the Energy rules, recorded by the server when it first runs
/// with a different rules version. Epochs are append-only history.
public struct RecoveryEnergyRulesEpoch: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let effectiveFrom: Date

    public init(schemaVersion: Int, effectiveFrom: Date) {
        self.schemaVersion = schemaVersion
        self.effectiveFrom = effectiveFrom
    }
}

/// One previous session's pre-modifier XP, for the v2 effort reference.
public struct RecoveryEnergyEffortSample: Sendable, Equatable {
    public let startedAt: Date
    public let effortXP: Double

    public init(startedAt: Date, effortXP: Double) {
        self.startedAt = startedAt
        self.effortXP = effortXP
    }
}

/// What the server needs, beyond the workout itself, to price its debit.
public struct RecoveryEnergyCostContext: Sendable, Equatable {
    public let rules: RecoveryEnergyRules
    public let referenceEfforts: [Double]

    public init(rules: RecoveryEnergyRules, referenceEfforts: [Double]) {
        self.rules = rules
        self.referenceEfforts = referenceEfforts
    }

    public static let v1 = Self(rules: .v1, referenceEfforts: [])
}

/// Which Energy rules applied when. Every fact is judged by the rules in force
/// at its own time, so a switch never rewrites earlier history, and the phone
/// and server derive identical passive ticks on both sides of it.
///
/// Passive recovery in each era is anchored at the later of the ledger's own
/// anchor and the era's start, and its event IDs name the rules version and
/// that anchor, so a v1 interval index is never reinterpreted under v2.
public struct RecoveryEnergyRulesSchedule: Codable, Sendable, Equatable {
    /// Rules before the first epoch. Always v1 on the wire; tests and legacy
    /// single-rules callers may supply custom constants.
    public let base: RecoveryEnergyRules
    public let epochs: [RecoveryEnergyRulesEpoch]

    public static let v1Only = Self()

    public init(base: RecoveryEnergyRules = .v1, epochs: [RecoveryEnergyRulesEpoch] = []) {
        self.base = base
        self.epochs = epochs
    }

    private enum CodingKeys: String, CodingKey { case epochs }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(epochs: try container.decode([RecoveryEnergyRulesEpoch].self, forKey: .epochs))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(epochs, forKey: .epochs)
    }

    @discardableResult
    public func validated() throws -> Self {
        try validateEpochs()
        return self
    }

    /// Kept out of line and returning nothing on purpose. When this loop sat
    /// inside `validated()`, Swift 6.2.4's optimised x86-64 build reused the
    /// error register (r12) as scratch while searching the supported rules,
    /// then returned `self` by tail-calling memcpy without restoring it. Every
    /// schedule with an epoch therefore looked like a thrown error, and the
    /// Linux server crashed recording the v2 switch at boot (11 Oct 2026).
    /// Without a returned value there is no copy to tail-call.
    @inline(never)
    private func validateEpochs() throws {
        var previousVersion = base.schemaVersion
        var previousStart: Date?
        for epoch in epochs {
            guard RecoveryEnergyRules.supported(schemaVersion: epoch.schemaVersion) != nil else {
                throw RecoveryEnergyValidationError.unsupportedSchemaVersion(epoch.schemaVersion)
            }
            guard epoch.effectiveFrom.timeIntervalSince1970.isFinite,
                  previousStart.map({ $0 < epoch.effectiveFrom }) != false else {
                throw RecoveryEnergyValidationError.invalidEventDate
            }
            guard epoch.schemaVersion != previousVersion else {
                throw RecoveryEnergyValidationError.unsupportedSchemaVersion(epoch.schemaVersion)
            }
            previousVersion = epoch.schemaVersion
            previousStart = epoch.effectiveFrom
        }
    }

    /// Unsupported versions resolve to the base rules; `validated()` is the
    /// boundary that refuses them.
    public func rules(at date: Date) -> RecoveryEnergyRules {
        guard let epoch = epochs.last(where: { $0.effectiveFrom <= date }) else { return base }
        return RecoveryEnergyRules.supported(schemaVersion: epoch.schemaVersion) ?? base
    }

    public var latestRules: RecoveryEnergyRules {
        epochs.last.flatMap { RecoveryEnergyRules.supported(schemaVersion: $0.schemaVersion) } ?? base
    }

    /// The union of every era's bounds.
    public var balanceRange: ClosedRange<Int> {
        let all = [base] + epochs.compactMap { RecoveryEnergyRules.supported(schemaVersion: $0.schemaVersion) }
        return all.map(\.minimumBalance).min()!...all.map(\.maximumBalance).max()!
    }

    /// The passive anchor a ledger anchored at `anchor` uses at `date`.
    public func passiveAnchor(for anchor: Date, at date: Date) -> Date {
        guard let epoch = epochs.last(where: { $0.effectiveFrom <= date }) else { return anchor }
        return max(anchor, epoch.effectiveFrom)
    }

    /// The earliest moment from which two schedules may disagree, or nil when
    /// they are identical. Facts before it are unaffected by the change.
    public func firstDifference(from other: Self) -> Date? {
        guard self != other else { return nil }
        for (lhs, rhs) in zip(epochs, other.epochs) where lhs != rhs {
            return min(lhs.effectiveFrom, rhs.effectiveFrom)
        }
        let longer = epochs.count > other.epochs.count ? epochs : other.epochs
        return longer[min(epochs.count, other.epochs.count)].effectiveFrom
    }

    private struct Segment {
        let rules: RecoveryEnergyRules
        let from: Date?
        let until: Date?
    }

    private var segments: [Segment] {
        var result: [Segment] = []
        var rules = base
        var from: Date?
        for epoch in epochs {
            result.append(Segment(rules: rules, from: from, until: epoch.effectiveFrom))
            rules = RecoveryEnergyRules.supported(schemaVersion: epoch.schemaVersion) ?? base
            from = epoch.effectiveFrom
        }
        result.append(Segment(rules: rules, from: from, until: nil))
        return result
    }

    /// Every passive tick effective strictly after `after` and at or before
    /// `through`, for a ledger whose own passive anchor is `anchor`. With no
    /// epochs this reproduces `RecoveryEnergyCalculator.passiveEvents` exactly,
    /// including its event IDs.
    public func passiveEvents(anchor: Date, after: Date, through: Date) -> [RecoveryEnergyEvent] {
        let start = anchor.timeIntervalSince1970
        let lower = after.timeIntervalSince1970
        let upper = through.timeIntervalSince1970
        guard start.isFinite, lower.isFinite, upper.isFinite, upper > lower, upper > start else { return [] }

        var events: [RecoveryEnergyEvent] = []
        for segment in segments {
            let segmentAnchor = max(start, segment.from?.timeIntervalSince1970 ?? -.infinity)
            let until = segment.until?.timeIntervalSince1970 ?? .infinity
            let interval = segment.rules.passiveInterval
            guard segmentAnchor < until, segmentAnchor < upper else { continue }
            // Tick i is effective at anchor + (i + 1) x interval.
            let first = max(0, floor((max(lower, segmentAnchor) - segmentAnchor) / interval))
            // The era bound may admit one tick too many; the guard below drops it.
            let lastByThrough = floor((upper - segmentAnchor) / interval) - 1
            let last = until.isFinite
                ? min(lastByThrough, ceil((until - segmentAnchor) / interval) - 1)
                : lastByThrough
            guard first.isFinite, last.isFinite, last >= first, last < Double(Int.max) else { continue }

            let anchorDate = Date(timeIntervalSince1970: segmentAnchor)
            let token = String(segmentAnchor.bitPattern, radix: 16)
            for index in Int(first)...Int(last) {
                let effectiveAt = anchorDate.addingTimeInterval(Double(index + 1) * interval)
                let instant = effectiveAt.timeIntervalSince1970
                guard instant > lower, instant <= upper, instant < until else { continue }
                events.append(RecoveryEnergyEvent(
                    id: "passive:v\(segment.rules.schemaVersion):\(token):\(index)",
                    kind: .passiveRest,
                    effectiveAt: effectiveAt,
                    requestedDelta: segment.rules.passivePointsPerInterval,
                    title: "Passive recovery",
                    detail: segment.rules.passiveDetail,
                    sleepDurationSeconds: nil
                ))
            }
        }
        return events
    }

    /// One "Standard night" per local calendar day at 07:00, effective after
    /// `after` and at or before `through` (the same window as passive ticks, so
    /// a watermark never repeats or skips a night), only where the era in force
    /// at that instant credits one. Nothing is produced while Sleep recovery is
    /// on. IDs name the local date, so a night is the same fact on every
    /// device; `existingIDs` lets a caller that changed time zone skip dates it
    /// already credited rather than produce a contradictory twin.
    public func assumedNightEvents(
        timeZone: TimeZone,
        after: Date,
        through: Date,
        sleepRecoveryEnabled: Bool,
        existingIDs: Set<String> = []
    ) -> [RecoveryEnergyEvent] {
        guard !sleepRecoveryEnabled,
              after.timeIntervalSince1970.isFinite,
              through.timeIntervalSince1970.isFinite,
              through > after else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = Self.localDateFormatter(timeZone)

        var events: [RecoveryEnergyEvent] = []
        var day = calendar.startOfDay(for: after)
        // A day of slack either side covers a zone whose local date differs
        // from the start instant's; the window test below is what decides.
        day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        var guardCount = 0
        while day <= through, guardCount < 4_000 {
            guardCount += 1
            if let night = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day),
               night > after, night <= through {
                let points = rules(at: night).assumedNightPoints
                let id = RecoveryEnergyEvent.assumedNightIDPrefix + formatter.string(from: night)
                if points > 0, !existingIDs.contains(id) {
                    events.append(RecoveryEnergyEvent(
                        id: id, kind: .sleep, effectiveAt: night, requestedDelta: points,
                        title: "Standard night", detail: nil, sleepDurationSeconds: nil
                    ))
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return events.sorted { $0.effectiveAt < $1.effectiveAt }
    }

    /// The standard-night ID for the local date `instant` falls on. IDs sort
    /// in date order, so callers compare them to bound a range of dates.
    public static func assumedNightID(localDateOf instant: Date, in timeZone: TimeZone) -> String {
        RecoveryEnergyEvent.assumedNightIDPrefix + localDateFormatter(timeZone).string(from: instant)
    }

    private static func localDateFormatter(_ timeZone: TimeZone) -> DateFormatter {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}
