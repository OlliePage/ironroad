import Foundation
import Testing

@testable import IronroadAppOrchestration

/// The one XP formatter (app audit PC2, findings F17, F23 and F40): every XP
/// figure the player reads is whole, grouped the British way and rounded half
/// to even, so the Chest XP history, the Log receipt and Home agree.
@Suite("XP format")
struct XPFormatTests {
    @Test("Fractional XP renders whole and grouped, as the audit's own figures")
    func auditFigures() {
        #expect(XPFormat.text(16_434.61) == "16,435")
        #expect(XPFormat.text(227_016.8) == "227,017")
        #expect(XPFormat.text(95_439.66) == "95,440")
        #expect(XPFormat.text(3_712.96) == "3,713")
    }

    @Test("Halves round to the even neighbour, not always up")
    func halvesRoundToEven() {
        #expect(XPFormat.text(0.5) == "0")
        #expect(XPFormat.text(1.5) == "2")
        #expect(XPFormat.text(2.5) == "2")
        #expect(XPFormat.text(16_434.5) == "16,434")
        #expect(XPFormat.text(16_435.5) == "16,436")
    }

    @Test("Never negative, never a fraction, never a non-number")
    func edges() {
        #expect(XPFormat.text(0) == "0")
        #expect(XPFormat.text(-5) == "0")
        #expect(XPFormat.text(-0.4) == "0")
        #expect(XPFormat.text(1.4) == "1")
        #expect(XPFormat.text(700.6427) == "701")
        #expect(XPFormat.text(Double.nan) == "—")
        #expect(XPFormat.text(Double.infinity) == "—")
        #expect(XPFormat.text(13_034_431) == "13,034,431")
    }

    @Test("Whole-number XP (levels' thresholds, to-next-level) uses the same grouping")
    func integers() {
        #expect(XPFormat.text(12_345) == "12,345")
        #expect(XPFormat.text(999) == "999")
        #expect(XPFormat.text(-1) == "0")
    }
}
