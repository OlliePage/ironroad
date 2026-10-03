import IronroadCore
import SwiftUI

/// Local presentation progress only. It neither computes XP nor acknowledges
/// receipts; the mounted canonical outcome view owns that existing boundary.
/// Since 14 September the phone shows raised levels only as banners and
/// notification rows, one subject at a time; there is no paged dialog.
@MainActor
final class PhoneLevelUpSequence: ObservableObject {
    struct Gain: Equatable {
        let subject: LevelUpSubject
        let before: Int
        let after: Int

        init(subject: LevelUpSubject, before: Int, after: Int) {
            self.subject = subject
            self.before = before
            self.after = after
        }

        init(skill: Skill, before: Int, after: Int) {
            self.init(subject: .skill(skill), before: before, after: after)
        }

        var congratulations: String {
            // The current subject names have regular initial vowel sounds
            // (notably Endurance); no user-supplied noun enters this copy.
            let article = "aeiou".contains(subject.displayName.prefix(1).lowercased()) ? "an" : "a"
            return "Congratulations, you just advanced \(article) \(subject.displayName) level."
        }

        var newLevel: String { "Your \(subject.displayName) level is now \(after)." }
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
        var consumed: Set<LevelUpSubject> = []
        var completed = false
    }

    @Published private var progress: Progress?

    /// Raised skills in Stats order, then Fitness when the recorded current
    /// Stats raised it. Fitness needs the complete snapshot, so a schema-1
    /// receipt lists skills only.
    static func gains(in item: ProgressionInboxItem) -> [Gain] {
        guard case .outcome(let outcome) = item else { return [] }
        let gains: [Gain]
        if let progression = outcome.progression {
            gains = progression.skills.map { .init(skill: $0.skill, before: $0.levelBefore, after: $0.levelAfter) }
        } else {
            gains = outcome.skillAwards.map { .init(skill: $0.skill, before: $0.levelBefore, after: $0.levelAfter) }
        }
        var ordered = Skill.allCases.compactMap { skill in
            gains.first { $0.subject == .skill(skill) && $0.after > $0.before }
        }
        if let fitness = outcome.progression?.fitnessLevelIncrease {
            ordered.append(.init(subject: .fitness, before: fitness.before, after: fitness.after))
        }
        return ordered
    }

    /// The art beside a retained notification row.
    enum HistoryIcon: Equatable {
        case token(WorkoutOutcomeIconToken)
        /// Several subjects rose at once: the shared levels art (the Skills
        /// tab's, which the Watch complication also uses for total level),
        /// never whichever skill happens to come first in Stats order.
        case levels

        static let levelsAssetName = "NavSkills"
    }

    /// A retained notification row, line by line: the headline gain, then
    /// the other raised skills, then Power on its own line. Power is a
    /// derived level, not a skill, so it is never listed among them.
    struct HistoryCopy: Equatable {
        let title: String
        let headline: String
        let otherSkills: String?
        let power: String?
        let icon: HistoryIcon

        var lines: [String] { [headline] + [otherSkills, power].compactMap { $0 } }
        var body: String { lines.joined(separator: "\n") }
    }

    /// Copy for a retained notification row: the same congratulations as the
    /// banners and pushes, naming every raised subject's recorded final level.
    /// It never counts levels; the stored aggregate title did, and Ollie
    /// rejected that as noise. The headline is the skill that rose furthest
    /// (Stats order breaks a tie).
    static func historyCopy(for gains: [Gain]) -> HistoryCopy? {
        let skills = gains.filter { $0.subject.skill != nil }
        let fitness = gains.first { $0.subject == .fitness }
        var headline = skills.first
        for gain in skills.dropFirst() {
            if let current = headline, gain.after - gain.before > current.after - current.before {
                headline = gain
            }
        }
        guard let lead = headline ?? fitness else { return nil }
        let others = skills.filter { $0.subject != lead.subject }
        let otherSkills: String? = others.isEmpty
            ? nil
            : "Also raised: " + others.map { "\($0.subject.displayName) \($0.after)" }.joined(separator: " · ") + "."
        let power: String? = lead.subject == .fitness ? nil : fitness?.newLevel
        let icon: HistoryIcon = gains.count > 1 ? .levels : .token(lead.subject.iconToken)
        return HistoryCopy(title: "Congratulations!", headline: lead.newLevel,
                           otherSkills: otherSkills, power: power, icon: icon)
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
        let remaining = gains.filter { previous?.consumed.contains($0.subject) != true }
        guard let gain = remaining.first else { return nil }
        return .init(gain: gain, number: gains.count - remaining.count + 1, count: gains.count,
            render: .init(eventID: outcome.id, presentation: identity, isCanonical: true,
                          canonicalContent: .outcome(outcome)))
    }

    func advance(_ page: Page) {
        guard page == currentPage, var next = progress else { return }
        next.consumed.insert(page.gain.subject)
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
