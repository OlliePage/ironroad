import IronroadCore
import SwiftUI

struct WatchLevelUpGain: Sendable, Equatable {
    let skill: Skill
    let before: Int
    let after: Int
    let congratulations: String
    let newLevel: String

    static func gains(in item: ProgressionInboxItem) -> [Self] {
        guard case .outcome(let outcome) = item else { return [] }
        guard let notices = try? LevelUpNotificationContent.notices(for: outcome) else { return [] }
        return notices.compactMap { notice in
            let before = outcome.progression?.skills.first { $0.skill == notice.skill }?.levelBefore
                ?? outcome.skillAwards.first { $0.skill == notice.skill }?.levelBefore
            guard let before else { return nil }
            return .init(skill: notice.skill, before: before, after: notice.finalLevel,
                         congratulations: notice.title, newLevel: notice.body)
        }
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
