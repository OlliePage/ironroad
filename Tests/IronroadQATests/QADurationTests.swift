import Foundation
import Testing

@testable import IronroadQA

@Suite("QADuration")
struct QADurationTests {

    @Test("A whole number with a unit suffix parses to seconds", arguments: [
        ("30s", 30.0),
        ("90m", 5_400.0),
        ("12h", 43_200.0),
        ("2d", 172_800.0),
        ("56h", 201_600.0)
    ])
    func parsesToSeconds(text: String, expectedSeconds: TimeInterval) throws {
        let duration = try QADuration.parse(text)
        #expect(duration.seconds == expectedSeconds)
    }

    @Test("An empty string has nothing to parse")
    func emptyStringRejected() {
        #expect(throws: QADuration.ParseError.empty) {
            try QADuration.parse("")
        }
    }

    @Test("A bare number with no unit suffix is rejected")
    func missingUnitRejected() {
        #expect(throws: QADuration.ParseError.missingUnit("2")) {
            try QADuration.parse("2")
        }
    }

    @Test("A suffix outside s/m/h/d names the offending unit")
    func unknownUnitRejected() {
        #expect(throws: QADuration.ParseError.unknownUnit("w")) {
            try QADuration.parse("2w")
        }
    }

    @Test("A non-numeric prefix names the text that failed to parse")
    func invalidNumberRejected() {
        #expect(throws: QADuration.ParseError.invalidNumber("x2")) {
            try QADuration.parse("x2d")
        }
    }

    @Test("Zero is not a positive duration")
    func nonPositiveRejected() {
        #expect(throws: QADuration.ParseError.nonPositive("0d")) {
            try QADuration.parse("0d")
        }
    }

    @Test("A fractional amount is not a whole number")
    func fractionalRejected() {
        #expect(throws: QADuration.ParseError.invalidNumber("2.5")) {
            try QADuration.parse("2.5d")
        }
    }

    @Test("A unit with no number in front of it is not a whole number")
    func bareUnitRejected() {
        #expect(throws: QADuration.ParseError.invalidNumber("")) {
            try QADuration.parse("d")
        }
    }

    @Test("The unit suffix is case-sensitive")
    func uppercaseUnitRejected() {
        #expect(throws: QADuration.ParseError.unknownUnit("D")) {
            try QADuration.parse("2D")
        }
    }

    @Test("Trailing whitespace is not a unit")
    func trailingSpaceRejected() {
        #expect(throws: QADuration.ParseError.unknownUnit(" ")) {
            try QADuration.parse("2d ")
        }
    }

    @Test("Text that Double.init could parse as a special value is still rejected", arguments: [
        ("infd", "inf"),
        ("infinityd", "infinity"),
        ("1e3d", "1e3"),
        ("0x10d", "0x10"),
        ("+2d", "+2"),
        ("2.0d", "2.0")
    ])
    func doubleSpecialCasesRejected(text: String, expectedPrefix: String) {
        #expect(throws: QADuration.ParseError.invalidNumber(expectedPrefix)) {
            try QADuration.parse(text)
        }
    }

    @Test("A number too large to be a sane duration is rejected rather than overflowing")
    func excessivelyLargeNumberRejected() {
        let digits = "999999999999999999999"
        #expect(throws: QADuration.ParseError.invalidNumber(digits)) {
            try QADuration.parse("\(digits)d")
        }
    }

    @Test("Prints in the largest unit that divides the duration exactly", arguments: [
        (172_800.0, "2d"),
        (5_400.0, "90m"),
        (45.0, "45s")
    ])
    func roundTrips(seconds: TimeInterval, expected: String) {
        #expect(QADuration(seconds: seconds).description == expected)
    }

    @Test("String interpolation prints the same thing as description")
    func customStringConvertibleConformance() {
        let duration = QADuration(seconds: 172_800)
        #expect("\(duration)" == "2d")
        #expect("\(duration)" == duration.description)
    }

    @Test("A non-finite or unrepresentable seconds value degrades to a plain rendering rather than trapping", arguments: [
        (TimeInterval.infinity, "infs"),
        (TimeInterval.nan, "nans"),
        (8.64e25, "8.64e+25s")
    ])
    func descriptionNeverTraps(seconds: TimeInterval, expected: String) {
        // These values only arise by constructing `QADuration` directly —
        // `parse` now rejects everything that could produce them — but the
        // initialiser is public and unconstrained, so `description` must
        // stay safe regardless of how the value was built.
        #expect(QADuration(seconds: seconds).description == expected)
    }

    @Test("A whole-second count of exactly 2^63 degrades to plain rendering rather than trapping")
    func exactly2Pow63SecondsDoesNotTrap() {
        // `Double(Int.max)` rounds UP to 2^63 (Int.max is 2^63 - 1 and is not
        // exactly representable as a Double), so a naive
        // `divided <= Double(Int.max)` guard admits a `divided` of exactly
        // 2^63 and then `Int(divided)` traps (SIGTRAP) because that value is
        // one past `Int.max`. This is unreachable through `parse` (capped by
        // `maximumSeconds`) but reachable through the public
        // `init(seconds:)` — exactly the path a hand-edited or corrupted
        // persisted value takes.
        let seconds = 9_223_372_036_854_775_808.0 // 2^63, exactly representable
        #expect(seconds == Double(Int.max))
        #expect(QADuration(seconds: seconds).description == "9.223372036854776e+18s")
    }

    // MARK: - allowZero (Task 20 review, Important 1)

    @Test("Zero is still rejected by default, unaffected by allowZero existing")
    func zeroStillRejectedByDefault() {
        // Pins that adding the `allowZero` parameter did not weaken the
        // default (`send --every 0s` must keep failing).
        #expect(throws: QADuration.ParseError.nonPositive("0s")) {
            try QADuration.parse("0s")
        }
    }

    @Test("allowZero: true permits exactly zero")
    func allowZeroPermitsZero() throws {
        // `clock advance`'s own recovery advice — "re-run with a
        // zero-length advance to retry only the sweep" — is worthless if
        // the grammar that has to accept "0s" rejects it. `QAClock.advance(by:)`
        // already documents 0 as an intentional, allowed input.
        let duration = try QADuration.parse("0s", allowZero: true)
        #expect(duration.seconds == 0)
    }

    @Test("allowZero: true still rejects a negative-shaped duration")
    func allowZeroStillRejectsNegative() {
        // `parse` has no negative-number syntax at all (no unary minus is
        // recognised), so "negative" here means the smallest value below
        // zero this grammar could otherwise produce — there is none; the
        // real boundary this guards is `value > 0` vs `value >= 0`, not
        // `value >= 0` vs allowing true negatives through.
        #expect(throws: QADuration.ParseError.invalidNumber("-1")) {
            try QADuration.parse("-1s", allowZero: true)
        }
    }

    @Test("allowZero: true does not weaken the unit or digit checks")
    func allowZeroDoesNotWeakenOtherChecks() {
        #expect(throws: QADuration.ParseError.unknownUnit("w")) {
            try QADuration.parse("2w", allowZero: true)
        }
    }
}
