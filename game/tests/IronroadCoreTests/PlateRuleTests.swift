import Testing

@testable import IronroadCore

struct PlateRuleTests {
    @Test("The plates on each side, heaviest first", arguments: [
        (82.5, [20, 10, 1.25]), (20, []), (142.5, [20, 20, 20, 1.25]), (57.5, [10, 5, 2.5, 1.25]),
    ] as [(Double, [Double])])
    func loads(total: Double, plates: [Double]) {
        #expect(PlateRule.load(total) == .init(eachSide: plates, leftOver: 0, isLighterThanBar: false))
    }

    @Test("A weight the plates cannot make, or one lighter than the bar, is never given advice", arguments: [
        (80.5, [20, 10], 0.5, false), (81, [20, 10], 1, false), (15, [], 0, true),
    ] as [(Double, [Double], Double, Bool)])
    func whatTheBarCannotHold(total: Double, plates: [Double], leftOver: Double, isLighter: Bool) {
        #expect(PlateRule.load(total) == .init(eachSide: plates, leftOver: leftOver, isLighterThanBar: isLighter))
        for (weight, previous) in [(total, nil), (total, 80), (80, total)] as [(Double, Double?)] {
            #expect(PlateRule.advice(kit: .barbell, oneDumbbell: false, weight: weight, previous: previous) == nil)
        }
    }

    @Test("What changes on the bar, and what is in each hand", arguments: [
        (.barbell, 82.5, 80, .add(1.25)), (.barbell, 60, 80, .takeOff(10)), (.barbell, 80, 80, nil),
        (.barbell, 82.5, nil, .eachSide([20, 10, 1.25])), (.barbell, 20, nil, .justTheBar), (.barbell, nil, 80, nil),
        (.dumbbells, 28, 28, .inEachHand(28)), (.dumbbells, nil, nil, nil), (.clear, 65, 60, nil),
    ] as [(LiftKit, Double?, Double?, PlateRule.Advice?)])
    func advice(kit: LiftKit, weight: Double?, previous: Double?, expected: PlateRule.Advice?) {
        #expect(PlateRule.advice(kit: kit, oneDumbbell: false, weight: weight, previous: previous) == expected)
        if kit == .dumbbells { #expect(PlateRule.advice(kit: kit, oneDumbbell: true, weight: weight, previous: previous) == nil) }
    }
}
