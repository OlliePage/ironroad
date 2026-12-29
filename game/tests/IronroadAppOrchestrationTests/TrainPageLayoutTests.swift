import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Train page layout")
struct TrainPageLayoutTests {
    @Test("From 640 points of page the list stands beside the work",
          arguments: [(1_043, 700, 2), (679, 1_000, 2), (640, 700, 2), (639, 700, 1), (589, 1_000, 1), (347, 560, 1)]
              as [(CGFloat, CGFloat, Int)])
    func columns(width: CGFloat, height: CGFloat, expected: Int) throws {
        let size = CGSize(width: width, height: height)
        let layout = TrainPageLayout.make(size: size)
        let page = CGRect(origin: .zero, size: size)
        #expect(layout.columns == expected)
        #expect(layout.finishBeneathList == (expected == 2))
        #expect(page.contains(layout.work))
        guard expected == 2 else {
            #expect(layout.exercises == nil)
            #expect(layout.work == page)
            return
        }
        let list = try #require(layout.exercises)
        #expect(page.contains(list))
        #expect(list.maxX < layout.work.minX)
        #expect(layout.work.maxX == width)
        #expect(layout.work.width >= 380, "Five whole rep counts need this much")
    }

    @Test("The list is as wide as the boards draw it: 258 upright, and no wider than it is given on its side")
    func listWidths() {
        #expect(TrainPageLayout.make(size: CGSize(width: 679, height: 1_000)).exercises?.width == 258)
        #expect(TrainPageLayout.make(size: CGSize(width: 1_043, height: 700)).exercises?.width == 320)
        #expect(TrainPageLayout.make(size: CGSize(width: 1_043, height: 700), widestList: 340).exercises?.width == 340)
    }

    @Test("A size of nothing makes no negative frame", arguments: [CGSize.zero, CGSize(width: 40, height: 20)])
    func degenerate(size: CGSize) {
        let layout = TrainPageLayout.make(size: size)
        #expect(layout.work.width >= 0 && layout.work.height >= 0)
    }
}
