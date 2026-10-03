import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }

@Suite("Lamp ritual copy")
struct LampRitualCopyTests {
    @Test("The drawer states the exact gain and any level reached")
    func drawer() throws {
        let crossing = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 28) - 1, rules: .default).get()
        #expect(LampRitualCopy.drawerLine(grade: .lesser, quantity: 1, outcome: crossing)
            == "One Lesser Lamp: +\(LampSpendPresentation.number(crossing.xp)) XP, enough to reach level 28")
        let small = try LampSpend.spend(grade: .lesser, quantity: 3, atTotalXP: start(of: 1), rules: .default).get()
        #expect(small.levelAfter == small.levelBefore)
        #expect(LampRitualCopy.drawerLine(grade: .lesser, quantity: 3, outcome: small)
            == "3 Lesser Lamps: +\(LampSpendPresentation.number(small.xp)) XP")
    }

    @Test("Prompt detail follows the quantity")
    func promptDetail() {
        #expect(LampRitualCopy.promptDetail(quantity: 1) == "Gold shows how far one lamp carries each skill")
        #expect(LampRitualCopy.promptDetail(quantity: 3) == "Gold shows how far 3 lamps carry each skill")
    }

    @Test("Result headline celebrates only a real level gain")
    func headline() {
        #expect(LampRitualCopy.resultHeadline(skill: .quads, levelBefore: 27, levelAfter: 28, duplicate: false) == "Quads level 28!")
        #expect(LampRitualCopy.resultHeadline(skill: .flexibility, levelBefore: 1, levelAfter: 1, duplicate: false) == "Flexibility")
        let replay = LampRitualCopy.resultHeadline(skill: .quads, levelBefore: 27, levelAfter: 28, duplicate: true)
        #expect(replay == "Quads, now level 28")
        #expect(!replay.contains("!"))
        #expect(LampRitualCopy.resultHeadline(skill: .flexibility, levelBefore: 1, levelAfter: 1, duplicate: true) == "Flexibility")
        #expect(LampRitualCopy.gain(1_234) == "+1,234 XP")
        #expect(LampRitualCopy.rubAnother(left: 2) == "Rub another (2 left)")
    }

    @Test("Watch card and reward lines")
    func watchLines() throws {
        let crossing = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 28) - 1, rules: .default).get()
        #expect(LampRitualCopy.watchCardDetail(crossing) == "+\(LampSpendPresentation.number(crossing.xp)) XP · level up!")
        #expect(LampRitualCopy.watchReached(skill: .quads, xp: 412, levelBefore: 27, levelAfter: 28) == "Quads reached level 28")
        #expect(LampRitualCopy.watchReached(skill: .quads, xp: 412, levelBefore: 27, levelAfter: 27) == "Quads +412 XP")
    }

    @Test("Chips never offer more lamps than are held")
    func chips() {
        #expect(LampRitualQuantity.chips(held: 0) == [])
        #expect(LampRitualQuantity.chips(held: 2) == [1, 2])
        #expect(LampRitualQuantity.chips(held: 3) == [1, 2, 3])
        #expect(LampRitualQuantity.chips(held: 40) == [1, 2, 3])
        #expect(!LampRitualQuantity.offersMore(held: 3))
        #expect(LampRitualQuantity.offersMore(held: 4))
    }

    @Test("The Watch puts level-ups first and keeps grid order within each group")
    func watchOrder() {
        let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, start(of: 20)) })
            .merging([.quads: start(of: 28) - 1, .chest: start(of: 30) - 1]) { $1 }
        let ordered = LampRitualOrdering.watch(LampSpendPresentation.options(grade: .lesser, quantity: 1, totalXPBySkill: totals))
        #expect(ordered.prefix(2).map(\.skill) == [.chest, .quads])
        #expect(ordered.dropFirst(2).map(\.skill) == Skill.allCases.filter { $0 != .chest && $0 != .quads })
    }

    @Test("The hold hint, confirmation title and level caption keep their wording")
    func holdCopy() {
        #expect(LampRitualCopy.holdHint(quantity: 1, skillName: "Quads") == "Rubs one lamp on Quads")
        #expect(LampRitualCopy.holdHint(quantity: 3, skillName: "Quads") == "Rubs 3 lamps on Quads")
        #expect(LampRitualCopy.accessibleConfirmTitle(quantity: 1, skillName: "Core") == "Rub one lamp on Core?")
        #expect(LampRitualCopy.accessibleConfirmTitle(quantity: 2, skillName: "Core") == "Rub 2 lamps on Core?")
        #expect(LampRitualCopy.levelCaption(61) == "Level 61")
    }

    @Test("Every fixed line passes the display copy policy")
    func policy() {
        for text in LampRitualCopy.staticCopy {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }
}
