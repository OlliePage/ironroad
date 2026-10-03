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

    /// The icon of a retained notification row. One raised skill keeps its own
    /// artwork; two or more share the Skills tab's icon, because the first
    /// skill's artwork on its own wrongly said only that skill had risen. The
    /// shared icon is chosen here and not added to `WorkoutOutcomeIconToken`,
    /// which is stored and pushed.
    enum HistoryIcon: Equatable {
        case token(WorkoutOutcomeIconToken)
        case levels
    }

    /// A retained notification row: the congratulations, the biggest gain on
    /// its own line, any other skills on a second line, and Power on a line of
    /// its own so it is never read as one more skill.
    struct HistoryCopy: Equatable {
        let title: String
        let headline: String
        let others: String?
        let power: String?
        let icon: HistoryIcon

        /// The whole row as one sentence group for VoiceOver.
        var spoken: String {
            func sentence(_ text: String) -> String { text.hasSuffix(".") ? text : text + "." }
            var parts = [title, sentence(headline)]
            if let others { parts.append(sentence("Also " + others.replacingOccurrences(of: " \u{00B7} ", with: ", "))) }
            if let power { parts.append(sentence(power)) }
            return parts.joined(separator: " ")
        }
    }

    /// Copy for a retained notification row: the same congratulations as the
    /// banners and pushes. It never counts levels; the stored aggregate title
    /// did, and Ollie rejected that as noise. A lone raised subject keeps its
    /// full sentence; with several, the skill that rose furthest leads (ties
    /// keep Stats order), the other skills follow, and Power stands apart.
    static func historyCopy(for gains: [Gain]) -> HistoryCopy? {
        guard let first = gains.first else { return nil }
        if gains.count == 1 {
            return .init(title: "Congratulations!", headline: first.newLevel, others: nil, power: nil,
                         icon: .token(first.subject.iconToken))
        }
        let skills = gains.filter { $0.subject != .fitness }
        let power = gains.first { $0.subject == .fitness }.map { "Power level \($0.after)" }
        guard var lead = skills.first else {
            return .init(title: "Congratulations!", headline: first.newLevel, others: nil, power: nil,
                         icon: .token(first.subject.iconToken))
        }
        for gain in skills.dropFirst() where gain.after - gain.before > lead.after - lead.before { lead = gain }
        let rest = skills.filter { $0.subject != lead.subject }
            .map { "\($0.subject.displayName) \($0.after)" }
        return .init(title: "Congratulations!", headline: "\(lead.subject.displayName) \(lead.after)",
                     others: rest.isEmpty ? nil : rest.joined(separator: " \u{00B7} "), power: power,
                     icon: skills.count > 1 ? .levels : .token(lead.subject.iconToken))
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
