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
            == "One Lesser Lamp: +\(XPFormat.whole(crossing.xp)) XP, enough to reach level 28")
        let small = try LampSpend.spend(grade: .lesser, quantity: 3, atTotalXP: start(of: 1), rules: .default).get()
        #expect(small.levelAfter == small.levelBefore)
        #expect(LampRitualCopy.drawerLine(grade: .lesser, quantity: 3, outcome: small)
            == "3 Lesser Lamps: +\(XPFormat.whole(small.xp)) XP")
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
        #expect(replay == "Quads is now level 28")
        #expect(!replay.contains("!"))
        #expect(LampRitualCopy.resultHeadline(skill: .flexibility, levelBefore: 1, levelAfter: 1, duplicate: true) == "Flexibility")
        #expect(LampRitualCopy.gain(1_234) == "+1,234 XP")
        #expect(LampRitualCopy.rubAnother(left: 2) == "Use another lamp (2 left)")
    }

    @Test("Watch card and reward lines")
    func watchLines() throws {
        let crossing = try LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 28) - 1, rules: .default).get()
        #expect(LampRitualCopy.watchCardDetail(crossing) == "+\(XPFormat.whole(crossing.xp)) XP · level up!")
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

    @Test("A skill keeps its card when new XP brings another one to the front")
    func placeFollowsTheSkill() {
        func ordered(oneLampShortOf levels: [Skill: Int]) -> [LampSpendPresentation.SkillOption] {
            let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, start(of: 20)) })
                .merging(levels.mapValues { start(of: $0) - 1 }) { $1 }
            return LampRitualOrdering.watch(LampSpendPresentation.options(grade: .lesser, quantity: 1, totalXPBySkill: totals))
        }
        let before = ordered(oneLampShortOf: [.quads: 28])
        let after = ordered(oneLampShortOf: [.quads: 28, .hamstrings: 21])
        let place = LampRitualOrdering.place(of: .shoulders, in: before)
        #expect(place == 3)
        #expect(LampRitualOrdering.place(of: .shoulders, in: after) == 4)
        #expect(after[LampRitualOrdering.place(of: .shoulders, in: after)].skill == .shoulders)
        // Nothing chosen yet, or no levels read: the first card.
        #expect(LampRitualOrdering.place(of: nil, in: after) == 0)
        #expect(LampRitualOrdering.place(of: .shoulders, in: []) == 0)
    }

    @Test("The level caption keeps its wording")
    func levelCaption() {
        #expect(LampRitualCopy.levelCaption(61) == "Level 61")
    }

    @Test("A bar leads to the next level, and at 99 there is none")
    func nextLevelCaption() {
        #expect(LampRitualCopy.nextLevelCaption(after: 98) == "Level 99")
        #expect(LampRitualCopy.nextLevelCaption(after: 99) == nil)
    }

    @Test("On another lamp's page the Watch's button names the lamp it leads to")
    func watchUse() {
        #expect(LampRitualCopy.watchUse(.standard) == "Use a Standard Lamp")
        for grade in LampGrade.allCases {
            #expect(DisplayCopyPolicy.violations(in: LampRitualCopy.watchUse(grade)).isEmpty)
        }
    }

    @Test("The Watch names why the iPhone sent nothing")
    func notAcceptedReasons() {
        #expect(LampRitualCopy.watchNotAccepted(.busy)
            == "Your iPhone has an earlier lamp to finish. Check it on your iPhone.")
        #expect(LampRitualCopy.watchNotAccepted(.recoveryBlocked)
            == "Your iPhone needs to check an earlier lamp. Open Iron Road on your iPhone.")
        #expect(LampRitualCopy.watchNotAccepted(.writeNotConfigured) == "To rub lamps, reconnect your iPhone with a full setup code in Settings → Connection.")
        #expect(LampRitualCopy.watchNotAccepted(.phoneNotReady) == "Open Iron Road on your iPhone, then try again.")
        #expect(LampRitualCopy.watchNotAccepted(.connectionChanged) == "Your iPhone's account changed. Try again.")
        #expect(LampRelayNotAccepted(reason: "busy") == .busy)
        #expect(LampRelayNotAccepted(reason: "somethingNew") == .connectionChanged)
        for reason in LampRelayNotAccepted.allCases {
            #expect(LampRitualCopy.staticCopy.contains(LampRitualCopy.watchNotAccepted(reason)))
        }
        #expect(LampRitualCopy.staticCopy.contains(LampRitualCopy.checking))
        #expect(LampRitualCopy.staticCopy.contains(LampRitualCopy.watchCheckNeedsPhone))
        #expect(LampRitualCopy.watchCheckNeedsPhone == "Bring your iPhone closer to check.")
    }

    @Test("Every fixed line passes the display copy policy")
    func policy() {
        for text in LampRitualCopy.staticCopy {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }
}
