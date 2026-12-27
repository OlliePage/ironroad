import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How the Log's page is divided, from its own measured width and nothing else.
struct LogPageLayout: Equatable, Sendable {
    enum Columns: Sendable { case one, two, three }

    let columns: Columns
    let gap: CGFloat
    /// The list of workouts or lifts.
    let list: CGFloat
    /// What was chosen in it.
    let detail: CGFloat
    /// One exercise's sets, or a skill's sources, beside the workout.
    let inspector: CGFloat
    /// The item collection, with the pets beside it or, at the page's whole
    /// width, below it.
    let items: CGFloat
    let pets: CGFloat
    /// Smaller pictures and closer rows, where three columns share an 11-inch page.
    let isCompact: Bool

    /// How far a list runs on under the gap beside it, so that the neck of its
    /// open row covers the next pane's outline.
    var reach: CGFloat { gap + 1.5 }

    var collectionsStandSideBySide: Bool { columns == .three }

    /// `two` and `three` are the widths from which that many columns fit.
    init(width: CGFloat, two: CGFloat, three: CGFloat) {
        let width = max(0, width)
        columns = width >= three ? .three : width >= two ? .two : .one
        gap = width >= 1_000 || (width < three && width >= 800) ? 18 : 14
        isCompact = columns == .three && width < 1_100
        switch columns {
        case .one:
            list = width
            detail = width
            inspector = 0
        case .two:
            list = min(360, max(284, (width * 0.393).rounded()))
            detail = width - gap - list
            inspector = 0
        case .three:
            list = min(360, max(284, (width * 0.30).rounded()))
            let rest = width - list - 2 * gap
            detail = (rest * 0.565).rounded()
            inspector = rest - detail
        }
        if columns == .three {
            items = ((width - gap) * 0.635).rounded()
            pets = width - gap - items
        } else {
            items = width
            pets = width
        }
    }

    /// The workout's own column, or both columns when it has nothing to open
    /// beside it.
    func workout(hasInspector: Bool) -> CGFloat {
        hasInspector || columns != .three ? detail : detail + gap + inspector
    }

    /// Where a card floating beside the item it names goes: to its right, or to
    /// its left when the page ends there.
    static func floating(_ size: CGSize, beside anchor: CGRect, gap: CGFloat, in page: CGSize) -> (frame: CGRect, isRight: Bool) {
        let isRight = anchor.maxX + gap + size.width <= page.width || anchor.minX - gap - size.width < 0
        let x = isRight ? min(anchor.maxX + gap, max(0, page.width - size.width)) : anchor.minX - gap - size.width
        let y = min(max(0, anchor.midY - size.height / 2), max(0, page.height - size.height))
        return (CGRect(origin: CGPoint(x: x, y: y), size: size), isRight)
    }
}
