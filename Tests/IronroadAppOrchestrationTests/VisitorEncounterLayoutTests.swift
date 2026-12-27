import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import IronroadAppOrchestration

@Suite struct VisitorEncounterLayoutTests {
    private static let wide = [CGSize(width: 1376, height: 1032), CGSize(width: 1210, height: 834),
                               CGSize(width: 1133, height: 744)]
    private static let upright = [CGSize(width: 1032, height: 1376), CGSize(width: 834, height: 1210),
                                  CGSize(width: 744, height: 1133), CGSize(width: 700, height: 1000)]

    private func layout(_ window: CGSize, painting: Bool = true, button: Bool = true,
                        note: CGFloat?) -> VisitorEncounterLayout {
        .make(window: window, safeTop: 24, safeBottom: 20, hasPainting: painting, hasButton: button, noteHeight: note)
    }

    @Test("A wide window has the whole painting at its full height, and the note in the middle of the rest")
    func wideWindow() {
        for window in Self.wide {
            let layout = layout(window, note: 200)
            #expect(layout.painting == CGRect(x: 0, y: 0, width: (window.height * 2 / 3).rounded(), height: window.height))
            let words = (layout.painting!.maxX + window.width) / 2
            #expect(abs(layout.note.midX - words) <= 1)
            #expect(abs(layout.button.midX - words) <= 1)
            #expect(layout.header.minX == layout.painting!.maxX)
            // The note and its button stand together in the middle of the window.
            #expect(abs((layout.note.minY + layout.button.maxY) / 2 - window.height / 2) <= 1)
        }
    }

    @Test("An upright window has the painting above the note")
    func uprightWindow() {
        for window in Self.upright {
            for note in [CGFloat(200), 420, nil] {
                let layout = layout(window, note: note)
                let painting = layout.painting!
                #expect(painting.width <= VisitorEncounterLayout.widestPainting)
                #expect(painting.height <= window.height * 0.6 + 1)
                #expect(painting.height >= window.height * 0.33)
                #expect(painting.minY >= layout.header.maxY)
                #expect(layout.note.minY > painting.maxY)
                #expect(abs(painting.midX - window.width / 2) <= 1)
            }
        }
    }

    @Test("Nothing leaves the window, runs under the header or meets the button, however tall the note")
    func staysInTheWindow() {
        for window in Self.wide + Self.upright + [CGSize(width: 1000, height: 500)] {
            for painting in [true, false] {
                for button in [true, false] {
                    for note in [CGFloat(120), 500, 900, nil] {
                        let layout = layout(window, painting: painting, button: button, note: note)
                        #expect(layout.note.minY >= layout.header.maxY)
                        #expect(layout.note.minX >= (layout.painting.map { $0.minY == 0 ? $0.maxX : 0 } ?? 0))
                        #expect(layout.note.maxX <= window.width)
                        #expect(layout.note.height <= layout.noteRoom)
                        #expect(max(layout.note.maxY, button ? layout.button.maxY : 0) <= window.height - 20)
                        if button { #expect(layout.button.minY > layout.note.maxY) }
                    }
                }
            }
        }
    }

    @Test("A visitor with no painting has the note in the middle of the window")
    func withoutAPainting() {
        let layout = layout(CGSize(width: 1210, height: 834), painting: false, note: 300)
        #expect(layout.painting == nil)
        #expect(layout.note.width == 620)
        #expect(layout.note.midX == 605)
        // The header is inside the panel the note stands in, which clears the status bar.
        let panel = VisitorEncounterLayout.panel(window: CGSize(width: 1210, height: 834), safeTop: 24)
        #expect(panel.minY == 28)
        #expect(panel.contains(layout.header))
        #expect(panel.contains(layout.button))
    }

    @Test("A narrow window puts the painting above rather than squeezing the words")
    func neverSqueezes() {
        #expect(!VisitorEncounterLayout.standsBeside(CGSize(width: 908, height: 1032)))
        #expect(VisitorEncounterLayout.noteWidth(window: CGSize(width: 700, height: 1000), hasPainting: true) == 620)
        for window in Self.wide {
            #expect(VisitorEncounterLayout.noteWidth(window: window, hasPainting: true) == 560)
        }
    }

    @Test("A reward grows with the window up to what its picture can bear")
    func rewards() {
        #expect(VisitorEncounterLayout.rewardSize(window: CGSize(width: 1376, height: 1032)) == 512)
        #expect(VisitorEncounterLayout.rewardSize(window: CGSize(width: 1210, height: 834)) == 417)
        #expect(VisitorEncounterLayout.rewardSize(window: CGSize(width: 1133, height: 744)) == 372)
        #expect(VisitorEncounterLayout.rewardSize(window: CGSize(width: 744, height: 1133)) == 461)
    }
}
