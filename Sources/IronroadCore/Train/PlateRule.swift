import Foundation

/// Which plates make a weight. Worked out in whole hundredths of a kilogram,
/// because a sum of `Double`s would now and then miss a plate.
public enum PlateRule {
    public static let barKilograms = 20.0
    /// The ones that are drawn.
    public static let plates = [20, 10, 5, 2.5, 1.25]

    public struct Load: Equatable, Sendable {
        /// Heaviest first, as many of each as it takes.
        public let eachSide: [Double]
        /// Of the whole weight: 0 when the plates make it exactly.
        public let leftOver: Double
        public let isLighterThanBar: Bool

        var isExact: Bool { leftOver == 0 && !isLighterThanBar }
    }

    private static func hundredths(_ kilograms: Double) -> Int { Int((kilograms * 100).rounded()) }

    public static func load(_ total: Double, bar: Double = barKilograms) -> Load {
        let onTheBar = hundredths(total) - hundredths(bar)
        guard onTheBar >= 0 else { return Load(eachSide: [], leftOver: 0, isLighterThanBar: true) }
        var left = onTheBar / 2, eachSide: [Double] = []
        for plate in plates {
            let count = left / hundredths(plate)
            eachSide += Array(repeating: plate, count: count)
            left -= count * hundredths(plate)
        }
        let made = eachSide.reduce(0) { $0 + hundredths($1) } * 2
        return Load(eachSide: eachSide, leftOver: Double(onTheBar - made) / 100, isLighterThanBar: false)
    }

    public enum Advice: Equatable, Sendable {
        case eachSide([Double]), add(Double), takeOff(Double), justTheBar, inEachHand(Double)
    }

    /// Beside the weight on the rest road. `previous` is the last set logged for
    /// this block, nil before its first. Nil when there is nothing true to say.
    public static func advice(kit: LiftKit, oneDumbbell: Bool, weight: Double?, previous: Double?) -> Advice? {
        guard let weight, weight > 0 else { return nil }
        switch kit {
        case .clear, .stretching: return nil
        case .dumbbells: return oneDumbbell ? nil : .inEachHand(weight)
        case .barbell:
            let next = load(weight)
            guard next.isExact else { return nil }
            guard let previous else { return next.eachSide.isEmpty ? .justTheBar : .eachSide(next.eachSide) }
            guard load(previous).isExact else { return nil }
            let change = Double(hundredths(weight) - hundredths(previous)) / 200
            return change == 0 ? nil : change > 0 ? .add(change) : .takeOff(-change)
        }
    }
}
