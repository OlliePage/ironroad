import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the lamp ritual's parts stand on an iPad page, worked out from the
/// page's own size and nothing else.
///
/// On its side the stone plate stands at the left with the skills beside it.
/// Upright the plate is the whole page and the skills lie on its foot, as they
/// do on iPhone. The lamp has one place for every phase, so the light bursts
/// from the lamp the player was holding.
struct LampRitualPadLayout: Equatable, Sendable {
    /// The stone plate as painted, and the inner edge of the bronze frame in it.
    enum Art {
        static let size = CGSize(width: 851, height: 1849)
        static let frameTop: CGFloat = 0.036
        static let frameBottom: CGFloat = 0.950
        static let frameSide: CGFloat = 0.04
    }

    static let skillCount = 15
    static let gap: CGFloat = 14
    static let headerHeight: CGFloat = 44
    static let chipHeight: CGFloat = 44
    /// The LEVEL UP plate stands this far proud of a tile, and the page cuts off at its top edge.
    static let proud: CGFloat = 9
    private static let columnGap: CGFloat = 10
    private static let rowGap: CGFloat = 12
    /// Five columns stand beside the plate only where their names still fit.
    private static let fiveAcross: CGFloat = 5 * 110 + 4 * columnGap
    private static let threeAcross: CGFloat = 3 * 84 + 2 * columnGap
    /// Shorter than this, the skills would crowd the lamp off its own plate.
    private static let uprightHeight: CGFloat = 880

    /// The skills stand beside the plate, not on it.
    let isBeside: Bool
    let columns: Int
    let plate: CGRect
    /// How large the plate's picture is drawn. It keeps its own shape: where the
    /// plate is shorter than the picture, its head and foot meet in the dark middle.
    let artSize: CGSize
    /// How much of the wall outside the painted frame is left off the head and the foot.
    let artTrim: CGFloat
    /// Inside the painted frame.
    let frame: CGRect
    /// Large words, or the smaller ones a short plate needs.
    let isRoomy: Bool

    let header: CGRect
    let lamp: CGRect
    let chips: CGRect
    /// Under the chips: the question, or the chosen skill standing on its foot.
    let words: CGRect
    let grid: CGRect
    let tile: CGSize

    /// How far the iPhone's light is scaled, the same up as across.
    let lightScale: CGFloat
    let xpY: CGFloat
    let cardY: CGFloat
    let waitingY: CGFloat

    /// Once the light has gone. A short plate has less room above the result, so
    /// the lamp draws back from the small card and the gain under it.
    let settledLamp: CGRect
    let settledCard: CGRect
    let settledXP: CGRect
    let resultWords: CGRect
    let buttons: CGRect
    let buttonsShareARow: Bool

    var lampScale: CGFloat { lamp.height / 162 }
    var settledCardScale: CGFloat { settledCard.height / CGFloat(LampRitualStage.result.card.height) }
    /// The foot of the picture is laid over its head from here down.
    var artOverlaps: Bool { artSize.height - 2 * artTrim > plate.height + 1 }

    func tileFrame(_ index: Int) -> CGRect {
        CGRect(x: grid.minX + CGFloat(index % columns) * (tile.width + Self.columnGap),
               y: grid.minY + CGFloat(index / columns) * (tile.height + Self.rowGap),
               width: tile.width, height: tile.height)
    }

    static func make(size: CGSize) -> LampRitualPadLayout {
        let height = max(0, size.height - proud)
        let shape = Art.size.width / Art.size.height
        let plateWidth = max(height * shape, min(340, height * 0.56)).rounded()
        let rest = size.width - plateWidth - gap
        if rest >= fiveAcross { return beside(size, plateWidth: plateWidth, columns: 5) }
        if size.height >= uprightHeight { return upright(size) }
        return beside(size, plateWidth: min(plateWidth, max(0, size.width - gap - threeAcross)), columns: 3)
    }

    private static func beside(_ size: CGSize, plateWidth: CGFloat, columns: Int) -> LampRitualPadLayout {
        let plate = CGRect(x: 0, y: proud, width: plateWidth, height: max(0, size.height - proud))
        let left = plate.maxX + gap
        let grid = CGRect(x: left, y: plate.minY, width: max(0, size.width - left), height: plate.height)
        let frame = frame(of: plate, trim: 0)
        let padding: CGFloat = plateWidth >= 330 ? 14 : 10
        return make(isBeside: true, columns: columns, plate: plate, trim: 0, frame: frame, grid: grid,
                    foot: frame.maxY - padding, padding: padding, isRoomy: plate.height >= 800 && plateWidth >= 380,
                    lampLimit: frame.width * 0.55, chipsPreferred: plate.minY + plate.height * 0.462)
    }

    private static func upright(_ size: CGSize) -> LampRitualPadLayout {
        let plate = CGRect(origin: .zero, size: size)
        let trim = size.width * 0.041
        let frame = frame(of: plate, trim: trim)
        let padding: CGFloat = 14
        let width = frame.width - 2 * padding
        let lampLimit = min(230, 150 + max(0, frame.height - 930) * 0.25)
        let tileWidth = (width - 4 * columnGap) / 5
        // The header, the lamp, the chips and the chosen skill's panel, with the space between them.
        let head = 11 + headerHeight + lampLimit + chipHeight + panelHeight(roomy: true) + 64
        let room = (frame.height - padding - head - 2 * rowGap) / 3
        let tileHeight = min(tileWidth * 1.3, max(92, room)).rounded(.down)
        let gridHeight = 3 * tileHeight + 2 * rowGap
        let grid = CGRect(x: frame.minX + padding, y: frame.maxY - padding - gridHeight, width: width, height: gridHeight)
        return make(isBeside: false, columns: 5, plate: plate, trim: trim, frame: frame, grid: grid,
                    foot: grid.minY - 18, padding: padding, isRoomy: true, lampLimit: lampLimit, chipsPreferred: nil)
    }

