import IronroadCore
import SwiftUI

/// Local presentation progress only. It neither computes XP nor acknowledges
/// receipts; the mounted canonical outcome view owns that existing boundary.
@MainActor
final class PhoneLevelUpSequence: ObservableObject {
    struct Gain: Equatable {
        let skill: Skill
        let before: Int
        let after: Int

        var congratulations: String {
            // The current skill names have regular initial vowel sounds
            // (notably Endurance); no user-supplied noun enters this copy.
            let article = "aeiou".contains(skill.displayName.prefix(1).lowercased()) ? "an" : "a"
            return "Congratulations, you just advanced \(article) \(skill.displayName) level."
        }

        var newLevel: String { "Your \(skill.displayName) level is now \(after)." }
    }

    struct Page: Equatable {
        let gain: Gain
        let number: Int
        let count: Int
        fileprivate let render: PhoneOutcomeRenderTaskIdentity
    }

    private struct Progress {
        let outcome: WorkoutOutcomePayload
        let identity: PhoneOutcomePresentationIdentity
        var consumed: Set<Skill> = []
        var completed = false
    }

    @Published private var progress: Progress?

    static func gains(in item: ProgressionInboxItem) -> [Gain] {
        guard case .outcome(let outcome) = item else { return [] }
        let gains: [Gain]
        if let progression = outcome.progression {
            gains = progression.skills.map { .init(skill: $0.skill, before: $0.levelBefore, after: $0.levelAfter) }
        } else {
            gains = outcome.skillAwards.map { .init(skill: $0.skill, before: $0.levelBefore, after: $0.levelAfter) }
        }
        return Skill.allCases.compactMap { skill in gains.first { $0.skill == skill && $0.after > $0.before } }
    }

    /// Called when this canonical content is mounted, before the render task
    /// yields. A same-event upgrade keeps user progress but adopts its facts.
    func activate(_ outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity) {
        if let progress, progress.outcome == outcome, progress.identity == identity { return }
        let previous = matchingProgress(outcome, identity: identity)
        progress = .init(outcome: outcome, identity: identity,
                         consumed: previous?.consumed ?? [], completed: previous?.completed ?? false)
    }

    var currentPage: Page? {
        guard let progress else { return nil }
        return page(for: progress.outcome, identity: progress.identity)
    }

    /// Pure rendering also supplies the initial page before SwiftUI starts its
    /// task. Construction cannot create seen intent or reset another event.
    func page(for outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity) -> Page? {
        let previous = matchingProgress(outcome, identity: identity)
        guard previous?.completed != true else { return nil }
        let gains = Self.gains(in: .outcome(outcome))
        let remaining = gains.filter { previous?.consumed.contains($0.skill) != true }
        guard let gain = remaining.first else { return nil }
        return .init(gain: gain, number: gains.count - remaining.count + 1, count: gains.count,
            render: .init(eventID: outcome.id, presentation: identity, isCanonical: true,
                          canonicalContent: .outcome(outcome)))
    }

    func advance(_ page: Page) {
        guard page == currentPage, var next = progress else { return }
        next.consumed.insert(page.gain.skill)
        next.completed = page.number == page.count
        progress = next
    }

    func skip(_ page: Page) {
        guard page == currentPage, var next = progress else { return }
        next.completed = true
        progress = next
    }

    /// Whether dismissing this captured notice closes the workout's banner.
    func dismissNotice(_ page: Page) -> Bool {
        guard page == currentPage else { return false }
        advance(page)
        return page.number == page.count
    }

    private func matchingProgress(
        _ outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity
    ) -> Progress? {
        guard let progress, progress.outcome.id == outcome.id, progress.identity == identity else { return nil }
        return progress
    }
}
