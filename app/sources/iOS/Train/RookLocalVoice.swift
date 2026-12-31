import Foundation
import IronroadCore
#if canImport(FoundationModels)
import FoundationModels

/// The model can vary a story, never a number, an instruction or a result.
/// These are the only details it can supply. No transcript or workout data.
@available(iOS 26, macOS 26, *)
@Generable private enum InnJob { case washingPots, peelingSpuds, polishingSpoons, scrubbingFloors }
@available(iOS 26, macOS 26, *)
@Generable private enum InnShift { case tillDawn, allWeek, tillFriday, tonight }
@available(iOS 26, macOS 26, *)
@Generable private struct InnForfeit {
    var job: InnJob
    var shift: InnShift

    var line: String {
        let chore = switch job {
        case .washingPots: "washing pots"
        case .peelingSpuds: "peeling spuds"
        case .polishingSpoons: "polishing spoons"
        case .scrubbingFloors: "scrubbing floors"
        }
        let when = switch shift {
        case .tillDawn: "till dawn"
        case .allWeek: "all week"
        case .tillFriday: "till Friday"
        case .tonight: "tonight"
        }
        return "I told them you couldn’t do it twice. I’m \(chore) \(when)."
    }
}

@available(iOS 26, macOS 26, *)
@Generable private enum RookProp { case notebook, bestPen, supper }
#endif

enum RookLocalVoice {
    /// The inn opening queues its possible ending. Other moments queue an
    /// alternative before the road reveals it. A miss always leaves the script.
    static func prepare(_ beat: RookAside.Beat) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), !Task.isCancelled,
              case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(model: .default, instructions: """
            Rook is a proud rival in a village training yard. He notices the little things.
            His own vanity is the joke. Choose the detail that best suits the scene.
            """)
        do {
            if beat == .inn {
                let result = try await session.respond(to: """
                    He told everyone at the inn his opponent couldn’t do it twice.
                    They did. The cook is short of help after a feast. What job is Rook stuck doing?
                    """, generating: InnForfeit.self)
                return result.content.line
            }
            let scene: String
            switch beat {
            case .record: scene = "His opponent has just set a personal best. He wants to mark the occasion."
            case .ahead: scene = "He lost this round. Where will the evidence turn up?"
            case .behind: scene = "He won by the narrowest margin. He is going to make the most of it."
            case .level: scene = "A draw. Rook had only made plans for a single winner."
            default: return nil
            }
            let choice = try await session.respond(to: scene, generating: RookProp.self)
            switch (beat, choice.content) {
            case (.record, .bestPen): return "A personal best. That deserves my best ink."
            case (.record, .notebook): return "A new best. You get a page to yourself."
            case (.record, .supper): return "A personal best. They’ll hear about that at supper."
            case (.ahead, .supper): return "That set’s yours. I’ll never hear the end of it at supper."
            case (.ahead, _): return "Your set. Funny how the ink dries faster when I win."
            case (.behind, .supper): return "Mine by one. I’ve got my toast ready."
            case (.behind, _): return "One ahead on that set. I’ve underlined it."
            case (.level, .supper): return "A draw. Half a pie each, then."
            case (.level, _): return "A draw. I’ve only left room for one name."
            default: return nil
            }
        } catch { return nil }
        #else
        return nil
        #endif
    }
}
