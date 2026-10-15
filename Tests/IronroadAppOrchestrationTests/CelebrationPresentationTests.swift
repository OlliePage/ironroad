import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Approved celebration presentation")
struct CelebrationPresentationTests {
    @Test func noticesHaveAnAccountVersionAndExpiryCannotRemoveANewerNotice() {
        let first = SmallCelebrationNotice.equipped(item: EquipmentCatalog.ironboundBarbell, configurationVersion: 3)
        let second = SmallCelebrationNotice.equipped(item: EquipmentCatalog.ironboundBarbell, configurationVersion: 3)
        var presentation = SmallCelebrationPresentation()
        let accepted1 = !presentation.present(first, configurationVersion: 4, isActive: true)
        #expect(accepted1)
        let accepted2 = !presentation.present(first, configurationVersion: 3, isActive: false)
        #expect(accepted2)
        let accepted3 = presentation.present(first, configurationVersion: 3, isActive: true)
        #expect(accepted3)
        #expect(first.text == "Equipped: Ironbound Barbell")
        let accepted4 = presentation.present(second, configurationVersion: 3, isActive: true)
        #expect(accepted4)
        presentation.dismiss(id: first.id)
        #expect(presentation.current == second)
        presentation.suspend()
        #expect(presentation.current == nil)
        let accepted5 = !presentation.present(second, configurationVersion: 3, isActive: true)
        #expect(accepted5)
        presentation.reset()
        #expect(presentation.current == nil)
    }

    @Test func lampNoticeUsesOnlyANewConfirmedSmallReceipt() throws {
        func outcome(grade: LampGrade = .lesser, xp: Int = 2_140, duplicate: Bool = false) -> LampRitualOutcome {
            .init(response: .init(requestID: "confirmed-request", itemID: grade.itemID.rawValue,
                skill: .chest, quantity: 1, xpByLamp: [xp], levelBefore: 20, levelAfter: 20,
                bag: .empty, duplicate: duplicate))
        }
        for grade in [LampGrade.lesser, .standard] {
            let notice = try #require(SmallCelebrationNotice.lamp(outcome: outcome(grade: grade), configurationVersion: 3))
            #expect(notice.text == "Chest +2,140 XP")
            #expect(notice.icon == .skill(.chest))
            #expect(notice.id == "lamp:confirmed-request")
        }
        #expect(SmallCelebrationNotice.lamp(outcome: outcome(duplicate: true), configurationVersion: 3) == nil)
        #expect(SmallCelebrationNotice.lamp(outcome: outcome(xp: 0), configurationVersion: 3) == nil)
        for grade in [LampGrade.greater, .radiant] {
            #expect(SmallCelebrationNotice.lamp(outcome: outcome(grade: grade), configurationVersion: 3) == nil)
        }
        // The ritual's applying phase can contain a preview, distinguished by its empty request ID.
        let preview = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: 0, rules: .default).get()
        let predicted = LampRitualOutcome(predicted: preview,
            skill: .chest, grade: .lesser, quantity: 1)
        #expect(SmallCelebrationNotice.lamp(outcome: predicted, configurationVersion: 3) == nil)
    }

    @Test func casketItemsFitNarrowFramesAndEveryAwardGetsARow() {
        for width in [180.0, 264, 342] {
            for count in 0...12 {
                let layout = RewardCasketLayout(width: width, itemCount: count)
                #expect(layout.stageHeight >= layout.chestSize + 128)
                for index in 0..<count {
                    let centre = layout.itemCentre(index: index)
                    #expect(centre.x - layout.itemWidth / 2 >= -0.001)
                    #expect(centre.x + layout.itemWidth / 2 <= width + 0.001)
                    #expect(centre.y >= 64 && centre.y <= layout.itemsHeight - 64)
                }
            }
        }
    }

    @Test func lampWaitsForTheMatchingAuthoritativeResultAndDoesNotReplay() {
        let receipt = LampRitualOutcome(response: .init(requestID: "confirmed-request", itemID: "lamp_lesser",
            skill: .chest, quantity: 1, xpByLamp: [12], levelBefore: 1, levelAfter: 1, bag: .empty, duplicate: false))
        var presentation = SmallCelebrationPresentation()
        for phase: LampRitualPhase in [.revealing(receipt), .applying(receipt, revealDone: true)] {
            let accepted6 = !presentation.presentLamp(phase: phase, confirmedOutcome: receipt, configurationVersion: 1, isActive: true)
            #expect(accepted6)
        }
        let accepted7 = !presentation.presentLamp(phase: .result(receipt), confirmedOutcome: nil, configurationVersion: 1, isActive: true)
        #expect(accepted7)
        let accepted8 = presentation.presentLamp(phase: .result(receipt), confirmedOutcome: receipt, configurationVersion: 1, isActive: true)
        #expect(accepted8)
        presentation.dismiss(id: "lamp:confirmed-request")
        let accepted9 = !presentation.presentLamp(phase: .result(receipt), confirmedOutcome: receipt, configurationVersion: 1, isActive: true)
        #expect(accepted9)
    }
}
