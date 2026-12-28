import Foundation
import IronroadCore
@testable import IronroadAppOrchestration
import Testing

@Suite("Random event presentation")
struct RandomEventPresentationTests {
    @Test("The permanent board remains selectable between visits without taking over achievements")
    func visitorAvailability() {
        var state = ChallengesPresentation()
        #expect(!state.hasVisitor)
        state.select(.visitor)
        #expect(state.showsVisitor)
        state.select(.achievements)
        state.updateVisitor(42)
        #expect(state.hasVisitor)
        #expect(!state.showsVisitor)
        state.select(.visitor)
        #expect(state.showsVisitor)
        state.updateVisitor(42)
        #expect(state.showsVisitor)
        state.updateVisitor(nil)
        #expect(!state.hasVisitor)
        #expect(state.showsVisitor)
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

    @Test("A visitor who comes while the bare board is open is shown there")
    func arrivalOnTheOpenBoard() {
        var state = ChallengesPresentation()
        state.select(.visitor)
        state.updateVisitor(42)
        #expect(state.hasVisitor)
        #expect(state.showsVisitor)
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


extension RandomEventPresentationTests {
    @Test func eachChallengeDisplaysItsOwnCountableUnit() {
        let cases: [(RandomEventTemplateID, Int, Int, Int, String)] = [
            (.distanceOuting, 8_500, 8_000, 0, "8.5 / 8 km"),
            (.pacedDistance, 7_500, 10_000, 0, "7.5 / 10 km"),
            (.mindfulSitting, 12, 20, 0, "12 / 20 minutes"),
            (.conditioningOuting, 10, 30, 0, "10 / 30 minutes"),
            (.flexibilityOuting, 5, 15, 0, "5 / 15 minutes"),
            (.effortsOnSkill, 3, 5, 0, "3 / 5 efforts"),
            (.effortsAcrossGroup, 2, 3, 0, "2 / 3 efforts"),
            (.coreHold, 40, 60, 0, "40 / 60 seconds"),
            (.strengthGoal, 575, 800, 5, "57.5 / 80 kg · 5 times")
        ]
        for (template, progress, target, repetitions, expected) in cases {
            let display = RandomEventChallengeProgress(templateID: template, progress: progress,
                target: target, repetitions: repetitions)
            #expect(display.label == expected)
            #expect(display.fraction == min(1, Double(progress) / Double(target)))
        }
        let unknown = RandomEventChallengeProgress(templateID: .strengthGoal, progress: nil, target: 800)
        #expect(unknown.label == "Progress not yet recorded")
        #expect(unknown.fraction == 0)
        let invalid = RandomEventChallengeProgress(templateID: .effortsOnSkill, progress: -10, target: 0)
        #expect(invalid.fraction == 0)
    }

    @Test func oldOrAcknowledgedDeparturesCannotReplayAndReceiptRetentionIsBounded() {
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        func visit(departsAt: Date, completed: Bool = false) -> RandomEventPayload {
            .init(id: 42, visitorID: .quarryman, templateID: .effortsOnSkill,
                params: .init(skill: .chest, target: 5), conditionText: "Make five efforts",
                pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
                arrivedAt: instant.addingTimeInterval(-1_000), departsAt: departsAt,
                completedAt: completed ? instant : nil, reward: [], rewardWorkoutID: nil)
        }
        let departure = instant.addingTimeInterval(-100)
        #expect(RandomEventFarewellPolicy.shouldPresent(visit(departsAt: departure), at: instant, seen: [:]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: departure), at: instant, seen: ["42": departure]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: departure, completed: true), at: instant, seen: [:]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: instant.addingTimeInterval(1)), at: instant, seen: [:]))
        #expect(!RandomEventFarewellPolicy.shouldPresent(visit(departsAt: instant.addingTimeInterval(-604_801)), at: instant, seen: [:]))
        var receipts = Dictionary(uniqueKeysWithValues: (1...100).map { (String($0), instant.addingTimeInterval(Double($0 - 101))) })
        receipts["101"] = instant.addingTimeInterval(20)
        receipts["102"] = instant.addingTimeInterval(-604_801)
        let kept = RandomEventFarewellPolicy.retained(receipts, at: instant)
        #expect(kept.count == 64)
        #expect(kept["1"] == nil)
        #expect(kept["100"] != nil)
        #expect(kept["101"] == nil)
        #expect(kept["102"] == nil)
    }
}

/// The Watch's one notice of the visitor who is here.
extension RandomEventPresentationTests {
    @Test func theWatchSaysWhoIsHereOrThatARewardWaits() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func visit(_ visitorID: RandomEventVisitorID, progress: Int? = nil, finished: Double? = nil, seen: Bool = false) -> RandomEventPayload {
            .init(id: 7, visitorID: visitorID, templateID: visitorID == .quarryman ? .effortsOnSkill : .distanceOuting,
                params: .init(skill: .endurance, target: 5), conditionText: "What they ask", pitch: .atLevel, targetLevel: 20,
                lampGrade: .standard, cosmeticAlreadyOwned: false, arrivedAt: now.addingTimeInterval(-86_400),
                departsAt: now.addingTimeInterval(2.5 * 86_400), completedAt: finished.map { now.addingTimeInterval(-$0) },
                reward: [.init(itemID: "lamp_standard", quantity: 1)], rewardWorkoutID: finished == nil ? nil : "w",
                progress: progress, seenAt: seen ? now : nil)
        }
        func glance(_ active: RandomEventPayload?, _ completed: [RandomEventPayload] = [], roadwarden: Bool = true,
                    at instant: Date? = nil) -> RandomEventGlance? {
            RandomEventGlance(.init(enabled: roadwarden, active: active, completed: completed, liftingEnabled: true), at: instant ?? now)
        }
        let here = glance(visit(.roadwarden))
        #expect(here?.name == "The Roadwarden" && here?.words == "What they ask" && here?.status == "Leaves in 3 days")
        // The iPhone keeps his count, so the Watch claims none.
        #expect(here?.progress == nil && here?.lamp == "lamp_standard")
        #expect(glance(visit(.quarryman, progress: 3))?.progress?.label == "3 / 5 efforts")
        #expect(glance(visit(.roadwarden), roadwarden: false) == nil)
        #expect(glance(visit(.roadwarden), at: now.addingTimeInterval(3 * 86_400)) == nil)
        #expect(glance(nil) == nil)

        #expect(glance(nil, [visit(.stoker, finished: 3_600)])?.words == "Your reward awaits.")
        #expect(glance(nil, [visit(.stoker, finished: 3_600, seen: true)]) == nil)
        #expect(glance(nil, [visit(.stoker, finished: 4 * 86_400)]) == nil)
    }
}
