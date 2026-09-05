import Foundation
import IronroadCore
import Testing

@testable import IronroadServer

/// `SkillPayload.init(totals:)` clamps `SkillTotals.total` to a safe `Int`
/// before it ever reaches `LevelCurve`, which is what stops a corrupt or
/// extreme ledger figure from trapping the process on the `Double` -> `Int`
/// boundary. That clamp had no direct test.
@Suite("Skills response payload")
struct SkillsResponseTests {
    private static func totals(_ total: Double) -> SkillTotals {
        // `earned` alone carries the extreme value; `granted` stays at zero
        // so `total` (their sum) is exactly the value under test.
        SkillTotals(skill: .chest, earned: total, granted: 0)
    }

    @Test("A total above the level-99 cap, negative, infinite or NaN neither traps nor produces a bad figure",
          arguments: [
            Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel)) * 2,
            -500,
            Double.infinity,
            Double.nan
          ])
    func extremeTotalsAreClamped(total: Double) {
        let payload = SkillPayload(totals: Self.totals(total))
        #expect((LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains(payload.level))
        #expect(payload.progress.isFinite)
        #expect(payload.progress >= 0 && payload.progress <= 1)
        if let toNext = payload.xpToNextLevel {
            #expect(toNext >= 0)
        }
    }

    @Test("A total exactly at the level-99 cap reports the maximum level with nothing left to earn")
    func exactlyAtCap() {
        let cap = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        let payload = SkillPayload(totals: Self.totals(cap))
        #expect(payload.level == LevelCurve.maximumLevel)
        #expect(payload.xpToNextLevel == nil)
        #expect(payload.progress == 1.0)
    }

    @Test("An ordinary total below the cap reports a level between 1 and 98 with XP still to go")
    func ordinaryTotal() {
        let payload = SkillPayload(totals: Self.totals(1_000))
        #expect((1..<LevelCurve.maximumLevel).contains(payload.level))
        #expect(payload.xpToNextLevel != nil)
    }
}
