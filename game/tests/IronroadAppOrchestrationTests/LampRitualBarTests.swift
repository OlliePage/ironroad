import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }
private func span(_ level: Int) -> Double { Double(LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level)) }
private func outcome(_ grade: LampGrade, _ quantity: Int, at total: Double) throws -> LampSpend.Outcome {
    try LampSpend.spend(grade: grade, quantity: quantity, atTotalXP: total, rules: .default).get()
}

@Suite("Lamp ritual bar")
struct LampRitualBarTests {
    @Test("A small gain stays inside the bar as a visible gold slice")
    func smallGain() throws {
        let total = start(of: 1) + 0.33 * span(1)
        let bar = LampRitualBar.preview(totalXP: total, outcome: try outcome(.lesser, 1, at: total))
        #expect(!bar.crossesLevel)
        #expect(bar.gain > 0)
        #expect(bar.current + bar.gain <= 1)
        #expect(abs(bar.gain - 0.02) < 0.01)
    }

    @Test("Crossing a level fills the bar to its end and no further")
    func crossing() throws {
        let total = start(of: 28) - 1
        let bar = LampRitualBar.preview(totalXP: total, outcome: try outcome(.lesser, 1, at: total))
        #expect(bar.crossesLevel)
        #expect(abs(bar.current + bar.gain - 1) < 1e-9)
        let spent = try outcome(.lesser, 1, at: total)
        #expect(bar.regained == nil && LampRitualBar.preview(totalXP: total, outcome: spent, best: 27).regained == nil)
        #expect(LampRitualBar.preview(totalXP: total, outcome: spent, best: 28).regained == 28)
    }

    @Test("A batch crossing several levels still ends at the bar's end")
    func multiLevel() throws {
        let total = start(of: 10)
        let spent = try outcome(.radiant, 8, at: total)
        #expect(spent.levelAfter > spent.levelBefore + 1)
        let bar = LampRitualBar.preview(totalXP: total, outcome: spent)
        #expect(bar.crossesLevel)
        #expect(abs(bar.current + bar.gain - 1) < 1e-9)
    }

    @Test("No outcome means no gold, and level 99 shows a full bar")
    func noOutcome() {
        let mid = start(of: 40) + 0.5 * span(40)
        #expect(LampRitualBar.preview(totalXP: mid, outcome: nil) == .init(current: LevelCurve.progressThroughLevel(fromXP: Int(mid)), gain: 0, crossesLevel: false))
        let capped = LampRitualBar.preview(totalXP: start(of: 99), outcome: nil)
        #expect(capped.current == 1)
        #expect(capped.gain == 0)
    }
}
