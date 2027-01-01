import Foundation
import Testing
@testable import IronroadAppOrchestration

/// The frame is measured inside the safe area. Only the iPad rail has an outer margin.
@Suite("Shell layout")
struct ShellLayoutTests {
    private static func shell(window width: CGFloat, height: CGFloat = 900) -> CGSize {
        CGSize(width: width - 2 * ShellLayout.outerMargin, height: height)
    }

    @Test("The phone uses the whole safe width and keeps the tabs clear of the page",
          arguments: [375, 393, 402, 430, 440] as [CGFloat], [false, true])
    func phoneFrames(width: CGFloat, inFight: Bool) {
        let window = CGSize(width: width, height: 756)
        let style = ShellLayout.style(windowWidth: width, previous: nil)
        let size = style.frameSize(in: window)
        #expect(size == window)
        let layout = ShellLayout.make(size: size, style: style, inFight: inFight, showsTrain: true, liveBarHeight: 0)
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
        let style = ShellLayout.style(windowWidth: width, previous: previous)
        #expect(style == expected)
        let size = style.frameSize(in: CGSize(width: width, height: 900))
        #expect(size == (expected == .pad ? CGSize(width: width - 14, height: 897) : CGSize(width: width, height: 900)))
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

    @Test("TRAIN has no bell, so its figures go to the end of the strip, and every other page keeps its place",
          arguments: [CGSize(width: 1210, height: 834), CGSize(width: 834, height: 1210), CGSize(width: 744, height: 1133)])
    func figuresOnTrain(window: CGSize) throws {
        let layout = ShellLayout.make(size: Self.shell(window: window.width, height: window.height - 47), inFight: false, showsTrain: true)
        let usual = try #require(layout.resources), onTrain = try #require(layout.resources(on: .train))
        #expect(layout.panel.maxX - onTrain.maxX == 16, "PadTrainHome: 22 from the window, whose page ends at 6")
        #expect(onTrain.size == usual.size && onTrain.minY == usual.minY)
        #expect(onTrain.minX - usual.minX == layout.titleTrailingInset(on: .home) - layout.titleTrailingInset(on: .train))
        for page in [ShellDestination.home, .adventureLog, .skills] { #expect(layout.resources(on: page) == usual) }
        #expect(ShellLayout.make(size: Self.shell(window: 402), inFight: false).resources(on: .train) == nil)
    }

    @Test("A page's switch stands beside its title in landscape only",
          arguments: [(1376, true), (1210, true), (1133, true), (1032, false), (834, false), (402, false)] as [(CGFloat, Bool)])
    func switchPlace(width: CGFloat, beside: Bool) {
        #expect(ShellLayout.make(size: Self.shell(window: width), inFight: false).titleHoldsSwitch == beside)
    }

    @Test("The rail's nine tabs, with or without Train's larger tile, fit a full-height iPad and never shrink below 56 points",
          arguments: [(985, 86, 86), (787, 78, 70), (697, 68, 60), (619, 59, 56), (550, 56, 56), (480, 56, 56)]
              as [(CGFloat, CGFloat, CGFloat)])
    func tabHeights(height: CGFloat, alone: CGFloat, besideTrain: CGFloat) {
        let size = Self.shell(window: 1210, height: height)
        let without = ShellLayout.make(size: size, inFight: false)
        #expect(without.railTabHeight == alone)
        #expect(without.railScrolls == (height < 9 * 56))
        let with = ShellLayout.make(size: size, inFight: false, showsTrain: true)
        #expect(with.railTabHeight == besideTrain)
        #expect(with.railScrolls == (height < 9 * 56 + 116))
        #expect(with.railScrolls || 9 * with.railTabHeight + ShellLayout.railTrainHeight <= height, "Nothing overlaps Train")
    }

    @Test("A shrunk workout's bar floats over the foot of the iPhone's page and moves nothing")
    func phoneBar() throws {
        let size = Self.shell(window: 402, height: 774)
        let without = ShellLayout.make(size: size, inFight: false, showsTrain: true)
        #expect(without.liveBar == nil)
        let layout = ShellLayout.make(size: size, inFight: false, showsTrain: true, liveBarHeight: 50)
        let bar = try #require(layout.liveBar)
        #expect(bar.width == 358 && bar.height == 50)
        #expect(bar.midX == size.width / 2)
        #expect(bar.maxY == size.height - ShellLayout.bottomRailHeight)
        #expect(layout.well == without.well)
        #expect(layout.panel == without.panel)
        #expect(layout.bell == without.bell)
        #expect(layout.notice == without.notice)
        #expect(layout.pageBottomMargin == without.pageBottomMargin)

        // A name of two lines makes it taller, upwards, and the page ends that much sooner.
        let tall = ShellLayout.make(size: size, inFight: false, showsTrain: true, liveBarHeight: 70)
        #expect(tall.liveBar?.maxY == bar.maxY)
        #expect(tall.liveBar?.height == 70)
        #expect(tall.pageBottomMargin == without.pageBottomMargin + 20)
        #expect(tall.panel == without.panel)
    }

    @Test("On iPad the page gives up the bar's height and the bar stands in it, right of the rail",
          arguments: [CGSize(width: 1210, height: 834), CGSize(width: 834, height: 1210), CGSize(width: 744, height: 1133)])
    func padBar(window: CGSize) throws {
        let size = Self.shell(window: window.width, height: window.height - 47)
        let without = ShellLayout.make(size: size, inFight: false, showsTrain: true)
        let layout = ShellLayout.make(size: size, inFight: false, showsTrain: true, liveBarHeight: 64)
        let bar = try #require(layout.liveBar)
        #expect(layout.panel.height == without.panel.height - 64)
        #expect(layout.panel.minX == without.panel.minX && layout.panel.width == without.panel.width)
        #expect(layout.panel.minY == without.panel.minY)
        #expect(bar.height == 58 && bar.width == layout.panel.width && bar.minX == layout.panel.minX)
        #expect(bar.minY >= layout.panel.maxY + 6)
        #expect(bar.maxY == without.panel.maxY)
        #expect(layout.rail == without.rail && layout.railTabHeight == without.railTabHeight)
        #expect(layout.resources == without.resources && layout.bell == without.bell)
    }

    @Test("A workout fills an iPhone, and on iPad the open page below its title")
    func workoutFrames() throws {
        let phoneWindow = CGSize(width: 402, height: 874)
        let phone = ShellLayout.make(size: Self.shell(window: 402, height: 756), inFight: false, showsTrain: true)
        #expect(phone.workoutFrame(.page, in: phoneWindow) == CGRect(origin: .zero, size: phoneWindow))
        #expect(phone.workoutFrame(.window, in: phoneWindow) == CGRect(origin: .zero, size: phoneWindow))

        let window = CGSize(width: 1210, height: 810)
        let pad = ShellLayout.make(size: Self.shell(window: 1210, height: 787), inFight: false, showsTrain: true)
        let frame = pad.workoutFrame(.page, in: window)
        let panel = pad.panel.offsetBy(dx: ShellLayout.outerMargin, dy: 0)
        #expect(panel.contains(frame))
        #expect(frame.minX > ShellLayout.outerMargin + ShellLayout.railWidth)
        #expect(frame.minY >= pad.panel.minY + pad.titleTopPadding + pad.titleHeight)
        #expect(frame.maxY == panel.maxY)
        #expect(pad.workoutFrame(.window, in: window) == CGRect(origin: .zero, size: window))
    }

    @Test("A window narrowed in the middle of a workout keeps the bar on its other layout")
    func narrowed() {
        let wide = ShellLayout.make(size: Self.shell(window: 1210), inFight: false, showsTrain: true, liveBarHeight: 64)
        let narrow = ShellLayout.make(size: Self.shell(window: 600), inFight: false, previous: wide.style,
                                      showsTrain: true, liveBarHeight: 50)
        #expect(wide.style == .pad && narrow.style == .phone)
        #expect(wide.liveBar != nil && narrow.liveBar != nil)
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

    @Test("The iPad's rail lists the phone's top row, then Train by itself, then the rest of the bottom row")
    func railOrder() {
        for showsTrain in [false, true] {
            let now = ShellDestination.tabs(inFight: false, showsTrain: showsTrain)
            #expect(ShellDestination.railGroups(inFight: false, showsTrain: showsTrain)
                == (showsTrain ? [now.top, [.train], now.bottom.filter { $0 != .train }] : [now.top, now.bottom]))
            #expect(ShellDestination.railGroups(inFight: true, showsTrain: showsTrain)
                == [[.bag, .home, .adventureLog, .settings]])
        }
    }

    @Test("A keyboard numbers the first nine tabs down the rail, and Settings keeps Command-comma")
    func shortcuts() {
        let with = ShellDestination.shortcuts(showsTrain: true)
        #expect(with.map(\.key) == ["1", "2", "3", "4", "5", "6", "7", "8", "9"])
        #expect(with[5].tab == .train && with[7].tab == .home && with[8].tab == .adventureLog)
        let without = ShellDestination.shortcuts(showsTrain: false)
        #expect(without.count == 9)
        #expect(without[6].tab == .home && without[7].tab == .adventureLog && without[8].tab == .settings)
    }

    @Test("A size of nothing makes no negative frame", arguments: [CGSize.zero, CGSize(width: 40, height: 20)])
    func degenerate(size: CGSize) {
        let layout = ShellLayout.make(size: size, inFight: false)
        #expect(layout.well.width >= 0 && layout.well.height >= 0)
        #expect(layout.panel.width >= 0 && layout.panel.height >= 0)
        #expect(layout.notice.width >= 0)
    }
}
