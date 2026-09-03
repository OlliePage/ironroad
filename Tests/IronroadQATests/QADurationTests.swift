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

    @Test("Prints in the largest unit that divides the duration exactly", arguments: [
        (172_800.0, "2d"),
        (5_400.0, "90m"),
        (45.0, "45s")
    ])
    func roundTrips(seconds: TimeInterval, expected: String) {
        #expect(QADuration(seconds: seconds).description == expected)
    }
}
