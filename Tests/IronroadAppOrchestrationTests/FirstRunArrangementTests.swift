import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("First run arrangement")
struct FirstRunArrangementTests {
    /// Whole windows: a 13-inch, an 11-inch and a mini iPad, on their sides and upright.
    static let onTheirSides = [CGSize(width: 1_376, height: 1_032), CGSize(width: 1_210, height: 834),
                               CGSize(width: 1_133, height: 744)]
    static let upright = onTheirSides.map { CGSize(width: $0.height, height: $0.width) }

    /// The window as the screen measures it: less the clock above and the home indicator below.
    private static func arrange(_ window: CGSize, previous: ShellLayout.Style? = nil) -> FirstRunArrangement {
        .make(size: CGSize(width: window.width, height: window.height - 24 - 20), top: 24, bottom: 20, previous: previous)
    }

    @Test("Every iPhone keeps its single column at its own sizes",
          arguments: [(375, 667), (393, 852), (402, 874), (440, 956)] as [(CGFloat, CGFloat)])
    func iPhones(width: CGFloat, height: CGFloat) {
        let arrangement = Self.arrange(CGSize(width: width, height: height))
        #expect(arrangement == .phone)
        #expect(arrangement.either(29, pad: 36) == 29)
    }

    @Test("The column gives way where the shell's bars do, and comes back where they do")
    func threshold() {
        #expect(Self.arrange(CGSize(width: 699, height: 1_000)).kind == .column)
        #expect(Self.arrange(CGSize(width: 700, height: 1_000)).kind == .stacked)
        #expect(Self.arrange(CGSize(width: 695, height: 1_000), previous: .pad).kind == .stacked)
        #expect(Self.arrange(CGSize(width: 689, height: 1_000), previous: .pad).kind == .column)
        // Wide enough for the rail, with room for neither arrangement.
        #expect(Self.arrange(CGSize(width: 800, height: 700)).kind == .column)
        #expect(Self.arrange(CGSize(width: 800, height: 700)).style == .pad)
    }

    @Test("On its side the picture is on the left at the drawn proportions", arguments: onTheirSides)
    func side(window: CGSize) {
        let arrangement = Self.arrange(window)
        #expect(arrangement.kind == .side)
        let places = arrangement.places(words: 300, foot: 104, gap: 20)
        #expect(places.frame.minX == arrangement.box.minX && places.frame.height == arrangement.box.height)
        #expect(places.words.minX > places.frame.maxX && places.words.maxX < arrangement.box.maxX)
        // 480 is what the widest title needs at full size.
        #expect(places.words.width >= 480 * arrangement.scale)
        #expect(places.words.maxY == places.foot.minY - 20)
    }

    @Test("The drawing's own figures come out at 13 inches")
    func thirteenInch() {
        let arrangement = FirstRunArrangement.make(size: CGSize(width: 1_376, height: 1_032))
        #expect(arrangement.box == CGRect(x: 8, y: 28, width: 1_360, height: 996))
        #expect(arrangement.scale == 1)
        let places = arrangement.places(words: 300, foot: 104, gap: 44)
        #expect(places.frame == CGRect(x: 8, y: 28, width: 800, height: 996))
        #expect(places.picture == CGRect(x: 28, y: 48, width: 760, height: 956))
        #expect(places.words == CGRect(x: 848, y: 310, width: 480, height: 300))
        #expect(abs(places.foot.minY - 654) < 0.001)
    }

    @Test("On its side the main button stays put, whatever stands above and below it", arguments: onTheirSides)
    func buttonStaysPut(window: CGSize) {
        let arrangement = Self.arrange(window)
        let usual = arrangement.places(words: 100, foot: 104, gap: 44).foot.minY
        for words in [0, 200, 380] as [CGFloat] {
            for foot in [104, 200] as [CGFloat] {
                #expect(arrangement.places(words: words, foot: foot, gap: 20).foot.minY == usual)
            }
        }
    }

    @Test("Words too long for the room above push the button down and stay on the screen", arguments: onTheirSides)
    func longWords(window: CGSize) {
        let arrangement = Self.arrange(window)
        let words = arrangement.box.height * 0.66
        let places = arrangement.places(words: words, foot: 100, gap: 20)
        #expect(places.words.minY >= arrangement.box.minY)
        #expect(places.foot.maxY <= arrangement.box.maxY)
        #expect(places.words.maxY <= places.foot.minY)
    }

    @Test("Upright, the picture is above and gives way to long words", arguments: upright)
    func stacked(window: CGSize) {
        let arrangement = Self.arrange(window)
        #expect(arrangement.kind == .stacked)
        let opening = arrangement.places(words: 200 * arrangement.scale, foot: 104, gap: 20)
        #expect(abs(opening.frame.height / arrangement.box.height - 822 / 1_340) < 0.01)
        let setup = arrangement.places(words: 560 * arrangement.scale, foot: 104, gap: 20)
        #expect(setup.frame.height < opening.frame.height && setup.frame.height > 200)
        for places in [opening, setup] {
            #expect(places.words.minY > places.frame.maxY)
            #expect(places.words.maxY <= places.foot.minY - 20 + 0.001)
            #expect(places.foot.maxY < arrangement.box.maxY)
        }
        #expect(opening.foot == setup.foot, "The button is in one place upright too")
    }

    @Test("Pixel art is drawn at whole steps")
    func sprites() {
        #expect(FirstRunArrangement.sprite(640) == 640)
        #expect(FirstRunArrangement.sprite(507) == 480)
        #expect(FirstRunArrangement.sprite(20) == 32)
        #expect(FirstRunArrangement.sprite(266, step: 64) == 256)
    }
}
