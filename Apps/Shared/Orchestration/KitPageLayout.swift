import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the bag, the worn figure and the chosen item stand on the iPad's kit
/// page, worked out from the page's own size and nothing else.
///
/// The bag is four columns by seven rows whatever the shape of the page: a
/// place in it is a number shared with the iPhone and the Watch, so another
/// grid would look rearranged on each device.
struct KitPageLayout: Equatable, Sendable {
    static let columns = 4
    static let rows = 7
    static let cellGap: CGFloat = 8
    /// The iPhone's own floor.
    static let smallestCell: CGFloat = 30
    static let largestCell: CGFloat = 116
    static let gap: CGFloat = 14
    static let stripHeight: CGFloat = 44
    static let countHeight: CGFloat = 36
    static let threeAcross: CGFloat = 960

    /// Bag, figure and item side by side. Otherwise the item lies beneath the other two.
    let isThreeAcross: Bool
    let cell: CGFloat
    let bag: CGRect
    /// "19 OF 28 SLOTS USED": under the bag, or above it when the item lies beneath.
    let count: CGRect
    /// What the last mix or drink said, or the second ingredient being asked
    /// for. It has its place whether or not it is wanted, so the bag never shifts.
    let strip: CGRect
    /// The rows of links that do not share the count's line.
    let links: CGRect
    let figure: CGRect
    let item: CGRect
    /// The bronze pane: round the figure and the item, or round the item alone.
    let work: CGRect
    /// Where a chest or a lamp is shown. The bag stays in view beside it wherever there is room.
    let stage: CGRect
    let padding: CGFloat

    /// - Parameters:
    ///   - linkRows: Lines of links, beyond any that shares the count's.
    ///   - showsStrip: Whether the strip has anything in it. Only the shape with
    ///     the item beneath asks: there the item gives up the room, not the bag.
    static func make(size: CGSize, linkRows: Int = 0, showsStrip: Bool = false) -> KitPageLayout {
        size.width >= threeAcross ? across(size, linkRows: linkRows)
            : stacked(size, linkRows: linkRows, showsStrip: showsStrip)
    }

    private static let gridGaps = CGFloat(rows - 1) * cellGap

    private static func cell(width: CGFloat, height: CGFloat) -> CGFloat {
        let widest = (width - CGFloat(columns - 1) * cellGap) / CGFloat(columns)
        let tallest = (height - gridGaps) / CGFloat(rows)
        return min(largestCell, max(smallestCell, min(widest, tallest).rounded(.down)))
    }

    private static func grid(_ cell: CGFloat, at origin: CGPoint) -> CGRect {
        CGRect(x: origin.x, y: origin.y, width: cell * CGFloat(columns) + cellGap * CGFloat(columns - 1),
               height: cell * CGFloat(rows) + gridGaps)
    }

    private static func across(_ size: CGSize, linkRows: Int) -> KitPageLayout {
        let linksHeight = CGFloat(linkRows) * stripHeight
        let foot = countHeight + linksHeight
        let cell = cell(width: size.width * 0.385, height: size.height - foot - stripHeight - cellGap)
        let bag = grid(cell, at: .zero)
        let count = CGRect(x: 0, y: size.height - countHeight, width: bag.width, height: countHeight)
        let strip = CGRect(x: 0, y: size.height - foot - stripHeight, width: bag.width, height: stripHeight)
        let links = CGRect(x: 0, y: strip.maxY, width: bag.width, height: linksHeight)
        let work = CGRect(x: bag.maxX + gap, y: 0, width: max(0, size.width - bag.maxX - gap), height: size.height)
        let padding: CGFloat = size.height >= 800 ? 14 : 11
        let inner = work.insetBy(dx: min(padding, work.width / 2), dy: min(padding, work.height / 2))
        let figure = CGRect(x: inner.minX, y: inner.minY,
                            width: min(340, max(288, (inner.width * 0.48).rounded())), height: inner.height)
        let item = CGRect(x: figure.maxX + gap, y: inner.minY,
                          width: max(0, inner.maxX - figure.maxX - gap), height: inner.height)
        return KitPageLayout(isThreeAcross: true, cell: cell, bag: bag, count: count, strip: strip, links: links,
                             figure: figure, item: item, work: work, stage: work, padding: padding)
    }

    private static func stacked(_ size: CGSize, linkRows: Int, showsStrip: Bool) -> KitPageLayout {
        let head = countHeight + cellGap + 4
        let itemHeight = min(380, max(300, size.height * 0.31))
        let cell = cell(width: size.width * 0.49, height: size.height - head - gap - itemHeight)
        let bag = grid(cell, at: CGPoint(x: 0, y: head))
        let count = CGRect(x: 0, y: 0, width: bag.width, height: countHeight)
        let strip = CGRect(x: 0, y: bag.maxY + cellGap, width: size.width, height: stripHeight)
        let figure = CGRect(x: bag.maxX + gap, y: 0, width: max(0, size.width - bag.maxX - gap), height: bag.maxY)
        let links = CGRect(x: 0, y: showsStrip ? strip.maxY : strip.minY, width: size.width,
                           height: CGFloat(linkRows) * stripHeight)
        let top = (linkRows > 0 ? links.maxY : showsStrip ? strip.maxY : bag.maxY) + gap
        let item = CGRect(x: 0, y: top, width: size.width, height: max(0, size.height - top))
        return KitPageLayout(isThreeAcross: false, cell: cell, bag: bag, count: count, strip: strip, links: links,
                             figure: figure, item: item, work: item, stage: CGRect(origin: .zero, size: size), padding: 14)
    }

    func slotFrame(_ index: Int) -> CGRect {
        CGRect(x: bag.minX + CGFloat(index % Self.columns) * (cell + Self.cellGap),
               y: bag.minY + CGFloat(index / Self.columns) * (cell + Self.cellGap), width: cell, height: cell)
    }

    func slot(at point: CGPoint) -> Int? {
        (0..<Self.columns * Self.rows).first { slotFrame($0).contains(point) }
    }

    /// Anywhere on the figure's side counts as the body: the piece knows its own place.
    func isBody(_ point: CGPoint) -> Bool {
        isThreeAcross ? CGRect(x: work.minX, y: work.minY, width: item.minX - work.minX, height: work.height).contains(point)
            : figure.contains(point)
    }

    /// The side a chosen slot is joined to the bronze pane from. Only the slots
    /// that stand next to it are joined.
    enum Join: Sendable { case trailing, bottom }

    func join(_ index: Int) -> Join? {
        if isThreeAcross { return index % Self.columns == Self.columns - 1 ? .trailing : nil }
        return index / Self.columns == Self.rows - 1 && item.minY == bag.maxY + Self.gap ? .bottom : nil
    }

    /// The eleven places of the worn figure in a column of this size.
    struct Lattice: Equatable, Sendable {
        let socket: CGFloat
        let size: CGSize
    }

    /// Any shorter and the small sockets would touch.
    static let smallestLattice: CGFloat = 64 / 0.19

    /// The sockets stand at fixed fractions of the figure, so it is drawn a
    /// little wider than a narrow column to keep them from touching.
    static func lattice(in column: CGSize) -> Lattice {
        let socket: CGFloat = column.width >= 320 && column.height >= 445 ? 76 : 60
        let wanted = max(column.width, socket == 76 ? 384 : 320)
        let width = min(wanted, max(column.width, (column.width - socket) / 0.6))
        let height = min(max(column.height, (socket + 4) / 0.19), width * 1.8)
        return Lattice(socket: socket, size: CGSize(width: width.rounded(), height: height.rounded(.down)))
    }
}