    private static func frame(of plate: CGRect, trim: CGFloat) -> CGRect {
        let art = plate.width * Art.size.height / Art.size.width
        let top = plate.minY + art * Art.frameTop - trim
        let bottom = plate.maxY - art * (1 - Art.frameBottom) + trim
        return CGRect(x: plate.minX + plate.width * Art.frameSide, y: top,
                      width: plate.width * (1 - 2 * Art.frameSide), height: max(0, bottom - top))
    }

    /// What the chosen skill's panel comes to with its gain on two lines.
    private static func panelHeight(roomy: Bool) -> CGFloat { roomy ? 296 : 242 }

    private static func make(
        isBeside: Bool, columns: Int, plate: CGRect, trim: CGFloat, frame: CGRect, grid: CGRect,
        foot: CGFloat, padding: CGFloat, isRoomy: Bool, lampLimit: CGFloat, chipsPreferred: CGFloat?
    ) -> LampRitualPadLayout {
        let rows = CGFloat(skillCount / columns)
        let tile = CGSize(width: max(0, (grid.width - CGFloat(columns - 1) * columnGap) / CGFloat(columns)),
                          height: max(0, (grid.height - (rows - 1) * rowGap) / rows))
        let width = min(frame.width - 2 * padding, 480)
        let left = frame.midX - width / 2

        let header = CGRect(x: frame.minX + padding, y: frame.minY + (isRoomy ? 11 : 6),
                            width: frame.width - 2 * padding, height: headerHeight)
        let chipsLowest = foot - panelHeight(roomy: isRoomy) - 12 - chipHeight
        let chips = CGRect(x: left, y: min(chipsPreferred ?? chipsLowest, chipsLowest), width: width, height: chipHeight)
        let air = CGRect(x: frame.minX, y: header.maxY, width: frame.width, height: max(0, chips.minY - header.maxY))
        let lampHeight = max(80, min(lampLimit, air.height - 16))
        let lamp = CGRect(x: frame.midX - lampHeight * 130 / 162, y: air.midY - lampHeight / 2,
                          width: lampHeight * 260 / 162, height: lampHeight)
        let words = CGRect(x: left, y: chips.maxY + 8, width: width, height: max(0, foot - chips.maxY - 8))

        // The light: the iPhone's own drop from lamp to card, shrunk evenly to what the plate has.
        let stage = LampRitualStage.reveal
        let cardDrop = CGFloat(stage.card.centre.y - stage.lamp.centre.y), xpDrop = CGFloat(stage.xp.centre.y - stage.lamp.centre.y)
        let cardHalf = CGFloat(stage.card.height) / 2
        let scale = max(0.4, min(1.1, min(width, frame.width) / 374, (foot - 26 - lamp.midY) / (cardDrop + cardHalf)))
        let cardY = lamp.midY + cardDrop * scale

        let sharesARow = width >= 440
        let buttonsHeight: CGFloat = sharesARow ? 53 : 53 + 9 + 48
        let buttons = CGRect(x: left, y: foot - buttonsHeight, width: width, height: buttonsHeight)
        let side = CGFloat(LampRitualStage.result.card.height) * min(1.05, max(0.88, scale))
        // The gain keeps the height the light counted it at, unless what the
        // result has to say under it needs that room.
        let resultHeight: CGFloat = isRoomy ? 194 : 140
        let xpY = lamp.midY + xpDrop * scale
        let cardTop = min(xpY - side / 2, buttons.minY - 8 - resultHeight - 10 - side)
        let settledCard = CGRect(x: left, y: cardTop, width: side, height: side)
        let settledXP = CGRect(x: settledCard.maxX + 12, y: cardTop, width: max(0, width - side - 12), height: side)
        // The light's lamp is drawn a little larger than the one that is held.
        let lit = CGFloat(stage.lamp.height) / 162
        let lampFoot = cardTop - 4
        let settledHeight = min(lamp.height, max(50, (lampFoot - header.maxY) / lit))
        let settledLampY = min(lamp.midY, lampFoot - settledHeight * lit / 2)
        let settledLamp = CGRect(x: frame.midX - settledHeight * 130 / 162, y: settledLampY - settledHeight / 2,
                                 width: settledHeight * 260 / 162, height: settledHeight)
        let resultWords = CGRect(x: left, y: settledCard.maxY + 10, width: width,
                                 height: max(0, buttons.minY - 8 - settledCard.maxY - 10))

        return LampRitualPadLayout(
            isBeside: isBeside, columns: columns, plate: plate,
            artSize: CGSize(width: plate.width, height: plate.width * Art.size.height / Art.size.width), artTrim: trim,
            frame: frame, isRoomy: isRoomy, header: header, lamp: lamp, chips: chips, words: words, grid: grid, tile: tile,
            lightScale: scale, xpY: xpY, cardY: cardY, waitingY: cardY + cardHalf * scale + 15,
            settledLamp: settledLamp, settledCard: settledCard, settledXP: settledXP, resultWords: resultWords, buttons: buttons,
            buttonsShareARow: sharesARow)
    }
}
