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
    public enum Unit: String, Sendable {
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
    public var isReadable: Bool { false }

    /// This example with one number moved a step and the others worked out
    /// again where they trade against it, or nil when it cannot go that way.
    public func stepped(_ index: Int, _ direction: Direction) -> DiaryExample? {
        nil
    }

    /// The example in words ("9 sets of 60 kg × 10").
    public var sentence: String { "" }
}
