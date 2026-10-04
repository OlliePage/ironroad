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
}
