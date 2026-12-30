import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }

private func totals(_ level: Int, overrides: [Skill: Double] = [:]) -> [Skill: Double] {
    Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, overrides[$0] ?? start(of: level)) })
}

@Suite("Lamp spend presentation")
struct LampSpendPresentationTests {

    @Test("Every skill is offered in the fixed grid order, each previewing what the lamps pay it")
    func optionsPreviewEachSkill() {
        let options = LampSpendPresentation.options(
            grade: .standard, quantity: 1, totalXPBySkill: totals(94, overrides: [.back: start(of: 10)])
        )
        #expect(options.map(\.skill) == Skill.gridOrder)
        let chest = options[0]
        #expect(chest.isAvailable && chest.level == 94)
        #expect(chest.preview?.xp == 41_348)
        #expect(chest.detail == "Level 94 · +41,348 XP")
        #expect(options[1].preview?.xp == ((LevelCurve.xp(forLevel: 11) - LevelCurve.xp(forLevel: 10)) * 50 + 999) / 1_000)
    }

    @Test("A preview that crosses a level names both levels")
    func optionNamesTheLevelChange() {
        let options = LampSpendPresentation.options(
            grade: .radiant, quantity: 2, totalXPBySkill: totals(94, overrides: [.chest: start(of: 95) - 1_000])
        )
        let chest = options[0]
        #expect(chest.preview?.levelAfter == 95)
        #expect(chest.detail.hasPrefix("Level 94 → 95 · +"))
    }

    @Test("A skill at 99 is offered but disabled, and one that can take fewer lamps still opens and says how many")
    func maximumLevelOptions() {
        let options = LampSpendPresentation.options(
            grade: .radiant, quantity: 2,
            totalXPBySkill: totals(50, overrides: [.chest: start(of: 99), .back: start(of: 99) - 100])
        )
        #expect(!options[0].isAvailable)
        #expect(!options[0].takesSome)
        #expect(options[0].detail == "Level 99 · already at the maximum")
        #expect(!options[1].isAvailable)
        #expect(options[1].takesSome)
        #expect(options[1].detail == "Level 98 · only 1 can be rubbed here")
        #expect(options[2].isAvailable && options[2].takesSome)
    }

    @Test("A skill the phone has no level for is not offered as available")
    func missingTotals() {
        let options = LampSpendPresentation.options(grade: .lesser, quantity: 1, totalXPBySkill: [.chest: start(of: 5)])
        #expect(options[0].isAvailable)
        #expect(options.dropFirst().allSatisfy { !$0.isAvailable && !$0.takesSome && $0.detail == "Level not loaded" })
    }

    @Test("The count runs from one to what is held, within the per-spend limit")
    func quantityRange() {
        #expect(LampSpendPresentation.quantityRange(held: 3) == 1...3)
        #expect(LampSpendPresentation.quantityRange(held: 1) == 1...1)
        #expect(LampSpendPresentation.quantityRange(held: 0) == nil)
        #expect(LampSpendPresentation.quantityRange(held: 5_000) == 1...LampSpendConstants.maximumQuantity)
    }

