import Foundation

/// The comeback bonus: the first session back after seven days or more
/// without one pays double, at most once every four weeks
/// (`ironroad-app-spec.md`, "Bonus XP events"). It multiplies with every
/// other session bonus and has no cap (decision 2,
/// `docs/product/2026-09-06-grill-session-decisions.md`).
///
/// A value is the record of a bonus already earned: what it multiplied by,
/// and when the gap before it began.
public struct Comeback: Codable, Sendable, Equatable {
    public static let multiplier = 2.0
    public static let minimumGap: TimeInterval = 7 * 86_400
    /// The least time between two sessions it doubles. Without it, someone who
    /// trains every eighth day would be paid double every time.
    public static let minimumWait: TimeInterval = 28 * 86_400

    public let multiplier: Double
    /// When the last session before the gap ended.
    public let gapStartedAt: Date

    public init(gapStartedAt: Date, multiplier: Double = Comeback.multiplier) {
        self.multiplier = multiplier
        self.gapStartedAt = gapStartedAt
    }

    /// A gap that has already paid: from the end of the session before it to
    /// the start of the session it doubled, as both were when it paid.
    public struct PaidGap: Sendable, Equatable {
        public let startedAt: Date
        public let endedAt: Date

        public init(startedAt: Date, endedAt: Date) {
            self.startedAt = startedAt
            self.endedAt = endedAt
        }
    }

    /// What a session starting at `start` earns, when the latest session
    /// before it ended at `previousEnd`. The gap runs from that end to this
    /// start, so a session that touches or overlaps an earlier one has none,
    /// and the first session ever is not a return.
    ///
    /// No stretch of rest pays twice. A session that arrives late, or whose
    /// predecessor has since been edited or removed, can measure a paid gap
    /// again from another end, so only the rest since the last paid gap ended
    /// counts. Nor do two doubled sessions start within `minimumWait` of each
    /// other, whichever of them arrives first.
    public static func earned(start: Date, previousEnd: Date?, paidGaps: [PaidGap] = []) -> Comeback? {
        guard let previousEnd else { return nil }
        let unpaidFrom = paidGaps.filter { $0.startedAt < start }.map(\.endedAt).reduce(previousEnd, max)
        guard start.timeIntervalSince(unpaidFrom) >= minimumGap,
              paidGaps.allSatisfy({ abs(start.timeIntervalSince($0.endedAt)) >= minimumWait }) else { return nil }
        return Comeback(gapStartedAt: unpaidFrom)
    }

    /// What counts as training: everything but mindful minutes. Ollie: "gym
    /// sessions and recorded activities count as training; mindful minutes
    /// don't" (`docs/product/2026-12-22-owner-answers.md`, answer 5).
    ///
    /// `derivedAwardSource` is nil for a gym workout or a recorded activity,
    /// and names the source of an award the phone scored itself. Such an
    /// award ends a gap but is never doubled for one: it says when its
    /// session ended and not when it began, so there is no gap to measure.
    public static func countsAsSession(derivedAwardSource: String?) -> Bool {
        derivedAwardSource != "healthkit.mindful-minutes"
    }
}
