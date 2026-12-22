import Foundation

/// A set, several sets or an outing that would tick an open diary task, as
/// numbers the player can step on the task's half-height sheet.
///
/// It always ticks the task (TestFlight AKSrT0o4n0Z_iKlVtxNlBf0: "it just
/// shows reps and sets and exercises that would qualify"): no number goes
/// below what the rule allows, and where numbers trade against each other,
/// stepping one works out another again.
public struct DiaryExample: Codable, Sendable, Equatable {

    /// How the numbers answer for the task together. Carried as text, so a
    /// build that predates a new rule still reads the rest of the book.
    public enum Rule: String, Sendable {
        /// Each number counts on its own, at its minimum or above.
        case each
        /// The numbers multiplied together reach `target`.
        case product
        /// The weights' estimated one-rep maximums at the last number's
        /// repetitions, added up, reach `target` × `bodyMassKilograms`.
        case estimate
        /// The first number's metres in the second's seconds, at a pace that
        /// covers the first's minimum within `target` seconds.
        case pace
    }

    /// What a number counts, and so how it is written.
    public enum Unit: String, Sendable, CaseIterable {
        case kilograms
        case addedKilograms
        case repetitions
        case sets
        /// How long a hold lasts.
        case seconds
        /// A distance written in metres ("5,000 m").
        case metres
        /// A distance in metres written in kilometres ("5 km").
        case kilometres
        case metresClimbed
        /// How long an outing lasts, in minutes.
        case minutes
        /// How long an outing takes, in seconds, written as a clock ("25:00").
        case clock
        case outings
        case sittings
        case weeks
    }

    public struct Number: Codable, Sendable, Equatable {
        /// A `Unit`'s raw value.
        public let unit: String
        /// The lift a weight belongs to, where the task adds up several.
        public let name: String?
        public let value: Double
        public let step: Double
        public let minimum: Double
        public let maximum: Double

        public init(unit: Unit, name: String? = nil, value: Double, step: Double, minimum: Double, maximum: Double) {
            self.unit = unit.rawValue
            self.name = name
            self.value = value
            self.step = step
            self.minimum = minimum
            self.maximum = maximum
        }

        /// False when the task fixes it, so there is nothing to step.
        public var moves: Bool { true }
    }

    public enum Direction: Sendable, CaseIterable {
        case up
        case down
    }

    /// A `Rule`'s raw value.
    public let rule: String
    public let target: Double
    /// The mass an `estimate` is measured against; nil for every other rule.
    public let bodyMassKilograms: Double?
    public let numbers: [Number]

    public init(rule: Rule, target: Double, bodyMassKilograms: Double? = nil, numbers: [Number]) {
        self.rule = rule.rawValue
        self.target = target
        self.bodyMassKilograms = bodyMassKilograms
        self.numbers = numbers
    }

    /// False when a later server sent a rule or a unit this build does not
    /// know: the sheet then shows the task's words and no numbers.
    public var isReadable: Bool {
        guard Rule(rawValue: rule) != nil, !numbers.isEmpty else { return false }
        return numbers.allSatisfy { Unit(rawValue: $0.unit) != nil && $0.step > 0 && $0.minimum <= $0.maximum }
    }

    /// This example with one number moved a step and the others worked out
    /// again where they trade against it, or nil when it cannot go that way.
    public func stepped(_ index: Int, _ direction: Direction) -> DiaryExample? {
        guard isReadable, numbers.indices.contains(index), let rule = Rule(rawValue: rule) else { return nil }
        var values = numbers.map(\.value)
        values[index] = numbers[index].next(direction)
        guard values[index] != numbers[index].value else { return nil }
        let last = numbers.count - 1
        switch rule {
        case .each:
            return with(values)
        case .product:
            return with(values, reworking: index == last ? 0 : last)
        case .estimate:
            let lastWeight = last - 1
            if index == last {
                // Every weight keeps its share of the total at the new repetitions.
                let scale = lifted(numbers[last].value) / lifted(values[last])
                for weight in 0..<lastWeight { values[weight] = numbers[weight].nearestStep(to: values[weight] * scale) }
                return with(values, reworking: lastWeight)
            }
            // A lone weight answers for itself, so it stops at the lightest that ticks.
            guard lastWeight > 0 else { return qualifies(values) ? with(values) : nil }
            return with(values, reworking: index == lastWeight ? 0 : lastWeight)
        case .pace:
            guard index == 0 else { return qualifies(values) ? with(values) : nil }
            // A longer distance is allowed the same pace, so its time starts
            // again at the slowest that ticks.
            return Self.pace(distance: numbers[0].at(values[0]), limitSeconds: target, clockStep: numbers[1].step,
                             fastestSeconds: numbers[1].minimum * values[0] / numbers[0].value)
        }
    }
}

