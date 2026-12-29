import Foundation
import Testing
@testable import IronroadAppOrchestration

/// `width` is the page inside the shell's margins, on each iPad and each way up.
@Suite("Log page layout")
struct LogPageLayoutTests {
    private static func page(window: CGSize) -> CGFloat {
        let shell = ShellLayout.make(size: CGSize(width: window.width - 2 * ShellLayout.outerMargin,
                                                  height: window.height - 47), inFight: false)
        return shell.panel.width - 2 * shell.contentPadding
    }

    private static func layout(_ width: CGFloat) -> LogPageLayout { LogPageLayout(width: width, two: 640, three: 960) }

    @Test("Three columns on every iPad on its side, two upright, one on an upright mini",
          arguments: [(CGSize(width: 1376, height: 1032), LogPageLayout.Columns.three),
                      (CGSize(width: 1210, height: 834), .three), (CGSize(width: 1133, height: 744), .three),
                      (CGSize(width: 1032, height: 1376), .two), (CGSize(width: 834, height: 1210), .two),
                      (CGSize(width: 744, height: 1133), .one)])
    func columns(window: CGSize, expected: LogPageLayout.Columns) {
        let width = Self.page(window: window)
        let layout = Self.layout(width)
        #expect(layout.columns == expected)
        #expect(layout.list >= 284)
        switch expected {
        case .one: #expect(layout.list == width && layout.detail == width)
        case .two:
            #expect(layout.list + layout.gap + layout.detail == width)
            #expect(layout.detail >= 370)
        case .three:
            #expect(abs(layout.list + layout.detail + layout.inspector + 2 * layout.gap - width) < 0.01)
            #expect(layout.detail >= 350)
            #expect(layout.inspector >= 270)
            #expect(layout.workout(hasInspector: false) == layout.detail + layout.gap + layout.inspector)
            #expect(layout.pets >= 340)
        }
    }

    @Test("A floating card stands to the right of what it names, or to the left at the page's edge")
    func floating() {
        let page = CGSize(width: 1000, height: 800), size = CGSize(width: 258, height: 250)
        let middle = LogPageLayout.floating(size, beside: CGRect(x: 300, y: 400, width: 100, height: 112), gap: 18, in: page)
        #expect(middle.isRight)
        #expect(middle.frame == CGRect(x: 418, y: 331, width: 258, height: 250))

        let edge = LogPageLayout.floating(size, beside: CGRect(x: 880, y: 4, width: 100, height: 112), gap: 18, in: page)
        #expect(!edge.isRight)
        #expect(edge.frame.maxX == 862)
        #expect(edge.frame.minY == 0, "It never leaves the page")

        let foot = LogPageLayout.floating(size, beside: CGRect(x: 300, y: 760, width: 100, height: 112), gap: 18, in: page)
        #expect(foot.frame.maxY == 800)
    }
}
