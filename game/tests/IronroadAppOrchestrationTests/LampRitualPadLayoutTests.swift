import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp ritual on iPad")
struct LampRitualPadLayoutTests {
    /// The page under the title on each iPad, as `ShellLayout` leaves it.
    static let pages: [(name: String, size: CGSize, columns: Int, isBeside: Bool)] = [
        ("13-inch on its side", CGSize(width: 1209, height: 864), 5, true),
        ("11-inch on its side", CGSize(width: 1043, height: 666), 5, true),
        ("mini on its side", CGSize(width: 966, height: 576), 5, true),
        ("13-inch upright", CGSize(width: 865, height: 1208), 5, false),
        ("11-inch upright", CGSize(width: 679, height: 1048), 5, false),
        ("mini upright", CGSize(width: 589, height: 971), 5, false),
        ("a narrow, short window", CGSize(width: 578, height: 560), 3, true),
    ]

    @Test("All fifteen skills stand on the page and none lies over another or over the plate's words", arguments: pages.map(\.size))
    func skillsAreAllOnThePage(size: CGSize) {
        let layout = LampRitualPadLayout.make(size: size)
        let page = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
        let tiles = (0..<LampRitualPadLayout.skillCount).map(layout.tileFrame)
        for (index, tile) in tiles.enumerated() {
            #expect(page.contains(tile))
            #expect(tile.minY >= LampRitualPadLayout.proud)
            #expect(tile.width >= 80 && tile.height >= 88)
            for other in tiles[..<index] { #expect(!other.insetBy(dx: 0.5, dy: 0.5).intersects(tile)) }
            for part in [layout.header, layout.lamp, layout.chips, layout.words, layout.buttons, layout.resultWords] {
                #expect(!part.intersects(tile))
            }
        }
    }

    @Test("Five across beside the plate or on its foot, and three where five would be too narrow")
    func columns() {
        for page in Self.pages {
            let layout = LampRitualPadLayout.make(size: page.size)
            #expect(layout.columns == page.columns, "\(page.name)")
            #expect(layout.isBeside == page.isBeside, "\(page.name)")
        }
    }

    @Test("The plate's picture keeps its shape, and is never shorter than the plate", arguments: pages.map(\.size))
    func pictureIsNeverStretched(size: CGSize) {
        let layout = LampRitualPadLayout.make(size: size)
        let art = LampRitualPadLayout.Art.size
        #expect(abs(layout.artSize.width / layout.artSize.height - art.width / art.height) < 0.001)
        #expect(layout.artSize.width == layout.plate.width)
        #expect(layout.artSize.height - 2 * layout.artTrim >= layout.plate.height - 1.5)
    }

    @Test("The lamp, the numbers and what is said under them follow each other down the plate", arguments: pages.map(\.size))
    func partsFollowEachOther(size: CGSize) {
        let layout = LampRitualPadLayout.make(size: size)
        let order = [layout.header, layout.lamp, layout.chips, layout.words]
        for (above, below) in zip(order, order.dropFirst()) { #expect(above.maxY <= below.minY + 0.5) }
        for part in order + [layout.buttons, layout.resultWords] {
            #expect(layout.frame.insetBy(dx: -0.5, dy: -0.5).contains(part))
        }
        // The chosen skill's panel, with its button, fits whole.
        #expect(layout.words.height >= (layout.isRoomy ? 296 : 242))
    }

    @Test("The light's card and the wait's words end above the skills, and the result fits under the gain", arguments: pages.map(\.size))
    func lightFitsThePlate(size: CGSize) {
        let layout = LampRitualPadLayout.make(size: size)
        let card = LampRitualStage.reveal.card
        let cardBottom = layout.cardY + CGFloat(card.height) / 2 * layout.lightScale
        #expect(cardBottom < layout.waitingY)
        #expect(layout.waitingY + 10 <= layout.words.maxY + 0.5)
        #expect(layout.xpY < layout.cardY - CGFloat(card.height) / 2 * layout.lightScale)
        #expect(layout.settledCard.maxX < layout.settledXP.minX)
        #expect(layout.settledCard.maxY < layout.resultWords.minY)
        #expect(layout.resultWords.height >= (layout.isRoomy ? 194 : 140) - 0.5)
        #expect(layout.resultWords.maxY < layout.buttons.minY)
        // The gain is counted clear of the lamp, and the settled lamp stands clear of the gain.
        let lit = CGFloat(LampRitualStage.reveal.lamp.height) / 162
        #expect(layout.xpY - 30 * layout.lightScale >= layout.lamp.midY + layout.lamp.height * lit / 2)
        #expect(layout.settledXP.midY <= layout.xpY + 0.5)
        #expect(layout.settledLamp.midY + layout.settledLamp.height * lit / 2 <= layout.settledCard.minY)
        #expect(layout.settledLamp.midY - layout.settledLamp.height * lit / 2 >= layout.header.maxY - 6)
        #expect(layout.settledLamp.height >= 64)
    }
}