// MARK: - Working the numbers out

extension DiaryExample {

    /// A distance and the slowest whole second at which it still keeps the
    /// pace that covers its minimum in `limitSeconds`.
    static func pace(distance: Number, limitSeconds: Double, clockStep: Double, fastestSeconds: Double) -> DiaryExample {
        func keepsPace(_ seconds: Double) -> Bool { seconds / distance.value * distance.minimum <= limitSeconds }
        var slowest = (limitSeconds * distance.value / distance.minimum).rounded(.down) + 1
        while slowest > 1, !keepsPace(slowest) { slowest -= 1 }
        return DiaryExample(rule: .pace, target: limitSeconds, numbers: [
            distance,
            Number(unit: .clock, value: slowest, step: clockStep, minimum: min(slowest, fastestSeconds), maximum: slowest)
        ])
    }

    /// Rough numbers made an example: the last one that can give way brought
    /// to the least that ticks the task.
    func settled() -> DiaryExample? {
        guard isReadable else { return nil }
        return with(numbers.map(\.value), reworking: rule == Rule.estimate.rawValue ? numbers.count - 2 : numbers.count - 1)
    }

    /// Whether these values answer for the task, asked the way `DiaryJudge`
    /// asks it, so a rounding error can never show a number one step short.
    private func qualifies(_ values: [Double]) -> Bool {
        guard zip(values, numbers).allSatisfy({ $0 >= $1.minimum && $0 <= $1.maximum }) else { return false }
        switch Rule(rawValue: rule) {
        case .each:
            return true
        case .product:
            return values.reduce(1, *) >= target
        case .estimate:
            guard let bodyMassKilograms, bodyMassKilograms > 0, let repetitions = values.last else { return false }
            return values.dropLast().reduce(0) { sum, weight in
                sum + ((try? LiftingXP.estimatedOneRepMax(weightKilograms: weight, repetitions: repetitions)) ?? 0) / bodyMassKilograms
            } >= target
        case .pace:
            return values[1] / values[0] * numbers[0].minimum <= target
        case nil:
            return false
        }
    }

    /// `values` with number `index` brought to the least step that qualifies,
    /// or nil when none within its bounds does.
    private func with(_ values: [Double], reworking index: Int) -> DiaryExample? {
        let number = numbers[index]
        let needed = needed(index, beside: values)
        guard needed.isFinite, needed <= number.maximum else { return nil }
        // The sum is only a place to start looking; `qualifies` decides.
        var values = values
        values[index] = max(number.minimum, ((needed / number.step).rounded(.down) - 1) * number.step)
        while !qualifies(values) {
            let next = number.at(values[index]).next(.up)
            guard next > values[index] else { return nil }
            values[index] = next
        }
        return with(values)
    }

    /// What number `index` has to be for the rest of `values` to reach the target.
    private func needed(_ index: Int, beside values: [Double]) -> Double {
        let others = values.indices.filter { $0 != index }
        guard rule == Rule.estimate.rawValue, let repetitions = values.last else {
            return target / others.map { values[$0] }.reduce(1, *)
        }
        let otherWeights = others.filter { $0 != values.count - 1 }.map { values[$0] }.reduce(0, +)
        return target * (bodyMassKilograms ?? 0) / lifted(repetitions) - otherWeights
    }

    /// What one kilogram's estimated maximum is at these repetitions.
    private func lifted(_ repetitions: Double) -> Double {
        (try? LiftingXP.estimatedOneRepMax(weightKilograms: 1, repetitions: repetitions)) ?? 1
    }

    private func with(_ values: [Double]) -> DiaryExample {
        DiaryExample(rule: rule, target: target, bodyMassKilograms: bodyMassKilograms,
                     numbers: zip(numbers, values).map { $0.at($1) })
    }

    private init(rule: String, target: Double, bodyMassKilograms: Double?, numbers: [Number]) {
        self.rule = rule
        self.target = target
        self.bodyMassKilograms = bodyMassKilograms
        self.numbers = numbers
    }
}

extension DiaryExample.Number {

