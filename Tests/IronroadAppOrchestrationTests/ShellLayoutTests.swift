import Foundation
import Testing
@testable import IronroadAppOrchestration

/// `size` is what the shell's `GeometryReader` measures: the window less its
/// safe areas and the shell's own margin of 7 points each side and 3 below.
@Suite("Shell layout")
struct ShellLayoutTests {
    private static func shell(window width: CGFloat, height: CGFloat = 900) -> CGSize {
        CGSize(width: width - 2 * ShellLayout.outerMargin, height: height)
    }

    @Test("Every iPhone width keeps the frames it has always had",
          arguments: [375, 393, 402, 430, 440] as [CGFloat], [false, true])
    func phoneFramesAreUnchanged(width: CGFloat, inFight: Bool) {
        let size = Self.shell(window: width, height: 756)
        let layout = ShellLayout.make(size: size, inFight: inFight)
        let top: CGFloat = inFight ? 0 : 79
        #expect(layout.style == .phone)
        #expect(layout.rail == nil)
        #expect(layout.well == CGRect(x: 4, y: top, width: size.width - 8, height: 756 - top - 85))
        #expect(layout.panel == layout.well.insetBy(dx: 4, dy: 8))
        #expect(layout.contentPadding == 12)
        #expect(layout.pageBottomMargin == 68)
        #expect(layout.titleTopPadding == 12)
        #expect(layout.bell == CGPoint(x: size.width - 38, y: top + 38))
        #expect(layout.titleSize == 23)
        #expect(layout.titleHeight == 44)
        #expect(layout.titleTrailingInset == 0)
        #expect(layout.resources == nil, "The player's own dragged place decides it on iPhone")
        #expect(layout.notice == CGRect(x: 8, y: 0, width: size.width - 16, height: 756))
    }

    @Test("The rail appears at 700 points of window and goes again below 690",
          arguments: [(699, nil, ShellLayout.Style.phone), (700, nil, .pad), (695, .pad, .pad),
                      (690, .pad, .pad), (689, .pad, .phone), (699, .phone, .phone)]
              as [(CGFloat, ShellLayout.Style?, ShellLayout.Style)])
    func threshold(width: CGFloat, previous: ShellLayout.Style?, expected: ShellLayout.Style) {
        let layout = ShellLayout.make(size: Self.shell(window: width), inFight: false, previous: previous)
        #expect(layout.style == expected)
    }

    @Test("On iPad the page fills everything beside the rail",
          arguments: [CGSize(width: 1376, height: 1032), CGSize(width: 1210, height: 834),
                      CGSize(width: 1133, height: 744), CGSize(width: 1032, height: 1376),
                      CGSize(width: 834, height: 1210), CGSize(width: 744, height: 1133)])
    func padFrames(window: CGSize) throws {
        let size = Self.shell(window: window.width, height: window.height - 47)
        let layout = ShellLayout.make(size: size, inFight: false)
        let rail = try #require(layout.rail)
        #expect(layout.style == .pad)
        #expect(rail.minX == 0 && rail.width == 96)
        #expect(rail.height == size.height)
        #expect(layout.panel.minX - rail.maxX == 16)
        #expect(layout.panel.maxX == size.width - 1)
        #expect(layout.panel.maxY <= size.height)
        #expect(layout.panel.width >= 600)
        #expect(layout.well == CGRect(origin: .zero, size: size), "The gate stands behind the rail too")
        #expect(layout.pageBottomMargin == 16)
    }

    @Test("The four figures and the bell keep one place in the title strip, clear of each other",
          arguments: [744, 834, 1032, 1210, 1376] as [CGFloat])
    func strip(width: CGFloat) throws {
        let layout = ShellLayout.make(size: Self.shell(window: width), inFight: false)
        let resources = try #require(layout.resources)
        #expect(resources.height == 44)
        #expect(resources.width <= 370)
        #expect(layout.panel.contains(resources))
        #expect(resources.midY == layout.bell.y)
        #expect(resources.midY == layout.panel.minY + layout.titleTopPadding + layout.titleHeight / 2)
        #expect(layout.bell.x - 22 >= resources.maxX)
        #expect(layout.bell.x + 22 <= layout.panel.maxX)
        #expect(layout.titleTrailingInset >= layout.panel.maxX - layout.contentPadding - resources.minX)
        #expect(resources.minX - layout.panel.minX - layout.contentPadding >= 150, "Room for ADVENTURE LOG")
    }

    @Test("A page's switch stands beside its title in landscape only",
          arguments: [(1376, true), (1210, true), (1133, true), (1032, false), (834, false), (402, false)] as [(CGFloat, Bool)])
    func switchPlace(width: CGFloat, beside: Bool) {
        #expect(ShellLayout.make(size: Self.shell(window: width), inFight: false).titleHoldsSwitch == beside)
    }

    @Test("The rail's nine tabs fit a full-height iPad and never shrink below 56 points",
          arguments: [(985, 86), (787, 78), (697, 68), (480, 56)] as [(CGFloat, CGFloat)])
    func tabHeights(height: CGFloat, expected: CGFloat) {
        let layout = ShellLayout.make(size: Self.shell(window: 1210, height: height), inFight: false)
        #expect(layout.railTabHeight == expected)
        #expect(layout.railScrolls == (height < 9 * 56))
    }

    @Test("A banner hangs at the right of the page, under the strip, at a readable width")
    func notices() {
        let wide = ShellLayout.make(size: Self.shell(window: 1376), inFight: false)
        #expect(wide.notice.width == 440)
        for width in [1376, 1210, 1133, 1032, 834, 744, 700] as [CGFloat] {
            let layout = ShellLayout.make(size: Self.shell(window: width), inFight: false)
            #expect(layout.notice.maxX == layout.panel.maxX - layout.contentPadding)
            #expect(layout.notice.minX >= layout.panel.minX + layout.contentPadding)
            // Clear of the title, the figures and the bell.
            #expect(layout.notice.minY >= layout.panel.minY + layout.titleTopPadding + layout.titleHeight)
        }
    }

    @Test("A page joins its tab from the side on iPad and from its own rail on iPhone")
    func sourceEdge() {
        let pad = ShellLayout.make(size: Self.shell(window: 1210), inFight: false)
        let phone = ShellLayout.make(size: Self.shell(window: 402), inFight: false)
        for destination in ShellDestination.allCases {
            #expect(pad.sourceEdge(for: destination) == .leading)
            #expect(phone.sourceEdge(for: destination) == (destination.opensFromTop ? .top : .bottom))
        }
    }

    @Test("The iPad's rail lists the tabs in the phone's order: the top row, then the bottom row")
    func railOrder() {
        #expect(ShellDestination.railGroups(inFight: false) == [ShellDestination.topRow, ShellDestination.bottomRow])
        #expect(ShellDestination.railGroups(inFight: true) == [ShellDestination.bottomRow(inFight: true)])
    }

    @Test("A size of nothing makes no negative frame", arguments: [CGSize.zero, CGSize(width: 40, height: 20)])
    func degenerate(size: CGSize) {
        let layout = ShellLayout.make(size: size, inFight: false)
        #expect(layout.well.width >= 0 && layout.well.height >= 0)
        #expect(layout.panel.width >= 0 && layout.panel.height >= 0)
        #expect(layout.notice.width >= 0)
    }
}
