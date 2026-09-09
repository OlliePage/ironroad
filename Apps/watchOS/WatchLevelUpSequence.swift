import IronroadCore
import SwiftUI

struct WatchLevelUpGain: Sendable, Equatable {
    let skill: Skill
    let before: Int
    let after: Int

    var congratulations: String {
        let difference = after - before
        let article = "aeiou".contains(skill.displayName.prefix(1).lowercased()) ? "an" : "a"
        return difference == 1
            ? "Congratulations!\nYou advanced \(article) \(skill.displayName) level."
            : "Congratulations!\nYou advanced \(difference) \(skill.displayName) levels."
    }
    var newLevel: String { "Your \(skill.displayName) level is now \(after)." }

    static func gains(in item: ProgressionInboxItem) -> [Self] {
        guard case .outcome(let outcome) = item else { return [] }
        let rows: [Self]
        if let progression = outcome.progression {
            rows = progression.skills.map { .init(skill: $0.skill, before: $0.levelBefore, after: $0.levelAfter) }
        } else {
            rows = outcome.skillAwards.map { .init(skill: $0.skill, before: $0.levelBefore, after: $0.levelAfter) }
        }
        return Skill.allCases.compactMap { skill in rows.first { $0.skill == skill && $0.after > $0.before } }
    }
}

/// Presentation progress only. The coordinator still owns canonical acceptance,
/// haptics, rendered receipts and navigation. A frame captures the accepted UUID,
/// generation and immutable facts, so delayed controls cannot affect a successor.
@MainActor
final class WatchLevelUpSequence: ObservableObject {
    struct Frame: Equatable {
        let presentation: WatchCanonicalPresentation
        fileprivate(set) var reducer: WatchOutcomeReducer
    }

    @Published private(set) var currentFrame: Frame?

    func frame(for presentation: WatchCanonicalPresentation, reduceMotion: Bool = false) -> Frame? {
        guard case .outcome(let outcome) = presentation.item else { return nil }
        if let currentFrame, currentFrame.presentation.id == presentation.id,
           currentFrame.presentation.generation == presentation.generation,
           currentFrame.presentation.item.id == presentation.item.id {
            return .init(presentation: presentation,
                         reducer: currentFrame.reducer.updating(outcome, reduceMotion: reduceMotion))
        }
        return .init(presentation: presentation,
                     reducer: .init(outcome: outcome, reduceMotion: reduceMotion))
    }

    func activate(_ presentation: WatchCanonicalPresentation, reduceMotion: Bool = false) {
        let next = frame(for: presentation, reduceMotion: reduceMotion)
        if currentFrame != next { currentFrame = next }
    }

    func advance(_ captured: Frame) {
        guard captured == currentFrame else { return }
        var next = captured
        next.reducer.advance()
        currentFrame = next
    }

    func skip(_ captured: Frame) {
        guard captured == currentFrame else { return }
        var next = captured
        next.reducer.skip()
        currentFrame = next
    }
}