    func at(_ value: Double) -> DiaryExample.Number {
        DiaryExample.Number(unit: unit, name: name, value: value, step: step, minimum: minimum, maximum: maximum)
    }

    private init(unit: String, name: String?, value: Double, step: Double, minimum: Double, maximum: Double) {
        self.unit = unit
        self.name = name
        self.value = value
        self.step = step
        self.minimum = minimum
        self.maximum = maximum
    }

    /// The next whole step in `direction`, held between the bounds. A number
    /// that starts between two steps (a 21.1 km target) lands on a round one.
    func next(_ direction: DiaryExample.Direction) -> Double {
        let steps = value / step
        let whole = direction == .up ? (steps + 1e-6).rounded(.down) + 1 : (steps - 1e-6).rounded(.up) - 1
        return min(maximum, max(minimum, whole * step))
    }

    func nearestStep(to value: Double) -> Double {
        min(maximum, max(minimum, (value / step).rounded() * step))
    }
}

// MARK: - Words

extension DiaryExample {

    /// The example in words ("9 sets of 60 kg × 10"), or "" when this build
    /// cannot read it.
    public var sentence: String {
        guard isReadable else { return "" }
        func value(_ unit: Unit) -> Double? { numbers.first { $0.unit == unit.rawValue }?.value }

        let named = numbers.filter { $0.name != nil }
        if named.count > 1, let repetitions = value(.repetitions) {
            let lifts = named.enumerated().map { index, number in
                let name = number.name ?? ""
                return "\(index == 0 ? name : name.lowercased()) \(DiaryFormat.kilograms(number.value))"
            }
            return "\(DiaryCopy.list(lifts)), each × \(DiaryFormat.count(repetitions))"
        }
        if let repetitions = value(.repetitions) {
            let load = value(.kilograms).map(DiaryFormat.kilograms)
                ?? value(.addedKilograms).map { "\(DiaryFormat.kilograms($0)) added" }
            guard let sets = value(.sets) else {
                let set = load.map { "\($0) × \(DiaryFormat.count(repetitions))" } ?? DiaryCopy.repetitions(repetitions)
                return "\(set) in one set"
            }
            let set = load.map { "\($0) × \(DiaryFormat.count(repetitions))" } ?? DiaryFormat.count(repetitions)
            return "\(DiaryCopy.sets(sets)) of \(set)"
        }
        if let seconds = value(.seconds) { return "\(DiaryFormat.seconds(seconds)) in one set" }

        let minutes = value(.minutes).map { DiaryFormat.minutesWord(seconds: $0 * 60) }
        if let minutes, let weeks = value(.weeks) {
            return "\(minutes) in each of \(DiaryFormat.count(weeks)) weeks in a row"
        }
        let distance = value(.kilometres).map(DiaryFormat.distance(metres:)) ?? value(.metres).map(DiaryFormat.metres)
        if let distance, let clock = value(.clock) { return "\(distance) in \(DiaryFormat.clock(seconds: clock))" }
        let climb = value(.metresClimbed).map { "\(DiaryFormat.metres($0)) climbed" }
        guard let one = distance ?? climb ?? minutes else { return "" }
        if let outings = value(.outings) { return "\(DiaryCopy.outings(outings)) of \(one)" }
        if let sittings = value(.sittings) { return "\(DiaryCopy.sittings(sittings)) of \(one)" }
        return minutes == nil ? "\(one) in one outing" : "\(one) in one sitting"
    }
}

extension DiaryExample.Number {

    /// The number alone: "60", "21.1", "25:00".
    public var figure: String {
        switch DiaryExample.Unit(rawValue: unit) {
        case .kilograms, .addedKilograms: DiaryFormat.trimmed(value, maximumDecimals: 1)
        case .kilometres: DiaryFormat.trimmed(value / 1_000, maximumDecimals: 2)
        case .clock: DiaryFormat.clock(seconds: value)
        default: DiaryFormat.count(value)
        }
    }

    /// What it counts, under its figure: "kg", "reps".
    public var unitWord: String {
        DiaryExample.Unit(rawValue: unit).map { DiaryCopy.unitWord($0, one: figure == "1") } ?? ""
    }

    /// How far one press moves it: "2.5 kg", "1 rep".
    public var stepWord: String {
        DiaryExample.Unit(rawValue: unit).map { DiaryCopy.stepWord($0, step) } ?? ""
    }
}
