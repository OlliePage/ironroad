/// A figure turned with the Watch's crown: a weight, a count, a distance or a
/// time. It always stands on a whole step, whatever it was opened on.
public struct CrownDrum: Equatable, Sendable {
    public let value: Double
    public let step: Double
    public let range: ClosedRange<Double>

    public init(value: Double, step: Double, range: ClosedRange<Double>) {
        self.value = min(max(range.lowerBound, value), range.upperBound)
        self.step = step
        self.range = range
    }

    public static func weights(from kilograms: Double, step: Double) -> CrownDrum {
        CrownDrum(value: kilograms, step: step, range: 0...LoggedWorkoutLimits.kilograms)
    }

    /// Thirty under a bar, and a hundred of a body-weight exercise. A set already past that keeps its count.
    public static func repetitions(from count: Int, hasWeight: Bool) -> CrownDrum {
        CrownDrum(value: Double(count), step: 1, range: 1...Double(max(count, hasWeight ? 30 : 100)))
    }

    /// The smaller figure, which stands above the chosen one. Nil at the end.
    public var above: Double? { next(-1) }
    /// The larger one, beneath it.
    public var below: Double? { next(1) }

    /// A notch upwards adds a step. A weight between two steps, such as 81.25,
    /// goes to the step beside it first.
    public func turned(by notches: Int) -> CrownDrum {
        guard notches != 0 else { return self }
        let place = value / step, whole = place.rounded()
        let near = abs(place - whole) < 1e-6 ? whole + Double(notches)
            : notches > 0 ? place.rounded(.down) + Double(notches) : place.rounded(.up) + Double(notches)
        return CrownDrum(value: near * step, step: step, range: range)
    }

    private func next(_ way: Int) -> Double? {
        let next = turned(by: way).value
        return next == value ? nil : next
    }
}
