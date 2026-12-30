import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Whetstone presentation")
struct WhetstonePresentationTests {
    private let date = Date(timeIntervalSince1970: 1_788_590_400)

    @Test("Each skill says what a stone would add, what its stone has left, or that it is mastered")
    func options() throws {
        let totals: [Skill: Double] = [.chest: Double(LevelCurve.xp(forLevel: 94)), .back: Double(LevelCurve.xp(forLevel: 50)),
                                       .quads: Double(LevelCurve.xp(forLevel: 99))]
        let options = WhetstonePresentation.options(
            totalXPBySkill: totals, atWork: [WhetstoneAtWork(skill: .back, level: 50, charge: 5_000, left: 1_200.2, usedAt: date)])
        #expect(options.map(\.skill) == Skill.gridOrder)
        let details = Dictionary(uniqueKeysWithValues: options.map { ($0.skill, $0.detail) })
        #expect(details[.chest] == "+413,472 XP")
        #expect(details[.back] == "1,201 XP left")
        #expect(details[.quads] == "Mastered")
        #expect(details[.prayer] == "Level not loaded")
        #expect(options.filter(\.isAvailable).map(\.skill) == [.chest])
    }

    @Test("A workout shows only what stones paid for it, a line for each skill")
    func paid() {
        let payments = [WhetstonePayment(workoutID: "w1", skill: .back, xp: 310.4, paidAt: date),
                        WhetstonePayment(workoutID: "w1", skill: .chest, xp: 4_201, paidAt: date),
                        WhetstonePayment(workoutID: "w2", skill: .chest, xp: 9, paidAt: date)]
        let lines = WhetstonePresentation.paid(for: "w1", in: payments)
        #expect(lines.map(\.skill) == [.chest, .back])
        #expect(lines.map(\.paidXP) == ["+4,201 XP", "+310 XP"])
        #expect(WhetstonePresentation.paid(for: "w3", in: payments).isEmpty)
    }
}
