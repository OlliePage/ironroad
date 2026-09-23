import Foundation
import Testing

@testable import IronroadAppOrchestration

@Suite("Colour independence")
struct ColourIndependenceTests {
    @Test("Two states that differ only in tone are reported by name")
    func colourOnlyPairIsCaught() {
        let violations = ColourIndependence.violations(element: "bar", states: [
            ("advancing", StateCue(tone: .progress)),
            ("decaying", StateCue(tone: .decay))
        ])
        #expect(violations == [.init(element: "bar", first: "advancing", second: "decaying")])
        #expect(violations.first?.description == "bar: \"advancing\" and \"decaying\" differ only in colour")
    }

    @Test("A glyph, text or pattern each separates two tones")
    func anyNonColourCueSeparates() {
        let separated: [StateCue] = [
            StateCue(tone: .decay, glyph: "hourglass"),
            StateCue(tone: .decay, text: "LOW"),
            StateCue(tone: .decay, pattern: .dashedOutline)
        ]
        for cue in separated {
            #expect(ColourIndependence.violations(element: "e", states: [
                ("plain", StateCue(tone: .progress)), ("marked", cue)
            ]).isEmpty)
        }
    }

    @Test("States painted in the same tone are never compared")
    func sameToneIsNotAColourCue() {
        #expect(ColourIndependence.violations(element: "e", states: [
            ("a", StateCue(tone: .subdued)), ("b", StateCue(tone: .subdued))
        ]).isEmpty)
    }

    @Test("Every pair is checked, not only neighbours")
    func everyPair() {
        let violations = ColourIndependence.violations(element: "e", states: [
            ("first", StateCue(tone: .progress, text: "A")),
            ("middle", StateCue(tone: .progress, text: "B")),
            ("last", StateCue(tone: .decay, text: "A"))
        ])
        #expect(violations.map(\.second) == ["last"])
    }
}