    @Test("The confirmation names the lamps, the skill, the XP and the level change")
    func confirmationCopy() throws {
        let rising = try LampSpend.spend(grade: .radiant, quantity: 2, atTotalXP: start(of: 95) - 1_000, rules: .default).get()
        #expect(LampSpendPresentation.confirmationTitle(grade: .radiant, quantity: 2, skill: .chest)
            == "Rub 2 Radiant Lamps on Chest?")
        #expect(LampSpendPresentation.confirmationTitle(grade: .lesser, quantity: 1, skill: .back)
            == "Rub the Lesser Lamp on Back?")
        #expect(LampSpendPresentation.confirmationMessage(skill: .chest, outcome: rising)
            == "Chest gains \(rising.xp.formatted(.number.locale(Locale(identifier: "en_GB")))) XP and rises from level 94 to \(rising.levelAfter).")
        let steady = try LampSpend.spend(grade: .standard, quantity: 1, atTotalXP: start(of: 94), rules: .default).get()
        #expect(LampSpendPresentation.confirmationMessage(skill: .chest, outcome: steady)
            == "Chest gains 41,348 XP and stays at level 94.")
    }

    @Test("The result states what the server actually paid")
    func resultCopy() {
        func response(levelAfter: Int) -> LampSpendResponse {
            LampSpendResponse(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_standard",
                              skill: .chest, quantity: 2, xpByLamp: [41_347, 41_347], levelBefore: 94,
                              levelAfter: levelAfter, bag: .empty, duplicate: false)
        }
        #expect(LampSpendPresentation.resultMessage(response(levelAfter: 95)) == "Chest gained 82,694 XP and reached level 95.")
        #expect(LampSpendPresentation.resultMessage(response(levelAfter: 94)) == "Chest gained 82,694 XP. Still level 94.")
    }

    @Test("A retry after a lost answer reuses the request id until the server answers, then a new rub gets a new id")
    func pendingRequestsSurviveUntilAnswered() {
        var ids = (1...4).map { "lamp-00000000-0000-4000-8000-00000000000\($0)" }
        let next = { ids.removeFirst() }
        var pending = LampSpendPendingRequests()

        let first = pending.request(grade: .greater, skill: .chest, quantity: 2, newRequestID: next)
        #expect(first == LampSpendRequest(requestID: "lamp-00000000-0000-4000-8000-000000000001",
                                          itemID: "lamp_greater", skill: .chest, quantity: 2))
        // The answer was lost; the sheet closed and reopened; the same choice goes again.
        let retry = pending.request(grade: .greater, skill: .chest, quantity: 2, newRequestID: next)
        #expect(retry.requestID == first.requestID)
        #expect(pending.isPending(grade: .greater, skill: .chest, quantity: 2))

        // A different choice is a different spend.
        let other = pending.request(grade: .greater, skill: .back, quantity: 2, newRequestID: next)
        #expect(other.requestID == "lamp-00000000-0000-4000-8000-000000000002")

        pending.settle(retry)
        #expect(!pending.isPending(grade: .greater, skill: .chest, quantity: 2))
        #expect(pending.isPending(grade: .greater, skill: .back, quantity: 2))
        let fresh = pending.request(grade: .greater, skill: .chest, quantity: 2, newRequestID: next)
        #expect(fresh.requestID == "lamp-00000000-0000-4000-8000-000000000003")
        #expect(LampSpendConstants.isValidRequestID(LampSpendPendingRequests.newRequestID()))
    }

    @Test("A replayed answer tells the player the earlier rub had landed")
    func duplicateResultCopy() {
        let response = LampSpendResponse(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_standard",
                                          skill: .chest, quantity: 1, xpByLamp: [41_348], levelBefore: 94,
                                          levelAfter: 94, bag: .empty, duplicate: true)
        #expect(LampSpendPresentation.resultMessage(response) == "Your earlier rub had landed. Chest gained 41,348 XP. Still level 94.")
    }

    @Test("Previews wait for a skills read that started after the sheet opened or the last spend, never a cached one")
    func previewsNeedALiveRead() {
        let opened = Date(timeIntervalSince1970: 1_000)
        #expect(!LampSpendPresentation.levelsAreLive(lastReadStartedAt: nil, neededSince: opened))
        #expect(!LampSpendPresentation.levelsAreLive(lastReadStartedAt: opened.addingTimeInterval(-86_400), neededSince: opened))
        #expect(LampSpendPresentation.levelsAreLive(lastReadStartedAt: opened, neededSince: opened))
        #expect(LampSpendPresentation.levelsAreLive(lastReadStartedAt: opened.addingTimeInterval(2), neededSince: opened))
    }

    @Test("None of the lamp copy tells the player what to train")
    func copyPolicy() throws {
        let outcome = try LampSpend.spend(grade: .radiant, quantity: 2, atTotalXP: start(of: 95) - 1_000, rules: .default).get()
        let copy = LampSpendPresentation.staticCopy + [
            LampSpendPresentation.confirmationTitle(grade: .radiant, quantity: 2, skill: .quads),
            LampSpendPresentation.confirmationMessage(skill: .quads, outcome: outcome)
        ] + LampSpendPresentation.options(grade: .radiant, quantity: 2, totalXPBySkill: totals(98)).map(\.detail)
        for text in copy {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }
}
