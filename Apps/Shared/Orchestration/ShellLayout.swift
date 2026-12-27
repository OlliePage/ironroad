import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The side of an open page its tab is joined to.
enum ShellEdge: Sendable {
    case top, bottom, leading
}

/// Where the shell's parts stand, worked out from the size of the window and
/// nothing else. A window of 700 points or more has the iPad's rail; anything
/// narrower, on any device, has the iPhone's two bars.
///
/// Only these numbers change when a window crosses that width. The pages stay
/// at one place in the view tree, so none loses its scroll position, its
/// chosen row or a half-typed setup code.
struct ShellLayout: Equatable, Sendable {
    enum Style: Sendable { case phone, pad }

    static let railWindowWidth: CGFloat = 700
    /// A window being dragged past the edge would otherwise flicker between the two.
    static let barsWindowWidth: CGFloat = 690
    /// The shell's own margin at each side, outside the size it measures.
    static let outerMargin: CGFloat = 7

    static let sideRailWidth: CGFloat = 4
    static let topRailHeight: CGFloat = 79
    static let bottomRailHeight: CGFloat = 85
    static let resourceHeight: CGFloat = 44
    static let resourceMaxWidth: CGFloat = 370
    static let railWidth: CGFloat = 96
    static let railGap: CGFloat = 16
    static let railTabHeights: ClosedRange<CGFloat> = 56...86
    static let railTabCount: CGFloat = 9
    static let bellSize: CGFloat = 44
    static let noticeMaxWidth: CGFloat = 440

    let style: Style
    /// The world behind the pages. On iPad it stands behind the rail as well.
    let well: CGRect
    /// The outline of the open page.
    let panel: CGRect
    /// The iPad's column of tabs.
    let rail: CGRect?
    let railTabHeight: CGFloat
    let railScrolls: Bool
    /// The four figures' fixed place on iPad. On iPhone the player drags them.
    let resources: CGRect?
    /// The centre of the bell.
    let bell: CGPoint
    let contentPadding: CGFloat
    let titleTopPadding: CGFloat
    let titleSize: CGFloat
    let titleHeight: CGFloat
    /// What the figures and bell take from the title's row.
    let titleTrailingInset: CGFloat
    /// Space left under a page's last row.
    let pageBottomMargin: CGFloat
    /// Where a banner hangs: on iPad at the right of the page, under the strip,
    /// where the bell is. Its height is only the room there is.
    let notice: CGRect

    /// Whether a page's own switch, such as WORKOUTS, LIFTS and COLLECTIONS,
    /// fits beside the title. Where it does not, the page gives it a line of its own.
    var titleHoldsSwitch: Bool { style == .pad && panel.width >= 1_000 }

    static func style(shellWidth: CGFloat, previous: Style?) -> Style {
        let window = shellWidth + 2 * outerMargin
        return window >= (previous == .pad ? barsWindowWidth : railWindowWidth) ? .pad : .phone
    }

    static func make(size: CGSize, inFight: Bool, previous: Style? = nil) -> ShellLayout {
        style(shellWidth: size.width, previous: previous) == .pad
            ? pad(size: size) : phone(size: size, inFight: inFight)
    }

    func sourceEdge(for destination: ShellDestination) -> ShellEdge {
        style == .pad ? .leading : destination.opensFromTop ? .top : .bottom
    }

    private static func phone(size: CGSize, inFight: Bool) -> ShellLayout {
        let top = inFight ? 0 : topRailHeight
        let well = CGRect(x: sideRailWidth, y: top, width: max(0, size.width - 2 * sideRailWidth),
                          height: max(0, size.height - top - bottomRailHeight))
        return ShellLayout(
            style: .phone, well: well, panel: inset(well, dx: 4, dy: 8),
            rail: nil, railTabHeight: 0, railScrolls: false, resources: nil,
            bell: CGPoint(x: size.width - 38, y: well.minY + 38),
            contentPadding: 12, titleTopPadding: 12, titleSize: 23, titleHeight: 44, titleTrailingInset: 0,
            pageBottomMargin: ShellChrome.fadeHeight + 52,
            notice: CGRect(x: 8, y: 0, width: max(0, size.width - 16), height: size.height))
    }

    private static func pad(size: CGSize) -> ShellLayout {
        let rail = CGRect(x: 0, y: 0, width: railWidth, height: size.height)
        let left = rail.maxX + railGap
        let panel = CGRect(x: left, y: 2, width: max(0, size.width - left - 1), height: max(0, size.height - 4))
        let padding: CGFloat = panel.width < 760 ? 14 : 20
        let titleHeight: CGFloat = 60
        let titleTop: CGFloat = 4
        let centre = panel.minY + titleTop + titleHeight / 2
        let bell = CGPoint(x: panel.maxX - padding - bellSize / 2 + 8, y: centre)
        let right = bell.x - bellSize / 2 - 4
        let width = min(resourceMaxWidth, max(0, right - panel.minX - padding - 170))
        let resources = CGRect(x: right - width, y: centre - resourceHeight / 2, width: width, height: resourceHeight)
        let noticeWidth = min(noticeMaxWidth, max(0, panel.width - 2 * padding))
        return ShellLayout(
            style: .pad, well: CGRect(origin: .zero, size: size), panel: panel, rail: rail,
            railTabHeight: min(railTabHeights.upperBound, max(railTabHeights.lowerBound,
                                                              ((size.height - 80) / railTabCount).rounded(.down))),
            railScrolls: size.height < railTabCount * railTabHeights.lowerBound,
            resources: resources, bell: bell, contentPadding: padding, titleTopPadding: titleTop,
            titleSize: panel.width < 760 ? 26 : 32, titleHeight: titleHeight,
            titleTrailingInset: panel.maxX - padding - resources.minX + 12,
            pageBottomMargin: 16,
            notice: CGRect(x: panel.maxX - padding - noticeWidth, y: panel.minY + 72, width: noticeWidth,
                           height: max(0, panel.height - 72)))
    }

    /// `insetBy` gives a null rectangle when there is nothing left; this gives an empty one.
    private static func inset(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: rect.minX + dx, y: rect.minY + dy,
               width: max(0, rect.width - 2 * dx), height: max(0, rect.height - 2 * dy))
    }
}

extension ShellDestination {
    /// The iPad's rail, top to bottom: the iPhone's top row, then its bottom
    /// row. A fight leaves only the bottom row's four.
    static func railGroups(inFight: Bool) -> [[ShellDestination]] {
        inFight ? [bottomRow(inFight: true)] : [topRow, bottomRow]
    }
}
