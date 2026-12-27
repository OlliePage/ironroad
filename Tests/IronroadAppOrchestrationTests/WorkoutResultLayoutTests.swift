import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// Every size an iPad offers a full-screen moment, less its safe areas: the
/// three iPads both ways up.
private let windows: [CGSize] = [
    CGSize(width: 1_376, height: 988), CGSize(width: 1_032, height: 1_332),
    CGSize(width: 1_210, height: 790), CGSize(width: 834, height: 1_166),
    CGSize(width: 1_133, height: 700), CGSize(width: 744, height: 1_089),
]

@Suite("Workout result layout")
struct WorkoutResultLayoutTests {
    private struct Case {
        let window: CGSize
        let content: CGFloat
        let available: CGFloat
        let sideBySide: Bool

        init(_ window: CGSize, isQuiet: Bool = false) {
            self.window = window
            content = WorkoutResultLayout.panelWidth(window: window.width, isQuiet: isQuiet) - 2 * WorkoutResultLayout.inset
            available = window.height - 2 * WorkoutResultLayout.leastMargin(windowHeight: window.height)
                - WorkoutResultLayout.headerHeight - WorkoutResultLayout.bottomInset
            sideBySide = WorkoutResultLayout.isSideBySide(window: window)
        }

        func make(_ parts: WorkoutResultLayout.Parts) -> WorkoutResultLayout {
            .make(width: content, available: available, sideBySide: sideBySide, parts: parts)
        }
    }

    private func overlap(_ rects: [CGRect]) -> Bool {
        rects.indices.contains { i in
            rects.indices.contains { j in i < j && !rects[i].intersection(rects[j]).isEmpty }
        }
    }

    @Test("The panel always fits the window, whatever is in it, and its parts never cover one another", arguments: windows)
    func fits(window: CGSize) {
        for main in [150, 474, 900, 1_800] as [CGFloat] {
            for drop in [nil, 260, 500] as [CGFloat?] {
                for side in [nil, 180, 700] as [CGFloat?] {
                    let size = Case(window)
                    let layout = size.make(.init(main: main, drop: drop, side: side, footer: 46))
                    let parts = [layout.main, layout.drop, layout.side, layout.footer].compactMap { $0 }
                    #expect(layout.height <= size.available + 0.001)
                    #expect(!overlap(parts), "\(parts)")
                    for part in parts {
                        #expect(part.minX >= 0 && part.maxX <= size.content + 0.001)
                        #expect(part.minY >= 0 && part.maxY <= layout.height + 0.001)
                        #expect(part.height >= 0)
                    }
                    #expect(layout.footer.height == 46, "The buttons are always whole and always on show.")
                }
            }
        }
    }

    @Test("The drop is on show from the start at every size, tall enough to open", arguments: windows)
    func theDropIsOnShow(window: CGSize) throws {
        // Nine raised skills and nine lines of XP: the longest result there is.
        let layout = Case(window).make(.init(main: 1_400, drop: 520, side: 600, footer: 46))
        let drop = try #require(layout.drop)
        #expect(drop.height >= 470 && drop.width >= 320)
        #expect(layout.main.height >= 250, "The skills keep a readable part of the panel.")
    }

    @Test("On its side the drop fills the column beside the skills; upright it stands below them", arguments: windows)
    func whereTheDropStands(window: CGSize) throws {
        let size = Case(window)
        let layout = size.make(.init(main: 480, drop: 500, side: size.sideBySide ? nil : 240, footer: 46))
        let drop = try #require(layout.drop)
        if size.sideBySide {
            #expect(drop.minX > layout.main.maxX && drop.minY == 0)
            #expect(layout.footer.minX == drop.minX)
            #expect(drop.maxY + WorkoutResultLayout.rowGap == layout.footer.minY)
        } else {
            #expect(drop.minY > layout.main.maxY && drop.minX == 0)
            #expect(layout.side?.minX == layout.footer.minX)
            #expect(drop.maxY == layout.footer.maxY)
        }
    }

    @Test("The details are shown exactly once, whether or not there is a drop", arguments: [true, false], [true, false])
    func detailsHaveOnePlace(sideBySide: Bool, hasDrop: Bool) {
        let inMain = WorkoutResultLayout.detailsInMain(sideBySide: sideBySide, hasDrop: hasDrop)
        #expect(inMain == (sideBySide ? hasDrop : !hasDrop))
    }

