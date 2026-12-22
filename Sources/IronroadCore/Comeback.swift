import Foundation

/// The comeback bonus: the first session back after seven days or more
/// without one pays double (`ironroad-app-spec.md`, "Bonus XP events"). It
/// multiplies with every other session bonus and has no cap (decision 2,
/// `docs/product/2026-09-06-grill-session-decisions.md`).
///
/// A value is the record of a bonus already earned: what it multiplied by,
/// and when the gap before it began.
public struct Comeback: Codable, Sendable, Equatable {
    public static let multiplier = 2.0
    public static let minimumGap: TimeInterval = 7 * 86_400

    public let multiplier: Double
    /// When the last session before the gap ended.
    public let gapStartedAt: Date

    public init(gapStartedAt: Date, multiplier: Double = Comeback.multiplier) {
        self.multiplier = multiplier
        self.gapStartedAt = gapStartedAt
    }

    /// A gap that has already paid: from the end of the session before it to
    /// the start of the session it doubled.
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
    /// One gap pays once. A session that arrives late, or whose predecessor
    /// has since been edited or removed, can measure the same gap from
    /// another end, so starting inside a paid gap counts as the same gap too.
    public static func earned(start: Date, previousEnd: Date?, paidGaps: [PaidGap] = []) -> Comeback? {
        guard let previousEnd, start.timeIntervalSince(previousEnd) >= minimumGap,
              !paidGaps.contains(where: { $0.startedAt == previousEnd || ($0.startedAt < start && start <= $0.endedAt) })
        else { return nil }
        return Comeback(gapStartedAt: previousEnd)
    }

    /// What counts as a session, both to end a gap and to earn the bonus: a
    /// scored gym workout, and a recorded activity with its own award.
    /// Mindful minutes and every other derived award do neither.
    ///
    /// [ASSUMPTION] The spec says only "no training". Which records that
    /// means is Ollie's to confirm, and this is the one place that decides.
    public static func countsAsSession(sourceID: String) -> Bool {
        !DerivedAwards.isDerivedAwardID(sourceID)
    }
}
