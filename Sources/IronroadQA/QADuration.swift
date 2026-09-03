import Foundation

/// The offset the QA rig's clock advances by, and the interval `send --every`
/// repeats on. Parsed from the CLI grammar's single-unit shorthand (`2d`,
/// `90m`) so a QA session can express "advance the clock two days" without
/// typing seconds.
public struct QADuration: Sendable, Equatable {

    /// Why a piece of text failed to parse as a `QADuration`. The associated
    /// string is always the text a corrected invocation needs to change:
    /// the whole input for `missingUnit` and `nonPositive`, the offending
    /// unit character alone for `unknownUnit`, and the numeric prefix alone
    /// for `invalidNumber`.
    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case empty
        case missingUnit(String)
        case unknownUnit(String)
        case invalidNumber(String)
        case nonPositive(String)

        public var description: String {
            switch self {
            case .empty:
                return "a duration is required, for example \"2d\""
            case .missingUnit(let text):
                return "\"\(text)\" has no unit; append one of s, m, h, d"
            case .unknownUnit(let unit):
                return "\"\(unit)\" is not a recognised unit; use one of s, m, h, d"
            case .invalidNumber(let text):
                return "\"\(text)\" is not a whole number"
            case .nonPositive(let text):
                return "\"\(text)\" must be a positive duration"
            }
        }
    }

    /// The unit suffixes `send --every` and `clock advance` accept.
    public static let unitsInSeconds: [Character: TimeInterval] = [
        "s": 1, "m": 60, "h": 3_600, "d": 86_400
    ]

    /// `unitsInSeconds`, largest first, so `description` can pick the first
    /// unit that divides a duration exactly. Derived rather than restated, so
    /// the two can never drift apart.
    private static let descendingUnits: [(unit: Character, seconds: TimeInterval)] =
        unitsInSeconds
            .sorted { $0.value > $1.value }
            .map { (unit: $0.key, seconds: $0.value) }

    public let seconds: TimeInterval

    public init(seconds: TimeInterval) {
        self.seconds = seconds
    }

    /// `30s`, `90m`, `12h`, `2d`. Whole numbers only; no spaces; one unit.
    public static func parse(_ text: String) throws -> QADuration {
        guard !text.isEmpty, let unitCharacter = text.last else {
            throw ParseError.empty
        }

        // A trailing digit means the unit was left off altogether, not that
        // an unrecognised one was supplied.
        if unitCharacter.isNumber {
            throw ParseError.missingUnit(text)
        }

        guard let unitSeconds = unitsInSeconds[unitCharacter] else {
            throw ParseError.unknownUnit(String(unitCharacter))
        }

        let numberText = String(text.dropLast())
        guard let value = Double(numberText), value == value.rounded() else {
            throw ParseError.invalidNumber(numberText)
        }

        guard value > 0 else {
            throw ParseError.nonPositive(text)
        }

        return QADuration(seconds: value * unitSeconds)
    }

    /// `2d`, `90m`, `45s` — the largest exact unit, for printing.
    public var description: String {
        for (unit, unitSeconds) in Self.descendingUnits
        where seconds.truncatingRemainder(dividingBy: unitSeconds) == 0 {
            return "\(Int(seconds / unitSeconds))\(unit)"
        }
        return "\(Int(seconds))s"
    }
}
