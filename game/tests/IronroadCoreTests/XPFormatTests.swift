import Testing
@testable import IronroadCore

@Suite("XP format")
struct XPFormatTests {
    @Test("fractional XP is rounded to whole and grouped, as in the audit's Chest and Log screens")
    func roundsAndGroups() {
        #expect(XPFormat.whole(16_434.61) == "16,435")
        #expect(XPFormat.whole(227_016.8) == "227,017")
    }

    @Test("halves round to even")
    func halfToEven() {
        #expect(XPFormat.whole(0.5) == "0")
        #expect(XPFormat.whole(1.5) == "2")
        #expect(XPFormat.whole(2.5) == "2")
    }

    @Test("non-finite input shows a dash and negatives show their magnitude")
    func edges() {
        #expect(XPFormat.whole(.infinity) == "—")
        #expect(XPFormat.whole(.nan) == "—")
        #expect(XPFormat.whole(-1_234.4) == "1,234")
        #expect(XPFormat.whole(1_000_000) == "1,000,000")
        #expect(XPFormat.whole(12_345 as Int) == "12,345")
    }

    @Test("signed XP takes its sign from the rounded figure, so a fading skill never reads \"−0\"")
    func signed() {
        #expect(XPFormat.signed(-0.2) == "0")
        #expect(XPFormat.signed(0.4) == "0")
        #expect(XPFormat.signed(0) == "0")
        #expect(XPFormat.signed(-0.6) == "−1")
        #expect(XPFormat.signed(1_234.4) == "+1,234")
        for unwritable in [Double.nan, .infinity, -.infinity, 1e300, -1e300] {
            #expect(XPFormat.signed(unwritable) == "—")
        }
    }
}
