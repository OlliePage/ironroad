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
    enum Style: Sendable {
        case phone, pad

        var margin: CGFloat { self == .pad ? ShellLayout.outerMargin : 0 }
        var foot: CGFloat { self == .pad ? 3 : 0 }

        /// The safe area has already taken out the camera and home indicator.
        func frameSize(in window: CGSize) -> CGSize {
            CGSize(width: max(0, window.width - 2 * margin), height: max(0, window.height - foot))
        }
    }

    static let railWindowWidth: CGFloat = 700
    /// A window being dragged past the edge would otherwise flicker between the two.
    static let barsWindowWidth: CGFloat = 690
    /// The iPad frame stands in from the window. Phone tabs run all the way across.
    static let outerMargin: CGFloat = 7

    static let sideRailWidth: CGFloat = 4
    static let topRailHeight: CGFloat = 79
    static let bottomRailHeight: CGFloat = 85
    static let resourceHeight: CGFloat = 44
    static let resourceMaxWidth: CGFloat = 370
    static let railWidth: CGFloat = 96
    static let railGap: CGFloat = 16
    static let railTabHeights: ClosedRange<CGFloat> = 56...86
    /// Train's larger tile in the middle of the rail, and the least plain
    /// stone left above and below it together before the other tabs shrink.
    static let railTrainHeight: CGFloat = 116
    static let railTrainMargin: CGFloat = 36
    /// A shrunk workout's bar at its usual height: one line of name on iPhone,
    /// and on iPad the bar with the gap above it.
    static let phoneLiveBarHeight: CGFloat = 50
    static let padLiveBarHeight: CGFloat = 64
    static let padLiveBarGap: CGFloat = 6
    static let bellSize: CGFloat = 44
    /// How far inside an iPad's page TRAIN's rows start and its figures end.
    static let padTrainInset: CGFloat = 16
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
    /// The bar of a workout shrunk while the player looks elsewhere, or none.
    /// On iPhone it floats over the page's foot in the place of the four
    /// figures, on iPad it stands under the page's frame, so no page has to
    /// know about it.
    let liveBar: CGRect?

    /// How much of the window a workout takes.
    enum WorkoutFill: Sendable { case page, window }

    /// Where a workout stands in a window measured inside its safe area. On
    /// iPhone it has the whole of it; on iPad the open page below its title,
    /// so the tabs stay in view, unless it asks for the window.
    func workoutFrame(_ fill: WorkoutFill, in window: CGSize) -> CGRect {
        guard style == .pad, fill == .page else { return CGRect(origin: .zero, size: window) }
        let top = panel.minY + titleTopPadding + titleHeight
        return CGRect(x: panel.minX + Self.outerMargin, y: top, width: panel.width, height: max(0, panel.maxY - top))
    }

    /// The first line of the list a workout is chosen from, and what stands between its parts. On an iPhone that line is the
    /// shell's title in TRAIN and the list's own for a day of the week, and both are drawn by these: the list under it is one list.
    var chooserLine: CGFloat { style == .phone ? 36 : 40 }
    var chooserGap: CGFloat { style == .phone ? 8 : 10 }

    /// Whether a page's own switch, such as WORKOUTS, LIFTS and COLLECTIONS,
    /// fits beside the title. Where it does not, the page gives it a line of its own.
    var titleHoldsSwitch: Bool { style == .pad && panel.width >= 1_000 }

    /// Where the figures stand on a page of the iPad. TRAIN has no bell, and
    /// its boards draw them at the very end of the strip.
    func resources(on destination: ShellDestination?) -> CGRect? {
        guard destination == .train, let resources else { return resources }
        return resources.offsetBy(dx: panel.maxX - Self.padTrainInset - resources.maxX, dy: 0)
    }

    /// What the title's row leaves for them there.
    func titleTrailingInset(on destination: ShellDestination?) -> CGFloat {
        titleTrailingInset - ((resources(on: destination)?.minX ?? 0) - (resources?.minX ?? 0))
    }

    static func style(shellWidth: CGFloat, previous: Style?) -> Style {
        style(windowWidth: shellWidth + 2 * outerMargin, previous: previous)
    }

    static func style(windowWidth: CGFloat, previous: Style?) -> Style {
        windowWidth >= (previous == .pad ? barsWindowWidth : railWindowWidth) ? .pad : .phone
    }

    /// `liveBarHeight` is what a shrunk workout's bar asks for, 0 when there is none.
    static func make(size: CGSize, inFight: Bool, previous: Style? = nil, showsTrain: Bool = false,
                     liveBarHeight: CGFloat = 0) -> ShellLayout {
        make(size: size, style: style(shellWidth: size.width, previous: previous), inFight: inFight,
             showsTrain: showsTrain, liveBarHeight: liveBarHeight)
    }

    static func make(size: CGSize, style: Style, inFight: Bool, showsTrain: Bool, liveBarHeight: CGFloat) -> ShellLayout {
        style == .pad
            ? pad(size: size, showsTrain: showsTrain, liveBarHeight: liveBarHeight)
            : phone(size: size, inFight: inFight, liveBarHeight: liveBarHeight)
    }

    func sourceEdge(for destination: ShellDestination) -> ShellEdge {
        style == .pad ? .leading : destination.opensFromTop ? .top : .bottom
    }

    private static func phone(size: CGSize, inFight: Bool, liveBarHeight: CGFloat) -> ShellLayout {
        let top = inFight ? 0 : topRailHeight
        let well = CGRect(x: sideRailWidth, y: top, width: max(0, size.width - 2 * sideRailWidth),
                          height: max(0, size.height - top - bottomRailHeight))
        return ShellLayout(
            style: .phone, well: well, panel: inset(well, dx: 4, dy: 8),
            rail: nil, railTabHeight: 0, railScrolls: false, resources: nil,
            bell: CGPoint(x: size.width - 38, y: well.minY + 38),
            contentPadding: 12, titleTopPadding: 12, titleSize: 23, titleHeight: 44, titleTrailingInset: 0,
            pageBottomMargin: ShellChrome.fadeHeight + 52 + max(0, liveBarHeight - phoneLiveBarHeight),
            notice: CGRect(x: 8, y: 0, width: max(0, size.width - 16), height: size.height),
            liveBar: liveBarHeight > 0
                ? CGRect(x: well.minX + 11, y: well.maxY - liveBarHeight, width: max(0, well.width - 22), height: liveBarHeight)
                : nil)
    }

    private static func pad(size: CGSize, showsTrain: Bool, liveBarHeight: CGFloat) -> ShellLayout {
        let rail = CGRect(x: 0, y: 0, width: railWidth, height: size.height)
        let left = rail.maxX + railGap
        let page = CGRect(x: left, y: 2, width: max(0, size.width - left - 1), height: max(0, size.height - 4))
        let panel = CGRect(x: page.minX, y: page.minY, width: page.width, height: max(0, page.height - liveBarHeight))
        let tabCount = CGFloat(ShellDestination.railGroups(inFight: false, showsTrain: false).joined().count)
        let trainHeight = showsTrain ? railTrainHeight : 0
        let spare = showsTrain ? railTrainHeight + railTrainMargin : 80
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
                                                              ((size.height - spare) / tabCount).rounded(.down))),
            railScrolls: size.height < tabCount * railTabHeights.lowerBound + trainHeight,
            resources: resources, bell: bell, contentPadding: padding, titleTopPadding: titleTop,
            titleSize: panel.width < 760 ? 26 : 32, titleHeight: titleHeight,
            titleTrailingInset: panel.maxX - padding - resources.minX + 12,
            pageBottomMargin: 16,
            notice: CGRect(x: panel.maxX - padding - noticeWidth, y: panel.minY + 72, width: noticeWidth,
                           height: max(0, panel.height - 72)),
            liveBar: liveBarHeight > 0
                ? CGRect(x: panel.minX, y: panel.maxY + padLiveBarGap, width: panel.width,
                         height: max(0, liveBarHeight - padLiveBarGap))
                : nil)
    }

    /// `insetBy` gives a null rectangle when there is nothing left; this gives an empty one.
    private static func inset(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: rect.minX + dx, y: rect.minY + dy,
               width: max(0, rect.width - 2 * dx), height: max(0, rect.height - 2 * dy))
    }
}

extension ShellDestination {
    /// The iPad's rail, top to bottom: the iPhone's top row, Train by itself in
    /// the middle, then the bottom row. A fight leaves only the bottom row's four.
    static func railGroups(inFight: Bool, showsTrain: Bool) -> [[ShellDestination]] {
        let now = tabs(inFight: inFight, showsTrain: showsTrain)
        return [now.top, now.bottom.filter { $0 == .train }, now.bottom.filter { $0 != .train }].filter { !$0.isEmpty }
    }

    /// Command and a number for each tab down the rail, as far as nine keys go.
    /// The tenth is Settings, which has Command-comma.
    static func shortcuts(showsTrain: Bool) -> [(key: Character, tab: ShellDestination)] {
        zip("123456789", railGroups(inFight: false, showsTrain: showsTrain).joined()).map { (key: $0, tab: $1) }
    }
}
