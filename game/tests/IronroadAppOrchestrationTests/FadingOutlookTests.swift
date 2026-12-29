import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Fading outlook")
struct FadingOutlookTests {
    /// A fifth of the way through level 56.
    private let best56 = 0.8 * Double(LevelCurve.xp(forLevel: 56)) + 0.2 * Double(LevelCurve.xp(forLevel: 57))

    @Test("The page shows what the rules will do", arguments: [
        (SkillDecay.Speed.easy, [56, 53, 47]), (.normal, [55, 52, 47]), (.hard, [53, 49, 41])
    ])
    func levels(speed: SkillDecay.Speed, expected: [Int]) {
        let outlook = FadingOutlook(skill: .chest, bestXP: best56, speed: speed)
        #expect(outlook.best == 56)
        #expect([14, 28, 84].map { outlook.level(afterDays: $0) } == expected)
        #expect(outlook.lowest == 41)
        #expect(outlook.steps.map(\.level) == outlook.steps.map(\.level).sorted(by: >))
    }

    @Test("Nothing falls before the wait is over")
    func wait() {
        #expect(FadingOutlook(skill: .chest, bestXP: best56, speed: .normal).level(afterDays: 7) == 56)
        #expect(FadingOutlook(skill: .chest, bestXP: best56, speed: .easy).level(afterDays: 14) == 56)
    }

    @Test("Prayer falls by its own rules, not a lift's")
    func ownRules() {
        let prayer = FadingOutlook(skill: .prayer, bestXP: best56, speed: .normal)
        #expect(prayer.level(afterDays: 84) < FadingOutlook(skill: .chest, bestXP: best56, speed: .normal).level(afterDays: 84))
    }

    @Test("The example is the player's best lift, and another skill only when there is none")
    func example() {
        #expect(FadingOutlook.example(bestXP: [.chest: 900, .back: 1_200, .prayer: 9_000])?.skill == .back)
        #expect(FadingOutlook.example(bestXP: [.chest: 0, .prayer: 90])?.skill == .prayer)
        #expect(FadingOutlook.example(bestXP: [:]) == nil)
        #expect(FadingOutlook.example(bestXP: [.chest: 0]) == nil)
    }
}
