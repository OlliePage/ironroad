import Foundation
import IronroadCore
@testable import IronroadAppOrchestration
import Testing

@Suite("Random event presentation")
struct RandomEventPresentationTests {
    @Test("Visitors are absent when idle and appear without taking over achievements")
    func visitorAvailability() {
        var state = ChallengesPresentation()
        #expect(!state.hasVisitor)
        state.select(.visitor)
        #expect(state.selectedSection == .achievements)
        state.updateVisitor(42)
        #expect(state.hasVisitor)
        #expect(!state.showsVisitor)
        state.select(.visitor)
        #expect(state.showsVisitor)
        state.updateVisitor(42)
        #expect(state.showsVisitor)
        state.updateVisitor(nil)
        #expect(!state.hasVisitor)
        #expect(state.selectedSection == .achievements)
    }

    @Test("A replacement visit does not inherit the previous visitor selection")
    func visitorReplacement() {
        var state = ChallengesPresentation()
        state.updateVisitor(42)
        state.select(.visitor)
        state.updateVisitor(43)
        #expect(state.visitorID == 43)
        #expect(state.selectedSection == .achievements)
    }

    @Test("A pending observation cannot reach a reward by continuing or skipping")
    func pendingProofCannotReveal() {
        for stage in RandomEventPresentationStage.allCases {
            let next = stage.next(verified: false, hasCosmetic: true)
            #expect(![.stamp, .casket, .opening, .lamp, .cosmetic, .farewell].contains(next))
        }
    }

    @Test("The guaranteed lamp precedes the optional keepsake")
    func rewardBranches() {
        #expect(RandomEventPresentationStage.casket.next(verified: true, hasCosmetic: false) == .opening)
        #expect(RandomEventPresentationStage.opening.next(verified: true, hasCosmetic: true) == .lamp)
        #expect(RandomEventPresentationStage.lamp.next(verified: true, hasCosmetic: true) == .cosmetic)
        #expect(RandomEventPresentationStage.lamp.next(verified: true, hasCosmetic: false) == .farewell)
        #expect(RandomEventPresentationStage.cosmetic.next(verified: true, hasCosmetic: true) == .farewell)
        #expect(RandomEventPresentationStage.farewell.next(verified: true, hasCosmetic: true) == .finished)
    }

    @Test("Arrival waits for a safe foreground destination")
    func defersInterruptions() {
        #expect(RandomEventPresentationPolicy.mayArrive(isActive: true, hasBlockingPresentation: false, destination: .skills))
        #expect(!RandomEventPresentationPolicy.mayArrive(isActive: false, hasBlockingPresentation: false, destination: .home))
        #expect(!RandomEventPresentationPolicy.mayArrive(isActive: true, hasBlockingPresentation: true, destination: .skills))
        for destination in [ShellDestination.settings, .adventureLog, .inventory, .wornEquipment] {
            #expect(!RandomEventPresentationPolicy.mayArrive(isActive: true, hasBlockingPresentation: false, destination: destination))
        }
    }

    @Test("Overflow stays visible while only the progress bar is capped")
    func progressDoesNotDiscardEvidence() {
        let board = RandomEventBoardProgress(bestMetres: 8_400, targetMetres: 8_000)
        #expect(board.fraction == 1)
        #expect(board.bestKilometres == "8.4")
        #expect(RandomEventBoardProgress(bestMetres: 5_200, targetMetres: 8_000).fraction == 0.65)
        #expect(RandomEventBoardProgress(bestMetres: 7_100, targetMetres: 8_000).fraction == 0.8875)
        #expect(RandomEventBoardProgress(bestMetres: -1, targetMetres: 0).fraction == 0)
    }

    @Test("Encounter copy excludes forbidden whole words and exercise names")
    func vocabulary() throws {
        let forbidden = try NSRegularExpression(pattern: "\\b(set|sets|rep|reps|session|workout|training|daily|weekly)\\b", options: .caseInsensitive)
        for text in RandomEventPresentationCopy.all {
            #expect(forbidden.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil)
        }
    }
}
