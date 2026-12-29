import Foundation

/// The offset the QA rig's clock advances by, and the interval `send --every`
/// repeats on. Parsed from the CLI grammar's single-unit shorthand (`2d`,
/// `90m`) so a QA session can express "advance the clock two days" without
/// typing seconds.
public struct QADuration: Sendable, Equatable, CustomStringConvertible {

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
                return "\"\(text)\" is not a usable whole number"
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

    /// The largest total duration `parse` will accept, in seconds. Ten years
    /// is far past any real `--every` or `clock advance` argument, so this
    /// exists purely to reject a mistyped run of digits before it can reach
    /// `description`'s unit conversion — never to constrain real QA use.
    public static let maximumSeconds: TimeInterval = 315_360_000

    public let seconds: TimeInterval

    public init(seconds: TimeInterval) {
        self.seconds = seconds
    }

    /// `30s`, `90m`, `12h`, `2d`. Whole numbers only; no spaces; one unit.
    ///
    /// - Parameter allowZero: `false` by default, so `send --every 0s` and
    ///   every other ordinary caller keeps rejecting a zero-length duration
    ///   as meaningless. `clock advance` alone passes `true`: `QAClock.advance(by:)`
    ///   explicitly documents `0` as a deliberate, allowed input ("a caller
    ///   may want the side effects of the surrounding route … without
    ///   actually moving the clock"), and it is the one recovery this rig
    ///   advertises for a clock move whose expiry sweep failed
    ///   (`QAClockCommandOutcome`'s 502 message: "re-run `clock advance 0s`
    ///   to retry only the sweep") — advice that was worthless while this
    ///   parser rejected the exact text it told an operator to type (Task 20
    ///   review, Important 1).
    public static func parse(_ text: String, allowZero: Bool = false) throws -> QADuration {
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

        // Whole numbers only: every character must be an ASCII digit. This
        // is what rejects "inf"/"infinity", "1e3" (exponents), "0x10" (hex
        // floats), "+2" (a sign), "2.0" (a decimal point) and stray
        // whitespace — everything `Double.init?` would otherwise happily
        // accept, and some of which the resulting `Double` cannot then
        // survive being printed by `description` without trapping.
        guard !numberText.isEmpty, numberText.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw ParseError.invalidNumber(numberText)
        }

        guard let value = Double(numberText) else {
            throw ParseError.invalidNumber(numberText)
        }

        guard value > 0 || (allowZero && value == 0) else {
            throw ParseError.nonPositive(text)
        }

        let seconds = value * unitSeconds
        // A digit string long enough parses to a huge or infinite `Double`
        // without failing the checks above; reject it here rather than let
        // it reach `description`'s unit conversion.
        guard seconds.isFinite, seconds <= maximumSeconds else {
            throw ParseError.invalidNumber(numberText)
        }

        return QADuration(seconds: seconds)
    }

    /// `2d`, `90m`, `45s` — the largest exact unit, for printing. `seconds`
    /// can be set directly through `init`, not only via `parse`, so this
    /// never force-converts: a non-finite or out-of-`Int`-range value falls
    /// through to a plain numeric rendering instead of trapping.
    public var description: String {
        for (unit, unitSeconds) in Self.descendingUnits {
            if let count = Self.wholeUnitCount(seconds: seconds, unitSeconds: unitSeconds) {
                return "\(count)\(unit)"
            }
        }
        return "\(seconds)s"
    }

    /// `seconds / unitSeconds` as an `Int`, but only when the division is
    /// exact and the result actually fits in an `Int` — never a
    /// force-conversion that could trap.
    ///
    /// `Int(exactly:)` is what makes this safe at the boundary:
    /// `Double(Int.max)` rounds *up* to 2^63 (`Int.max` is 2^63 - 1, which is
    /// not exactly representable as a `Double`), so a range check written as
    /// `divided <= Double(Int.max)` would admit a `divided` of exactly 2^63
    /// and hand it to a force-converting `Int(divided)`, which traps.
    /// `Int(exactly:)` returns `nil` for exactly that value instead.
    private static func wholeUnitCount(seconds: TimeInterval, unitSeconds: TimeInterval) -> Int? {
        guard seconds.isFinite, seconds.truncatingRemainder(dividingBy: unitSeconds) == 0 else {
            return nil
        }
        let divided = seconds / unitSeconds
        return Int(exactly: divided)
    }
}
