import Foundation

/// Decision D4: when a Hevy row and a Health workout are the same effort.
/// Pure and total: the same inputs in any order give the same decision.
public enum ActivityMatching {

    public struct Rules: Sendable, Equatable {
        /// Owner decision 4 (27 September 2026): seconds either side of the Hevy workout a Health
        /// window may reach and still count as "inside" it.
        public let timingGraceSeconds: Double
        /// D4's "within 5 per cent", measured against the larger figure.
        public let figureTolerance: Double

        public static let v1 = Rules(timingGraceSeconds: 300, figureTolerance: 0.05)
    }

    public struct Candidate: Sendable, Equatable {
        public let record: ActivityRecord
        public let activityID: String
        /// False when that activity already holds a founding, linked or
        /// pending record from the newcomer's source.
        public let isOpenToNewcomerSource: Bool

        public init(record: ActivityRecord, activityID: String, isOpenToNewcomerSource: Bool) {
            self.record = record
            self.activityID = activityID
            self.isOpenToNewcomerSource = isOpenToNewcomerSource
        }
    }

    public enum Decision: Sendable, Equatable {
        case found
        case sure(Candidate)
        case doubtful(Candidate)
    }

    public enum EvidenceRank: Int, Sendable, Comparable {
        case nothing, duration, heartRate, distance, power
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public static func decide(newcomer: ActivityRecord, candidates: [Candidate], rules: Rules = .v1) -> Decision {
        let eligible = candidates.filter { candidate in
            candidate.record.source != newcomer.source
                && candidate.record.activity == newcomer.activity
                && candidate.isOpenToNewcomerSource
                && timingAgrees(newcomer, candidate.record, graceSeconds: rules.timingGraceSeconds)
        }
        guard !eligible.isEmpty else { return .found }
        let comparisons = eligible.map { ($0, figures(newcomer, $0.record, tolerance: rules.figureTolerance)) }
        let sure = comparisons.filter { $0.1.isSure }.map(\.0)
        if sure.count == 1 { return .sure(sure[0]) }
        let pool = sure.isEmpty ? comparisons : comparisons.filter { $0.1.isSure }
        let closest = pool.min { lhs, rhs in
            let l = (lhs.1.worstDifference, abs(lhs.0.record.windowEnd.timeIntervalSince(newcomer.windowEnd)), lhs.0.record.recordID)
            let r = (rhs.1.worstDifference, abs(rhs.0.record.windowEnd.timeIntervalSince(newcomer.windowEnd)), rhs.0.record.recordID)
            return l < r
        }!
        return .doubtful(closest.0)
    }

    /// How much of its time an Apple Health recording must share with another
    /// before the player is asked whether they are one outing.
    public static let sameSourceShare = 0.95

    /// Overlap divided by the shorter of the two windows. Nobody runs twice at
    /// once, so a short recording inside a long one shares all of its time.
    public static func sharedTime(_ a: ActivityRecord, _ b: ActivityRecord) -> Double {
        let shorter = min(a.windowEnd.timeIntervalSince(a.windowStart), b.windowEnd.timeIntervalSince(b.windowStart))
        guard shorter > 0 else { return 0 }
        return max(0, min(a.windowEnd, b.windowEnd).timeIntervalSince(max(a.windowStart, b.windowStart))) / shorter
    }

    /// The recording this one may be a second copy of, when two apps put one
    /// outing in Apple Health. It is always asked about and never joined
    /// unasked: `decide` compares Hevy with Health only, so both would be paid.
    /// `standing` holds records that are paid, or stand for a paid one.
    public static func sameSourceDouble(newcomer: ActivityRecord, standing: [Candidate]) -> Candidate? {
        guard newcomer.source == .health else { return nil }
        return standing
            .filter { $0.record.source == .health && $0.record.activity == newcomer.activity && $0.record.recordID != newcomer.recordID }
            .map { (candidate: $0, share: sharedTime(newcomer, $0.record)) }
            .filter { $0.share >= sameSourceShare }
            .min { ($1.share, $0.candidate.record.recordID) < ($0.share, $1.candidate.record.recordID) }?.candidate
    }

    /// The Health window inside the Hevy window, widened by the grace.
    public static func timingAgrees(_ a: ActivityRecord, _ b: ActivityRecord, graceSeconds: Double) -> Bool {
        guard a.source != b.source else { return false }
        let (hevy, health) = a.source == .hevy ? (a, b) : (b, a)
        return health.windowStart >= hevy.windowStart.addingTimeInterval(-graceSeconds)
            && health.windowEnd <= hevy.windowEnd.addingTimeInterval(graceSeconds)
    }

    public static func rank(_ record: ActivityRecord, rules: ActivityScoring.Rules) -> EvidenceRank {
        let entry = rules.registry[record.activity]
        let timed = usable(record.activeSeconds)
        if entry?.referenceWatts != nil, usable(record.averageWatts), timed { return .power }
        if entry?.referenceSpeedMetresPerSecond != nil, usable(record.distanceMetres), timed { return .distance }
        if record.heartRateBaseXP.map({ $0.isFinite && $0 >= 0 }) == true { return .heartRate }
        if timed || usable(record.elapsedSeconds) { return .duration }
        return .nothing
    }

    /// Richer evidence pays; a tie goes to Health (owner decision 5). Symmetric.
    public static func payingRecord(_ a: ActivityRecord, _ b: ActivityRecord, rules: ActivityScoring.Rules) -> ActivityRecord {
        let (ra, rb) = (rank(a, rules: rules), rank(b, rules: rules))
        if ra != rb { return ra > rb ? a : b }
        return a.source == .health ? a : b
    }

    struct FigureComparison {
        let comparable: Int
        let worstDifference: Double
        let allAgree: Bool
        var isSure: Bool { comparable > 0 && allAgree }
    }

    static func figures(_ a: ActivityRecord, _ b: ActivityRecord, tolerance: Double) -> FigureComparison {
        var comparable = 0
        var worst = 0.0
        var allAgree = true
        for (x, y) in [(a.distanceMetres, b.distanceMetres), (a.activeSeconds, b.activeSeconds)] {
            guard let x, let y, usable(x), usable(y) else { continue }
            comparable += 1
            let difference = abs(x - y) / max(x, y)
            worst = max(worst, difference)
            if abs(x - y) > tolerance * max(x, y) { allAgree = false }
        }
        return FigureComparison(comparable: comparable, worstDifference: comparable == 0 ? .infinity : worst, allAgree: allAgree)
    }

    private static func usable(_ value: Double?) -> Bool { value.map { $0.isFinite && $0 > 0 } ?? false }
}
