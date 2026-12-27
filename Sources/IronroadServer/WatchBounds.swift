import Foundation
import IronroadCore

/// What a request from a Watch's own key is held to and an iPhone's is not
/// (`docs/superpowers/specs/2026-12-26-watch-key-design.md`).
///
/// An outing pays XP and boxes, and neither a weight nor an achievement's outing
/// can be taken back. So a copied key must not be able to send years of them.
/// Each answers the reason for a refusal, or nil.
enum WatchBounds {
    private static let hour: TimeInterval = 60 * 60
    private static let oldestOuting = 30 * 24 * hour
    private static let longestOuting = 48 * hour
    private static let oldestWeight = 24 * hour
    /// The iPhone may send fifty (`DiaryRules`).
    private static let mostAchievementOutings = 5

    private static func refusal(ofOutingFrom start: Date, to end: Date, at now: Date) -> String? {
        guard now.timeIntervalSince(end) <= oldestOuting else { return "ended_too_long_ago" }
        guard end.timeIntervalSince(start) <= longestOuting else { return "lasted_too_long" }
        return nil
    }

    /// A Watch sends only outings that it measured by their distance. Every other
    /// method is the iPhone's, and one brings an XP figure of its own.
    ///
    /// The method as sent is only a label. A time alone, yoga or a pace nobody
    /// could keep can carry it too, so `record`, which is what the server scores,
    /// must come out by its distance as well.
    static func refusal(of outing: HealthActivitySubmission, record: ActivityRecord, at now: Date) -> String? {
        guard outing.method == .performanceDistance,
              let version = ScoringVersion.supported(id: outing.formulaVersion),
              let score = try? ActivityScoring.score(record.evidence(), version: version),
              score.method == .performanceDistance else { return "method_not_allowed" }
        return refusal(ofOutingFrom: outing.startedAt, to: outing.endedAt, at: now)
    }

    /// Every stored outing is judged again on each one that follows, so a Watch
    /// sends a few at a time. One that is refused refuses them all.
    static func refusal(of submission: DiaryOutingSubmission, at now: Date) -> String? {
        guard submission.outings.count <= mostAchievementOutings else { return "too_many_outings" }
        return submission.outings.lazy.compactMap { refusal(ofOutingFrom: $0.startedAt, to: $0.endedAt, at: now) }.first
    }

    static func refusal(ofWeightAt date: Date, at now: Date) -> String? {
        now.timeIntervalSince(date) <= oldestWeight ? nil : "measured_too_long_ago"
    }
}