    @Test("A result with little in it has a small panel")
    func hugs() {
        let size = Case(windows[0], isQuiet: true)
        #expect(WorkoutResultLayout.panelWidth(window: 1_376, isQuiet: true) == 1_120)
        #expect(size.make(.init(main: 420, drop: 300, footer: 46)).height == 420)
        #expect(size.make(.init(main: 150, side: 200, footer: 46)).height == 260)
    }

    @Test("Few raised skills are pictures, many are lines, and none is squeezed")
    func levelCards() {
        #expect(LevelCardGrid.make(count: 1, width: 778) == .init(columns: 1, card: .banner))
        #expect(LevelCardGrid.make(count: 3, width: 778) == .init(columns: 3, card: .tall))
        #expect(LevelCardGrid.make(count: 4, width: 778) == .init(columns: 4, card: .tall))
        #expect(LevelCardGrid.make(count: 4, width: 639) == .init(columns: 2, card: .line))
        #expect(LevelCardGrid.make(count: 9, width: 639) == .init(columns: 3, card: .line))
        for width in [600, 639, 668, 758, 778, 940] as [CGFloat] {
            for count in 1...9 {
                let grid = LevelCardGrid.make(count: count, width: width)
                #expect(grid.cardWidth(in: width) >= 180, "\(count) at \(width)")
            }
        }
    }

    @Test("Tiles leave no more of a last row empty than they must")
    func tiles() {
        #expect((1...9).map { LevelCardGrid.tileColumns(count: $0, width: 778) } == [1, 2, 3, 2, 3, 3, 3, 3, 3])
        #expect(LevelCardGrid.tileColumns(count: 9, width: 330) == 1)
    }
}

@Suite("Forge layout on iPad")
struct ForgeSceneLayoutTests {
    @Test("The die is in the scene, with room over it for the hammer, and the words are clear of both", arguments: windows)
    func scene(window: CGSize) {
        let panel = CGSize(width: window.width - 16, height: window.height - 10)
        let layout = ForgeSceneLayout.make(panel: panel, skillCount: 3)
        #expect(layout.scene.contains(layout.contact))
        #expect(layout.contact.y - 81 * layout.scale > 74, "The risen coin stays under Close and Skip.")
        #expect(layout.words.maxX <= panel.width && layout.words.maxY <= panel.height)
        #expect(!layout.words.contains(layout.contact))
        #expect(layout.wordsWidth <= layout.words.width)
        #expect(layout.picture.minX <= layout.scene.minX || panel.height > panel.width)
        #expect(abs(layout.picture.height / layout.picture.width - 1.5) < 0.001, "The picture is never stretched.")
    }

    @Test("Every skill of a full day's training fits, and the words with them", arguments: windows)
    func skills(window: CGSize) {
        let panel = CGSize(width: window.width - 16, height: window.height - 10)
        for count in 0...Skill.allCases.count {
            let layout = ForgeSceneLayout.make(panel: panel, skillCount: count)
            #expect(layout.skills.rows * layout.skills.columns >= count)
            #expect(count > 9 || layout.skills.columns == 3)
            #expect(ForgeSceneLayout.effortHeight + layout.skills.height <= layout.sharedHeight + 0.001, "\(count) skills")
            #expect(layout.sharedHeight + ForgeSceneLayout.fixedHeight <= layout.words.height + 0.001, "\(count) skills")
            #expect(layout.scene.contains(layout.contact))
        }
        #expect(ForgeSceneLayout.make(panel: panel, skillCount: 3).skills.icon == 64)
    }

    @Test("In the shortest window the skills scroll and the button keeps its place")
    func shortest() {
        let panel = CGSize(width: 984, height: 657)
        let layout = ForgeSceneLayout.make(panel: panel, skillCount: Skill.allCases.count)
        #expect(layout.skills.height > layout.sharedHeight - ForgeSceneLayout.effortHeight)
        #expect(layout.sharedHeight + ForgeSceneLayout.fixedHeight <= layout.words.height)
        #expect(ForgeSceneLayout.make(panel: panel, skillCount: 9).skills.columns == 5)
    }
}
