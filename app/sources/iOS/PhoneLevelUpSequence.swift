import IronroadCore
import SwiftUI

/// Local presentation progress only. It neither computes XP nor acknowledges
/// receipts; the mounted canonical outcome view owns that existing boundary.
/// Since 14 September the phone shows raised levels only as banners and
/// notification rows; there is no paged dialog. A won pet comes after the last.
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

        /// Shown on the lamp ritual's result.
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

    struct PetPage: Equatable {
        let pet: Skill
        fileprivate let render: PhoneOutcomeRenderTaskIdentity
    }

    private struct Progress {
        let outcome: WorkoutOutcomePayload
        let identity: PhoneOutcomePresentationIdentity
        var consumed: Set<LevelUpSubject> = []
        var completed = false
        var dismissedPets: Set<Skill> = []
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

    /// Called when this canonical content is mounted, before the render task
    /// yields. A same-event upgrade keeps user progress but adopts its facts.
    func activate(_ outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity) {
        if let progress, progress.outcome == outcome, progress.identity == identity { return }
        let previous = matchingProgress(outcome, identity: identity)
        progress = .init(outcome: outcome, identity: identity,
                         consumed: previous?.consumed ?? [], completed: previous?.completed ?? false,
                         dismissedPets: previous?.dismissedPets ?? [])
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
            render: Self.render(outcome, identity))
    }

    var currentPetPage: PetPage? {
        guard let progress else { return nil }
        return petPage(for: progress.outcome, identity: progress.identity)
    }

    /// One page a won pet, in Stats order, and none while a level is still to be shown.
    func petPage(for outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity) -> PetPage? {
        guard page(for: outcome, identity: identity) == nil else { return nil }
        let dismissed = matchingProgress(outcome, identity: identity)?.dismissedPets ?? []
        guard let pet = outcome.petWins.first(where: { !dismissed.contains($0) }) else { return nil }
        return .init(pet: pet, render: Self.render(outcome, identity))
    }

    private static func render(_ outcome: WorkoutOutcomePayload,
                               _ identity: PhoneOutcomePresentationIdentity) -> PhoneOutcomeRenderTaskIdentity {
        .init(eventID: outcome.id, presentation: identity, isCanonical: true, canonicalContent: .outcome(outcome))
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
        return page.number == page.count && currentPetPage == nil
    }

    /// The same for a won pet's notice.
    func dismissNotice(_ page: PetPage) -> Bool {
        guard page == currentPetPage else { return false }
        progress?.dismissedPets.insert(page.pet)
        return currentPetPage == nil
    }

    private func matchingProgress(
        _ outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity
    ) -> Progress? {
        guard let progress, progress.outcome.id == outcome.id, progress.identity == identity else { return nil }
        return progress
    }
}
